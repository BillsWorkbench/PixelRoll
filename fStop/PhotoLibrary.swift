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
    nonisolated init(photos: [PhotoFile], unreadableItems: Int, directories: [URL],
                     notes: [URL: NotesSnapshot] = [:], noteErrors: [URL: String] = [:], inspectedItems: Int = 0) {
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
                                 mode: LibraryDiscoveryMode = .automatic) -> ScanResult {
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        let network = mode == .directoryEntries || (try? root.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) != true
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
        var pending = [root], entries: [URL] = [], entryIndex = 0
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
                if entryIndex >= entries.count {
                    guard let folder = pending.popLast() else { break }
                    currentFolder = folder
                    report(force: true) // Publish the operation before a server call can block.
                    do { entries = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) }
                    catch { unreadable += 1; entries = [] }
                    entryIndex = 0
                    if entries.isEmpty { continue }
                }
                url = entries[entryIndex]; entryIndex += 1
            } else {
                guard let next = enumerator?.nextObject() as? URL else { break }
                url = next; currentFolder = url.deletingLastPathComponent()
            }
            inspected += 1; report()
            do {
                let values = try url.resourceValues(forKeys: keySet)
                if includeNotes, url.pathExtension.lowercased() == NotesStore.fileExtension {
                    sidecarPaths.insert(url.deletingPathExtension().appendingPathExtension(NotesStore.fileExtension).path)
                }
                guard values.isSymbolicLink != true else { continue }
                if values.isDirectory == true {
                    let package = network ? isDirectoryPackage(url) : (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
                    if !package { directories.append(url); if network { pending.append(url) } }
                    continue
                }
                guard values.isRegularFile == true else { continue }
                let inferred = UTType(filenameExtension: url.pathExtension.lowercased())
                // Never sniff video/photo contents just to list a network directory.
                let type = network ? inferred : inferred ?? (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
                if isMedia(url, type: type) { photos.append(PhotoFile(url: url, modifiedDate: values.contentModificationDate, fileSize: values.fileSize)) }
            } catch { unreadable += 1 }
        }
        if includeNotes && !Task.isCancelled {
            report("Reading catalog notes", force: true)
            for photo in photos {
                if Task.isCancelled { break }
                guard sidecarPaths.contains(NotesStore.sidecar(for: photo.url).path) else { continue }
                currentFolder = photo.url.deletingLastPathComponent(); report("Reading catalog notes")
                do { notes[photo.id] = try NotesStore.read(photo.url) }
                catch { noteErrors[photo.id] = error.localizedDescription }
            }
        }
        report("Preparing library", force: true)
        photos.sort { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
        return ScanResult(photos: photos, unreadableItems: unreadable, directories: directories, notes: notes, noteErrors: noteErrors, inspectedItems: inspected)
    }

    nonisolated static func isDirectoryPackage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        // These contain the user's source footage. Traverse them consistently on
        // network shares even when an installed editor registers them as packages.
        if ["cmproj", "tccamproj", "fcpbundle", "fcplibrary"].contains(ext) { return false }
        let opaque: Set<String> = ["app", "bundle", "framework", "plugin", "appex", "xcodeproj", "xcworkspace", "photoslibrary", "photolibrary", "imovielibrary", "imovieproj", "theater"]
        if opaque.contains(ext) { return true }
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .package) || type.conforms(to: .bundle)
    }
}
