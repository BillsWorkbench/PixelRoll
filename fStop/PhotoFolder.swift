import Foundation

// Scanner and watcher paths already exclude child symlinks. UI grouping/scoping must
// not resolve every path through the filesystem, especially over SMB.
nonisolated enum LibraryBrowsePath {
    static func components(_ url: URL) -> [String] {
        var parts: [String] = []
        for component in url.pathComponents {
            if component == "." { continue }
            if component == ".." { if parts.count > 1 { parts.removeLast() } }
            else { parts.append(component) }
        }
        if parts.count > 1, ["var", "tmp", "etc"].contains(parts[1]) { parts.insert("private", at: 1) }
        return parts
    }
    static func key(_ url: URL) -> String { components(url).joined(separator: "/") }
}

struct PhotoFolder: Identifiable, Sendable {
    let url: URL
    let children: [PhotoFolder]?
    nonisolated var id: URL { url }

    nonisolated static func tree(root: URL, directories: [URL]) -> PhotoFolder {
        let grouped = Dictionary(grouping: directories, by: { LibraryBrowsePath.key($0.deletingLastPathComponent()) })
        func node(_ url: URL) -> PhotoFolder {
            let children = (grouped[LibraryBrowsePath.key(url)] ?? [])
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .map { node($0) }
            return PhotoFolder(url: url, children: children.isEmpty ? nil : children)
        }
        return node(root)
    }
}

enum PhotoScope {
    nonisolated static func filter(_ photos: [PhotoFile], folder: URL, includesSubfolders: Bool) -> [PhotoFile] {
        let components = LibraryBrowsePath.components(folder)
        // Resolve each distinct folder once, rather than once per photograph.
        var parents: [String: [String]] = [:]
        return photos.filter { photo in
            let parentURL = photo.url.deletingLastPathComponent()
            let parent: [String]
            if let cached = parents[parentURL.path] {
                parent = cached
            } else {
                parent = LibraryBrowsePath.components(parentURL)
                parents[parentURL.path] = parent
            }
            return includesSubfolders ? parent.starts(with: components) : parent == components
        }
    }
}

struct VisibleFolder: Identifiable, Sendable {
    let folder: PhotoFolder
    let depth: Int
    nonisolated var id: URL { folder.id }
}

extension PhotoFolder {
    nonisolated func visibleRows(expanded: Set<URL>, depth: Int = 0) -> [VisibleFolder] {
        var rows = [VisibleFolder(folder: self, depth: depth)]
        if expanded.contains(id) {
            for child in children ?? [] {
                rows += child.visibleRows(expanded: expanded, depth: depth + 1)
            }
        }
        return rows
    }
}
