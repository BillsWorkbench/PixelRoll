import Foundation

@MainActor enum RatingShortcutChecks {
    static func run(base: URL) async throws {
        let root = base.appendingPathComponent("RatingShortcuts")
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let photo = root.appendingPathComponent("Still.jpg"), video = root.appendingPathComponent("Clip.mp4")
        let bytes = Data("original media".utf8)
        for url in [photo, video] {
            try bytes.write(to: url)
            var notes = PhotoNotes(keywords: ["Channel"], caption: "Keep these notes")
            notes.timelineNotes = url == video ? [VideoTimelineNote(seconds: 12, text: "Opening", keywords: ["Scene"])] : []
            notes.adjustments.exposure = 0.5
            _ = try await NotesStore.shared.save(notes, photo: url, access: root, expected: nil)
        }
        let suite = "fStop.rating-shortcut-check.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults)
        model.open(root)
        for _ in 0..<800 {
            if !model.isScanning { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        model.selection.selectAll(in: model.photos)
        precondition(model.photos.count == 2)
        for digit in 1...5 {
            precondition(model.applyRatingShortcut(String(digit)))
            precondition(model.selectedPhotos.allSatisfy { model.draft(for: $0.id).rating == digit && !model.draft(for: $0.id).isRejected })
        }
        precondition(model.applyRatingShortcut("9"))
        precondition(model.selectedPhotos.allSatisfy { model.draft(for: $0.id).rating == 0 && model.draft(for: $0.id).isRejected })
        precondition(model.applyRatingShortcut("9"))
        precondition(model.selectedPhotos.allSatisfy { model.draft(for: $0.id).isRejected })
        precondition(model.applyRatingShortcut("3"))
        precondition(model.selectedPhotos.allSatisfy { model.draft(for: $0.id).rating == 3 && !model.draft(for: $0.id).isRejected })
        precondition(model.applyRatingShortcut("0"))
        precondition(model.selectedPhotos.allSatisfy { model.draft(for: $0.id).rating == 0 })
        for key in ["6", "7", "8", "10", "x", ""] { precondition(!model.applyRatingShortcut(key)) }
        for item in model.selectedPhotos {
            let notes = model.draft(for: item.id)
            precondition(notes.keywords == ["Channel"] && notes.caption == "Keep these notes" && notes.adjustments.exposure == 0.5)
            if item.isVideo { precondition(notes.timelineNotes.count == 1) }
        }
        print("PASS: number shortcuts set exact 0–5 ratings, 9 rejects consistently, positive ratings clear rejection, and catalog/develop data survive")

        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        undo.beginUndoGrouping()
        precondition(model.applyRatingShortcut("5"))
        undo.endUndoGrouping()
        undo.undo()
        precondition(model.selectedPhotos.allSatisfy { model.draft(for: $0.id).rating == 0 })
        model.undoManager = nil
        model.selection.clear()
        precondition(!model.applyRatingShortcut("9"))
        model.selection.selectAll(in: model.photos)
        precondition(model.applyRatingShortcut("4"))
        for _ in 0..<800 {
            if model.noteDrafts.isEmpty { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        for url in [photo, video] {
            let saved = try NotesStore.read(url)
            precondition(saved.notes.rating == 4 && saved.notes.keywords == ["Channel"])
            let after = try Data(contentsOf: url)
            precondition(after == bytes)
        }
        print("PASS: rating shortcuts support batch undo, ignore empty selections, autosave sidecars and preserve original media")
    }
}
