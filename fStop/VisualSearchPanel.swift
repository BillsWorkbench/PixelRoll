import SwiftUI
import AVFoundation

struct VisualSearchPanel: View {
    @ObservedObject var library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var rebuild = false
    private var files: [PhotoFile] { library.visualUseCurrentView ? library.photos.filter(\.isVideo) : library.visualTargets }
    private var indexed: Int { files.filter { library.hasCurrentVisualIndex($0) }.count }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Visual Video Search").font(.title2.bold())
            Text("Describe what you can see, such as ‘a radio controlled truck’ or ‘hands working on electronics’. Search runs on this Mac, including footage without speech.").foregroundStyle(.secondary)
            if !library.visualModelsReady {
                Text("One-time download: approximately 270 MB. Your videos stay on this Mac.").font(.callout)
                Button("Download Search Models", action: library.installVisualModels).disabled(library.visualBusy)
            } else {
                Picker("Videos", selection: $library.visualUseCurrentView) {
                    Text("Current view (\(library.photos.filter(\.isVideo).count))").tag(true)
                    Text("\(library.visualTargetScopeName) (\(library.visualTargets.count))").tag(false)
                }.pickerStyle(.segmented).disabled(library.visualBusy)
                HStack {
                    Text("\(indexed) of \(files.count) videos indexed").font(.callout)
                    Spacer()
                    Toggle("Reindex existing", isOn: $rebuild).toggleStyle(.checkbox)
                    Button("Index Videos") { library.indexVisualVideos(files, rebuild: rebuild) }.disabled(files.isEmpty || library.visualBusy)
                }
                Text("Samples about every 20 seconds, up to 180 frames per video. Brief moments may be missed.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    TextField("Describe the picture you want to find", text: $library.visualQuery).textFieldStyle(.roundedBorder)
                        .onSubmit { search() }
                    Button("Search", action: search).disabled(library.visualQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || library.visualBusy || indexed == 0)
                }
            }
            if library.visualBusy {
                HStack { ProgressView(value: library.visualProgress).frame(maxWidth: .infinity); Button("Cancel", action: library.cancelVisualWork) }
            }
            Text(library.visualMessage).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), alignment: .top)], alignment: .leading, spacing: 14) {
                    ForEach(library.visualHits) { hit in
                        Button { library.openVisualHit(hit) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                VisualHitThumbnail(hit: hit, root: library.root)
                                Text(hit.photo.url.lastPathComponent).font(.callout).lineLimit(2).multilineTextAlignment(.leading)
                                Text(VideoTimelineNote.timestamp(hit.seconds)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(8).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain).help("Open video at this frame")
                    }
                }
            }.frame(minHeight: 240, maxHeight: 440)
            HStack {
                Text("Visual indexes are saved in .fstop. Click a result to open that moment.").font(.caption).foregroundStyle(.secondary)
                Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width: 780)
        .onChange(of: library.visualUseCurrentView) { _, _ in library.clearVisualResults() }
    }
    private func search() { if !library.visualBusy { library.searchVisualVideos(library.visualQuery, files: files) } }
}

private struct VisualHitThumbnail: View {
    let hit: VisualSearchHit
    let root: URL?
    @State private var image: CGImage?
    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.08))
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            else { Image(systemName: "video").foregroundStyle(.secondary) }
        }.frame(height: 125).clipped()
        .task(id: hit.id) {
            guard let root else { return }
            let scoped = root.startAccessingSecurityScopedResource(); defer { if scoped { root.stopAccessingSecurityScopedResource() } }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: hit.photo.url)); generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 420, height: 240)
            defer { generator.cancelAllCGImageGeneration() }
            image = try? await generator.image(at: CMTime(seconds: hit.seconds, preferredTimescale: 600)).image
        }
    }
}
