import Foundation
import UniformTypeIdentifiers

nonisolated struct PhotoFile: Identifiable, Hashable, Sendable {
    let url: URL
    let modifiedDate: Date?
    let fileSize: Int?
    nonisolated init(url: URL, modifiedDate: Date? = nil, fileSize: Int? = nil) {
        self.url = url
        self.modifiedDate = modifiedDate
        self.fileSize = fileSize
    }
    nonisolated var id: URL { url }
    nonisolated var isVideo: Bool { PhotoScanner.isVideo(url) }
}

nonisolated struct LibraryScanProgress: Sendable {
    let inspectedItems: Int
    let media: Int
    let folders: Int
    var phase = "Finding photos and videos"
    var folder = ""
}

nonisolated enum LibraryDiscoveryMode: Sendable { case automatic, directoryEntries }


nonisolated struct PreparedLibraryScan: Sendable {
    let result: ScanResult
    let tree: PhotoFolder
}

struct ScanResult: Sendable {
    let photos: [PhotoFile]
    let unreadableItems: Int
    let inspectedItems: Int
    let directories: [URL]
    let notes: [URL: NotesSnapshot]
    let noteErrors: [URL: String]
    let issues: [LibraryScanIssue]
    nonisolated init(photos: [PhotoFile], unreadableItems: Int, directories: [URL],
                     notes: [URL: NotesSnapshot] = [:], noteErrors: [URL: String] = [:], inspectedItems: Int = 0, issues: [LibraryScanIssue] = []) {
        self.issues = issues
        self.inspectedItems = inspectedItems
        self.photos = photos; self.unreadableItems = unreadableItems; self.directories = directories
        self.notes = notes; self.noteErrors = noteErrors
    }
}

enum PhotoScanner {
    nonisolated static let rawExtensions = ["nef", "nrw", "dng", "arw", "cr2", "cr3", "raf", "orf", "rw2", "pef", "srw"]

    nonisolated static func isVideo(_ url: URL) -> Bool {
        let suffix = url.pathExtension.lowercased()
        return suffix == "avi" || UTType(filenameExtension: suffix)?.conforms(to: .movie) == true
    }

    nonisolated static func isMedia(_ url: URL, type: UTType?) -> Bool {
        isPhoto(url, type: type) || isVideo(url)
    }

    nonisolated static func isPhoto(_ url: URL, type: UTType?) -> Bool {
        type?.conforms(to: .image) == true || rawExtensions.contains(url.pathExtension.lowercased())
    }

