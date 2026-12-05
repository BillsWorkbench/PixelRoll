import Foundation
import Darwin

nonisolated struct LibraryScanIssue: Codable, Equatable, Identifiable, Sendable {
    let folder: URL
    let item: String
    let message: String
    var id: String { folder.path + "#" + item }
}

nonisolated struct ScanDirectoryEntry: Codable, Sendable {
    let name: String
    let url: URL
    let directory: Bool
    let regular: Bool
    let package: Bool
    let symlink: Bool
    let modified: Date?
    let size: Int?
}

nonisolated struct ScanIORequest: Codable {
    var action: String
    var root: URL
    var path: URL
    var bookmark: Data?
}
nonisolated struct ScanIOPacket: Codable {
    var progress: String?
    var entries: [ScanDirectoryEntry]?
    var notes: NotesSnapshot?
    var error: String?
    var done = false
}
nonisolated enum ScanIOFailure: LocalizedError {
    case timedOut
    case message(String)
    var errorDescription: String? { if case .message(let value) = self { return value }; return "The server stopped responding. This folder was skipped and can be retried." }
}

// One persistent, read-only child per network scan. A blocked SMB syscall cannot
// hold the app's scanner forever; only this child is terminated on timeout.
nonisolated final class NetworkScanIO {
    private var process: Process?
    private var input: Pipe?
    private var output: Pipe?
    private var buffer = Data()
    private let root: URL
    private let timeout: TimeInterval
    private let executable: URL
    private let arguments: [String]
    private var bookmark: Data?
    init(root: URL, accessBookmark: Data? = nil, timeout: TimeInterval = 15, executable: URL? = nil, arguments: [String]? = nil) {
        self.root = root; self.timeout = timeout
        self.executable = executable ?? Bundle.main.executableURL!
        self.arguments = arguments ?? ["--fstop-scan-io"]
        bookmark = accessBookmark
    }
    deinit { stop() }
    private func start() throws {
        if process?.isRunning == true { return }
        stop()
        let child = Process(), stdin = Pipe(), stdout = Pipe()
        child.executableURL = executable; child.arguments = arguments
        child.standardInput = stdin; child.standardOutput = stdout; child.standardError = FileHandle.nullDevice
        try child.run()
        process = child; input = stdin; output = stdout
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let fd = stdout.fileHandleForReading.fileDescriptor
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    }
    func stop() {
        if let child = process, child.isRunning {
            // No shared-library write or user process is interrupted.
            _ = Darwin.kill(child.processIdentifier, SIGKILL)
        }
        try? input?.fileHandleForWriting.close(); try? output?.fileHandleForReading.close()
        process = nil; input = nil; output = nil; buffer.removeAll(keepingCapacity: false)
    }
    func request(_ action: String, path: URL, progress: ((String) -> Void)? = nil) throws -> ScanIOPacket {
        try Task.checkCancellation(); try start()
        var data = try JSONEncoder().encode(ScanIORequest(action: action, root: root, path: path, bookmark: bookmark))
        data.append(10)
        do { try input!.fileHandleForWriting.write(contentsOf: data) }
        catch { stop(); throw error }
        let fd = output!.fileHandleForReading.fileDescriptor
        var deadline = Date().addingTimeInterval(timeout)
        while true {
            if Task.isCancelled { stop(); throw CancellationError() }
            if Date() >= deadline { stop(); throw ScanIOFailure.timedOut }
            if let newline = buffer.firstIndex(of: 10) {
                let line = Data(buffer[..<newline]); buffer.removeSubrange(...newline)
                let packet = try JSONDecoder().decode(ScanIOPacket.self, from: line)
                if let item = packet.progress { deadline = Date().addingTimeInterval(timeout); progress?(item) }
                if packet.done {
                    if let error = packet.error { throw ScanIOFailure.message(error) }
                    return packet
                }
                continue
            }
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN | POLLHUP), revents: 0)
            let ready = Darwin.poll(&descriptor, 1, 100)
            if ready < 0 { if errno == EINTR { continue }; stop(); throw ScanIOFailure.message("The scan worker connection failed.") }
            guard ready > 0 else { continue }
            var bytes = [UInt8](repeating: 0, count: 32_768)
            let count = Darwin.read(fd, &bytes, bytes.count)
            if count > 0 {
                buffer.append(contentsOf: bytes.prefix(count))
                if buffer.count > 64 * 1_024 * 1_024 { stop(); throw ScanIOFailure.message("The directory response exceeded the scan limit.") }
            } else if count == 0 {
                stop(); throw ScanIOFailure.message("The read-only scan worker stopped unexpectedly. Retry the folder.")
            } else if errno != EAGAIN && errno != EINTR {
                stop(); throw ScanIOFailure.message("The scan worker response could not be read.")
            }
        }
    }
    func directory(_ path: URL, progress: ((String) -> Void)? = nil) throws -> [ScanDirectoryEntry] {
        try request("directory", path: path, progress: progress).entries ?? []
    }
    func notes(_ photo: URL, progress: ((String) -> Void)? = nil) throws -> NotesSnapshot {
        guard let result = try request("notes", path: photo, progress: progress).notes else { throw NotesError.invalid }
        return result
    }
}

