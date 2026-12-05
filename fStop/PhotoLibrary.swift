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
}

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
    nonisolated static func scan(_ root: URL, includeNotes: Bool = true, progress: (@Sendable (LibraryScanProgress) -> Void)? = nil) -> ScanResult {
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        var unreadable = 0
        var inspected = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in unreadable += 1; return true }
        ) else {
            return ScanResult(photos: [], unreadableItems: 1, directories: [])
        }
        var photos: [PhotoFile] = []
        var directories: [URL] = []
        var notes: [URL: NotesSnapshot] = [:]
        var noteErrors: [URL: String] = [:]
        var sidecarPaths: Set<String> = []
        var lastReport = Date.distantPast
        for case let url as URL in enumerator {
            if Task.isCancelled { break }
            do {
                inspected += 1
                if progress != nil, Date().timeIntervalSince(lastReport) >= 0.25 {
                    progress?(LibraryScanProgress(inspectedItems: inspected, media: photos.count, folders: directories.count))
                    lastReport = Date()
                }
                let values = try url.resourceValues(forKeys: Set(keys))
                if includeNotes, url.pathExtension.lowercased() == NotesStore.fileExtension {
                    sidecarPaths.insert(url.deletingPathExtension().appendingPathExtension(NotesStore.fileExtension).path)
                }
                // The URL enumerator does not follow symbolic links.
                guard values.isSymbolicLink != true else { continue }
                if values.isDirectory == true {
                    if (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) != true { directories.append(url) }
                    continue
                }
                guard values.isRegularFile == true else { continue }
                // Recognized extensions need no Launch Services/content-type probe.
                // Preserve discovery of extensionless images and unusual registered types.
                let inferred = UTType(filenameExtension: url.pathExtension.lowercased())
                let type = inferred ?? (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
                if isMedia(url, type: type) {
                    photos.append(PhotoFile(url: url, modifiedDate: values.contentModificationDate, fileSize: values.fileSize))
                }
            } catch {
                unreadable += 1
            }
        }
        // The enumeration already tells us which sidecars exist. Avoid two failed
        // network lookups for every untagged photo/video in a large server library.
        if includeNotes {
            for photo in photos {
                if Task.isCancelled { break }
                guard sidecarPaths.contains(NotesStore.sidecar(for: photo.url).path) else { continue }
                do { notes[photo.id] = try NotesStore.read(photo.url) }
                catch { noteErrors[photo.id] = error.localizedDescription }
            }
        }
        progress?(LibraryScanProgress(inspectedItems: inspected, media: photos.count, folders: directories.count))
        photos.sort { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
        return ScanResult(photos: photos, unreadableItems: unreadable, directories: directories, notes: notes, noteErrors: noteErrors, inspectedItems: inspected)
    }
}
