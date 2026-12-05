import Foundation
import AppKit

@MainActor enum KeywordVisualChecks {
    static func run(base: URL) async throws {
        let root = base.appendingPathComponent("KeywordVisual")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var video = root.appendingPathComponent("Clip.mp4")
        let original = Data("untouched video".utf8)
        try original.write(to: video)
        let source = PhotoFingerprint.read(video)!
        let cues = [TranscriptCue(start: 0, end: 5, text: "The radio receiver connects to the electronic speed controller."),
                    TranscriptCue(start: 6, end: 11, text: "This radio receiver uses a battery. Check the electronic speed controller."),
                    TranscriptCue(start: 12, end: 17, text: "Connect the battery to the radio receiver.")]
        var transcript = VideoTranscript(language: "en_US", engine: "Fixture", source: source, cues: cues)
        transcript.vocabulary = ["radio receiver", "Unspoken Brand"]
        let set = try await KeywordSuggestionService.shared.generate(transcript: transcript, existingKeywords: ["battery"], previous: nil)
        precondition(set.valid && !set.suggestions.isEmpty)
        precondition(set.suggestions.contains { $0.phrase == "radio receiver" })
        precondition(!set.suggestions.contains { $0.phrase.lowercased() == "unspoken brand" || $0.phrase == "battery" })
        precondition(set.suggestions.allSatisfy { suggestion in suggestion.status == .pending && suggestion.evidence.allSatisfy { item in cues.contains { $0.id == item.cue && $0.text == item.text } } })
        var reviewed = set
        reviewed.suggestions[0].status = .dismissed
        let again = try await KeywordSuggestionService.shared.generate(transcript: transcript, existingKeywords: [], previous: reviewed)
        precondition(again.suggestions.first { $0.phrase == reviewed.suggestions[0].phrase }?.status == .dismissed)
        print("PASS: local keyword candidates have real timed evidence, exclude existing and unspoken hints, and retain dismissals on regeneration")

        let suite = "fStop.keyword-visual.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults); model.open(root)
        for _ in 0..<800 { if !model.isScanning { break }; try await Task.sleep(for: .milliseconds(25)) }
        try model.authorizeOrganizing(root)
        precondition(model.photos.count == 1)
        video = model.photos[0].id
        var notes = model.draft(for: video); notes.rating = 4; notes.keywords = ["Manual"]; notes.transcript = transcript
        model.editNotes(notes, for: video)
        var saveStage = 0
        func saved() async throws {
            saveStage += 1
            for _ in 0..<800 {
                if model.noteDrafts.isEmpty && model.savingNoteIDs.isEmpty && model.subtitleExportingIDs.isEmpty { return }
                try await Task.sleep(for: .milliseconds(25))
            }; preconditionFailure("Keyword sidecar save timed out at stage \(saveStage); errors \(model.noteErrors) / \(model.noteSaveErrors), draft IDs \(Array(model.noteDrafts.keys)), saving \(model.savingNoteIDs), exporting \(model.subtitleExportingIDs)")
        }
        try await saved()
        let srt = try Data(contentsOf: SubRip.url(for: video))
        model.generateKeywordSuggestions(model.photos)
        for _ in 0..<800 { if !model.isGeneratingKeywords { break }; try await Task.sleep(for: .milliseconds(25)) }
        try await saved()
        precondition(model.notes(for: video).keywords == ["Manual"])
        let suggestion = model.notes(for: video).keywordSuggestions!.suggestions[0]
        let undo = UndoManager(); undo.groupsByEvent = false; model.undoManager = undo
        undo.beginUndoGrouping()
        model.reviewKeywordSuggestion(for: video, id: suggestion.id, keyword: "Edited keyword", approve: true)
        undo.endUndoGrouping(); try await saved()
        precondition(model.notes(for: video).keywords.contains("Edited keyword"))
        precondition(try! NotesStore.read(video).notes.keywordSuggestions!.suggestions.first { $0.id == suggestion.id }!.status == .approved)
        undo.undo(); try await saved()
        precondition(model.notes(for: video).keywords == ["Manual"] && model.notes(for: video).keywordSuggestions!.suggestions[0].status == .pending)
        model.undoManager = nil
        model.editTranscriptCue(for: video, cue: cues[0].id, text: "Changed transcript")
        try await saved()
        model.reviewKeywordSuggestion(for: video, id: suggestion.id, keyword: "Stale keyword", approve: true)
        precondition(!model.draft(for: video).keywords.contains("Stale keyword"))
        precondition(try! Data(contentsOf: video) == original)
        // Restore the original cues to compare caption output after review-only edits.
        model.editTranscriptCue(for: video, cue: cues[0].id, text: cues[0].text); try await saved()
        precondition(try! Data(contentsOf: SubRip.url(for: video)) == srt)
        print("PASS: generation never auto-tags; edited approval persists, undo restores pending review, stale transcript approval is blocked, and original video/captions are preserved")

        let vector = VisualEmbedding.normalized((0..<512).map { Float($0 + 1) })!
        let packed = VisualEmbedding.pack(vector), unpacked = VisualEmbedding.unpack(packed)!
        precondition(packed.count == 1024 && VisualEmbedding.similarity(vector, unpacked) > 0.999)
        precondition(VisualEmbedding.unpack(Data([0])) == nil && VisualEmbedding.normalized(Array(repeating: 0, count: 512)) == nil)
        precondition(VisualVideoIndex.sampleTimes(duration: .nan).isEmpty)
        let times = VisualVideoIndex.sampleTimes(duration: 100_000)
        precondition(times.count == 180 && times[0] == 0 && times.last! < 100_000 && times.last! > 99_999)
        let index = VisualVideoIndex(source: source, model: VisualVideoIndex.currentModel, generatedAt: Date(), interval: 20, samples: [VisualVideoSample(id: 0, seconds: 1, embedding: packed)])
        precondition(index.valid)
        var snapshot = try NotesStore.read(video)
        var updated = snapshot.notes; updated.visualIndex = index
        snapshot = try await NotesStore.shared.save(updated, photo: video, access: root, expected: snapshot.revision)
        precondition(try! NotesStore.read(video).notes.visualIndex == index)
        var before = updated, after = updated; after.rating = 5; before.rating = 1
        var latest = after; latest.visualIndex = index; latest.restoreChanges(from: before, replacing: after)
        precondition(latest.rating == 1 && latest.visualIndex == index)
        print("PASS: compact visual embeddings round-trip, invalid/zero vectors are rejected, sampling covers long videos within limits, sidecars persist indexes, and metadata undo preserves them")
    }
}
