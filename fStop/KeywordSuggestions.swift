import Foundation
import NaturalLanguage

nonisolated enum KeywordSuggestionStatus: String, Codable, Sendable { case pending, approved, dismissed }

nonisolated struct KeywordSuggestionEvidence: Codable, Equatable, Sendable {
    let cue: UUID
    let start: Double
    let end: Double
    let text: String
    var valid: Bool { start.isFinite && end.isFinite && start >= 0 && end > start && !text.isEmpty }
}

nonisolated struct KeywordSuggestion: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    let phrase: String
    let occurrences: Int
    let evidence: [KeywordSuggestionEvidence]
    var status: KeywordSuggestionStatus = .pending
    var approvedKeyword: String?
    var reviewedAt: Date?
    var valid: Bool { !phrase.isEmpty && phrase.count <= 200 && occurrences > 0 && !evidence.isEmpty && evidence.count <= 3 && evidence.allSatisfy(\.valid) }
}

nonisolated struct KeywordSuggestionSet: Codable, Equatable, Sendable {
    let source: PhotoFingerprint
    let transcriptDigest: String
    let algorithm: String
    let generatedAt: Date
    var suggestions: [KeywordSuggestion]
    var valid: Bool { source.modified.isFinite && source.size >= 0 && suggestions.count <= 200 && suggestions.allSatisfy(\.valid) && Set(suggestions.map(\.id)).count == suggestions.count && Set(suggestions.map { $0.phrase.lowercased() }).count == suggestions.count }
}

actor KeywordSuggestionService {
    static let shared = KeywordSuggestionService()
    private struct Candidate {
        var phrase: String
        var count = 0
        var evidence: [KeywordSuggestionEvidence] = []
        var words: Int
        var score: Double { log1p(Double(count)) * pow(Double(words), 1.25) + Double(evidence.count) * 0.15 }
    }
    private let stop: Set<String> = Set("thing things something anything everything stuff way ways time times bit bits part parts lot lots kind kinds guy guys video videos channel comment comments example examples minute minutes question questions people person reason reasons point points fact facts today day days sure yes okay right actually little more most much many other another same good better best first last next one two three four five six seven eight nine ten this that these those".split(separator: " ").map(String.init))

    func generate(transcript: VideoTranscript, existingKeywords: [String], previous: KeywordSuggestionSet?) throws -> KeywordSuggestionSet {
        guard transcript.valid else { throw TranscriptionError.invalid }
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        var candidates: [String: Candidate] = [:]
        for cue in transcript.cues {
            try Task.checkCancellation()
            let text = cue.text
            tagger.string = text
            var run: [(text: String, noun: Bool)] = []
            var previousEnd: String.Index?
            func flush() {
                defer { run.removeAll() }
                for start in run.indices {
                    for length in 1...min(4, run.count - start) {
                        let group = run[start..<(start + length)]
                        guard group.last!.noun else { continue }
                        let phrase = group.map(\.text).joined(separator: " ")
                        add(phrase: phrase, words: length, cue: cue, into: &candidates)
                    }
                }
            }
            tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, range in
                if let previousEnd, text[previousEnd..<range.lowerBound].contains(where: { $0.isPunctuation && $0 != "-" }) { flush() }
                let word = String(text[range])
                let normalized = word.lowercased()
                let noun = tag == .noun
                let allowed = (noun || tag == .adjective) && !stop.contains(normalized) && word.count > 1 && word.count < 60 && !word.contains(",")
                if allowed {
                    let display = word.allSatisfy { !$0.isLetter || $0.isUppercase } || word.contains(where: \.isNumber) ? word : normalized
                    run.append((display, noun))
                    if run.count > 5 { flush() }
                } else { flush() }
                previousEnd = range.upperBound
                return true
            }
            flush()
            // A vocabulary hint is a candidate only when that phrase really occurs in a cue.
            for hint in transcript.vocabulary where hint.count >= 2 && hint.count <= 100 {
                let pattern = "(?i)(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: hint) + "(?![\\p{L}\\p{N}])"
                if text.range(of: pattern, options: .regularExpression) != nil && candidates[hint.lowercased()]?.evidence.contains(where: { $0.cue == cue.id }) != true {
                    add(phrase: hint, words: hint.split(separator: " ").count, cue: cue, into: &candidates)
                }
            }
        }
        let existing = Set(existingKeywords.map { $0.lowercased() })
        let ranked = candidates.values.filter { $0.count >= 2 || $0.words >= 3 || $0.phrase.contains(where: \.isNumber) || $0.phrase.allSatisfy { !$0.isLetter || $0.isUppercase } }
            .sorted { $0.score == $1.score ? $0.phrase < $1.phrase : $0.score > $1.score }
        var chosen: [Candidate] = []
        for candidate in ranked {
            if existing.contains(candidate.phrase.lowercased()) { continue }
            let padded = " " + candidate.phrase.lowercased() + " "
            if chosen.contains(where: { (" " + $0.phrase.lowercased() + " ").contains(padded) && Double(candidate.count) <= Double($0.count) * 1.2 }) { continue }
            chosen.append(candidate)
            if chosen.count >= 18 { break }
        }
        let old = Dictionary(uniqueKeysWithValues: (previous?.suggestions ?? []).map { ($0.phrase.lowercased(), $0) })
        var suggestions = chosen.map { value -> KeywordSuggestion in
            var suggestion = KeywordSuggestion(phrase: value.phrase, occurrences: value.count, evidence: value.evidence)
            if let prior = old[value.phrase.lowercased()] {
                suggestion.id = prior.id; suggestion.status = prior.status
                suggestion.approvedKeyword = prior.approvedKeyword; suggestion.reviewedAt = prior.reviewedAt
            }
            return suggestion
        }
        let current = Set(suggestions.map { $0.phrase.lowercased() })
        suggestions += (previous?.suggestions ?? []).filter { $0.status != .pending && !current.contains($0.phrase.lowercased()) }
        return KeywordSuggestionSet(source: transcript.source, transcriptDigest: transcript.desiredSubtitleDigest,
                                    algorithm: "NaturalLanguage noun phrases v1", generatedAt: Date(), suggestions: Array(suggestions.prefix(200)))
    }

    private func add(phrase: String, words: Int, cue: TranscriptCue, into candidates: inout [String: Candidate]) {
        guard phrase.count >= 3, phrase.count <= 120 else { return }
        let key = phrase.lowercased()
        var value = candidates[key] ?? Candidate(phrase: phrase, words: words)
        value.count += 1
        if value.evidence.count < 3 && !value.evidence.contains(where: { $0.cue == cue.id }) {
            value.evidence.append(KeywordSuggestionEvidence(cue: cue.id, start: cue.start, end: cue.end, text: String(cue.text.prefix(500))))
        }
        candidates[key] = value
    }
}
