import AppKit
import SwiftUI
import AVFoundation
import AppIntents

@main struct VideoIntelligenceProbe {
    @MainActor static func main() {
        NetworkScanHelper.runIfRequested()
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await run(); app.terminate(nil) }
            catch { print("FAILED: \(error)"); exit(1) }
        }; app.run()
    }
    @MainActor static func run() async throws {
        if CommandLine.arguments.count == 2 && CommandLine.arguments[1] == "--install" {
            try await VisualSearchEngine.shared.install { print($0) }
            let result = try await VisualSearchEngine.shared.query("a photo of a radio controlled truck")
            precondition(result.count == 512)
            print("PASS: sandboxed download, hash verification, unpacking, Core ML compilation/loading and text inference")
            return
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[1]), output = URL(fileURLWithPath: CommandLine.arguments[2])
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let suite = "fStop.intelligence.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults); model.open(root)
        for _ in 0..<800 { if !model.isScanning { break }; try await Task.sleep(for: .milliseconds(25)) }
        try model.authorizeOrganizing(root)
        let files = model.photos.filter(\.isVideo)
        precondition(!files.isEmpty)
        let before = Dictionary(uniqueKeysWithValues: files.map { ($0.id, model.draft(for: $0.id)) })
        let subtitles = Dictionary(uniqueKeysWithValues: files.compactMap { file -> (URL, Data)? in if let data = try? Data(contentsOf: SubRip.url(for: file.url)) { return (file.id, data) }; return nil })
        func waitSaved() async throws {
            for _ in 0..<1600 {
                if model.noteDrafts.isEmpty && model.savingNoteIDs.isEmpty && model.subtitleExportingIDs.isEmpty { return }
                try await Task.sleep(for: .milliseconds(25))
            }; preconditionFailure("Autosave failed")
        }
        model.generateKeywordSuggestions(files)
        while model.isGeneratingKeywords { try await Task.sleep(for: .milliseconds(50)) }
        try await waitSaved()
        for file in files {
            if let suggestions = model.draft(for: file.id).keywordSuggestions {
                print("KEYWORDS \(file.url.lastPathComponent): " + suggestions.suggestions.map(\.phrase).joined(separator: ", "))
            }
        }
        let tokenizer = try CLIPTokenizer(directory: VisualSearchEngine.directory)
        let cat = try tokenizer.encode("a photo of a cat")
        precondition(Array(cat.prefix(7)) == [49406, 320, 1125, 539, 320, 2368, 49407])
        print("PASS: original CLIP tokenizer known-token sequence")
        let start = Date()
        model.indexVisualVideos(files)
        while model.visualBusy { try await Task.sleep(for: .seconds(1)) }
        try await waitSaved()
        print("INDEX: \(model.visualMessage) elapsed \(Date().timeIntervalSince(start))s")
        for file in files {
            precondition(model.hasCurrentVisualIndex(file))
            var old = before[file.id]!, now = try NotesStore.read(file.url).notes
            now.visualIndex = nil; now.keywordSuggestions = nil; old.visualIndex = nil; old.keywordSuggestions = nil
            precondition(now == old, "Existing catalog metadata changed")
            if let data = subtitles[file.id] { precondition(try! Data(contentsOf: SubRip.url(for: file.url)) == data) }
        }
        let completedSidecars = Dictionary(uniqueKeysWithValues: files.map { ($0.id, try! Data(contentsOf: NotesStore.sidecar(for: $0.url))) })
        model.indexVisualVideos(files, rebuild: true); model.cancelVisualWork()
        while model.visualBusy { try await Task.sleep(for: .milliseconds(25)) }
        for file in files { precondition(try! Data(contentsOf: NotesStore.sidecar(for: file.url)) == completedSidecars[file.id]!) }
        let first = files[0], firstIndex = model.draft(for: files[0].id).visualIndex!
        let scope = try await VisualSearchEngine.shared.search("a battery and wires", files: [(first, firstIndex)])
        precondition(!scope.isEmpty && scope.allSatisfy { $0.photo.id == first.id })
        let staleFile = output.appendingPathComponent("stale-source-fixture.mp4")
        try Data("changed source".utf8).write(to: staleFile)
        let staleHits = try await VisualSearchEngine.shared.search("a battery and wires", files: [(PhotoFile(url: staleFile), firstIndex)])
        precondition(staleHits.isEmpty)
        try FileManager.default.removeItem(at: staleFile)
        print("PASS: scope filtering, stale-source exclusion and immediate cancellation preserve completed indexes")
        var bestScores: [String: Float] = [:]
        var report = ""
        for query in ["hands working on electronics", "a radio controlled truck", "a person speaking to the camera", "a snow covered mountain", "a battery and wires"] {
            model.searchVisualVideos(query, files: files)
            while model.visualBusy { try await Task.sleep(for: .milliseconds(50)) }
            bestScores[query] = model.visualHits.first?.score
            report += "\nQUERY: \(query)\n"
            for hit in model.visualHits.prefix(6) { report += String(format: "%.4f", hit.score) + " \(hit.photo.url.lastPathComponent) @ \(VideoTimelineNote.timestamp(hit.seconds))\n" }
            print(report.split(separator: "\n").suffix(7).joined(separator: "\n"))
        }
        precondition(bestScores["hands working on electronics"]! > bestScores["a snow covered mountain"]! + 0.03)
        precondition(bestScores["a battery and wires"]! > bestScores["a snow covered mountain"]! + 0.03)
        try report.write(to: output.appendingPathComponent("search-results.txt"), atomically: true, encoding: .utf8)
        let transcribed = files.filter { model.draft(for: $0.id).transcript != nil }
        model.prepareKeywordReview(transcribed)
        try await snapshot(KeywordReviewPanel(library: model), name: "keyword-review", output: output, width: 780, height: 760)
        model.searchVisualVideos("hands working on electronics", files: files)
        while model.visualBusy { try await Task.sleep(for: .milliseconds(50)) }
        try await snapshot(VisualSearchPanel(library: model), name: "visual-search", output: output, width: 820, height: 800)
        model.showingKeywordReview = false
        let routingWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 350), styleMask: [.titled], backing: .buffered, defer: false)
        routingWindow.isReleasedWhenClosed = false; routingWindow.makeKeyAndOrderFront(nil)
        FStopSearchRouter.shared.register(window: routingWindow, library: model)
        var voiceIntent = FindFStopVideoPictures(); voiceIntent.query = "a battery and wires"
        _ = try await voiceIntent.perform()
        while model.visualBusy { try await Task.sleep(for: .milliseconds(50)) }
        precondition(!model.visualHits.isEmpty && !model.visualUseCurrentView && model.visualTargetScopeName == "Library" && model.showingVisualSearch)
        try await snapshot(SiriSearchHelp(), name: "siri-setup", output: output, width: 620, height: 540)
        print("PASS: actual App Intent dispatches through foreground-window routing to local visual search with library scope")
        routingWindow.close()
        if let hit = model.visualHits.first { model.openVisualHit(hit); precondition(model.requestedVideoSeek?.video == hit.photo.id && model.requestedVideoSeek?.seconds == hit.seconds) }
        print("PASS: actual test-library suggestions, frame indexing, search, sidecar preservation, result navigation, and both review screens")
    }
    @MainActor static func snapshot<V: View>(_ content: V, name: String, output: URL, width: CGFloat, height: CGFloat) async throws {
        let host = NSHostingView(rootView: content.environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderFront(nil)
        try await Task.sleep(for: .seconds(4)); host.layoutSubtreeIfNeeded()
        if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let input = bitmap.cgImage!
            let context = CGContext(data: nil, width: input.width, height: input.height, bitsPerComponent: 8, bytesPerRow: input.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            let bounds = CGRect(x: 0, y: 0, width: input.width, height: input.height)
            context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(bounds); context.draw(input, in: bounds)
            let flat = NSBitmapImageRep(cgImage: context.makeImage()!)
            try flat.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
        }
        window.contentView = nil; window.close()
    }
}
