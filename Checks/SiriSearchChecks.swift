import Foundation

@MainActor enum SiriSearchChecks {
    static func run(base: URL) async throws {
        let root = base.appendingPathComponent("SiriSearch", isDirectory: true)
        let nested = root.appendingPathComponent("Episode", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let url = nested.appendingPathComponent("Clip.mp4")
        let original = Data("original fixture".utf8); try original.write(to: url)
        var notes = PhotoNotes(rating: 4, keywords: ["Receiver"], caption: "Battery installation")
        notes.timelineNotes = [VideoTimelineNote(seconds: 5, text: "Check wiring")]
        _ = try await NotesStore.shared.save(notes, photo: url, access: root, expected: nil)
        let sidecar = try Data(contentsOf: NotesStore.sidecar(for: url))
        let suite = "fStop.siri-checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults); model.open(root)
        for _ in 0..<800 { if !model.isScanning { break }; try await Task.sleep(for: .milliseconds(25)) }
        model.selectFolder(nested); model.notesFilter.minimumRating = 5
        let navigation = model.voiceSearchNavigation
        try model.performVoiceSearch("  Battery installation  ", kind: .catalog)
        for _ in 0..<800 { if !model.isSearching { break }; try await Task.sleep(for: .milliseconds(25)) }
        precondition(model.selectedFolder == root && model.searchQuery == "Battery installation" && model.photos.count == 1)
        precondition(!model.notesFilter.active && model.workspace.showingSearch && model.voiceSearchNavigation != navigation)
        precondition(try! Data(contentsOf: url) == original)
        precondition(try! Data(contentsOf: NotesStore.sidecar(for: url)) == sidecar)
        print("PASS: Siri catalog requests search the whole current library, clear restrictive filters, navigate to results and preserve originals/sidecars")
        let kept = model.searchQuery
        for query in ["  \n", String(repeating: "a", count: 2001)] {
            do { try model.performVoiceSearch(query, kind: .catalog); preconditionFailure("Invalid voice query accepted") }
            catch FStopVoiceSearchError.unavailable {}
        }
        model.showingKeywordReview = true
        do { try model.performVoiceSearch("battery", kind: .catalog); preconditionFailure("Review interrupted") }
        catch FStopVoiceSearchError.unavailable {}
        model.showingKeywordReview = false
        do { try model.performVoiceSearch("battery", kind: .pictures); preconditionFailure("Search without an index accepted") }
        catch FStopVoiceSearchError.unavailable {}
        precondition(model.searchQuery == kept && !model.showingVisualSearch)
        let unopened = LibraryModel(defaults: defaults)
        do { try unopened.performVoiceSearch("battery", kind: .catalog); preconditionFailure("Missing library accepted") }
        catch FStopVoiceSearchError.unavailable {}
        print("PASS: Siri search rejects empty/oversized requests, unavailable libraries and unindexed pictures, and does not interrupt an open review")
    }
}
