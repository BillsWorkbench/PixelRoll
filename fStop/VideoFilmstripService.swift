import Foundation
import AVFoundation
import CoreGraphics

nonisolated struct VideoFilmstripFrame: Identifiable, Sendable {
    let id: Int
    let seconds: Double
    let image: CGImage
}

actor VideoFilmstripService {
    static let shared = VideoFilmstripService()
    private struct Entry {
        let fingerprint: PhotoFingerprint
        let frames: [VideoFilmstripFrame]
    }
    private var cache: [String: Entry] = [:]
    private(set) var cacheHits = 0

    // Only sample the opened clip. Limit dimensions and retain at most 12 strips.
    func frames(for url: URL, root: URL, count: Int = 10) async -> [VideoFilmstripFrame] {
        guard !Task.isCancelled, PhotoScanner.isVideo(url), SessionPaths.relative(url, to: root) != nil else { return [] }
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        guard let fingerprint = PhotoFingerprint.read(url) else { return [] }
        let sampleCount = min(16, max(2, count))
        let key = url.standardizedFileURL.path + "#\(sampleCount)"
        if let cached = cache[key], cached.fingerprint == fingerprint { cacheHits += 1; return cached.frames }
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration), duration.seconds.isFinite, duration.seconds > 0 else { return [] }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 90)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)
        var result: [VideoFilmstripFrame] = []
        let end = max(0, duration.seconds - min(0.1, duration.seconds / 10))
        for index in 0..<sampleCount {
            guard !Task.isCancelled else { generator.cancelAllCGImageGeneration(); return [] }
            let target = end * Double(index) / Double(sampleCount - 1)
            if let decoded = try? await generator.image(at: CMTime(seconds: target, preferredTimescale: 600)) {
                let actual = decoded.actualTime.seconds
                result.append(VideoFilmstripFrame(id: index, seconds: actual.isFinite ? max(0, actual) : target, image: decoded.image))
            }
        }
        guard !Task.isCancelled, PhotoFingerprint.read(url) == fingerprint else { return [] }
        if !result.isEmpty {
            if cache.count >= 12 { cache.removeAll(keepingCapacity: true) }
            cache[key] = Entry(fingerprint: fingerprint, frames: result)
        }
        return result
    }
}
