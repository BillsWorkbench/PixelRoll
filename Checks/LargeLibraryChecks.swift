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

@MainActor enum NetworkLibraryChecks {
    static func run(base: URL) async throws {
        let root = base.appendingPathComponent("NetworkDiscovery", isDirectory: true)
        let episode = root.appendingPathComponent("Episode", isDirectory: true)
        let package = root.appendingPathComponent("HiddenProject.photoslibrary", isDirectory: true)
        try FileManager.default.createDirectory(at: episode, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let video = episode.appendingPathComponent("Clip.MOV")
        let data = Data("video fixture: do not decode".utf8)
        try data.write(to: video); try data.write(to: package.appendingPathComponent("Internal.mov"))
        let notes = PhotoNotes(rating: 3, keywords: ["Preserve"], caption: "Network fixture")
        _ = try await NotesStore.shared.save(notes, photo: video, access: root, expected: nil)
        let sidecar = try Data(contentsOf: NotesStore.sidecar(for: video))
        let outside = base.appendingPathComponent("OutsideNetworkScope", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try data.write(to: outside.appendingPathComponent("Outside.mov"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("LinkedFolder"), withDestinationURL: outside)
        let projects = ["Editing.cmproj", "Windows.tscproj", "Uppercase.TSCPROJ", "Recording.tccamproj", "Library.fcpbundle", "FinalCut.fcplibrary", "Example.bundle", "App.APP", "Backup.ZIP"].map { root.appendingPathComponent($0, isDirectory: true) }
        for project in projects {
            try FileManager.default.createDirectory(at: project.appendingPathComponent("media"), withIntermediateDirectories: true)
            try data.write(to: project.appendingPathComponent("media/Internal.mp4"))
        }
        let archive = root.appendingPathComponent("Footage.zip")
        try Data([0x50, 0x4b, 0x03, 0x04]).write(to: archive)
        let adjacent = root.appendingPathComponent("Editing.cmproj footage", isDirectory: true)
        try FileManager.default.createDirectory(at: adjacent, withIntermediateDirectories: true)
        try data.write(to: adjacent.appendingPathComponent("Original.mp4"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("MissingOriginal.mp4"), withDestinationURL: outside.appendingPathComponent("Missing.mp4"))
        let result = await Task.detached { PhotoScanner.scan(root, mode: .directoryEntries) }.value
        precondition(result.photos.count == 2 && Set(result.photos.map { $0.url.lastPathComponent }) == ["Clip.MOV", "Original.mp4"])
        precondition(!result.directories.contains { PhotoScanner.isExcludedContainer($0) })
        let local = await Task.detached { PhotoScanner.scan(root) }.value
        precondition(Set(local.photos.map(\.url)) == Set(result.photos.map(\.url)))
        for project in projects {
            precondition(PhotoScanner.scan(project, mode: .directoryEntries).photos.isEmpty)
            let updated = PhotoScanner.updating(local, root: root, changes: [.file(project.appendingPathComponent("media/Internal.mp4")), .subtree(project)])
            precondition(Set(updated.photos.map(\.url)) == Set(local.photos.map(\.url)))
            precondition(try! Data(contentsOf: project.appendingPathComponent("media/Internal.mp4")) == data)
        }
        let clip = result.photos.first { $0.url.lastPathComponent == "Clip.MOV" }!
        precondition(result.notes[clip.id]?.notes == notes)
        precondition(!result.directories.contains { $0.lastPathComponent == "HiddenProject.photoslibrary" || $0.lastPathComponent == "LinkedFolder" })
        precondition(try! Data(contentsOf: archive) == Data([0x50, 0x4b, 0x03, 0x04]))
        precondition(try! Data(contentsOf: video) == data)
        precondition(try! Data(contentsOf: NotesStore.sidecar(for: video)) == sidecar)
        print("PASS: directory-only discovery finds nested network media/notes, excludes known packages and linked folders, and leaves originals/sidecars untouched")
        let metadata = PhotoMetadataIndex(disk: PhotoDiskCache(directory: base.appendingPathComponent("NetworkVideoCache")))
        let indexed = await metadata.entry(for: clip, root: root)
        let reads = await metadata.sourceReads
        precondition(indexed != nil && indexed?.captureDate == nil && reads == 0)
        let cached = await metadata.entry(for: clip, root: root)
        precondition(cached == indexed)
        print("PASS: catalog metadata indexing never opens a movie with the photo decoder and safely caches its empty photo metadata")
    }
}

@MainActor enum ScanTimeoutChecks {
    static func run(base: URL) async throws {
        let root = base.appendingPathComponent("TimedNetworkScan", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let video = root.appendingPathComponent("Original.mp4"), original = Data("original video".utf8)
        try original.write(to: video)
        let notes = PhotoNotes(rating: 4, keywords: ["Keep"], caption: "Keep existing notes")
        let snapshot = try await NotesStore.shared.save(notes, photo: video, access: root, expected: nil)
        let worker = NetworkScanIO(root: root)
        let listing = try worker.directory(root)
        precondition(listing.contains { $0.name == video.lastPathComponent && $0.regular && !$0.symlink })
        let reread = try worker.notes(video)
        precondition(reread == snapshot)
        precondition(try! Data(contentsOf: video) == original)
        print("PASS: actual read-only child worker lists entries and round-trips complete sidecar snapshots without changing originals")

        let blocked = NetworkScanIO(root: root, timeout: 0.2, executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"])
        let start = Date()
        do { _ = try blocked.directory(root); preconditionFailure("Stalled helper did not time out") }
        catch ScanIOFailure.timedOut {}
        precondition(Date().timeIntervalSince(start) < 3)
        let cancelled = Task.detached { () throws -> [ScanDirectoryEntry] in
            let io = NetworkScanIO(root: root, timeout: 10, executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"])
            return try io.directory(root)
        }
        try await Task.sleep(for: .milliseconds(100)); let cancelledAt = Date(); cancelled.cancel()
        do { _ = try await cancelled.value; preconditionFailure("Cancelled helper returned success") }
        catch is CancellationError {}
        precondition(Date().timeIntervalSince(cancelledAt) < 3)
        print("PASS: genuinely unresponsive worker is terminated on deadline, and cancellation does not wait for its blocked operation")

        let issue = LibraryScanIssue(folder: root, item: video.lastPathComponent, message: "Simulated server timeout")
        let previous = ScanResult(photos: [PhotoFile(url: video)], unreadableItems: 0, directories: [root], notes: [video: snapshot])
        let failed = ScanResult(photos: [], unreadableItems: 1, directories: [], issues: [issue])
        let kept = PhotoScanner.preservingUnscanned(failed, from: previous)
        precondition(kept.photos.map(\.id) == [video] && kept.notes[video] == snapshot && kept.issues == [issue])
        let failedNotes = ScanResult(photos: previous.photos, unreadableItems: 0, directories: [], noteErrors: [video: "Timeout"], issues: [issue])
        let retainedNotes = PhotoScanner.preservingUnscanned(failedNotes, from: previous)
        precondition(retainedNotes.notes[video] == snapshot && retainedNotes.noteErrors[video] == "Timeout")
        precondition(try! Data(contentsOf: NotesStore.sidecar(for: video)) == snapshot.revision)
        print("PASS: timed-out folders retain previously known media/notes and expose scan issues rather than treating unreadable items as deleted")
    }
}
