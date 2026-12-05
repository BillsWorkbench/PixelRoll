import Foundation
import CoreML
import CoreGraphics
import AVFoundation
import CryptoKit

nonisolated enum VisualSearchError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let value) = self { return value }; return nil }
}

// OpenAI CLIP byte-level BPE, using the original model's pinned vocabulary.
nonisolated struct CLIPTokenizer {
    private let vocabulary: [String: Int]
    private let ranks: [String: Int]
    private let bytes: [UInt8: String]
    init(directory: URL) throws {
        vocabulary = try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: directory.appendingPathComponent("vocab.json")))
        let lines = try String(contentsOf: directory.appendingPathComponent("merges.txt"), encoding: .utf8).split(separator: "\n").dropFirst()
        ranks = Dictionary(uniqueKeysWithValues: lines.enumerated().map { ($0.element.split(separator: " ").joined(separator: " "), $0.offset) })
        var values = Array(33...126) + Array(161...172) + Array(174...255)
        var scalars = values; var extra = 0
        for byte in 0...255 where !values.contains(byte) { values.append(byte); scalars.append(256 + extra); extra += 1 }
        bytes = Dictionary(uniqueKeysWithValues: zip(values, scalars).map { (UInt8($0), String(UnicodeScalar($1)!)) })
    }
    func encode(_ text: String) throws -> [Int] {
        let cleaned = text.replacingOccurrences(of: "<|startoftext|>", with: " ").replacingOccurrences(of: "<|endoftext|>", with: " ").replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'").precomposedStringWithCanonicalMapping.lowercased()
        let regex = try NSRegularExpression(pattern: "'s|'t|'re|'ve|'m|'ll|'d|[\\p{L}]+|[\\p{N}]|[^\\s\\p{L}\\p{N}]+")
        var tokens = [49406]
        for match in regex.matches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)) {
            guard let range = Range(match.range, in: cleaned) else { continue }
            var parts = cleaned[range].utf8.map { bytes[$0]! }
            guard !parts.isEmpty else { continue }
            parts[parts.count - 1] += "</w>"
            while parts.count > 1 {
                var best: (index: Int, rank: Int)?
                for index in 0..<(parts.count - 1) { if let rank = ranks[parts[index] + " " + parts[index + 1]], best == nil || rank < best!.rank { best = (index, rank) } }
                guard let best else { break }
                let first = parts[best.index], second = parts[best.index + 1]
                var merged: [String] = []; var index = 0
                while index < parts.count {
                    if index + 1 < parts.count, parts[index] == first, parts[index + 1] == second { merged.append(first + second); index += 2 }
                    else { merged.append(parts[index]); index += 1 }
                }
                parts = merged
            }
            for part in parts { guard let token = vocabulary[part] else { throw VisualSearchError.message("The visual search vocabulary is incomplete. Reinstall its models.") }; tokens.append(token) }
            if tokens.count >= 76 { break }
        }
        tokens = Array(tokens.prefix(76)); tokens.append(49407)
        return tokens + Array(repeating: 0, count: 77 - tokens.count)
    }
}

