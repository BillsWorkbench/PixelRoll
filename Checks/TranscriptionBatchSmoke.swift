import Foundation

@main struct TranscriptionBatchSmoke {
    @MainActor static func main() async throws {
        NetworkScanHelper.runIfRequested()
        let args = CommandLine.arguments
        guard args.count >= 4 else { fatalError("Expected library, output folder, and relative video paths") }
        let root = URL(fileURLWithPath: args[1], isDirectory: true)
        let output = URL(fileURLWithPath: args[2], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let suite = "fStop.real-transcription-batch.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults)
        model.open(root)
        for _ in 0..<1200 { if !model.isScanning { break }; try await Task.sleep(for: .milliseconds(25)) }
        try model.authorizeOrganizing(root)
        let targets = args.dropFirst(3).map { relative -> PhotoFile in
            guard let file = model.photos.first(where: { PhotoSearchPaths(root: root).relative($0.url) == relative }) else { fatalError("Video not found: \(relative)") }
            return file
        }
        let before = Dictionary(uniqueKeysWithValues: try targets.map { ($0.id, (PhotoFingerprint.read($0.url)!, try NotesStore.read($0.url).notes)) })
        let start = ContinuousClock.now
        model.beginTranscriptions(targets, language: "en_US", vocabulary: ["MN82", "ESC", "receiver", "Camtasia"], replaceCompleted: false)
        for _ in 0..<7200 {
            if !model.isTranscribing { break }
            try await Task.sleep(for: .milliseconds(250))
        }
        precondition(!model.isTranscribing, "Batch did not finish")
        for _ in 0..<1200 {
            if model.noteDrafts.isEmpty && model.savingNoteIDs.isEmpty && model.subtitleExportingIDs.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        var report: [[String: Any]] = []
        for file in targets {
            let saved = try NotesStore.read(file.url)
            guard let transcript = saved.notes.transcript, !transcript.cues.isEmpty else { fatalError("No transcript: \(file.url.lastPathComponent) \(saved.notes.transcriptionJob?.message ?? "")") }
            precondition(transcript.valid && transcript.subtitleError == nil)
            let subtitles = try Data(contentsOf: SubRip.url(for: file.url))
            precondition(SubRip.digest(subtitles) == transcript.subtitleDigest)
            precondition(PhotoFingerprint.read(file.url) == before[file.id]!.0)
            var originalNotes = before[file.id]!.1, currentNotes = saved.notes
            originalNotes.transcript = nil; originalNotes.transcriptionJob = nil
            currentNotes.transcript = nil; currentNotes.transcriptionJob = nil
            precondition(currentNotes == originalNotes, "Existing notes/edits changed")
            report.append(["file": PhotoSearchPaths(root: root).relative(file.url), "cueCount": transcript.cues.count,
                           "srt": SubRip.url(for: file.url).path, "engine": transcript.engine,
                           "firstCues": transcript.cues.prefix(4).map { ["start": $0.start, "end": $0.end, "text": $0.text] }])
            print("PASS:", file.url.lastPathComponent, transcript.cues.count, "cues, SRT saved; existing catalog data and source unchanged")
        }
        model.searchQuery = "electronic speed control"
        for _ in 0..<1200 { if !model.isSearching { break }; try await Task.sleep(for: .milliseconds(25)) }
        print("SPOKEN SEARCH MATCHES", model.photos.map { $0.url.lastPathComponent })
        print("SUMMARY", model.transcriptionMessage, "TIME", start.duration(to: ContinuousClock.now))
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("transcription-batch-results.json"))
    }
}
