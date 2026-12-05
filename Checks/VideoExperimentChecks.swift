import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@MainActor enum VideoExperimentChecks {
    static func run(base: URL) async throws {
        let fm = FileManager.default
        let root = base.appendingPathComponent("SavedSearches")
        let episode = root.appendingPathComponent("Episode A")
        let other = root.appendingPathComponent("Episode B")
        for folder in [episode, other] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        for (folder, name, rating) in [(episode, "River.mp4", 5), (episode, "Forest.mp4", 2), (other, "River.mp4", 5)] {
            let url = folder.appendingPathComponent(name)
            try Data("fixture".utf8).write(to: url)
            var notes = PhotoNotes(rating: rating, keywords: ["Landscape"])
            notes.videoRole = .bRoll
            _ = try await NotesStore.shared.save(notes, photo: url, access: root, expected: nil)
        }
        let suite = "fStop.saved-search-check.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults)
        func ready(_ model: LibraryModel) async throws {
            for _ in 0..<800 {
                if !model.isScanning && !model.isSearching && !model.isRestoringWorkspace { return }
                try await Task.sleep(for: .milliseconds(25))
            }
            preconditionFailure("Saved search did not settle")
        }
        model.open(root); try await ready(model)
        model.selectFolder(episode)
        model.searchQuery = "River"
        model.notesFilter.minimumRating = 5
        model.notesFilter.format = .video
        model.notesFilter.keyword = "landscape"
        model.notesFilter.videoRole = .bRoll
        model.includesSubfolders = false
        model.sortOrder = .modifiedDate; model.sortAscending = false
        try await ready(model)
        precondition(!model.saveCurrentSearch(named: "  "))
        precondition(model.saveCurrentSearch(named: "  Five-star landscape  "))
        let saved = model.savedSearches[0]
        precondition(saved.name == "Five-star landscape" && saved.folder == "Episode A")
        model.selectFolder(other); model.notesFilter = NotesFilter(); model.includesSubfolders = true
        model.sortOrder = .filename; model.sortAscending = true
        model.runSavedSearch(saved.id); try await ready(model)
        precondition(model.photos.count == 1 && model.selectedFolder?.lastPathComponent == "Episode A")
        precondition(model.searchQuery == "River" && model.notesFilter.minimumRating == 5 && model.notesFilter.keyword == "landscape" && model.notesFilter.videoRole == .bRoll)
        precondition(!model.includesSubfolders && model.sortOrder == .modifiedDate && !model.sortAscending)
        model.renameSavedSearch(saved.id, name: "Keeper shots")
        precondition(model.savedSearches[0].name == "Keeper shots")
        let restored = LibraryModel(defaults: defaults)
        restored.restoreSession(); try await ready(restored)
        precondition(restored.savedSearches.count == 1 && restored.savedSearches[0].name == "Keeper shots")
        let elsewhere = base.appendingPathComponent("Different Library")
        try fm.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        restored.open(elsewhere); try await ready(restored)
        precondition(restored.savedSearches.isEmpty)
        restored.switchLibrary(restored.recentLibraries.first { $0.name == "SavedSearches" }!)
        try await ready(restored)
        precondition(restored.savedSearches.count == 1)
        print("PASS: saved searches restore folder, words, category, rating, keyword, format, recursion and sort; rename and library-isolated persistence survive relaunch")

        let moved = root.appendingPathComponent("Moved Episode")
        try fm.moveItem(at: episode, to: moved)
        let oldFolder = restored.selectedFolder
        restored.runSavedSearch(saved.id)
        precondition(restored.operationError != nil && restored.selectedFolder == oldFolder)
        restored.deleteSavedSearch(saved.id)
        precondition(restored.savedSearches.isEmpty)
        try fm.moveItem(at: moved, to: episode)
        print("PASS: missing saved-search folders report an error without widening scope; deletion persists")
    }

    static func checkGeneratedVideo(_ url: URL, root: URL) async throws {
        let service = VideoFilmstripService()
        let frames = await service.frames(for: url, root: root, count: 6)
        precondition(!frames.isEmpty && frames.count <= 6)
        precondition(frames.allSatisfy { $0.image.width <= 160 && $0.image.height <= 90 && $0.seconds.isFinite && $0.seconds >= 0 })
        let repeated = await service.frames(for: url, root: root, count: 6)
        let hits = await service.cacheHits
        precondition(repeated.count == frames.count && hits == 1)
        _ = await service.frames(for: url, root: root, count: 4)
        let hitsAfterSize = await service.cacheHits
        precondition(hitsAfterSize == 1)
        let invalid = root.appendingPathComponent("Broken.MOV")
        try Data("broken".utf8).write(to: invalid)
        let unavailable = await service.frames(for: invalid, root: root)
        precondition(unavailable.isEmpty)
        let metadata = await MetadataService.shared.read(url, root: root)
        precondition(metadata.allFields.first { $0.id == "video.codec" }?.value == "H.264")
        precondition(metadata.allFields.contains { $0.id == "video.frameRate" })
        precondition(metadata.allFields.first { $0.id == "audio.tracks" }?.value == "No audio track")
        print("PASS: bounded filmstrip decoding, sample-count-aware cache, corrupt-video fallback and H.264/frame-rate/no-audio metadata")
    }

    static func runRealLibrary() async throws {
        guard let path = ProcessInfo.processInfo.environment["FSTOP_VIDEO_TEST_LIBRARY"],
              let output = ProcessInfo.processInfo.environment["FSTOP_VIDEO_EXPERIMENT_OUTPUT"] else { return }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        let destination = URL(fileURLWithPath: output, isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let scan = PhotoScanner.scan(root)
        let videos = scan.photos.filter(\.isVideo).sorted { $0.url.path < $1.url.path }
        precondition(!videos.isEmpty)
        var report: [[String: Any]] = []
        let service = VideoFilmstripService()
        for (index, video) in videos.enumerated() {
            let before = PhotoFingerprint.read(video.url)
            let sidecar = try? Data(contentsOf: NotesStore.sidecar(for: video.url))
            let started = ContinuousClock.now
            let metadata = await MetadataService.shared.read(video.url, root: root)
            let frames = await service.frames(for: video.url, root: root)
            precondition(!frames.isEmpty, "No preview frames for \(video.url.lastPathComponent)")
            precondition(metadata.allFields.contains { $0.id == "video.codec" })
            let elapsed = started.duration(to: ContinuousClock.now)
            let w = 800, h = 180
            let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.setFillColor(CGColor(gray: 0, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: w, height: h))
            for (i, frame) in frames.enumerated() {
                let x = (i % 5) * 160, y = 90 - (i / 5) * 90
                let factor = min(160.0 / Double(frame.image.width), 90.0 / Double(frame.image.height))
                let fw = Double(frame.image.width) * factor, fh = Double(frame.image.height) * factor
                context.draw(frame.image, in: CGRect(x: Double(x) + (160 - fw) / 2, y: Double(y) + (90 - fh) / 2, width: fw, height: fh))
            }
            let imageURL = destination.appendingPathComponent(String(format: "%02d", index + 1) + "-" + video.url.deletingPathExtension().lastPathComponent + ".png")
            let imageDestination = CGImageDestinationCreateWithURL(imageURL as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(imageDestination, context.makeImage()!, nil)
            precondition(CGImageDestinationFinalize(imageDestination))
            precondition(PhotoFingerprint.read(video.url) == before)
            let sidecarAfter = try? Data(contentsOf: NotesStore.sidecar(for: video.url))
            precondition(sidecarAfter == sidecar)
            let values = Dictionary(uniqueKeysWithValues: metadata.allFields.map { ($0.id, $0.value) })
            report.append(["file": PhotoSearchPaths(root: root).relative(video.url), "metadata": values,
                           "frames": frames.map(\.seconds), "elapsed": String(describing: elapsed), "contactSheet": imageURL.path])
            print("EXPERIMENT: \(video.url.lastPathComponent) — \(values["video.codec"] ?? "unknown"), \(values["file.dimensions"] ?? "unknown"), \(frames.count) frames in \(elapsed)")
        }
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: destination.appendingPathComponent("video-report.json"))
        let suite = "fStop.real-video-experiment.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults)
        model.open(root)
        for _ in 0..<800 { if !model.isScanning { break }; try await Task.sleep(for: .milliseconds(25)) }
        if let episode = model.folderTree?.children?.first { model.selectFolder(episode.url) }
        model.notesFilter.format = .video
        precondition(model.saveCurrentSearch(named: "Episode videos"))
        let broad = model.savedSearches[0]
        let total = model.photos.count
        model.searchQuery = "Electronics"
        for _ in 0..<800 { if !model.isSearching { break }; try await Task.sleep(for: .milliseconds(25)) }
        let electronics = model.photos.count
        precondition(electronics > 0 && model.saveCurrentSearch(named: "Electronics footage"))
        model.runSavedSearch(broad.id)
        for _ in 0..<800 { if !model.isSearching { break }; try await Task.sleep(for: .milliseconds(25)) }
        precondition(model.photos.count == total)
        print("PASS: real test library — \(videos.count) videos decoded and inspected without changing media or sidecars; saved episode search returns \(total) clips and Electronics search returns \(electronics)")
    }
}
