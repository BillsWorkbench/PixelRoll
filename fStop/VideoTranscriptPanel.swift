import SwiftUI

struct VideoTranscriptPanel: View {
    @ObservedObject var library: LibraryModel
    let photo: PhotoFile
    let root: URL
    let seek: (Double) -> Void
    @State private var matchesOnly = true
    @State private var editing: TranscriptCue?
    @State private var fingerprint: PhotoFingerprint?
    private var notes: PhotoNotes { library.draft(for: photo.id) }
    private var transcript: VideoTranscript? { notes.transcript }
    private var query: String { library.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func matches(_ cue: TranscriptCue) -> Bool {
        let context = ([PhotoSearchPaths(root: root).relative(photo.url), notes.caption, cue.text] + notes.keywords).joined(separator: "\n")
        return query.split(whereSeparator: { $0.isWhitespace }).allSatisfy { context.localizedCaseInsensitiveContains($0) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Transcript").font(.headline)
                Spacer()
                if !query.isEmpty { Toggle("Search matches only", isOn: $matchesOnly).toggleStyle(.checkbox) }
                if transcript?.cues.isEmpty == false {
                    Button("Keywords…") { library.prepareKeywordReview([photo]) }
                }
                Button("Transcribe…") { library.prepareTranscription([photo]) }
            }
            if let job = notes.transcriptionJob {
                if library.isTranscribing && library.transcriptionCurrent == photo.id {
                    ProgressView(value: library.transcriptionProgress)
                    Text(library.transcriptionMessage).font(.caption).foregroundStyle(.secondary)
                } else if job.status == .failed || job.status == .cancelled || job.status == .skipped || job.status.isActive {
                    Text(job.status.isActive ? "Previous transcription was interrupted. Transcribe again to retry." : job.message)
                        .font(.caption).foregroundStyle(job.status == .failed ? .red : .secondary)
                }
            }
            if let transcript {
                if let fingerprint, fingerprint != transcript.source {
                    Text("This video changed since its transcript was generated. Transcribe again to update the captions.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let error = transcript.subtitleError {
                    HStack {
                        Text(error).font(.caption).foregroundStyle(.red)
                        Button("Retry SRT") { library.retryTranscriptExport(for: photo.id) }
                    }
                } else {
                    HStack {
                        Text(transcript.cues.isEmpty ? "No speech detected" : "Captions: " + SubRip.url(for: photo.url).lastPathComponent)
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if !transcript.cues.isEmpty {
                            Button("Export SRT") { library.retryTranscriptExport(for: photo.id) }
                                .help("Save updated captions beside the video; externally edited files are kept")
                        }
                    }
                }
                let cues = transcript.cues.filter { !matchesOnly || query.isEmpty || matches($0) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if cues.isEmpty && !query.isEmpty { Text("No transcript lines match this search.").foregroundStyle(.secondary) }
                        ForEach(cues) { cue in
                            HStack(alignment: .top, spacing: 10) {
                                Button(VideoTimelineNote.timestamp(cue.start)) { seek(cue.start) }.monospacedDigit()
                                    .help("Play from this spoken passage")
                                Text(cue.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                Button("Correct Transcript", systemImage: "pencil") { editing = cue }
                                    .labelStyle(.iconOnly).disabled(library.isTranscribing)
                            }.padding(8).background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }.font(.callout)
                }.frame(minHeight: 60, idealHeight: 145, maxHeight: 200)
            } else {
                Text("Transcribe this video to read and search its spoken words. Select any timestamp to return to that passage.")
                    .font(.callout).foregroundStyle(.secondary).padding(.vertical, 12)
            }
        }.padding(10)
        .task(id: photo) { fingerprint = PhotoFingerprint.read(photo.url) }
        .sheet(item: $editing) { cue in
            TranscriptCorrectionEditor(cue: cue) { text in library.editTranscriptCue(for: photo.id, cue: cue.id, text: text) }
        }
    }
}

private struct TranscriptCorrectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    let cue: TranscriptCue
    let save: (String) -> Void
    @State private var text: String
    init(cue: TranscriptCue, save: @escaping (String) -> Void) {
        self.cue = cue; self.save = save; _text = State(initialValue: cue.text)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Correct transcript at \(VideoTimelineNote.timestamp(cue.start))").font(.headline)
            TextEditor(text: $text).frame(height: 130).accessibilityLabel("Transcript correction")
            Text("Saving updates the .fstop transcript and its managed SRT captions.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                Spacer()
                Button("Save Correction") { save(text); dismiss() }.keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > 10_000)
            }
        }.padding(20).frame(width: 460)
    }
}
