import AppKit
import SwiftUI
import AVKit

@main struct VideoPreviewSmoke {
    @MainActor static func main() {
        NetworkScanHelper.runIfRequested()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let args = CommandLine.arguments
                guard args.count == 4 else { fatalError("Expected library, video, and output paths") }
                let root = URL(fileURLWithPath: args[1], isDirectory: true)
                let url = URL(fileURLWithPath: args[2])
                let output = URL(fileURLWithPath: args[3], isDirectory: true)
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                let suite = "fStop.video-preview-smoke.\(UUID().uuidString)"
                let defaults = UserDefaults(suiteName: suite)!
                defer { defaults.removePersistentDomain(forName: suite) }
                let model = LibraryModel(defaults: defaults)
                model.open(root)
                for _ in 0..<800 { if !model.isScanning { break }; try await Task.sleep(for: .milliseconds(25)) }
                let photo = model.photos.first { $0.url.path == url.path }!
                model.selectFolder(url.deletingLastPathComponent())
                model.notesFilter.format = .video
                precondition(model.saveCurrentSearch(named: "Episode videos"))
                model.searchQuery = "Electronics"
                precondition(model.saveCurrentSearch(named: "Electronics footage"))
                model.selection.id = photo.id
                let metadata = await MetadataService.shared.read(url, root: root)
                let content = HStack(spacing: 0) {
                    VideoPreview(library: model, photo: photo, root: root)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Video Information").font(.headline)
                            VideoMetadataSummary(metadata: metadata)
                        }.padding()
                    }.frame(width: 285)
                }.environment(\.colorScheme, .light)
                let host = NSHostingView(rootView: content)
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.title = "fStop video experiment"
                window.contentView = host
                window.orderFront(nil)
                func playerView(_ view: NSView) -> AVPlayerView? {
                    if let player = view as? AVPlayerView { return player }
                    return view.subviews.lazy.compactMap { playerView($0) }.first
                }
                var player: AVPlayer?
                for _ in 0..<200 {
                    host.layoutSubtreeIfNeeded()
                    player = playerView(host)?.player
                    if player?.currentItem?.status == .readyToPlay { break }
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard let player, player.currentItem?.status == .readyToPlay else { fatalError("Video preview failed to become ready") }
                player.isMuted = true
                player.play()
                try await Task.sleep(for: .milliseconds(300))
                player.pause()
                let duration = try await player.currentItem!.asset.load(.duration).seconds
                let target = duration / 3
                let succeeded = await player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                precondition(succeeded && abs(player.currentTime().seconds - target) < 1)
                let requested = duration * 0.55
                model.requestedVideoSeek = VideoSeekRequest(video: photo.id, seconds: requested)
                for _ in 0..<100 {
                    if model.requestedVideoSeek == nil && abs(player.currentTime().seconds - requested) < 1 { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
                precondition(model.requestedVideoSeek == nil && abs(player.currentTime().seconds - requested) < 1, "Catalog result did not seek the actual video player")
                try await Task.sleep(for: .seconds(4))
                host.layoutSubtreeIfNeeded()
                if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("video-preview.png"))
                }
                window.contentView = nil
                let searches = NSHostingView(rootView: SavedSearchPanel(library: model))
                window.setContentSize(NSSize(width: 600, height: 520))
                window.contentView = searches
                searches.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(500))
                if let bitmap = searches.bitmapImageRepForCachingDisplay(in: searches.bounds) {
                    searches.cacheDisplay(in: searches.bounds, to: bitmap)
                    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("saved-searches.png"))
                }
                window.contentView = nil
                model.prepareTranscription([photo])
                let transcription = NSHostingView(rootView: TranscriptionPanel(library: model))
                window.setContentSize(NSSize(width: 640, height: 650))
                window.contentView = transcription
                transcription.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .seconds(1))
                if let bitmap = transcription.bitmapImageRepForCachingDisplay(in: transcription.bounds) {
                    transcription.cacheDisplay(in: transcription.bounds, to: bitmap)
                    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("transcription-panel.png"))
                }
                window.contentView = nil; window.close()
                print("PASS: actual VideoPreview rendered with current-library footage, played, sought and opened a requested catalog timestamp; saved-search and metadata panels rendered")
                app.terminate(nil)
            } catch { fatalError("Video preview smoke failed: \(error)") }
        }
        app.run()
    }
}
