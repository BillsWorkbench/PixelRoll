import Foundation
import ImageIO

nonisolated struct BentoRow: Identifiable {
    static let frame = 4.0
    static let gap = 2.0
    let photos: Range<Int>
    let height: Double
    let widths: [Double]
    var id: Int { photos.lowerBound }

    static func pack(_ ratios: [Double], width: Double, targetHeight: Double) -> [Self] {
        guard width > frame * 2, targetHeight > 0, !ratios.isEmpty else { return [] }
        let ratios = ratios.map { $0.isFinite && $0 > 0 ? $0 : 1.5 }
        var rows: [Self] = []
        var first = 0
        var next = 0
        var totalRatio = 0.0

        func idealWidth(_ count: Int, _ ratio: Double) -> Double {
            ratio * targetHeight + Double(count) * (2 * frame + gap) - gap
        }

        func finish(last: Bool = false) {
            guard next > first else { return }
            let count = next - first
            let available = width - Double(count) * (2 * frame + gap) + gap
            let height = min(available / totalRatio, last ? targetHeight : targetHeight * 1.12)
            rows.append(Self(photos: first..<next, height: height,
                             widths: ratios[first..<next].map { $0 * height + 2 * frame }))
            first = next
            totalRatio = 0
        }

        while next < ratios.count {
            // Treat up to three consecutive portraits as a unit when they fit together.
            var end = next + 1
            var ratio = ratios[next]
            if ratio < 1 {
                while end < ratios.count, end - next < 3, ratios[end] < 1,
                      idealWidth(end - next + 1, ratio + ratios[end]) <= width {
                    ratio += ratios[end]
                    end += 1
                }
            }
            let proposed = idealWidth(end - first, totalRatio + ratio)
            if next > first, proposed > width,
               (end - next > 1 || abs(width - idealWidth(next - first, totalRatio)) < abs(width - proposed)) {
                finish()
            }
            totalRatio += ratio
            next = end
            if idealWidth(next - first, totalRatio) >= width { finish() }
        }
        finish(last: true)
        return rows
    }
}

actor PhotoAspectIndex {
    static let shared = PhotoAspectIndex()
    private var entries: [PhotoFile: Double] = [:]

    func ratios(for photos: [PhotoFile], root: URL) -> [URL: Double] {
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        if entries.count > 25_000 { entries.removeAll(keepingCapacity: true) }
        var result: [URL: Double] = [:]
        for photo in photos {
            if Task.isCancelled { return result }
            let ratio = entries[photo] ?? autoreleasepool { Self.read(photo.url) }
            if let ratio {
                entries[photo] = ratio
                result[photo.id] = ratio
            }
        }
        return result
    }

    private static func read(_ url: URL) -> Double? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let values = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = values[kCGImagePropertyPixelWidth] as? Double, width > 0,
              let height = values[kCGImagePropertyPixelHeight] as? Double, height > 0 else { return nil }
        let orientation = values[kCGImagePropertyOrientation] as? Int ?? 1
        return (5...8).contains(orientation) ? height / width : width / height
    }
}
