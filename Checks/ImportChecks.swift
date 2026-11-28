import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum ImportChecks {
    @MainActor static func run(base: URL, image: CGImage) async throws {
        let files = FileManager.default
        let workspace = base.appendingPathComponent("fStop Import")
        let root = workspace.appendingPathComponent("Library", isDirectory: true)
        let sources = workspace.appendingPathComponent("Sources", isDirectory: true)
        let outside = workspace.appendingPathComponent("Outside", isDirectory: true)
        for folder in [root, sources, outside] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        let capture = sources.appendingPathComponent("Capture.jpg")
        let jpeg = CGImageDestinationCreateWithURL(capture as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(jpeg, image, [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2025:01:02 00:01:00",
                                            "OffsetTimeOriginal": "+13:00"]
        ] as CFDictionary)
        precondition(CGImageDestinationFinalize(jpeg))
        let jpegBytes = try Data(contentsOf: capture)
        let nested = sources.appendingPathComponent("Nested", isDirectory: true)
        try files.createDirectory(at: nested, withIntermediateDirectories: true)
        let undated = nested.appendingPathComponent("No date.png")
        let pngWriter = CGImageDestinationCreateWithURL(undated as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(pngWriter, image, nil)
        precondition(CGImageDestinationFinalize(pngWriter))
        let png = try Data(contentsOf: undated)
        let importer = PhotoImporter.shared
        try FileManager.default.createSymbolicLink(at: sources.appendingPathComponent("Linked.png"), withDestinationURL: undated)
        try png.write(to: sources.appendingPathComponent(".Hidden.png"))
        try Data("Folder notes".utf8).write(to: sources.appendingPathComponent("Notes.txt"))
        let folderReview = PhotoScanner.scan(sources, includeNotes: false)
        let reviewedNames = folderReview.photos.map(\.url.lastPathComponent)
        precondition(reviewedNames == ["Capture.jpg", "No date.png"], "Unexpected folder contents: \(reviewedNames)")
        let photos = await importer.inspect(folderReview.photos.map(\.url), sourceFolder: sources)
        print("PASS: folder review includes nested photos and skips links, hidden files and unrelated files")
        precondition(photos.map(\.captureDay) == ["2025-01-02", nil], "Unexpected capture days: \(photos.map(\.captureDay))")

        let dayFolder = root.appendingPathComponent("2025/2025-01-02 Existing", isDirectory: true)
        try files.createDirectory(at: dayFolder, withIntermediateDirectories: true)
        let listed = await importer.existingFolders(for: ["2025-01-02", "2024-12-31"], root: root)
        precondition(listed == ["2025-01-02": ["2025-01-02 Existing"]])
        let archive = root.appendingPathComponent("2010/Archive", isDirectory: true)
        try files.createDirectory(at: archive, withIntermediateDirectories: true)
        let existingCopy = archive.appendingPathComponent("Renamed earlier.jpg")
        try jpegBytes.write(to: existingCopy)
        let similar = archive.appendingPathComponent(undated.lastPathComponent)
        var sameLength = png
        sameLength[sameLength.count - 1] ^= 1
        try sameLength.write(to: similar)
        let checked = await importer.findDuplicates(photos.map(\.url), library: root, sourceFolder: sources)
        precondition(checked.matches.map(\.lastPathComponent) == [capture.lastPathComponent] && checked.unreadableItems == 0)
        let sameFolder = await importer.findDuplicates([existingCopy], library: root, sourceFolder: archive)
        precondition(sameFolder.matches.isEmpty)
        let preservedDuplicate = try Data(contentsOf: existingCopy)
        precondition(preservedDuplicate == jpegBytes)
        print("PASS: optional library-wide duplicate check finds identical photos in other folders even after renaming, while ignoring same-folder and same-size nonmatches")
        let collision = dayFolder.appendingPathComponent(capture.lastPathComponent)
        let protected = Data("existing file".utf8)
        try protected.write(to: collision)
        let orphan = NotesStore.sidecar(for: dayFolder.appendingPathComponent("Capture (2).jpg"))
        try protected.write(to: orphan)
        let suite = "fStop.import-check.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults)
        model.open(root)
        let scanDeadline = ContinuousClock.now + .seconds(5)
        while model.isScanning && ContinuousClock.now < scanDeadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        precondition(!model.isScanning)
        model.selectFolder(archive)
        model.searchQuery = "excluded"
        model.notesFilter.minimumRating = 5

        let first = await importer.copy(photos, into: root, access: root, useCaptureDates: true,
                                        manualDay: "2024-12-31", event: "Trip", existing: ["2025-01-02": dayFolder.lastPathComponent], sourceFolder: sources)
        precondition(first.copied == 2 && first.renamed == 1 && first.failures.isEmpty, "\(first)")
        let copied = dayFolder.appendingPathComponent("Capture (3).jpg")
        let fallback = root.appendingPathComponent("2024/2024-12-31 Trip/No date.png")
        let untouchedCollision = try Data(contentsOf: collision)
        let untouchedOrphan = try Data(contentsOf: orphan)
        let untouchedSource = try Data(contentsOf: capture)
        guard let imported = first.firstImportedPhoto else { preconditionFailure("Missing import destination") }
        precondition(imported.lastPathComponent == copied.lastPathComponent)
        model.openImportedPhoto(imported, summary: "2 photos imported")
        let refreshDeadline = ContinuousClock.now + .seconds(8)
        while !model.photos.contains(where: { $0.url.lastPathComponent == copied.lastPathComponent }) &&
                ContinuousClock.now < refreshDeadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        precondition(model.photos.contains { $0.url.lastPathComponent == copied.lastPathComponent })
        precondition(model.selectedFolder?.lastPathComponent == dayFolder.lastPathComponent)
        precondition(model.selection.id?.lastPathComponent == copied.lastPathComponent)
        precondition(model.searchQuery.isEmpty && !model.notesFilter.active)
        precondition(model.expandedFolders.contains { $0.lastPathComponent == "2025" })
        print("PASS: import opens and expands the first successful destination, shows the imported photo and clears filters that could hide it")

        let copiedCapture = try Data(contentsOf: copied)
        let copiedFallback = try Data(contentsOf: fallback)
        precondition(untouchedCollision == protected && untouchedOrphan == protected)
        precondition(untouchedSource == jpegBytes && copiedCapture == jpegBytes && copiedFallback == png)

        let repeatImport = await importer.copy(photos, into: root, access: root, useCaptureDates: true,
                                               manualDay: "2024-12-31", event: "Trip", existing: ["2025-01-02": dayFolder.lastPathComponent])
        precondition(repeatImport.duplicates == 2 && repeatImport.copied == 0 && repeatImport.failures.isEmpty)
        let forced = await importer.copy(photos, into: root, access: root, useCaptureDates: false,
                                         manualDay: "2024-12-30", event: "", existing: [:])
        precondition(forced.copied == 2 && files.fileExists(atPath: root.appendingPathComponent("2024/2024-12-30/Capture.jpg").path))
        let missing = await importer.copy([photos[1]], into: root, access: root, useCaptureDates: true,
                                           manualDay: nil, event: "", existing: [:])
        precondition(missing.copied == 0 && missing.failures.count == 1)
        print("PASS: capture-local dates, explicit fallback and override, existing event selection, duplicate detection, collision suffixes and untouched originals")

        for (day, path) in [("2030-01-01", "2030"), ("2024-01-01", "2024/2024-01-01")] {
            try files.createSymbolicLink(at: root.appendingPathComponent(path), withDestinationURL: outside)
            let rejected = await importer.copy(photos, into: root, access: root, useCaptureDates: false,
                                                manualDay: day, event: "", existing: [:])
            precondition(rejected.copied == 0 && rejected.failures.count == photos.count)
        }
        let badEvent = await importer.copy(photos, into: root, access: root, useCaptureDates: true,
                                            manualDay: "2024-12-31", event: "../Outside", existing: [:])
        let outsideEntries = try files.contentsOfDirectory(atPath: outside.path)
        precondition(badEvent.copied == 0 && !badEvent.failures.isEmpty && outsideEntries.isEmpty)
        let entries = try files.contentsOfDirectory(atPath: dayFolder.path)
        precondition(entries.sorted() == ["Capture (2).jpg.fstop", "Capture (3).jpg", "Capture.jpg"])
        print("PASS: symlink destinations and unsafe names rejected without writes outside the library; staging cleaned up")

        // A valid old sidecar must remain untouched and must not be loaded by the new store.
        let oldSidecar = copied.appendingPathExtension("pixelroll")
        let oldNotes = try JSONSerialization.data(withJSONObject: [
            "version": 1, "photo": copied.lastPathComponent, "rating": 4,
            "flag": "pick", "keywords": ["Old"], "caption": "Legacy caption"
        ])
        try oldNotes.write(to: NotesStore.sidecar(for: copied))
        let legacy = try NotesStore.read(copied)
        precondition(legacy.notes.rating == 4)
        try files.moveItem(at: NotesStore.sidecar(for: copied), to: oldSidecar)
        let clean = try NotesStore.read(copied)
        precondition(clean.notes.rating == 0 && clean.revision == nil)
        var notes = clean.notes
        notes.rating = 3
        _ = try await NotesStore.shared.save(notes, photo: copied, access: root, expected: nil)
        let current = try NotesStore.read(copied)
        let unchanged = try Data(contentsOf: oldSidecar)
        precondition(current.notes.rating == 3 && unchanged == oldNotes)
        print("PASS: .fstop sidecars read and write independently of untouched .pixelroll files")
    }
}