nonisolated enum NetworkScanHelper {
    // Called before constructing any app windows, and by the test executables.
    @discardableResult static func runIfRequested() -> Bool {
        guard CommandLine.arguments.contains("--fstop-scan-io") else { return false }
        func send(_ packet: ScanIOPacket) {
            guard var data = try? JSONEncoder().encode(packet) else { return }
            data.append(10); try? FileHandle.standardOutput.write(contentsOf: data)
        }
        var input = Data()
        var access: URL?
        defer { access?.stopAccessingSecurityScopedResource() }
        while true {
            let chunk = FileHandle.standardInput.availableData
            if chunk.isEmpty { break }
            input.append(chunk)
            if input.count > 1_048_576 { break }
            while let newline = input.firstIndex(of: 10) {
                let line = Data(input[..<newline]); input.removeSubrange(...newline)
                do {
                    let request = try JSONDecoder().decode(ScanIORequest.self, from: line)
                    if access == nil, let data = request.bookmark {
                        var stale = false
                        if let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale), url.startAccessingSecurityScopedResource() { access = url }
                    }
                    let root = LibraryBrowsePath.components(request.root), path = LibraryBrowsePath.components(request.path)
                    guard path.starts(with: root) else { throw ScanIOFailure.message("The requested path is outside the library.") }
                    send(ScanIOPacket(progress: request.path.path))
                    switch request.action {
                    case "directory":
                        if try PhotoScanner.isExcludedContainer(request.path) || request.path.resourceValues(forKeys: [.isPackageKey]).isPackage == true {
                            send(ScanIOPacket(entries: [], done: true))
                            continue
                        }
                        let fm = FileManager.default
                        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]
                        let children = try fm.contentsOfDirectory(at: request.path, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
                        var records: [ScanDirectoryEntry] = []
                        for child in children {
                            send(ScanIOPacket(progress: child.path))
                            let value = try child.resourceValues(forKeys: keys)
                            let package = try value.isDirectory == true && (PhotoScanner.isExcludedContainer(child) || child.resourceValues(forKeys: [.isPackageKey]).isPackage == true)
                            records.append(ScanDirectoryEntry(name: child.lastPathComponent, url: child, directory: value.isDirectory == true, regular: value.isRegularFile == true, package: package,
                                symlink: value.isSymbolicLink == true, modified: value.contentModificationDate, size: value.fileSize))
                        }
                        send(ScanIOPacket(entries: records, done: true))
                    case "notes": send(ScanIOPacket(notes: try NotesStore.read(request.path), done: true))
                    default: throw ScanIOFailure.message("Unknown read-only scan operation.")
                    }
                } catch { send(ScanIOPacket(error: error.localizedDescription, done: true)) }
            }
        }
        Darwin.exit(0)
    }
}
