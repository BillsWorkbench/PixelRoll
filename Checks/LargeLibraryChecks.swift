import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor enum LargeLibraryChecks {
    static func run(base: URL) async throws {
        let root = base.appendingPathComponent("LargeLibraryChecks", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let named = root.appendingPathComponent("Video.mp4"), second = root.appendingPathComponent("Other.mov")
        let original = Data("unchanged video fixture".utf8)
        try original.write(to: named); try original.write(to: second)
        let notes = PhotoNotes(rating: 4, keywords: ["Original keyword"], caption: "Original notes")
        _ = try await NotesStore.shared.save(notes, photo: named, access: root, expected: nil)
        try FileManager.default.createSymbolicLink(at: NotesStore.sidecar(for: second), withDestinationURL: NotesStore.sidecar(for: named))
        let nested = root.appendingPathComponent("Episode", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let still = nested.appendingPathComponent("Still.png")
        let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let destination = CGImageDestinationCreateWithURL(still as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil); precondition(CGImageDestinationFinalize(destination))
        let saved = try Data(contentsOf: NotesStore.sidecar(for: named))
        let result = await Task.detached { PhotoScanner.scan(root) }.value
        precondition(result.photos.count == 3 && result.photos.contains { $0.url.lastPathComponent == "Still.png" })
        precondition(result.notes.first { $0.key.lastPathComponent == named.lastPathComponent }?.value.notes == notes)
        precondition(result.noteErrors.keys.contains { $0.lastPathComponent == second.lastPathComponent })
        precondition(try! Data(contentsOf: NotesStore.sidecar(for: named)) == saved)
        precondition(try! Data(contentsOf: named) == original)
        print("PASS: batched sidecar discovery preserves catalog bytes, rejects linked sidecars and still discovers nested photos")

        let folders = (0..<3_000).map { URL(fileURLWithPath: "/Volumes/fStop-unmounted-test/Episode\($0)", isDirectory: true) }
        let files = folders.flatMap { folder in (0..<4).map { PhotoFile(url: folder.appendingPathComponent("Clip\($0).mp4")) } }
        let virtual = URL(fileURLWithPath: "/Volumes/fStop-unmounted-test", isDirectory: true)
        let tree = PhotoFolder.tree(root: virtual, directories: folders)
        precondition(tree.children?.count == 3_000)
        precondition(PhotoScope.filter(files, folder: virtual, includesSubfolders: true).count == 12_000)
        precondition(PhotoScope.filter(files, folder: folders[40], includesSubfolders: false).count == 4)
        precondition(PhotoScope.filter(files, folder: URL(fileURLWithPath: "/Volumes/fStop-unmounted-test/Episode4-extra"), includesSubfolders: true).isEmpty)
        precondition(LibraryBrowsePath.key(URL(fileURLWithPath: "/var/folders/Example")) == LibraryBrowsePath.key(URL(fileURLWithPath: "/private/var/folders/Example")))
        print("PASS: large folder trees/scopes work without mounted paths, retain folder boundaries and normalize Mac temporary-path aliases")

        let suite = "fStop.cancel-scan.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = root.resolvingSymlinksInPath().standardizedFileURL.path
        let pending = PendingNote(photo: "Video.mp4", notes: PhotoNotes(rating: 5), originalNotes: notes, originalRevision: saved)
        let journal = try JSONEncoder().encode([pending])
        defaults.set([key: journal], forKey: "fStop.pendingNotes.v1")
        let model = LibraryModel(defaults: defaults)
        model.open(root); precondition(model.isScanning)
        model.cancelLibraryScan()
        precondition(!model.isScanning)
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(25)) }
        precondition(model.photos.isEmpty && model.noteDrafts.isEmpty)
        model.open(nested)
        precondition((defaults.dictionary(forKey: "fStop.pendingNotes.v1") as? [String: Data])?[key] == journal)
        for _ in 0..<800 { if !model.isScanning { break }; try await Task.sleep(for: .milliseconds(25)) }
        precondition(model.photos.count == 1 && model.photos[0].url.lastPathComponent == "Still.png")
        precondition(try! Data(contentsOf: NotesStore.sidecar(for: named)) == saved)
        print("PASS: cancelling a scan rejects its late results and allows opening another library without dropping an unloaded pending journal or touching sidecars")
    }
}
