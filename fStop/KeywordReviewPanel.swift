import SwiftUI

struct KeywordReviewPanel: View {
    @ObservedObject var library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var useView = false
    @State private var showReviewed = false
    private var files: [PhotoFile] { useView ? library.photos.filter { $0.isVideo && library.draft(for: $0.id).transcript?.cues.isEmpty == false } : library.keywordReviewTargets }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Suggested Keywords").font(.title2.bold())
            Text("Review phrases found in your transcripts. Edit a suggestion if needed, then approve it to add it to the video's keywords.")
                .foregroundStyle(.secondary)
            Picker("Videos", selection: $useView) {
                Text("Selected (\(library.keywordReviewTargets.count))").tag(false)
                Text("Transcribed videos in view").tag(true)
            }.pickerStyle(.segmented)
            HStack {
                Button("Generate Suggestions") { library.generateKeywordSuggestions(files) }
                    .disabled(files.isEmpty || library.isGeneratingKeywords || library.isTranscribing)
                if library.isGeneratingKeywords {
                    ProgressView().controlSize(.small)
                    Button("Cancel", action: library.cancelKeywordSuggestions)
                }
                Spacer()
                Toggle("Show reviewed", isOn: $showReviewed).toggleStyle(.checkbox)
            }
            if !library.keywordSuggestionMessage.isEmpty {
                Text(library.keywordSuggestionMessage).font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if files.isEmpty { Text("Transcribe a video first to generate keyword suggestions.").foregroundStyle(.secondary) }
                    ForEach(files) { file in
                        let notes = library.draft(for: file.id)
                        VStack(alignment: .leading, spacing: 10) {
                            Text(file.url.lastPathComponent).font(.headline)
                            if let set = notes.keywordSuggestions {
                                if set.transcriptDigest != notes.transcript?.desiredSubtitleDigest {
                                    Text("Transcript changed. Generate fresh suggestions before approving.").font(.caption).foregroundStyle(.orange)
                                }
                                let suggestions = set.suggestions.filter { showReviewed || $0.status == .pending }
                                if suggestions.isEmpty { Text("No pending suggestions.").font(.callout).foregroundStyle(.secondary) }
                                ForEach(suggestions) { suggestion in
                                    KeywordSuggestionRow(suggestion: suggestion, approve: { value in
                                        library.reviewKeywordSuggestion(for: file.id, id: suggestion.id, keyword: value, approve: true)
                                    }, dismiss: {
                                        library.reviewKeywordSuggestion(for: file.id, id: suggestion.id, keyword: nil, approve: false)
                                    }, seek: { seconds in library.showSuggestedKeywordEvidence(file: file, seconds: seconds) })
                                }
                            } else {
                                Text("Choose Generate Suggestions to review phrases from this transcript.").font(.callout).foregroundStyle(.secondary)
                            }
                        }.padding(12).background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }.frame(minHeight: 250, maxHeight: 450)
            HStack {
                Text("Review decisions and evidence are saved in .fstop. Captions stay unchanged.").font(.caption).foregroundStyle(.secondary)
                Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width: 740)
    }
}

private struct KeywordSuggestionRow: View {
    let suggestion: KeywordSuggestion
    let approve: (String) -> Void
    let dismiss: () -> Void
    let seek: (Double) -> Void
    @State private var keyword: String
    init(suggestion: KeywordSuggestion, approve: @escaping (String) -> Void, dismiss: @escaping () -> Void, seek: @escaping (Double) -> Void) {
        self.suggestion = suggestion; self.approve = approve; self.dismiss = dismiss; self.seek = seek
        _keyword = State(initialValue: suggestion.approvedKeyword ?? suggestion.phrase)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if suggestion.status == .pending {
                    TextField("Keyword", text: $keyword).textFieldStyle(.roundedBorder)
                    Button("Approve") { approve(keyword) }
                    Button("Dismiss", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                } else {
                    Text(suggestion.approvedKeyword ?? suggestion.phrase).font(.callout.bold())
                    Spacer()
                    Text(suggestion.status == .approved ? "Approved" : "Dismissed").font(.caption).foregroundStyle(.secondary)
                }
                Text("\(suggestion.occurrences) mentions").font(.caption).foregroundStyle(.secondary)
            }
            if let evidence = suggestion.evidence.first {
                HStack(alignment: .top) {
                    Button(VideoTimelineNote.timestamp(evidence.start)) { seek(evidence.start) }.monospacedDigit()
                    Text(evidence.text).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
        }.padding(8).background(.background, in: RoundedRectangle(cornerRadius: 6))
    }
}
