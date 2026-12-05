import SwiftUI
import AVKit

struct VideoPreview: View {
    @ObservedObject var library: LibraryModel
    let photo: PhotoFile
    let root: URL
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var duration = 0.0
    @State private var position = 0.0
    @State private var scrubbing = false
    @State private var resumeAfterScrubbing = false
    @State private var editingNote: VideoTimelineNote?
    @State private var showingDetails = false
    @State private var onlyMatches = false
    @State private var frames: [VideoFilmstripFrame] = []
    @State private var loadingFrames = false
    @State private var videoMetadata: PhotoMetadata?
    @State private var catalogPane = 0

    private var notes: PhotoNotes { library.draft(for: photo.id) }
    private var query: String { library.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var timeline: [VideoTimelineNote] { notes.timelineNotes.sorted { $0.seconds < $1.seconds } }
    private var canEdit: Bool { library.noteErrors[photo.id] == nil && !library.libraryUnavailable && !library.isManagingKeywords }

    private func matches(_ note: VideoTimelineNote) -> Bool {
        let context = ([PhotoSearchPaths(root: root).relative(photo.url), notes.caption, notes.videoRole == .unassigned ? "" : notes.videoRole.title] + notes.keywords + [note.searchText]).joined(separator: "\n")
        return query.split(whereSeparator: { $0.isWhitespace }).allSatisfy { context.localizedCaseInsensitiveContains($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                if failed {
                    ContentUnavailableView("Video Unavailable", systemImage: "film",
                        description: Text("macOS couldn’t play this file. You can still review and search its catalog notes."))
                        .foregroundStyle(.white)
                } else if let player {
                    VideoPlayer(player: player)
                        .contextMenu {
                            Button("Reveal in Finder", systemImage: "folder") { library.revealInFinder(photo.url) }
                                .disabled(library.libraryUnavailable)
                            Button("Transcribe Video…", systemImage: "text.bubble") { library.prepareTranscription([photo]) }
                            Divider()
                            ExternalEditorMenu(library: library, file: photo.url)
                        }
                } else {
                    ProgressView("Loading video…").tint(.white).foregroundStyle(.white)
                }
            }
            .frame(minHeight: 150, maxHeight: .infinity)
            transport
            Divider()
            Picker("Video catalog", selection: $catalogPane) {
                Text("Timeline Notes").tag(0)
                Text("Transcript").tag(1)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360).padding(.top, 8)
            if catalogPane == 0 { timelinePanel }
            else {
                VideoTranscriptPanel(library: library, photo: photo, root: root) { seconds in
                    player?.pause(); position = min(seconds, duration); seek(position)
                }
            }
        }
        .background(Color("WorkspaceBackground"))
        .popover(isPresented: $showingDetails) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(photo.url.lastPathComponent).font(.headline)
                    if let videoMetadata { VideoMetadataSummary(metadata: videoMetadata) }
                    PhotoNotesEditor(library: library, photo: photo)
                }.padding()
            }.frame(width: 380, height: 560)
        }
        .sheet(item: $editingNote) { note in
            VideoTimelineNoteEditor(note: note) { updated in
                var updatedNotes = library.draft(for: photo.id)
                if let index = updatedNotes.timelineNotes.firstIndex(where: { $0.id == updated.id }) {
                    updatedNotes.timelineNotes[index] = updated
                } else {
                    updatedNotes.timelineNotes.append(updated)
                }
                library.editNotes(updatedNotes, for: photo.id)
            }
        }
        .onChange(of: library.requestedVideoSeek) { _, _ in applyRequestedSeek() }
        .onAppear { if notes.transcript != nil && !query.isEmpty { catalogPane = 1 } }
        .onChange(of: notes.transcript?.generatedAt) { _, value in if value != nil { catalogPane = 1 } }
        .task(id: photo) { await loadVideo() }
        .task(id: photo) {
            frames = []; loadingFrames = true; videoMetadata = nil
            videoMetadata = await MetadataService.shared.read(photo.url, root: root)
            guard !Task.isCancelled else { return }
            let images = await VideoFilmstripService.shared.frames(for: photo.url, root: root)
            guard !Task.isCancelled else { return }
            frames = images; loadingFrames = false
        }
    }

    private var transport: some View {
        VStack(spacing: 8) {
            if loadingFrames {
                HStack { ProgressView().controlSize(.mini); Text("Preparing visual timeline…").foregroundStyle(.secondary); Spacer() }.font(.caption)
            } else if !frames.isEmpty {
                visualTimeline
            }
            HStack(spacing: 10) {
                Text(VideoTimelineNote.timestamp(position)).monospacedDigit().frame(minWidth: 55, alignment: .trailing)
                Slider(value: Binding(get: { position }, set: { value in
                    position = value
                    seek(value)
                }), in: 0...max(duration, 0.01)) { editing in
                    if editing { beginScrubbing() }
                    else { endScrubbing() }
                }
                .disabled(player == nil || duration <= 0)
                .accessibilityLabel("Scrub video timeline")
                Text(VideoTimelineNote.timestamp(duration)).monospacedDigit().frame(minWidth: 55, alignment: .leading)
            }
            if let videoMetadata {
                let summary = ["file.dimensions", "video.frameRate", "video.codec"].compactMap { key in
                    videoMetadata.allFields.first { $0.id == key }?.value
                }.joined(separator: " · ")
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    .help(summary)
            }
            HStack {
                Text(notes.videoRole == .unassigned ? "Video" : notes.videoRole.title).foregroundStyle(.secondary)
                Spacer()
                Button("Video Details", systemImage: "info.circle") { showingDetails = true }
                Button("Add Note at \(VideoTimelineNote.timestamp(position))", systemImage: "plus.bubble") {
                    player?.pause()
                    editingNote = VideoTimelineNote(seconds: max(0, position), text: "")
                }
                .disabled(player == nil || duration <= 0 || failed || !canEdit)
            }
        }
        .font(.callout).padding(10)
    }

    private var visualTimeline: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            ZStack(alignment: .leading) {
                HStack(spacing: 2) {
                    ForEach(frames) { frame in
                        Image(decorative: frame.image, scale: 1)
                            .resizable().scaledToFit()
                            .frame(width: max(1, (width - Double(frames.count - 1) * 2) / Double(frames.count)), height: 48)
                            .background(.black)
                    }
                }
                Rectangle().fill(Color.accentColor).frame(width: 2, height: 48)
                    .offset(x: duration > 0 ? min(width - 2, max(0, position / duration * width)) : 0)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                if !scrubbing { beginScrubbing() }
                position = min(1, max(0, value.location.x / width)) * duration
                seek(position)
            }.onEnded { _ in endScrubbing() })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Visual video timeline")
            .accessibilityValue(VideoTimelineNote.timestamp(position))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: position = min(duration, position + 5)
                case .decrement: position = max(0, position - 5)
                @unknown default: break
                }
                seek(position)
            }
            .help("Click or drag across the preview frames to scrub through this video")
            .disabled(player == nil || duration <= 0 || failed)
        }.frame(height: 48)
    }

    private func beginScrubbing() {
        resumeAfterScrubbing = (player?.rate ?? 0) > 0
        scrubbing = true
        player?.pause()
    }
    private func endScrubbing() {
        seek(position)
        scrubbing = false
        if resumeAfterScrubbing { player?.play() }
        resumeAfterScrubbing = false
    }

    private var timelinePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Timeline Notes").font(.headline)
                Text("\(timeline.count)").foregroundStyle(.secondary)
                Spacer()
                if !query.isEmpty {
                    Toggle("Search matches only", isOn: $onlyMatches).toggleStyle(.checkbox)
                }
            }
            if let error = library.noteErrors[photo.id] ?? library.noteSaveErrors[photo.id] {
                HStack {
                    Text(error).foregroundStyle(.red)
                    if library.noteErrors[photo.id] == nil {
                        Button("Retry Saving") { library.retryAutomaticSave(for: photo.id) }
                    }
                }.font(.caption)
            } else if library.noteDrafts[photo.id] != nil {
                Text("Saving catalog changes…").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if timeline.isEmpty {
                        Text("Scrub to a moment, then add a note or keywords. Select a timestamp to return to that moment.")
                            .foregroundStyle(.secondary).padding(.vertical, 8)
                    } else if onlyMatches && !query.isEmpty && !timeline.contains(where: matches) {
                        Text("No timeline notes match this search. The video may match its filename or clip details.")
                            .foregroundStyle(.secondary).padding(.vertical, 8)
                    }
                    ForEach(timeline.filter { !onlyMatches || query.isEmpty || matches($0) }) { note in
                        HStack(alignment: .top, spacing: 12) {
                            Button(VideoTimelineNote.timestamp(note.seconds)) { jump(to: note) }
                                .monospacedDigit().disabled(player == nil || failed)
                                .help("Jump to this moment")
                            VStack(alignment: .leading, spacing: 3) {
                                if !note.text.isEmpty { Text(note.text).textSelection(.enabled) }
                                if !note.keywords.isEmpty {
                                    Text(note.keywords.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                }
                                if !query.isEmpty && matches(note) {
                                    Label("Search match", systemImage: "magnifyingglass").font(.caption2).foregroundStyle(.tint)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Button("Edit", systemImage: "pencil") { player?.pause(); editingNote = note }
                                .labelStyle(.iconOnly).disabled(!canEdit)
                            Button("Delete", systemImage: "trash") {
                                var updated = notes
                                updated.timelineNotes.removeAll { $0.id == note.id }
                                library.editNotes(updated, for: photo.id)
                            }.labelStyle(.iconOnly).disabled(!canEdit)
                        }
                        .padding(8).background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
                    }
                }.font(.callout)
            }
            .frame(minHeight: 70, idealHeight: 145, maxHeight: 200)
        }.padding(10)
    }

    private func applyRequestedSeek() {
        guard player != nil, let request = library.requestedVideoSeek, request.video == photo.id else { return }
        player?.pause()
        position = min(duration, max(0, request.seconds))
        seek(position)
        library.requestedVideoSeek = nil
    }

    private func seek(_ seconds: Double) {
        guard seconds.isFinite, duration > 0 else { return }
        player?.seek(to: CMTime(seconds: min(max(0, seconds), duration), preferredTimescale: 600),
                     toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func jump(to note: VideoTimelineNote) {
        player?.pause()
        position = min(note.seconds, duration)
        seek(position)
    }

    @MainActor private func loadVideo() async {
        failed = false
        duration = 0
        position = 0
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: photo.url)
        guard (try? await asset.load(.isPlayable)) == true,
              let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty,
              let length = try? await asset.load(.duration), length.seconds.isFinite, length.seconds > 0 else {
            if !Task.isCancelled { failed = true }
            return
        }
        guard !Task.isCancelled else { return }
        duration = length.seconds
        let item = AVPlayerItem(asset: asset)
        let playback = AVPlayer(playerItem: item)
        player = playback
        applyRequestedSeek()
        let observation = item.observe(\.status, options: [.initial, .new]) { item, _ in
            if item.status == .failed {
                Task { @MainActor in
                    if player?.currentItem === item { failed = true }
                }
            }
        }
        let timeObserver = playback.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { time in
            Task { @MainActor in
                guard player === playback, !scrubbing, time.seconds.isFinite else { return }
                position = max(0, min(time.seconds, duration))
            }
        }
        defer {
            observation.invalidate()
            playback.removeTimeObserver(timeObserver)
            playback.pause()
            if player === playback { player = nil }
        }
        // Keep the library bookmark open while the player can still request data.
        do { try await Task.sleep(for: .seconds(Int32.max)) } catch {}
    }
}

private struct VideoTimelineNoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var note: VideoTimelineNote
    @State private var keywordText: String
    let save: (VideoTimelineNote) -> Void

    init(note: VideoTimelineNote, save: @escaping (VideoTimelineNote) -> Void) {
        _note = State(initialValue: note)
        _keywordText = State(initialValue: note.keywords.joined(separator: ", "))
        self.save = save
    }

    private var updated: VideoTimelineNote {
        var value = note
        value.text = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
        value.keywords = KeywordEditing.normalized(keywordText.split(separator: ",").map(String.init))
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Note at \(VideoTimelineNote.timestamp(note.seconds))").font(.headline)
            TextEditor(text: $note.text).font(.body).frame(height: 130)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                .accessibilityLabel("Timeline note")
            TextField("Keywords, separated by commas", text: $keywordText).textFieldStyle(.roundedBorder)
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                Spacer()
                Button("Save Note") { save(updated); dismiss() }
                    .keyboardShortcut(.defaultAction).disabled(!updated.valid)
            }
        }.padding(20).frame(width: 440)
    }
}
