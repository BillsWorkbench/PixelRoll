import Foundation
import CryptoKit

nonisolated struct TranscriptCue: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var start: Double
    var end: Double
    var originalText: String
    var text: String
    init(start: Double, end: Double, text: String) {
        self.start = start; self.end = end; self.originalText = text; self.text = text
    }
    var valid: Bool { start.isFinite && end.isFinite && start >= 0 && end > start && end < 1_000_000_000 && text.count <= 10_000 && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

nonisolated enum TranscriptionStatus: String, Codable, Sendable {
    case queued, preparing, transcribing, complete, failed, cancelled, skipped
    var isActive: Bool { self == .queued || self == .preparing || self == .transcribing }
    var title: String {
        switch self {
        case .queued: "Queued"
        case .preparing: "Preparing audio"
        case .transcribing: "Transcribing"
        case .complete: "Complete"
        case .failed: "Needs attention"
        case .cancelled: "Cancelled"
        case .skipped: "Skipped"
        }
    }
}

nonisolated struct VideoTranscriptionJob: Codable, Equatable, Sendable {
    var status: TranscriptionStatus
    var progress: Double
    var message: String
    var language: String
    var updatedAt = Date()
    var valid: Bool { progress.isFinite && (0...1).contains(progress) }
}

nonisolated struct VideoTranscript: Codable, Equatable, Sendable {
    var language: String
    var engine: String
    var source: PhotoFingerprint
    var generatedAt = Date()
    var vocabulary: [String] = []
    var cues: [TranscriptCue]
    var subtitleDigest: String?
    var subtitleAttemptDigest: String?
    var subtitleError: String?
    var subtitleExportRequested: Bool? = true

    var valid: Bool {
        !language.isEmpty && !engine.isEmpty && source.modified.isFinite && source.size >= 0 && cues.count <= 100_000 && cues.allSatisfy(\.valid) &&
        Set(cues.map(\.id)).count == cues.count &&
        zip(cues, cues.dropFirst()).allSatisfy { $0.start <= $1.start && $0.end <= $1.start + 0.001 }
    }
    var text: String { cues.map(\.text).joined(separator: "\n") }
    var desiredSubtitleDigest: String { SubRip.digest(SubRip.data(cues)) }
    var needsSubtitleExport: Bool { !cues.isEmpty && (subtitleExportRequested == true || subtitleDigest != desiredSubtitleDigest) && subtitleAttemptDigest != desiredSubtitleDigest }
}

nonisolated enum SubRip {
    static func url(for video: URL) -> URL { video.deletingPathExtension().appendingPathExtension("srt") }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 1_000_000_000 else { return "00:00:00,000" }
        let ms = Int64((seconds * 1000).rounded())
        return String(format: "%02lld:%02lld:%02lld,%03lld", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
    static func data(_ cues: [TranscriptCue]) -> Data {
        let blocks = cues.enumerated().map { index, cue in
            let body = cue.text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            // Wrap long captions at word boundaries for Camtasia/YouTube readability.
            var lines: [String] = []; var line = ""
            for word in body.split(separator: " ") {
                if !line.isEmpty && line.count + word.count + 1 > 42 { lines.append(line); line = "" }
                line += (line.isEmpty ? "" : " ") + word
            }
            if !line.isEmpty { lines.append(line) }
            let end = max(cue.end, cue.start + 0.001)
            return "\(index + 1)\n\(time(cue.start)) --> \(time(end))\n\(lines.joined(separator: "\n"))\n"
        }
        return Data((blocks.joined(separator: "\n") + (blocks.isEmpty ? "" : "\n")).utf8)
    }
}

nonisolated enum TranscriptionError: LocalizedError {
    case unavailable, unsupportedLanguage, noAudio, changed, protectedSubtitle, invalid, save(String)
    var errorDescription: String? {
        switch self {
        case .unavailable: "On-device transcription requires a supported Apple silicon Mac running macOS 26 or later."
        case .unsupportedLanguage: "The selected transcription language is unavailable on this Mac."
        case .noAudio: "This video has no audio track."
        case .changed: "The video changed after transcription began. Transcribe the current file again."
        case .protectedSubtitle: "An existing SRT has different contents. It was left unchanged. Move or rename it, then retry SRT export."
        case .invalid: "The transcript has invalid timing or text. It was left unchanged."
        case .save(let message): message
        }
    }
}

actor TranscriptSubtitleStore {
    static let shared = TranscriptSubtitleStore()
    func write(_ transcript: VideoTranscript, video: URL, access: URL) throws -> String {
        let scoped = access.startAccessingSecurityScopedResource()
        defer { if scoped { access.stopAccessingSecurityScopedResource() } }
        guard transcript.valid, !transcript.cues.isEmpty, SessionPaths.relative(video, to: access) != nil else { throw TranscriptionError.invalid }
        guard PhotoFingerprint.read(video) == transcript.source else { throw TranscriptionError.changed }
        let url = SubRip.url(for: video)
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == nil else { throw NotesError.unsafeLink }
        let data = SubRip.data(transcript.cues), desired = SubRip.digest(data)
        if FileManager.default.fileExists(atPath: url.path) {
            let current = try Data(contentsOf: url)
            let digest = SubRip.digest(current)
            if digest == desired { return desired } // Recover a write completed before sidecar acknowledgement.
            guard digest == transcript.subtitleDigest else { throw TranscriptionError.protectedSubtitle }
        }
        try data.write(to: url, options: .atomic)
        return desired
    }
}
