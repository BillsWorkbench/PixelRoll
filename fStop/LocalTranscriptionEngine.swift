import Foundation
import AVFoundation
import Speech

nonisolated struct TimedTranscriptWord: Sendable {
    let start: Double
    let end: Double
    let text: String
}

nonisolated enum TranscriptCaptionBuilder {
    static func cues(from words: [TimedTranscriptWord]) -> [TranscriptCue] {
        var result: [TranscriptCue] = []
        var text = "", start = 0.0, end = 0.0
        func flush() {
            let clean = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if !clean.isEmpty { result.append(TranscriptCue(start: start, end: max(end, start + 0.001), text: clean)) }
            text = ""
        }
        for word in words {
            guard word.start.isFinite, word.end.isFinite, word.start >= 0, word.end > word.start else { continue }
            let clean = word.text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            guard !clean.isEmpty else { continue }
            let safeStart = max(word.start, result.last?.end ?? 0)
            if !text.isEmpty && (text.count + clean.count + 1 > 84 || word.end - start > 6 || word.start - end > 1.2) { flush() }
            if text.isEmpty { start = max(safeStart, result.last?.end ?? 0) }
            // Attributed text runs normally contain complete words with their own timing.
            text += (text.isEmpty || ".,!?;:)".contains(clean.first!) ? "" : " ") + clean
            end = max(word.end, start + 0.001)
            if text.count >= 40 && ".!?".contains(clean.last!) { flush() }
        }
        flush()
        return result
    }
}

actor LocalTranscriptionEngine {
    static let shared = LocalTranscriptionEngine()
    typealias ProgressHandler = @Sendable (Double, String) async -> Void

    func transcribe(video: URL, root: URL, language: String, vocabulary: [String], limitSeconds: Double? = nil,
                    progress: @escaping ProgressHandler) async throws -> VideoTranscript {
        guard #available(macOS 26, *), SpeechTranscriber.isAvailable else { throw TranscriptionError.unavailable }
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        guard SessionPaths.relative(video, to: root) != nil, let fingerprint = PhotoFingerprint.read(video) else { throw TranscriptionError.changed }
        return try await transcribeAvailable(video: video, fingerprint: fingerprint, language: language,
                                            vocabulary: vocabulary, limitSeconds: limitSeconds, progress: progress)
    }

    @available(macOS 26, *)
    private func transcribeAvailable(video: URL, fingerprint: PhotoFingerprint, language: String, vocabulary: [String],
                                     limitSeconds: Double?, progress: @escaping ProgressHandler) async throws -> VideoTranscript {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else { throw TranscriptionError.unsupportedLanguage }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        await progress(0, "Preparing on-device speech assets…")
        try Task.checkCancellation()
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await withTaskCancellationHandler {
                try await request.downloadAndInstall()
            } onCancel: { request.progress.cancel() }
        }
        try Task.checkCancellation()
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("fstop-speech-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let audio = temporary.appendingPathComponent("audio.caf")
        let duration = try await extractAudio(video: video, destination: audio, limitSeconds: limitSeconds, progress: progress)
        try Task.checkCancellation()
        let file = try AVAudioFile(forReading: audio)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let context = AnalysisContext()
        context.contextualStrings[.general] = vocabulary
        try await analyzer.setContext(context)
        let results = Task { () throws -> [TranscriptCue] in
            var words: [TimedTranscriptWord] = []
            for try await result in transcriber.results {
                try Task.checkCancellation()
                var timed = false
                for run in result.text.runs {
                    if let range = run.audioTimeRange {
                        let text = String(result.text[run.range].characters)
                        words.append(TimedTranscriptWord(start: range.start.seconds, end: range.end.seconds, text: text))
                        timed = true
                    }
                }
                if !timed {
                    words.append(TimedTranscriptWord(start: result.range.start.seconds, end: result.range.end.seconds,
                                                     text: String(result.text.characters)))
                }
                await progress(min(0.98, 0.1 + max(0, result.range.end.seconds) / max(0.1, duration) * 0.88), "Transcribing speech locally…")
            }
            try Task.checkCancellation()
            return TranscriptCaptionBuilder.cues(from: words)
        }
        do {
            let cues = try await withTaskCancellationHandler {
                _ = try await analyzer.analyzeSequence(from: file)
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                return try await results.value
            } onCancel: {
                results.cancel()
                Task { await analyzer.cancelAndFinishNow() }
            }
            try Task.checkCancellation()
            guard PhotoFingerprint.read(video) == fingerprint else { throw TranscriptionError.changed }
            await progress(1, "Transcript ready")
            try Task.checkCancellation()
            return VideoTranscript(language: locale.identifier, engine: "Apple SpeechTranscriber", source: fingerprint,
                                   vocabulary: vocabulary, cues: cues)
        } catch {
            results.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    // Stream mono PCM to a temporary file. Preserve track offsets and gaps on the
    // video's timeline so subtitles still line up when audio starts after video.
    private func extractAudio(video: URL, destination: URL, limitSeconds: Double?, progress: @escaping ProgressHandler) async throws -> Double {
        let asset = AVURLAsset(url: video)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw TranscriptionError.noAudio }
        let fullDuration = try await asset.load(.duration).seconds
        guard fullDuration.isFinite, fullDuration > 0 else { throw TranscriptionError.invalid }
        let duration = min(fullDuration, limitSeconds ?? fullDuration)
        guard duration.isFinite, duration > 0 else { throw TranscriptionError.invalid }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: true
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw TranscriptionError.invalid }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? TranscriptionError.invalid }
        defer { reader.cancelReading() }
        let file = try AVAudioFile(forWriting: destination, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
        var written: Int64 = 0
        var lastReport = -1.0
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let count = CMSampleBufferGetNumSamples(sample)
            guard count > 0, count < 2_000_000 else { continue }
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard time.isFinite, abs(time) < 1_000_000_000 else { throw TranscriptionError.invalid }
            let target = Int64((time * 16000).rounded())
            while written < target {
                try Task.checkCancellation()
                silence.frameLength = AVAudioFrameCount(min(4096, target - written))
                memset(silence.floatChannelData![0], 0, Int(silence.frameLength) * MemoryLayout<Float>.size)
                try file.write(from: silence); written += Int64(silence.frameLength)
            }
            let offset = max(0, written - target)
            guard offset < count else { continue }
            let frames = count - Int(offset)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
            buffer.frameLength = AVAudioFrameCount(frames)
            let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: Int32(offset), frameCount: Int32(frames), into: buffer.mutableAudioBufferList)
            guard status == noErr else { throw TranscriptionError.invalid }
            try file.write(from: buffer)
            written += Int64(frames)
            let seconds = Double(written) / 16000
            if seconds - lastReport >= 5 {
                await progress(min(0.1, seconds / duration * 0.1), "Preparing audio…")
                lastReport = seconds
            }
        }
        if reader.status == .failed { throw reader.error ?? TranscriptionError.invalid }
        guard written > 0 else { throw TranscriptionError.noAudio }
        return Double(written) / 16000
    }

    nonisolated static func supportedLanguages() async -> [(id: String, title: String)] {
        guard #available(macOS 26, *), SpeechTranscriber.isAvailable else { return [] }
        return await SpeechTranscriber.supportedLocales.map { ($0.identifier, Locale.current.localizedString(forIdentifier: $0.identifier) ?? $0.identifier) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}