    // File traversal runs outside the main actor; original files are never modified.
    nonisolated static func scan(_ root: URL, includeNotes: Bool = true,
                                 progress: (@Sendable (LibraryScanProgress) -> Void)? = nil,
                                 mode: LibraryDiscoveryMode = .automatic, accessBookmark: Data? = nil) -> ScanResult {
        guard !isExcludedContainer(root) else { return ScanResult(photos: [], unreadableItems: 0, directories: []) }
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        let network = mode == .directoryEntries || root.pathComponents.dropFirst().first == "Volumes" || (try? root.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) != true
        if !network, (try? root.resourceValues(forKeys: [.isPackageKey]).isPackage) == true {
            return ScanResult(photos: [], unreadableItems: 0, directories: [])
        }
        var unreadable = 0, inspected = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
        let keySet = Set(keys)
        let fm = FileManager.default
        // Automatic recursive enumeration asks Launch Services to identify package
        // folders. On SMB this can read file data/extended attributes, depending on
        // installed applications. Network discovery uses only directory entries.
        let enumerator = network ? nil : fm.enumerator(at: root, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in unreadable += 1; return true })
        if !network && enumerator == nil { return ScanResult(photos: [], unreadableItems: 1, directories: []) }
        var photos: [PhotoFile] = [], directories: [URL] = []
        var notes: [URL: NotesSnapshot] = [:], noteErrors: [URL: String] = [:]
        var sidecarPaths: Set<String> = []
        let networkIO = network ? NetworkScanIO(root: root, accessBookmark: accessBookmark) : nil
        var issues: [LibraryScanIssue] = []
        var networkEntries: [ScanDirectoryEntry] = []
        var pending = [root], entryIndex = 0
        var lastItem = "", consecutiveTimeouts = 0
        var currentFolder = root, lastReport = Date.distantPast
        func report(_ phase: String = "Finding photos and videos", force: Bool = false) {
            guard progress != nil, force || Date().timeIntervalSince(lastReport) >= 0.25 else { return }
            let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            let path = currentFolder.path
            let folder = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : root.lastPathComponent
            progress?(LibraryScanProgress(inspectedItems: inspected, media: photos.count, folders: directories.count, phase: phase, folder: folder))
            lastReport = Date()
        }
        report(force: true)
        while !Task.isCancelled {
            let url: URL
            if network {
                if entryIndex >= networkEntries.count {
                    guard let folder = pending.popLast() else { break }
                    currentFolder = folder
                    report(force: true) // Publish the operation before a server call can block.
                    lastItem = folder.path
                    do {
                        networkEntries = try networkIO!.directory(folder) { item in lastItem = item; report() }
                        consecutiveTimeouts = 0
                    } catch {
                        if Task.isCancelled { break }
                        unreadable += 1; networkEntries = []
                        issues.append(LibraryScanIssue(folder: folder, item: lastItem, message: error.localizedDescription))
                        if case ScanIOFailure.timedOut = error { consecutiveTimeouts += 1 }
                        if consecutiveTimeouts >= 3 {
                            issues.append(LibraryScanIssue(folder: root, item: "", message: "The server stopped responding repeatedly. The remaining scan was stopped; reconnect and retry."))
                            break
                        }
                    }
                    entryIndex = 0
                    if networkEntries.isEmpty { continue }
                }
                url = networkEntries[entryIndex].url
                entryIndex += 1
            } else {
                guard let next = enumerator?.nextObject() as? URL else { break }
                url = next; currentFolder = url.deletingLastPathComponent()
            }
            inspected += 1; report()
            do {
                let record = network ? networkEntries[entryIndex - 1] : nil
                let values = network ? nil : try url.resourceValues(forKeys: keySet)
                if isExcludedContainer(url) {
                    if !network, values?.isDirectory == true { enumerator?.skipDescendants() }
                    continue
                }
                if includeNotes, url.pathExtension.lowercased() == NotesStore.fileExtension {
                    sidecarPaths.insert(url.deletingPathExtension().appendingPathExtension(NotesStore.fileExtension).path)
                }
                guard !(record?.symlink ?? values?.isSymbolicLink ?? false) else { continue }
                if record?.directory ?? values?.isDirectory ?? false {
                    let package = network ? record?.package == true : (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
                    if !package { directories.append(url); if network { pending.append(url) } }
                    continue
                }
                guard record?.regular ?? values?.isRegularFile ?? false else { continue }
                let inferred = UTType(filenameExtension: url.pathExtension.lowercased())
                // Never sniff video/photo contents just to list a network directory.
                let type = network ? inferred : inferred ?? (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
                if isMedia(url, type: type) { photos.append(PhotoFile(url: url, modifiedDate: record?.modified ?? values?.contentModificationDate, fileSize: record?.size ?? values?.fileSize)) }
            } catch { unreadable += 1 }
        }
        if includeNotes && !Task.isCancelled {
            consecutiveTimeouts = 0
            report("Reading catalog notes", force: true)
            for photo in photos {
                if Task.isCancelled { break }
                guard sidecarPaths.contains(photo.url.path + "." + NotesStore.fileExtension) else { continue }
                currentFolder = photo.url.deletingLastPathComponent(); report("Reading catalog notes")
                do {
                    if let networkIO { notes[photo.id] = try networkIO.notes(photo.url) { item in lastItem = item; report("Reading catalog notes") } }
                    else { notes[photo.id] = try NotesStore.read(photo.url) }
                    consecutiveTimeouts = 0
                } catch {
                    noteErrors[photo.id] = error.localizedDescription
                    issues.append(LibraryScanIssue(folder: photo.url.deletingLastPathComponent(), item: photo.url.lastPathComponent, message: error.localizedDescription))
                    if Task.isCancelled { break }
                    if case ScanIOFailure.timedOut = error { consecutiveTimeouts += 1 }
                    if consecutiveTimeouts >= 3 {
                        issues.append(LibraryScanIssue(folder: root, item: "", message: "The server stopped responding repeatedly while reading notes. Remaining notes were not read; reconnect and retry."))
                        break
                    }
                }
            }
        }
        report("Preparing library", force: true)
        photos.sort { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
        return ScanResult(photos: photos, unreadableItems: unreadable, directories: directories, notes: notes, noteErrors: noteErrors, inspectedItems: inspected, issues: issues)
    }

    // An unreadable subtree cannot prove a deletion. Keep its last known items
    // and notes on refresh; original sidecars remain untouched.
    nonisolated static func preservingUnscanned(_ found: ScanResult, from previous: ScanResult) -> ScanResult {
        guard !found.issues.isEmpty else { return found }
        let scopes = found.issues.map { LibraryBrowsePath.components($0.folder) }
        func affected(_ url: URL) -> Bool { let parts = LibraryBrowsePath.components(url); return scopes.contains { parts.starts(with: $0) } }
        var photos = Dictionary(uniqueKeysWithValues: found.photos.map { ($0.id, $0) })
        var notes = found.notes, errors = found.noteErrors
        for photo in previous.photos where affected(photo.url) {
            if photos[photo.id] == nil { photos[photo.id] = photo }
            if notes[photo.id] == nil { notes[photo.id] = previous.notes[photo.id] }
            if errors[photo.id] == nil { errors[photo.id] = previous.noteErrors[photo.id] }
        }
        let directories = Set(found.directories).union(previous.directories.filter(affected))
        return ScanResult(photos: photos.values.sorted { $0.url.path < $1.url.path }, unreadableItems: found.unreadableItems,
            directories: Array(directories), notes: notes, noteErrors: errors, inspectedItems: found.inspectedItems, issues: found.issues)
    }

    nonisolated static func isCamtasiaProject(_ url: URL) -> Bool {
        ["tscproj", "cmproj", "tccamproj"].contains(url.pathExtension.lowercased())
    }

    nonisolated static func isExcludedContainer(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "zip" || isDirectoryPackage(url)
    }

    nonisolated static func isDirectoryPackage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        // Camtasia projects are opaque regardless of installed app registrations.
        if isCamtasiaProject(url) { return true }
        if ["fcpbundle", "fcplibrary"].contains(ext) { return true }
        let opaque: Set<String> = ["app", "bundle", "framework", "plugin", "appex", "xcodeproj", "xcworkspace", "photoslibrary", "photolibrary", "imovielibrary", "imovieproj", "theater"]
        if opaque.contains(ext) { return true }
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .package) || type.conforms(to: .bundle)
    }
}