actor VisualSearchEngine {
    static let shared = VisualSearchEngine()
    static let modelRevision = "d75098e638ead36ef9bf1a86ec866aae1f066ea0"
    private var imageModel: MLModel?
    private var textModel: MLModel?
    private var tokenizer: CLIPTokenizer?
    private var queryCache: [String: [Float]] = [:]
    nonisolated static var directory: URL {
        if let override = ProcessInfo.processInfo.environment["FSTOP_VISUAL_MODELS"] { return URL(fileURLWithPath: override, isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("fStop/VisualModels/CLIP-ViTB32-v1", isDirectory: true)
    }
    nonisolated static var installed: Bool {
        ["CLIPImage.mlmodelc", "CLIPText.mlmodelc", "vocab.json", "merges.txt"].allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }
    func install(progress: @escaping @Sendable (String) async -> Void) async throws {
        if Self.installed { try load(); return }
        let fm = FileManager.default, target = Self.directory
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        let staging = target.appendingPathComponent("install-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let resources: [(String, String, String)] = [
            ("clip-image-p8.mlpackage.zip", "https://huggingface.co/veszelovszki/cmdr-clip-vit-b32-coreml/resolve/\(Self.modelRevision)/clip-image-p8.mlpackage.zip", "61ff585ef207495b435e57b4f73e353d11a1820358f8c6fc3155257fb2b7d396"),
            ("clip-text.mlpackage.zip", "https://huggingface.co/veszelovszki/cmdr-clip-vit-b32-coreml/resolve/\(Self.modelRevision)/clip-text.mlpackage.zip", "d48091c587b32033920870dfb9db3d30866162e46f3e69d07e79df1a99e5d7d3"),
            ("vocab.json", "https://huggingface.co/openai/clip-vit-base-patch32/resolve/f330785f9a2435f10d525312e9c0408703b80cfa/vocab.json", "5047b556ce86ccaf6aa22b3ffccfc52d391ea4accdab9c2f2407da5b742d4363"),
            ("merges.txt", "https://huggingface.co/openai/clip-vit-base-patch32/resolve/f330785f9a2435f10d525312e9c0408703b80cfa/merges.txt", "f526393189112391ce6f9795d4695f704121ce452c3aad1f5335cc41337eba85")]
        for (name, address, digest) in resources {
            try Task.checkCancellation()
            await progress("Downloading \(name.hasPrefix("clip-image") ? "image model (83 MB)" : name.hasPrefix("clip-text") ? "text model (184 MB)" : "search vocabulary")…")
            let (temporary, response) = try await URLSession.shared.download(from: URL(string: address)!)
            defer { try? fm.removeItem(at: temporary) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw VisualSearchError.message("The model download failed. Check your connection and retry.") }
            let actual = SHA256.hash(data: try Data(contentsOf: temporary, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            guard actual == digest else { throw VisualSearchError.message("The model download did not pass its integrity check. Please retry.") }
            let local = staging.appendingPathComponent(name); try fm.moveItem(at: temporary, to: local)
            if name.hasSuffix(".zip") {
                let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); process.arguments = ["-x", "-k", local.path, staging.path]
                try process.run(); process.waitUntilExit()
                guard process.terminationStatus == 0 else { throw VisualSearchError.message("The downloaded model could not be unpacked.") }
            }
        }
        for (package, name) in [("clip-image.mlpackage", "CLIPImage.mlmodelc"), ("clip-text.mlpackage", "CLIPText.mlmodelc")] {
            try Task.checkCancellation(); await progress("Preparing local visual search models…")
            let compiled = try await MLModel.compileModel(at: staging.appendingPathComponent(package)), destination = target.appendingPathComponent(name)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }; try fm.copyItem(at: compiled, to: destination)
        }
        for name in ["vocab.json", "merges.txt"] {
            let destination = target.appendingPathComponent(name)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }; try fm.copyItem(at: staging.appendingPathComponent(name), to: destination)
        }
        if let license = Bundle.main.url(forResource: "VisualSearchModel-LICENSE", withExtension: "txt") {
            let destination = target.appendingPathComponent("LICENSE-OpenAI.txt")
            if !fm.fileExists(atPath: destination.path) { try fm.copyItem(at: license, to: destination) }
        }
        try "OpenAI CLIP ViT-B/32 (MIT). Core ML conversion: veszelovszki/cmdr-clip-vit-b32-coreml, revision \(Self.modelRevision).\nhttps://github.com/openai/CLIP\nhttps://huggingface.co/veszelovszki/cmdr-clip-vit-b32-coreml\n".write(to: target.appendingPathComponent("ATTRIBUTION.txt"), atomically: true, encoding: .utf8)
        try Task.checkCancellation(); try load()
    }
    private func load() throws {
        guard Self.installed else { throw VisualSearchError.message("Download the visual search models first.") }
        if imageModel == nil {
            let configuration = MLModelConfiguration(); configuration.computeUnits = .all
            let image = try MLModel(contentsOf: Self.directory.appendingPathComponent("CLIPImage.mlmodelc"), configuration: configuration)
            let text = try MLModel(contentsOf: Self.directory.appendingPathComponent("CLIPText.mlmodelc"), configuration: configuration)
            let tokens = try CLIPTokenizer(directory: Self.directory)
            imageModel = image; textModel = text; tokenizer = tokens
        }
    }
    private func output(_ model: MLModel, input: MLMultiArray, name: String) throws -> [Float] {
        let result = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: [name: input]))
        guard let array = result.featureValue(for: "embedding")?.multiArrayValue, let normalized = VisualEmbedding.normalized((0..<array.count).map { array[$0].floatValue }) else { throw VisualSearchError.message("The visual search model returned an invalid result.") }
        return normalized
    }
    func query(_ text: String) throws -> [Float] {
        try Task.checkCancellation(); try load()
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw VisualSearchError.message("Describe what you want to find.") }
        if let existing = queryCache[clean] { return existing }
        let tokens = try tokenizer!.encode(clean), input = try MLMultiArray(shape: [1, 77], dataType: .int32)
        for index in tokens.indices { input[index] = NSNumber(value: tokens[index]) }
        let result = try output(textModel!, input: input, name: "input_ids")
        if queryCache.count >= 100 { queryCache.removeAll() }; queryCache[clean] = result; return result
    }
    func encode(_ image: CGImage) throws -> [Float] {
        try Task.checkCancellation(); try load()
        let side = 224, width = image.width, height = image.height
        let scale = Double(side) / Double(min(width, height))
        let resizedWidth = (Double(width) * scale).rounded(.down), resizedHeight = (Double(height) * scale).rounded(.down)
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: -floor((resizedWidth - Double(side)) / 2), y: -floor((resizedHeight - Double(side)) / 2), width: resizedWidth, height: resizedHeight)); return true
        }
        guard drawn else { throw VisualSearchError.message("A video frame could not be prepared.") }
        let input = try MLMultiArray(shape: [1, 3, 224, 224], dataType: .float32)
        let means: [Float] = [0.48145466, 0.4578275, 0.40821073], deviations: [Float] = [0.26862954, 0.26130258, 0.27577711]
        let pointer = input.dataPointer.bindMemory(to: Float.self, capacity: side * side * 3)
        for channel in 0..<3 { for pixel in 0..<(side * side) { pointer[channel * side * side + pixel] = (Float(rgba[pixel * 4 + channel]) / 255 - means[channel]) / deviations[channel] } }
        return try output(imageModel!, input: input, name: "image")
    }
    func index(video: URL, root: URL, progress: @escaping @Sendable (Double) async -> Void) async throws -> VisualVideoIndex {
        guard SessionPaths.relative(video, to: root) != nil else { throw VisualSearchError.message("The video is outside this library.") }
        let scoped = root.startAccessingSecurityScopedResource(); defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        guard let fingerprint = PhotoFingerprint.read(video) else { throw VisualSearchError.message("The video is unavailable.") }
        let asset = AVURLAsset(url: video), duration = try await asset.load(.duration).seconds
        let times = VisualVideoIndex.sampleTimes(duration: duration)
        guard !times.isEmpty else { throw VisualSearchError.message("This video has no readable duration.") }
        let generator = AVAssetImageGenerator(asset: asset); generator.appliesPreferredTrackTransform = true; generator.maximumSize = CGSize(width: 512, height: 512)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.15, preferredTimescale: 600); generator.requestedTimeToleranceAfter = CMTime(seconds: 0.15, preferredTimescale: 600)
        defer { generator.cancelAllCGImageGeneration() }
        var samples: [VisualVideoSample] = []
        for (index, time) in times.enumerated() {
            try Task.checkCancellation()
            let frame = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)), vector = try encode(frame.image)
            let actual = frame.actualTime.seconds
            samples.append(VisualVideoSample(id: index, seconds: actual.isFinite ? max(0, actual) : time, embedding: VisualEmbedding.pack(vector)))
            await progress(Double(index + 1) / Double(times.count))
        }
        try Task.checkCancellation()
        guard PhotoFingerprint.read(video) == fingerprint else { throw VisualSearchError.message("The video changed during indexing. Try again.") }
        return VisualVideoIndex(source: fingerprint, model: VisualVideoIndex.currentModel, generatedAt: Date(), interval: 20, samples: samples)
    }
    func search(_ query: String, files: [(PhotoFile, VisualVideoIndex)], limit: Int = 40) throws -> [VisualSearchHit] {
        let vector = try self.query(query); var hits: [VisualSearchHit] = []
        for (file, index) in files where index.model == VisualVideoIndex.currentModel && PhotoFingerprint.read(file.url) == index.source {
            try Task.checkCancellation()
            for sample in index.samples { if let embedding = VisualEmbedding.unpack(sample.embedding) { hits.append(VisualSearchHit(photo: file, sample: sample.id, seconds: sample.seconds, score: VisualEmbedding.similarity(vector, embedding))) } }
        }
        var diverse: [VisualSearchHit] = []
        for hit in hits.sorted(by: { $0.score == $1.score ? $0.id < $1.id : $0.score > $1.score }) {
            if diverse.contains(where: { $0.photo.id == hit.photo.id && abs($0.seconds - hit.seconds) < 25 }) { continue }
            diverse.append(hit); if diverse.count >= limit { break }
        }
        return diverse
    }
}
