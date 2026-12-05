import Foundation

@MainActor enum TranscriptionChecks {
    static func run(base: URL) async throws {
        let fm = FileManager.default
        let root = base.appendingPathComponent("TranscriptionChecks")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let video = root.appendingPathComponent("Episode.mp4")
        let original = Data("original video fixture".utf8)
        try original.write(to: video)
        let source = PhotoFingerprint.read(video)!
        let cues = [TranscriptCue(start: 1.25, end: 3.5, text: "Connect the ESC to the receiver."), TranscriptCue(start: 4, end: 6.25, text: "Café — check the battery.")]
        var transcript = VideoTranscript(language: "en_US", engine: "Test", source: source, cues: cues)
        precondition(transcript.valid)
        precondition(SubRip.url(for: video).lastPathComponent == "Episode.srt")
        precondition(SubRip.time(3661.235) == "01:01:01,235")
        precondition(SubRip.time(.nan) == "00:00:00,000")
        let text = String(data: SubRip.data(cues), encoding: .utf8)!
        precondition(text.contains("1\n00:00:01,250 --> 00:00:03,500\nConnect the ESC to the receiver."))
        precondition(text.contains("2\n00:00:04,000 --> 00:00:06,250") && text.contains("Café"))
        var notes = PhotoNotes(rating: 4, keywords: ["Channel"], caption: "Manual notes")
        notes.timelineNotes = [VideoTimelineNote(seconds: 9, text: "Manual timeline note")]
        notes.transcript = transcript
        notes.transcriptionJob = VideoTranscriptionJob(status: .complete, progress: 1, message: "Done", language: "en_US")
        let saved = try await NotesStore.shared.save(notes, photo: video, access: root, expected: nil)
        let reopened = try NotesStore.read(video)
        precondition(reopened.notes == notes)
        let firstDigest = try await TranscriptSubtitleStore.shared.write(transcript, video: video, access: root)
        transcript.subtitleDigest = firstDigest
        transcript.subtitleExportRequested = false
        transcript.cues[0].text = "Connect the corrected ESC."
        let correctedDigest = try await TranscriptSubtitleStore.shared.write(transcript, video: video, access: root)
        precondition(correctedDigest != firstDigest)
        transcript.subtitleDigest = correctedDigest
        let external = Data("External caption edit".utf8)
        try external.write(to: SubRip.url(for: video))
        transcript.cues[0].text = "Another correction"
        do { _ = try await TranscriptSubtitleStore.shared.write(transcript, video: video, access: root); preconditionFailure("External SRT overwritten") }
        catch TranscriptionError.protectedSubtitle {}
        precondition(tryData(SubRip.url(for: video)) == external)
        let other = root.appendingPathComponent("Other.MOV")
        try original.write(to: other)
        try fm.createSymbolicLink(at: SubRip.url(for: other), withDestinationURL: SubRip.url(for: video))
        var linked = transcript; linked.source = PhotoFingerprint.read(other)!
        do { _ = try await TranscriptSubtitleStore.shared.write(linked, video: other, access: root); preconditionFailure("SRT symlink followed") }
        catch NotesError.unsafeLink {}
        var invalid = notes
        invalid.transcript!.cues[0].start = -1
        do { _ = try await NotesStore.shared.save(invalid, photo: video, access: root, expected: saved.revision); preconditionFailure("Invalid transcript saved") }
        catch NotesError.invalid {}
        precondition(tryData(video) == original)
        print("PASS: UTF-8 SRT timestamps/naming, transcript and job sidecar round-trip, managed caption updates, external-SRT/symlink protection and invalid-data rejection")

        let words = (0..<30).map { TimedTranscriptWord(start: Double($0) / 2, end: Double($0) / 2 + 0.4, text: "word\($0)") }
        let grouped = TranscriptCaptionBuilder.cues(from: words)
        precondition(grouped.count > 1 && grouped.allSatisfy(\.valid))
        precondition(grouped.allSatisfy { $0.end - $0.start <= 6.01 && $0.text.count <= 84 })
        let withInvalid = TranscriptCaptionBuilder.cues(from: [TimedTranscriptWord(start: .nan, end: 2, text: "bad")] + words)
        precondition(withInvalid.count == grouped.count)
        var before = PhotoNotes(rating: 1)
        var after = before; after.rating = 5
        var latest = after; latest.transcript = notes.transcript; latest.transcriptionJob = notes.transcriptionJob
        latest.restoreChanges(from: before, replacing: after)
        precondition(latest.rating == 1 && latest.transcript == notes.transcript && latest.transcriptionJob == notes.transcriptionJob)
        before.transcript = notes.transcript; after = before
        after.transcript!.cues[0].text = "Corrected"
        latest = after; latest.transcript!.subtitleDigest = correctedDigest
        latest.restoreChanges(from: before, replacing: after)
        precondition(latest.transcript!.cues == before.transcript!.cues && latest.transcript!.subtitleDigest == correctedDigest)
        print("PASS: readable timed caption grouping and invalid-word filtering; undo keeps newer background transcripts and current SRT ownership")

        let modelRoot = base.appendingPathComponent("TranscriptModel")
        try fm.createDirectory(at: modelRoot, withIntermediateDirectories: true)
        let modelVideo = modelRoot.appendingPathComponent("Clip.mp4")
        try original.write(to: modelVideo)
        let suite = "fStop.transcription-model.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults)
        model.open(modelRoot)
        for _ in 0..<800 { if !model.isScanning { break }; try await Task.sleep(for: .milliseconds(25)) }
        try model.authorizeOrganizing(modelRoot)
        let id = model.photos[0].id
        var edited = model.draft(for: id)
        edited.rating = 3; edited.keywords = ["Channel"]
        edited.transcript = VideoTranscript(language: "en_US", engine: "Test", source: PhotoFingerprint.read(modelVideo)!, cues: cues)
        model.editNotes(edited, for: id)
        func waitForSaved(_ model: LibraryModel) async throws {
            for _ in 0..<800 {
                if model.noteDrafts.isEmpty && model.savingNoteIDs.isEmpty && model.subtitleExportingIDs.isEmpty { return }
                try await Task.sleep(for: .milliseconds(25))
            }
            preconditionFailure("Transcript/SRT autosave failed")
        }
        try await waitForSaved(model)
        precondition(tryData(SubRip.url(for: modelVideo)) == SubRip.data(cues))
        let undo = UndoManager(); undo.groupsByEvent = false; model.undoManager = undo
        undo.beginUndoGrouping()
        model.editTranscriptCue(for: id, cue: cues[0].id, text: "A corrected receiver caption")
        undo.endUndoGrouping()
        try await waitForSaved(model)
        precondition(String(data: tryData(SubRip.url(for: modelVideo)), encoding: .utf8)!.contains("corrected receiver"))
        undo.undo(); try await waitForSaved(model)
        precondition(tryData(SubRip.url(for: modelVideo)) == SubRip.data(cues))
        precondition(model.notes(for: id).transcript?.subtitleError == nil)
        model.undoManager = nil
        try fm.removeItem(at: SubRip.url(for: modelVideo))
        model.retryTranscriptExport(for: id); try await waitForSaved(model)
        precondition(tryData(SubRip.url(for: modelVideo)) == SubRip.data(cues))
        model.searchQuery = "receiver"
        for _ in 0..<800 { if !model.isSearching { break }; try await Task.sleep(for: .milliseconds(25)) }
        precondition(model.photos.count == 1 && model.notes(for: id).rating == 3 && model.notes(for: id).keywords == ["Channel"])
        print("PASS: transcript corrections and undo regenerate managed SRT, explicit export recreates deleted captions, and spoken words join catalog search without losing ratings/keywords")
        let kept = model.notes(for: id).transcript
        let keptSRT = tryData(SubRip.url(for: modelVideo))
        model.beginTranscriptions(model.photos, language: "en_US", vocabulary: [], replaceCompleted: true)
        precondition(model.isTranscribing && !model.canSwitchLibraries)
        model.cancelTranscriptions()
        for _ in 0..<800 { if !model.isTranscribing { break }; try await Task.sleep(for: .milliseconds(25)) }
        try await waitForSaved(model)
        precondition(!model.isTranscribing && model.notes(for: id).transcript == kept && tryData(SubRip.url(for: modelVideo)) == keptSRT)
        precondition(model.notes(for: id).transcriptionJob?.status == .cancelled)
        print("PASS: cancelling a queued batch preserves completed transcripts/captions and persists cancellation status")
        try fm.removeItem(at: SubRip.url(for: modelVideo))
        let generation = model.notes(for: id).transcript!.generatedAt
        model.beginTranscriptions(model.photos, language: "en_US", vocabulary: [], replaceCompleted: false)
        for _ in 0..<800 { if !model.isTranscribing { break }; try await Task.sleep(for: .milliseconds(25)) }
        try await waitForSaved(model)
        precondition(model.notes(for: id).transcript!.generatedAt == generation)
        precondition(model.notes(for: id).transcriptionJob?.status == .skipped && tryData(SubRip.url(for: modelVideo)) == keptSRT)
        print("PASS: repeat batches keep existing transcripts and corrections while recreating a missing SRT without rerunning recognition")
    }

    private static func tryData(_ url: URL) -> Data { try! Data(contentsOf: url) }
}
