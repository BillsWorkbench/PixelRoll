import Foundation

nonisolated struct VideoSeekRequest: Equatable, Identifiable {
    var id = UUID()
    let video: URL
    let seconds: Double
}

nonisolated enum VisualEmbedding {
    static let dimensions = 512
    static func normalized(_ values: [Float]) -> [Float]? {
        guard values.count == dimensions, values.allSatisfy(\.isFinite) else { return nil }
        let magnitude = sqrt(values.reduce(Float(0)) { $0 + $1 * $1 })
        guard magnitude.isFinite, magnitude > 0.000001 else { return nil }
        return values.map { $0 / magnitude }
    }
    static func pack(_ values: [Float]) -> Data {
        var words = values.map { Float16($0).bitPattern.littleEndian }
        return words.withUnsafeBytes { Data($0) }
    }
    static func unpack(_ data: Data) -> [Float]? {
        guard data.count == dimensions * 2 else { return nil }
        let result: [Float] = data.withUnsafeBytes { bytes in
            (0..<dimensions).map { Float(Float16(bitPattern: UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)))) }
        }
        guard result.allSatisfy(\.isFinite) else { return nil }
        return result
    }
    static func similarity(_ first: [Float], _ second: [Float]) -> Float {
        zip(first, second).reduce(0) { $0 + $1.0 * $1.1 }
    }
}

nonisolated struct VisualVideoSample: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let seconds: Double
    let embedding: Data
    var valid: Bool {
        guard seconds.isFinite, seconds >= 0, seconds < 1_000_000_000,
              let vector = VisualEmbedding.unpack(embedding) else { return false }
        let norm = vector.reduce(Float(0)) { $0 + $1 * $1 }
        return (0.8...1.2).contains(norm)
    }
}

nonisolated struct VisualVideoIndex: Codable, Equatable, Sendable {
    static let currentModel = "CLIP-ViT-B32-p8-CoreML-v1"
    let source: PhotoFingerprint
    let model: String
    let generatedAt: Date
    let interval: Double
    let samples: [VisualVideoSample]
    var valid: Bool {
        source.modified.isFinite && source.size >= 0 && interval.isFinite && interval > 0 &&
        !samples.isEmpty && samples.count <= 256 && samples.allSatisfy(\.valid) &&
        Set(samples.map(\.id)).count == samples.count
    }
    static func sampleTimes(duration: Double, interval: Double = 20, maximum: Int = 180) -> [Double] {
        guard duration.isFinite, duration > 0, duration < 1_000_000_000, interval > 0, interval.isFinite else { return [] }
        let count = min(max(2, maximum), max(2, Int(ceil(duration / interval)) + 1))
        let end = max(0, duration - min(0.1, duration / 10))
        return (0..<count).map { end * Double($0) / Double(count - 1) }
    }
}

nonisolated struct VisualSearchHit: Identifiable, Sendable {
    let photo: PhotoFile
    let sample: Int
    let seconds: Double
    let score: Float
    var id: String { photo.id.absoluteString + "#\(sample)" }
}
