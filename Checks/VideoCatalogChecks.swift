import Foundation

@MainActor enum VideoCatalogChecks {
    static func run(base: URL) async throws {
        let fm = FileManager.default
        let root = base.appendingPathComponent("VideoCatalog")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("Harbor.mp4")
        let original = Data("video fixture — original content".utf8)
        try original.write(to: url)
        let legacy = try await NotesStore.shared.save(PhotoNotes(rating: 4, keywords: ["Channel"], caption: "Episode 12"), photo: url, access: root, expected: nil)
        precondition(legacy.notes.videoRole == .unassigned && legacy.notes.timelineNotes.isEmpty)
        var fields = try JSONSerialization.jsonObject(with: legacy.revision!) as! [String: Any]
        precondition(fields["timelineNotes"] == nil && fields["videoRole"] == nil)
        fields["futureCatalogField"] = ["keep": true]
        try JSONSerialization.data(withJSONObject: fields).write(to: NotesStore.sidecar(for: url))
        let before = try NotesStore.read(url)
        var notes = before.notes
        notes.videoRole = .bRoll
        let first = VideoTimelineNote(seconds: 12.75, text: "Fishing boats arriving", keywords: ["Marina", "Sunrise"])
        let second = VideoTimelineNote(seconds: 83.25, text: "Usable closing shot", keywords: ["Outro"])
        notes.timelineNotes = [second, first]
        let saved = try await NotesStore.shared.save(notes, photo: url, access: root, expected: before.revision)
        let reopened = try NotesStore.read(url)
        precondition(reopened.notes == notes && reopened.notes.timelineNotes[1].seconds == 12.75)
        let object = try JSONSerialization.jsonObject(with: reopened.revision!) as! [String: Any]
        precondition((object["futureCatalogField"] as? [String: Bool])?["keep"] == true)
        var ratingEdit = reopened.notes
        ratingEdit.rating = 5
        _ = try await NotesStore.shared.save(ratingEdit, photo: url, access: root, expected: reopened.revision)
        let rated = try NotesStore.read(url)
        precondition(rated.notes.timelineNotes == notes.timelineNotes)
        print("PASS: legacy video sidecars default safely; categories and fractional timeline notes round-trip while ratings, keywords and unknown fields survive")

        for value in [-1.0, Double.infinity, Double.nan] {
            var invalid = ratingEdit
            invalid.timelineNotes[0].seconds = value
            do {
                _ = try await NotesStore.shared.save(invalid, photo: url, access: root, expected: nil)
                preconditionFailure("Invalid timeline time accepted")
            } catch NotesError.invalid {}
        }
        var duplicate = ratingEdit
        duplicate.timelineNotes.append(first)
        precondition(!duplicate.catalogValid)
        let empty = VideoTimelineNote(seconds: 0, text: " \n ")
        precondition(!empty.valid)
        precondition(VideoTimelineNote(seconds: 0, text: "", keywords: ["Opening"]).valid)
        do {
            _ = try await NotesStore.shared.save(notes, photo: url, access: root, expected: saved.revision)
            preconditionFailure("External sidecar conflict ignored")
        } catch NotesError.conflict {}
        precondition(VideoTimelineNote.timestamp(12.75) == "00:12")
        precondition(VideoTimelineNote.timestamp(3661) == "1:01:01")
        precondition(VideoTimelineNote.timestamp(.infinity) == "00:00")
        print("PASS: invalid and duplicate timeline data rejected; keyword-only markers supported; sidecar conflicts retained and long-video timestamps formatted")

        let photoURL = root.appendingPathComponent("Still.jpg")
        try Data("photo fixture".utf8).write(to: photoURL)
        let suite = "fStop.video-catalog-check.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibraryModel(defaults: defaults)
        library.open(root)
        func ready() async throws {
            for _ in 0..<800 {
                if !library.isScanning && !library.isSearching && !library.isRestoringWorkspace { return }
                try await Task.sleep(for: .milliseconds(25))
            }
            preconditionFailure("Catalog did not finish searching")
        }
        try await ready()
        for query in ["boats", "MARINA", "Episode Sunrise", "B-roll", "closing Outro"] {
            library.searchQuery = query
            try await ready()
            precondition(library.photos.count == 1 && library.photos[0].url.lastPathComponent == "Harbor.mp4", "Missing video catalog search: \(query)")
        }
        library.searchQuery = "not-present-anywhere"
        try await ready()
        precondition(library.photos.isEmpty)
        library.searchQuery = ""
        library.notesFilter.videoRole = .bRoll
        try await ready()
        precondition(library.photos.count == 1)
        library.notesFilter.keyword = "sunrise"
        try await ready()
        precondition(library.photos.count == 1)
        library.notesFilter.videoRole = .published
        try await ready()
        precondition(library.photos.isEmpty)
        library.notesFilter = NotesFilter()
        try await ready()
        precondition(library.photos.count == 2)
        let legacyFilter = Data(#"{"minimumRating":0,"format":"all","keyword":"","rejectedOnly":false}"#.utf8)
        let decodedFilter = try JSONDecoder().decode(NotesFilter.self, from: legacyFilter)
        precondition(decodedFilter.videoRole == nil)
        print("PASS: library search finds timeline notes and keywords, clip context and categories; video/category/keyword filters exclude photos and legacy filters still decode")

        let video = library.photos.first(where: \.isVideo)!
        library.selection.selectAll(in: library.photos)
        let undo = UndoManager()
        undo.groupsByEvent = false
        library.undoManager = undo
        undo.beginUndoGrouping()
        library.categorizeSelectedVideos(.published)
        undo.endUndoGrouping()
        precondition(library.draft(for: video.id).videoRole == .published)
        precondition(library.draft(for: photoURL).videoRole == .unassigned)
        undo.undo()
        precondition(library.draft(for: video.id).videoRole == .bRoll)
        library.undoManager = nil
        var updated = library.draft(for: video.id)
        updated.timelineNotes.removeAll { $0.id == first.id }
        updated.timelineNotes[0].text = "Revised closing shot"
        library.editNotes(updated, for: video.id)
        try library.authorizeOrganizing(root)
        library.retryAutomaticSave(for: video.id)
        for _ in 0..<800 {
            if library.noteDrafts[video.id] == nil { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let after = try NotesStore.read(url)
        precondition(after.notes.timelineNotes.count == 1 && after.notes.timelineNotes[0].text == "Revised closing shot")
        precondition(after.notes.rating == 5 && after.notes.keywords == ["Channel"])
        let originalAfter = try Data(contentsOf: url)
        precondition(originalAfter == original)
        print("PASS: bulk video category edits leave photos alone, support undo; timeline edits/deletions autosave and original video bytes remain unchanged")
    }
}
