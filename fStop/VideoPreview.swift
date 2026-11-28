import SwiftUI
import AVKit

struct VideoPreview: View {
    let photo: PhotoFile
    let root: URL
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if failed {
                ContentUnavailableView("Video Unavailable", systemImage: "film",
                    description: Text("macOS couldn’t play this file. Check the file or use a supported video codec."))
                    .foregroundStyle(.white)
            } else if let player {
                VideoPlayer(player: player)
            } else {
                ProgressView("Loading video…").tint(.white).foregroundStyle(.white)
            }
        }
        .task(id: photo) {
            failed = false
            let scoped = root.startAccessingSecurityScopedResource()
            defer {
                if scoped { root.stopAccessingSecurityScopedResource() }
            }
            let asset = AVURLAsset(url: photo.url)
            guard (try? await asset.load(.isPlayable)) == true,
                  let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty else {
                if !Task.isCancelled { failed = true }
                return
            }
            guard !Task.isCancelled else { return }
            let item = AVPlayerItem(asset: asset)
            let playback = AVPlayer(playerItem: item)
            player = playback
            let observation = item.observe(\.status, options: [.initial, .new]) { item, _ in
                if item.status == .failed {
                    Task { @MainActor in
                        if player?.currentItem === item { failed = true }
                    }
                }
            }
            defer {
                observation.invalidate()
                playback.pause()
                if player === playback { player = nil }
            }
            // Keep the library bookmark open while the player can still request data.
            do { try await Task.sleep(for: .seconds(Int32.max)) } catch {}
        }
    }
}
