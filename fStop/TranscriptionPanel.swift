import SwiftUI

struct TranscriptionPanel: View {
    @ObservedObject var library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var useCurrentView = false
    @State private var language = "en_US"
    @State private var vocabulary = "MN82, ESC"
    @State private var replaceCompleted = false
    @State private var languages: [(id: String, title: String)] = []

    private var targets: [PhotoFile] { useCurrentView ? library.photos.filter(\.isVideo) : library.transcriptionTargets }
    private var rows: [PhotoFile] { library.isTranscribing ? library.transcriptionBatch : targets }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Video Transcription").font(.title2.bold())
            Text("Create searchable transcripts on this Mac and matching .srt captions beside your videos for Camtasia or YouTube.")
                .foregroundStyle(.secondary)
            if !library.isTranscribing {
                Picker("Videos", selection: $useCurrentView) {
                    Text("Selected videos (\(library.transcriptionTargets.count))").tag(false)
                    Text("Current view (\(library.photos.filter(\.isVideo).count))").tag(true)
                }.pickerStyle(.segmented)
                Picker("Language", selection: $language) {
                    if languages.isEmpty { Text("English (United States)").tag("en_US") }
                    ForEach(languages, id: \.id) { item in Text(item.title).tag(item.id) }
                }
                TextField("Optional vocabulary, separated by commas", text: $vocabulary).textFieldStyle(.roundedBorder)
                Toggle("Re-transcribe completed videos", isOn: $replaceCompleted)
                if replaceCompleted {
                    Text("This replaces existing transcript corrections. Manual notes, ratings, and keywords are kept.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("First use may download Apple's speech assets. Existing unrelated or externally edited SRT files are kept.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if library.isTranscribing {
                Text(library.transcriptionCurrent?.lastPathComponent ?? "Preparing batch…").font(.headline)
                ProgressView(value: library.transcriptionProgress)
                Text("\(Int(library.transcriptionProgress * 100))% · \(library.transcriptionMessage)").font(.callout)
            } else if !library.transcriptionMessage.isEmpty {
                Text(library.transcriptionMessage).font(.callout)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(rows) { file in
                        let job = library.draft(for: file.id).transcriptionJob
                        let subtitleError = library.draft(for: file.id).transcript?.subtitleError
                        VStack(alignment: .leading, spacing: 3) {
                            Text(file.url.lastPathComponent).font(.callout.bold())
                            if let job {
                                Text(!library.isTranscribing && job.status.isActive ? "Interrupted — start again to retry" : job.status.title + " · " + job.message)
                                    .font(.caption).foregroundStyle(job.status == .failed ? .red : .secondary)
                            }
                            if let subtitleError { Text(subtitleError).font(.caption).foregroundStyle(.red) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }.frame(minHeight: 100, maxHeight: 240)
            HStack {
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if library.isTranscribing {
                    Button("Cancel Batch", role: .destructive, action: library.cancelTranscriptions)
                } else {
                    Button("Transcribe \(targets.count) \(targets.count == 1 ? "Video" : "Videos")") {
                        library.beginTranscriptions(targets, language: language,
                            vocabulary: KeywordEditing.normalized(vocabulary.split(separator: ",").map(String.init)), replaceCompleted: replaceCompleted)
                    }.keyboardShortcut(.defaultAction)
                    .disabled(targets.isEmpty || library.libraryUnavailable || library.isScanning)
                }
            }
            if library.isTranscribing {
                Text("Processing continues if you close this panel. Cancel the batch before switching libraries.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(20).frame(width: 580)
        .task { languages = await LocalTranscriptionEngine.supportedLanguages() }
    }
}
