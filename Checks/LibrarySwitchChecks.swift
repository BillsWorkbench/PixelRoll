import Foundation

@MainActor enum LibrarySwitchChecks {
    static func run(base: URL) async throws {
        let fm = FileManager.default
        let first = base.appendingPathComponent("Photo Library")
        let second = base.appendingPathComponent("Channel Videos")
        try fm.createDirectory(at: first, withIntermediateDirectories: true)
        try fm.createDirectory(at: second, withIntermediateDirectories: true)
        let photo = first.appendingPathComponent("First.jpg")
        let video = second.appendingPathComponent("Footage.mp4")
        let original = Data("fixture".utf8)
        try original.write(to: photo)
        try original.write(to: video)
        let suite = "fStop.library-switch-check.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults)
        func ready(_ model: LibraryModel) async throws {
            for _ in 0..<800 {
                if !model.isScanning && !model.isSearching && !model.isRestoringWorkspace { return }
                try await Task.sleep(for: .milliseconds(25))
            }
            preconditionFailure("Library switch did not settle")
        }
        model.open(first)
        try await ready(model)
        model.workspace.showingInformation = false
        model.includesSubfolders = false
        model.searchQuery = "First"
        try await ready(model)
        let photoID = model.photos[0].id
        model.selection.id = photoID
        model.open(second)
        try await ready(model)
        precondition(model.photos.count == 1 && model.photos[0].isVideo)
        precondition(model.searchQuery.isEmpty && model.notesFilter.videoRole == nil && model.includesSubfolders)
        model.workspace.showingPreview = true
        model.notesFilter.videoRole = .unassigned
        let videoID = model.photos[0].id
        model.selection.id = videoID
        let a = model.recentLibraries.first { $0.name == "Photo Library" }!
        model.switchLibrary(a)
        try await ready(model)
        precondition(model.root?.lastPathComponent == "Photo Library" && model.searchQuery == "First")
        precondition(!model.includesSubfolders && !model.workspace.showingInformation)
        precondition(model.selection.id?.lastPathComponent == "First.jpg")
        let b = model.recentLibraries.first { $0.name == "Channel Videos" }!
        model.switchLibrary(b)
        try await ready(model)
        precondition(model.workspace.showingPreview && model.notesFilter.videoRole == .unassigned)
        precondition(model.recentLibraries.count == 2 && model.recentLibraries[0].name == "Channel Videos")
        print("PASS: recent library switching restores independent searches, filters, panels, folder scope and selections without mixing photo/video libraries")

        // Switch before the debounce timer can write: journal must retain the new note.
        var pending = model.draft(for: videoID)
        pending.timelineNotes = [VideoTimelineNote(seconds: 20.5, text: "Keep this moment", keywords: ["Opening"])]
        model.editNotes(pending, for: videoID)
        model.switchLibrary(a)
        try await ready(model)
        precondition(model.currentPendingIDs.isEmpty && model.savedNotes.keys.allSatisfy { SessionPaths.relative($0, to: first) != nil })
        let restarted = LibraryModel(defaults: defaults)
        restarted.restoreSession()
        try await ready(restarted)
        precondition(restarted.root?.lastPathComponent == "Photo Library" && restarted.recentLibraries.count == 2)
        let rememberedVideos = restarted.recentLibraries.first { $0.name == "Channel Videos" }!
        restarted.switchLibrary(rememberedVideos)
        // Leave again before its first scan restores pending drafts.
        restarted.switchLibrary(restarted.recentLibraries.first { $0.name == "Photo Library" }!)
        try await ready(restarted)
        restarted.switchLibrary(rememberedVideos)
        try await ready(restarted)
        let reopenedID = restarted.photos[0].id
        precondition(restarted.draft(for: reopenedID).timelineNotes == pending.timelineNotes)
        for _ in 0..<800 {
            if restarted.noteDrafts[reopenedID] == nil { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let persisted = try NotesStore.read(video)
        precondition(persisted.notes.timelineNotes == pending.timelineNotes)
        let photoAfter = try Data(contentsOf: photo), videoAfter = try Data(contentsOf: video)
        precondition(photoAfter == original && videoAfter == original)
        print("PASS: pending timeline notes survive switching and relaunch, resume saving only in their own library, and originals remain unchanged")

        restarted.switchLibrary(restarted.recentLibraries.first { $0.name == "Photo Library" }!)
        try await ready(restarted)
        let renamed = base.appendingPathComponent("Temporarily Disconnected")
        try fm.moveItem(at: second, to: renamed)
        defer { try? fm.moveItem(at: renamed, to: second) }
        // An unavailable entry must never leak the currently displayed library's content.
        var offline = rememberedVideos
        offline.session = LibrarySession(bookmark: Data(), folder: "", photo: nil, includesSubfolders: true, searchQuery: "")
        offline.session.libraryPath = second.path
        restarted.switchLibrary(offline)
        precondition(restarted.libraryUnavailable && restarted.photos.isEmpty && restarted.root?.lastPathComponent == "Channel Videos")
        restarted.switchLibrary(restarted.recentLibraries.first { $0.name == "Photo Library" }!)
        try await ready(restarted)
        precondition(!restarted.libraryUnavailable && restarted.photos.count == 1)
        print("PASS: unavailable recent libraries show their own recovery state and allow switching back to an available library")
    }
}
