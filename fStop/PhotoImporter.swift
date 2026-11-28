import Foundation
import CryptoKit
import Darwin
import ImageIO
import UniformTypeIdentifiers

nonisolated struct ImportPhoto: Identifiable, Sendable {
    let url: URL
    let captureDay: String?
    var id: URL { url }
}

nonisolated struct ImportReport: Sendable {
    var copied = 0
    var firstImportedPhoto: URL?
    var duplicates = 0
    var renamed = 0
    var failures: [String] = []
}

nonisolated enum PhotoImportError: LocalizedError {
    case invalidSource, invalidDestination, missingDate, invalidEvent, sourceChanged, exhaustedNames

    var errorDescription: String? {
        switch self {
        case .invalidSource: "Choose a regular image file."
        case .invalidDestination: "The destination must be a regular folder inside the open library."
        case .missingDate: "Choose an import date."
        case .invalidEvent: "Use an event name without slashes, colons, or control characters."
        case .sourceChanged: "The original changed during the copy. Try again when the file is stable."
        case .exhaustedNames: "A unique filename couldn’t be assigned."
        }
    }
}

nonisolated struct ImportDuplicateResult: Sendable {
    var matches: Set<URL> = []
    var unreadableItems = 0
}

actor PhotoImporter {
    static let shared = PhotoImporter()
    private let files = FileManager.default

    func inspect(_ urls: [URL], sourceFolder: URL? = nil) -> [ImportPhoto] {
        let scoped = sourceFolder?.startAccessingSecurityScopedResource() == true
        defer { if scoped { sourceFolder?.stopAccessingSecurityScopedResource() } }
        return urls.map { url in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return ImportPhoto(url: url, captureDay: Self.captureDay(url))
        }
    }

    nonisolated static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    nonisolated private static func captureDay(_ url: URL) -> String? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else { return nil }
        let exif = properties["{Exif}"] as? [String: Any]
        let tiff = properties["{TIFF}"] as? [String: Any]
        // Keep the calendar day recorded by the camera, including captures near midnight.
        for case let value as String in [exif?["DateTimeOriginal"], exif?["DateTimeDigitized"], tiff?["DateTime"]] {
            if CaptureDateIndex.parse(value, offset: nil) != nil {
                return String(value.prefix(10)).replacingOccurrences(of: ":", with: "-")
            }
        }
        return nil
    }

    func findDuplicates(_ urls: [URL], library: URL, sourceFolder: URL) -> ImportDuplicateResult {
        let libraryScoped = library.startAccessingSecurityScopedResource()
        let sourceScoped = sourceFolder.startAccessingSecurityScopedResource()
        defer {
            if libraryScoped { library.stopAccessingSecurityScopedResource() }
            if sourceScoped { sourceFolder.stopAccessingSecurityScopedResource() }
        }

        let libraryContents = PhotoScanner.scan(library, includeNotes: false)
        var result = ImportDuplicateResult(unreadableItems: libraryContents.unreadableItems)
        let candidates = Dictionary(grouping: libraryContents.photos.compactMap { photo in
            photo.fileSize.map { (size: $0, url: photo.url) }
        }, by: \.size)
        var sourcesBySize: [Int: [URL]] = [:]
        for url in urls {
            if Task.isCancelled { return result }
            guard let fingerprint = PhotoFingerprint.read(url) else {
                result.unreadableItems += 1
                continue
            }
            if candidates[fingerprint.size] != nil { sourcesBySize[fingerprint.size, default: []].append(url) }
        }

        for (size, sources) in sourcesBySize {
            var pending: [SHA256.Digest: [URL]] = [:]
            for url in sources {
                if Task.isCancelled { return result }
                if let digest = importDigest(url, size: size) {
                    pending[digest, default: []].append(url)
                } else {
                    result.unreadableItems += 1
                }
            }
            for candidate in candidates[size] ?? [] {
                if Task.isCancelled || pending.isEmpty { break }
                guard let digest = importDigest(candidate.url, size: size) else {
                    result.unreadableItems += 1
                    continue
                }
                guard let matches = pending[digest] else { continue }
                let libraryFolder = candidate.url.deletingLastPathComponent().resolvingSymlinksInPath().path
                let sameFolder = matches.filter { $0.deletingLastPathComponent().resolvingSymlinksInPath().path == libraryFolder }
                result.matches.formUnion(Set(matches).subtracting(sameFolder))
                pending[digest] = sameFolder.isEmpty ? nil : sameFolder
            }
        }
        return result
    }

    private func importDigest(_ url: URL, size: Int) -> SHA256.Digest? {
        guard let before = PhotoFingerprint.read(url), before.size == size,
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256()
        do {
            while let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
                if Task.isCancelled { return nil }
                hash.update(data: chunk)
            }
            guard PhotoFingerprint.read(url) == before else { return nil }
            return hash.finalize()
        } catch {
            return nil
        }
    }

    func existingFolders(for days: Set<String>, root: URL) -> [String: [String]] {
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        var result: [String: [String]] = [:]
        for (year, dates) in Dictionary(grouping: days, by: { String($0.prefix(4)) }) {
            let parent = root.appendingPathComponent(year, isDirectory: true)
            guard isDirectory(parent),
                  let children = try? files.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            else { continue }
            let names = children.filter(isDirectory).map(\.lastPathComponent).sorted()
            for date in dates {
                result[date] = names.filter { Self.matches($0, day: date) }
            }
        }
        return result
    }

    func copy(_ photos: [ImportPhoto], into root: URL, access: URL, useCaptureDates: Bool,
              manualDay: String?, event: String, existing: [String: String], sourceFolder: URL? = nil) -> ImportReport {
        let scoped = access.startAccessingSecurityScopedResource()
        let sourceScoped = sourceFolder?.startAccessingSecurityScopedResource() == true
        defer {
            if scoped { access.stopAccessingSecurityScopedResource() }
            if sourceScoped { sourceFolder?.stopAccessingSecurityScopedResource() }
        }
        var report = ImportReport()
        let trimmedEvent = event.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEvent.contains("/"), !trimmedEvent.contains(":"),
              trimmedEvent.rangeOfCharacter(from: .controlCharacters) == nil,
              trimmedEvent.utf8.count <= 244 else {
            report.failures = [PhotoImportError.invalidEvent.localizedDescription]
            return report
        }

        for photo in photos {
            do {
                let day = (useCaptureDates ? photo.captureDay : nil) ?? manualDay
                guard let day, day.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil,
                      CaptureDateIndex.parse(day.replacingOccurrences(of: "-", with: ":") + " 00:00:00", offset: nil) != nil
                else { throw PhotoImportError.missingDate }

                let name = existing[day] ?? (trimmedEvent.isEmpty ? day : "\(day) \(trimmedEvent)")
                guard Self.matches(name, day: day), !name.contains("/"), !name.contains(":"),
                      root.resolvingSymlinksInPath().path == access.resolvingSymlinksInPath().path,
                      isDirectory(root) else { throw PhotoImportError.invalidDestination }
                let year = root.appendingPathComponent(String(day.prefix(4)), isDirectory: true)
                let destination = year.appendingPathComponent(name, isDirectory: true)
                let copied = try copyPhoto(photo.url, root: root, year: year, destination: destination, reuseOnly: existing[day] != nil)
                if let copied {
                    report.copied += 1
                    if report.firstImportedPhoto == nil { report.firstImportedPhoto = copied }
                    if copied.lastPathComponent != photo.url.lastPathComponent { report.renamed += 1 }
                } else {
                    report.duplicates += 1
                }
            } catch {
                report.failures.append("\(photo.url.lastPathComponent) — \(error.localizedDescription)")
            }
        }
        return report
    }

    private func copyPhoto(_ source: URL, root: URL, year: URL, destination: URL, reuseOnly: Bool) throws -> URL? {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentTypeKey]
        let values = try source.resourceValues(forKeys: keys)
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              !source.lastPathComponent.hasPrefix("."), PhotoScanner.isMedia(source, type: values.contentType),
              let fingerprint = PhotoFingerprint.read(source) else { throw PhotoImportError.invalidSource }

        let original = open(source.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard original >= 0 else { throw lastFileError() }
        defer { close(original) }
        var originalStat = stat()
        guard fstat(original, &originalStat) == 0, (originalStat.st_mode & S_IFMT) == S_IFREG else {
            throw PhotoImportError.invalidSource
        }

        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        let anchor = open(root.path, flags)
        guard anchor >= 0 else { throw lastFileError() }
        defer { close(anchor) }
        let yearFD = try openDirectory(year, under: anchor, flags: flags, create: !reuseOnly)
        defer { close(yearFD) }
        let folderFD = try openDirectory(destination, under: yearFD, flags: flags, create: !reuseOnly)
        defer { close(folderFD) }

        let staging = ".fstop-import-\(UUID().uuidString)"
        let stagedFD = openat(folderFD, staging, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard stagedFD >= 0 else { throw lastFileError() }
        defer {
            close(stagedFD)
            unlinkat(folderFD, staging, 0)
        }
        guard fcopyfile(original, stagedFD, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_XATTR)) == 0 else { throw lastFileError() }
        var timestamps = [originalStat.st_atimespec, originalStat.st_mtimespec]
        guard futimens(stagedFD, &timestamps) == 0 else { throw lastFileError() }
        var currentStat = stat()
        guard lstat(source.path, &currentStat) == 0,
              currentStat.st_dev == originalStat.st_dev, currentStat.st_ino == originalStat.st_ino,
              currentStat.st_ctimespec.tv_sec == originalStat.st_ctimespec.tv_sec,
              currentStat.st_ctimespec.tv_nsec == originalStat.st_ctimespec.tv_nsec,
              PhotoFingerprint.read(source) == fingerprint else { throw PhotoImportError.sourceChanged }

        // Confirm the open directories still correspond to the selected destination.
        guard directoryMatches(year, fd: yearFD), directoryMatches(destination, fd: folderFD) else {
            throw PhotoImportError.invalidDestination
        }
        let staged = destination.appendingPathComponent(staging)
        let comparisonKeys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentTypeKey]
        let stagedSize = try staged.resourceValues(forKeys: [.fileSizeKey]).fileSize
        let peers = try files.contentsOfDirectory(at: destination, includingPropertiesForKeys: Array(comparisonKeys), options: .skipsHiddenFiles)
        for peer in peers {
            guard let values = try? peer.resourceValues(forKeys: comparisonKeys),
                  values.isRegularFile == true, values.isSymbolicLink != true, values.fileSize == stagedSize,
                  PhotoScanner.isMedia(peer, type: values.contentType) else { continue }
            if files.contentsEqual(atPath: peer.path, andPath: staged.path) { return nil }
        }

        let stem = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension
        for number in 1...10_000 {
            let suffix = number == 1 ? "" : " (\(number))"
            let extensionPart = ext.isEmpty ? "" : "." + ext
            let length = 255 - suffix.utf8.count - extensionPart.utf8.count
            guard length > 0 else { throw PhotoImportError.exhaustedNames }
            var name = stem
            while name.utf8.count > length { name.removeLast() }
            let target = destination.appendingPathComponent(name + suffix + extensionPart)
            guard directoryMatches(year, fd: yearFD), directoryMatches(destination, fd: folderFD) else {
                throw PhotoImportError.invalidDestination
            }
            let sidecar = NotesStore.sidecar(for: target).lastPathComponent
            var info = stat()
            if fstatat(folderFD, sidecar, &info, AT_SYMLINK_NOFOLLOW) == 0 { continue }
            guard errno == ENOENT else { throw lastFileError() }
            // Publish an already-complete file without replacing any existing file or link.
            if renameatx_np(folderFD, staging, folderFD, target.lastPathComponent, UInt32(RENAME_EXCL)) == 0 { return target }
            if errno != EEXIST { throw lastFileError() }
        }
        throw PhotoImportError.exhaustedNames
    }

    private func openDirectory(_ url: URL, under parent: Int32, flags: Int32, create: Bool) throws -> Int32 {
        let name = url.lastPathComponent
        if create, mkdirat(parent, name, 0o755) != 0, errno != EEXIST { throw lastFileError() }
        let fd = openat(parent, name, flags)
        guard fd >= 0 else { throw lastFileError() }
        guard directoryMatches(url, fd: fd) else {
            close(fd)
            throw PhotoImportError.invalidDestination
        }
        return fd
    }

    private func directoryMatches(_ url: URL, fd: Int32) -> Bool {
        var path = stat()
        var opened = stat()
        return lstat(url.path, &path) == 0 && fstat(fd, &opened) == 0 &&
            path.st_ino == opened.st_ino && path.st_dev == opened.st_dev && isDirectory(url)
    }

    private func lastFileError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private func isDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isHiddenKey])
        else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true && values.isPackage != true && values.isHidden != true
    }

    private static func matches(_ name: String, day: String) -> Bool {
        name == day || name.hasPrefix(day + " ")
    }
}
