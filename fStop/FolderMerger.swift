import Foundation
import Darwin
import UniformTypeIdentifiers

nonisolated enum FolderMergeError: LocalizedError {
    case invalidFolders, unavailableName(String), incompleteRollback(String)

    var errorDescription: String? {
        switch self {
        case .invalidFolders: "Choose two different folders inside the library. The source cannot be the library root, and the destination cannot be inside the source."
        case .unavailableName(let name): "No unused name could be found for “\(name)”."
        case .incompleteRollback(let detail): "The merge stopped and some items could not be moved back. Review both folders before trying again. \(detail)"
        }
    }
}

nonisolated struct FolderMerger {
    private let files = FileManager.default
    private var undo: [() throws -> Void] = []
    private var moved = 0
    private let originalSource: URL

    static func canMerge(source: URL, into destination: URL, library: URL) -> Bool {
        guard source.path != destination.path,
              let sourcePath = SessionPaths.relative(source, to: library), !sourcePath.isEmpty,
              SessionPaths.relative(destination, to: library) != nil,
              SessionPaths.relative(destination, to: source) == nil else { return false }
        return true
    }

    static func merge(source: URL, into destination: URL, library: URL, access: URL) throws -> Int {
        let scoped = access.startAccessingSecurityScopedResource()
        defer { if scoped { access.stopAccessingSecurityScopedResource() } }
        var operation = Self(originalSource: source)
        guard canMerge(source: source, into: destination, library: library),
              operation.kind(source) == .typeDirectory, operation.kind(destination) == .typeDirectory else {
            throw FolderMergeError.invalidFolders
        }
        do {
            try operation.mergeContents(source, into: destination)
            return operation.moved
        } catch {
            var rollbackFailed = false
            for restore in operation.undo.reversed() {
                do { try restore() } catch { rollbackFailed = true }
            }
            if rollbackFailed { throw FolderMergeError.incompleteRollback(error.localizedDescription) }
            throw error
        }
    }

    private func kind(_ url: URL) -> FileAttributeType? {
        (try? files.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
    }

    private mutating func mergeContents(_ source: URL, into destination: URL) throws {
        guard kind(source) == .typeDirectory, kind(destination) == .typeDirectory else {
            throw FolderMergeError.invalidFolders
        }
        let items = try files.contentsOfDirectory(at: source, includingPropertiesForKeys: [.contentTypeKey])
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.lastPathComponent, $0) })
        var handled = Set<URL>()
        // Move photos and their sidecars together before processing orphan sidecars.
        for item in items where kind(item) == .typeRegular {
            let type = try? item.resourceValues(forKeys: [.contentTypeKey]).contentType
            guard PhotoScanner.isMedia(item, type: type) else { continue }
            let sidecar = byName[NotesStore.sidecar(for: item).lastPathComponent]
            let companion = sidecar.flatMap { kind($0) == .typeDirectory ? nil : $0 }
            let target = try freeName(for: item, in: destination, photo: true, paired: companion != nil)
            let updated = try companion.flatMap { try renamedSidecar($0, from: item, to: target) }
            try move(item, to: target)
            if let companion {
                let sidecarTarget = NotesStore.sidecar(for: target)
                try move(companion, to: sidecarTarget)
                if let updated {
                    try updated.new.write(to: sidecarTarget, options: .atomic)
                    undo.append { try updated.old.write(to: sidecarTarget, options: .atomic) }
                }
                handled.insert(companion)
            }
            handled.insert(item)
        }
        for item in items where !handled.contains(item) {
            let target = destination.appendingPathComponent(item.lastPathComponent)
            if kind(item) == .typeDirectory {
                let canReuse = kind(target) == .typeDirectory && SessionPaths.relative(originalSource, to: target) == nil
                if canReuse {
                    try mergeContents(item, into: target)
                } else {
                    let count = try fileCount(in: item)
                    try move(item, to: freeName(for: item, in: destination), count: count)
                }
            } else {
                try move(item, to: freeName(for: item, in: destination))
            }
        }
        try Self.removeEmptyDirectory(source)
        let manager = files
        undo.append { try manager.createDirectory(at: source, withIntermediateDirectories: false) }
    }

    private func freeName(for item: URL, in folder: URL, photo: Bool = false, paired: Bool = false) throws -> URL {
        let isFolder = kind(item) == .typeDirectory
        let orphan = !isFolder && item.pathExtension.lowercased() == NotesStore.fileExtension
        let subject = orphan ? item.deletingPathExtension() : item
        let ext = isFolder ? "" : subject.pathExtension
        let stem = ext.isEmpty ? subject.lastPathComponent : subject.deletingPathExtension().lastPathComponent
        for index in 1...10_000 {
            let suffix = index == 1 ? "" : " (\(index))"
            let extensionBytes = ext.isEmpty ? 0 : ext.utf8.count + 1
            let sidecarBytes = orphan || paired ? NotesStore.fileExtension.utf8.count + 1 : 0
            let available = Int(NAME_MAX) - extensionBytes - sidecarBytes - suffix.utf8.count
            guard available > 0 else { throw FolderMergeError.unavailableName(item.lastPathComponent) }
            var shortened = stem
            while shortened.utf8.count > available { shortened.removeLast() }
            let numbered = shortened + suffix
            var target = folder.appendingPathComponent(numbered, isDirectory: isFolder)
            if !ext.isEmpty { target.appendPathExtension(ext) }
            if orphan {
                guard kind(target) == nil else { continue }
                target.appendPathExtension(item.pathExtension)
            }
            guard kind(target) == nil, !photo || kind(NotesStore.sidecar(for: target)) == nil else { continue }
            return target
        }
        throw FolderMergeError.unavailableName(item.lastPathComponent)
    }

    private func renamedSidecar(_ url: URL, from original: URL, to target: URL) throws -> (old: Data, new: Data)? {
        guard original.lastPathComponent != target.lastPathComponent, kind(url) == .typeRegular else { return nil }
        let old = try Data(contentsOf: url)
        guard var fields = (try? JSONSerialization.jsonObject(with: old)) as? [String: Any],
              fields["photo"] as? String == original.lastPathComponent else { return nil }
        fields["photo"] = target.lastPathComponent
        return (old, try JSONSerialization.data(withJSONObject: fields, options: [.prettyPrinted, .sortedKeys]))
    }

    private func fileCount(in folder: URL) throws -> Int {
        try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).reduce(0) { count, item in
            try count + (kind(item) == .typeDirectory ? fileCount(in: item) : 1)
        }
    }

    private mutating func move(_ source: URL, to destination: URL, count: Int = 1) throws {
        try Self.moveExclusively(source, to: destination)
        moved += count
        undo.append { try Self.moveExclusively(destination, to: source) }
    }

    private static func moveExclusively(_ source: URL, to destination: URL) throws {
        guard renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func removeEmptyDirectory(_ url: URL) throws {
        guard rmdir(url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}
