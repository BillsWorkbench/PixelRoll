import Foundation

nonisolated enum PhotoFlag: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, pick, reject
    nonisolated var id: String { rawValue }
    nonisolated var title: String { switch self { case .none: "Unflagged"; case .pick: "Pick"; case .reject: "Reject" } }
}

nonisolated struct DevelopHistoryStep: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let title: String
    var adjustments: PhotoAdjustments
    var patch: Data? = nil

    var valid: Bool { !title.isEmpty && adjustments.valid }
}

nonisolated enum DevelopHistorySection: String, Sendable {
    case tone = "Tone", presence = "Presence", color = "Color", detail = "Detail"
    case whiteBalance = "White Balance", curves = "Curves", lens = "Lens Corrections"

    init?(action: String) {
        let name = action.hasPrefix("Reset ") ? String(action.dropFirst(6)) : action
        switch name {
        case "Exposure", "Contrast", "Highlights", "Shadows", "Whites", "Blacks", Self.tone.rawValue: self = .tone
        case "Texture", "Clarity", "Dehaze", Self.presence.rawValue: self = .presence
        case "Vibrance", "Saturation", Self.color.rawValue: self = .color
        case "Sharpening", "Luminance Noise", "Color Noise", "Enhanced RAW", Self.detail.rawValue: self = .detail
        case "Temperature", "Tint", "Pick Gray", Self.whiteBalance.rawValue: self = .whiteBalance
        case Self.curves.rawValue: self = .curves
        case "Lens Profile", "Distortion", "Vignette", "Red / Cyan", "Blue / Yellow", Self.lens.rawValue: self = .lens
        default: return nil
        }
    }
}

nonisolated struct DevelopHistoryDraft {
    let step: UUID
    let section: DevelopHistorySection
    let original: PhotoAdjustments
    var individualStep = false
    var adjustments: PhotoAdjustments
}

nonisolated struct DevelopHistoryGroup: Identifiable {
    let section: DevelopHistorySection?
    var steps: [DevelopHistoryStep]
    var id: UUID { steps[0].id }
}

nonisolated struct PhotoCoordinates: Codable, Equatable, Hashable, Sendable {
    let latitude: Double
    let longitude: Double

    var valid: Bool { (-90...90).contains(latitude) && (-180...180).contains(longitude) }
}

nonisolated enum VideoRole: String, Codable, CaseIterable, Identifiable, Sendable {
    case unassigned, aRoll, bRoll, published
    var id: String { rawValue }
    var title: String {
        switch self {
        case .unassigned: "Unassigned"
        case .aRoll: "A-roll"
        case .bRoll: "B-roll"
        case .published: "Published"
        }
    }
}

nonisolated struct VideoTimelineNote: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var seconds: Double
    var text: String
    var keywords: [String] = []
    var valid: Bool { seconds.isFinite && seconds >= 0 && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !keywords.isEmpty) }
    var searchText: String { ([text] + keywords).joined(separator: "\n") }

    static func timestamp(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max / 2) else { return "00:00" }
        let total = Int(seconds)
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

nonisolated struct PhotoNotes: Codable, Equatable, Sendable {
    var rating = 0
    var flag: PhotoFlag = .none
    var keywords: [String] = []
    var caption = ""
    var videoRole: VideoRole = .unassigned
    var timelineNotes: [VideoTimelineNote] = []
    var transcript: VideoTranscript?
    var transcriptionJob: VideoTranscriptionJob?
    var keywordSuggestions: KeywordSuggestionSet?
    var visualIndex: VisualVideoIndex?

    var catalogValid: Bool { visualIndex?.valid != false && keywordSuggestions?.valid != false && transcript?.valid != false && transcriptionJob?.valid != false && timelineNotes.allSatisfy(\.valid) && Set(timelineNotes.map(\.id)).count == timelineNotes.count }
    var catalogKeywords: [String] { keywords + timelineNotes.flatMap(\.keywords) }
    var catalogSearchText: String {
        ([caption, videoRole == .unassigned ? "" : videoRole.title] + keywords + timelineNotes.map(\.searchText) + [transcript?.text ?? ""]).joined(separator: "\n")
    }
    var locationOverride: PhotoCoordinates?
    var adjustments = PhotoAdjustments()
    private(set) var editHistory: [DevelopHistoryStep] = []

    // Undo only fields changed by that edit. Background transcription may have
    // added newer catalog data since a rating, keyword or adjustment was changed.
    mutating func restoreChanges(from before: PhotoNotes, replacing after: PhotoNotes) {
        if before.rating != after.rating { rating = before.rating }
        if before.flag != after.flag { flag = before.flag }
        if before.keywords != after.keywords { keywords = before.keywords }
        if before.caption != after.caption { caption = before.caption }
        if before.keywordSuggestions != after.keywordSuggestions { keywordSuggestions = before.keywordSuggestions }
        if before.locationOverride != after.locationOverride { locationOverride = before.locationOverride }
        if before.adjustments != after.adjustments { adjustments = before.adjustments }
        if before.editHistory != after.editHistory { editHistory = before.editHistory }
        if before.videoRole != after.videoRole { videoRole = before.videoRole }
        if before.timelineNotes != after.timelineNotes { timelineNotes = before.timelineNotes }
        if before.transcript?.cues != after.transcript?.cues,
           transcript?.generatedAt == after.transcript?.generatedAt {
            let managedDigest = transcript?.subtitleDigest
            transcript = before.transcript
            transcript?.subtitleDigest = managedDigest
            transcript?.subtitleAttemptDigest = nil
            transcript?.subtitleExportRequested = true
            transcript?.subtitleError = nil
        }
    }

    mutating func recordAdjustments(_ next: PhotoAdjustments, action: String, group: UUID? = nil) {
        guard next != adjustments else { return }
        let previous = editHistory.last?.adjustments ?? PhotoAdjustments()
        if previous != adjustments {
            editHistory.append(DevelopHistoryStep(id: UUID(), title: "Existing Adjustments", adjustments: adjustments))
        }
        if let group, let last = editHistory.indices.last, editHistory[last].id == group {
            let beforeGroup = last > 0 ? editHistory[last - 1].adjustments : PhotoAdjustments()
            if next == beforeGroup { editHistory.removeLast() }
            else { editHistory[last].adjustments = next }
        } else {
            let id = group.flatMap { candidate in editHistory.contains { $0.id == candidate } ? nil : candidate } ?? UUID()
            editHistory.append(DevelopHistoryStep(id: id, title: action, adjustments: next))
        }
        adjustments = next
    }

    var editableHistory: [DevelopHistoryStep] {
        editHistory.first?.title == "Existing Adjustments" ? Array(editHistory.dropFirst()) : editHistory
    }

    var historyGroups: [DevelopHistoryGroup] {
        var groups: [DevelopHistoryGroup] = []
        for step in editableHistory {
            let section = DevelopHistorySection(action: step.title)
            if let section, let index = groups.indices.last, groups[index].section == section {
                groups[index].steps.append(step)
            } else {
                groups.append(DevelopHistoryGroup(section: section, steps: [step]))
            }
        }
        return groups
    }

    mutating func rewriteHistory(_ id: UUID, destination: UUID?) throws {
        try rewriteHistory([id], destination: destination)
    }

    mutating func rewriteHistory(_ ids: [UUID], destination: UUID?) throws {
        let selected = Set(ids)
        let steps = editableHistory
        guard !selected.isEmpty, selected.isSubset(of: Set(steps.map(\.id))),
              !selected.contains(where: { $0 == destination }),
              destination == nil || steps.contains(where: { $0.id == destination }) else { return }
        var operations = try historyOperations()
        let moving = operations.filter { selected.contains($0.id) }
        let start = operations.firstIndex { selected.contains($0.id) }!
        let target = destination.flatMap { id in operations.firstIndex { $0.id == id } }
        operations.removeAll { selected.contains($0.id) }
        if let destination, let index = operations.firstIndex(where: { $0.id == destination }), let target {
            operations.insert(contentsOf: moving, at: index + (target > start ? 1 : 0))
        }
        try replayHistory(operations)
    }

    mutating func editHistoryGroup(endingAt id: UUID, section: DevelopHistorySection,
                                   original: PhotoAdjustments, updated: PhotoAdjustments,
                                   individualStep: Bool = false) throws {
        guard updated != original, let group = historyGroups.first(where: { group in
            individualStep ? group.steps.contains(where: { $0.id == id }) : group.steps.last?.id == id
        }), group.section == section,
        group.steps.first(where: { $0.id == id })?.adjustments == original else { return }
        var operations = try historyOperations()
        guard let index = operations.firstIndex(where: { $0.id == id }) else { return }
        let patch = try Self.historyPatch(from: Self.adjustmentFields(original), to: Self.adjustmentFields(updated))
        if individualStep {
            guard let old = operations[index].patch,
                  var fields = try JSONSerialization.jsonObject(with: old) as? [String: Any],
                  let updates = try JSONSerialization.jsonObject(with: patch) as? [String: Any] else { throw NotesError.invalid }
            fields.merge(updates) { _, updated in updated }
            operations[index].patch = try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys)
        } else {
            operations.insert(DevelopHistoryStep(id: UUID(), title: section.rawValue, adjustments: updated, patch: patch), at: index + 1)
        }
        try replayHistory(operations)
    }

    private var historyBaseline: DevelopHistoryStep? {
        editHistory.first.flatMap { $0.title == "Existing Adjustments" ? $0 : nil }
    }

    private func historyOperations() throws -> [DevelopHistoryStep] {
        let baseline = historyBaseline
        var state = try Self.adjustmentFields(baseline?.adjustments ?? PhotoAdjustments())
        var operations = try editableHistory.map { original in
            var step = original
            let next = try Self.adjustmentFields(step.adjustments)
            if step.patch == nil {
                step.patch = try Self.historyPatch(from: state, to: next)
            }
            state = next
            return step
        }
        // A compatible older build can update the current settings while leaving history intact.
        let lastSnapshot = editHistory.last?.adjustments ?? PhotoAdjustments()
        if lastSnapshot != adjustments {
            let next = try Self.adjustmentFields(adjustments)
            let patch = try Self.historyPatch(from: state, to: next)
            operations.append(DevelopHistoryStep(id: UUID(), title: "External Adjustments", adjustments: adjustments, patch: patch))
        }
        return operations
    }

    private mutating func replayHistory(_ steps: [DevelopHistoryStep]) throws {
        let baseline = historyBaseline
        var operations = steps
        var state = try Self.adjustmentFields(baseline?.adjustments ?? PhotoAdjustments())
        for index in operations.indices {
            guard let data = operations[index].patch,
                  let patch = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw NotesError.invalid }
            for (key, value) in patch { state[key] = value is NSNull ? nil : value }
            let snapshot = try JSONSerialization.data(withJSONObject: state)
            operations[index].adjustments = try JSONDecoder().decode(PhotoAdjustments.self, from: snapshot)
        }
        editHistory = (baseline.map { [$0] } ?? []) + operations
        adjustments = editHistory.last?.adjustments ?? PhotoAdjustments()
    }

    private static func historyPatch(from state: [String: Any], to next: [String: Any]) throws -> Data {
        var fields: [String: Any] = [:]
        for key in Set(state.keys).union(next.keys) {
            let before = state[key] as? NSObject ?? NSNull()
            let after = next[key] ?? NSNull()
            if !before.isEqual(after) { fields[key] = after }
        }
        return try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys)
    }

    private static func adjustmentFields(_ value: PhotoAdjustments) throws -> [String: Any] {
        let encoded = try JSONEncoder().encode(value)
        guard let fields = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] else { throw NotesError.invalid }
        return fields
    }

    var historyValid: Bool {
        editHistory.allSatisfy(\.valid) && Set(editHistory.map(\.id)).count == editHistory.count
    }
    var isRejected: Bool { flag == .reject }
    var isPick: Bool { rating > 0 && !isRejected }
    enum CodingKeys: String, CodingKey { case rating, flag, keywords, caption, adjustments, editHistory, locationOverride, videoRole, timelineNotes, transcript, transcriptionJob, keywordSuggestions, visualIndex }
    init(rating: Int = 0, flag: PhotoFlag = .none, keywords: [String] = [], caption: String = "", adjustments: PhotoAdjustments = PhotoAdjustments()) {
        self.rating = rating; self.flag = flag; self.keywords = keywords; self.caption = caption; self.adjustments = adjustments
    }
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        rating = try fields.decode(Int.self, forKey: .rating)
        flag = try fields.decode(PhotoFlag.self, forKey: .flag)
        keywords = try fields.decode([String].self, forKey: .keywords)
        caption = try fields.decode(String.self, forKey: .caption)
        visualIndex = try fields.decodeIfPresent(VisualVideoIndex.self, forKey: .visualIndex)
        keywordSuggestions = try fields.decodeIfPresent(KeywordSuggestionSet.self, forKey: .keywordSuggestions)
        transcript = try fields.decodeIfPresent(VideoTranscript.self, forKey: .transcript)
        transcriptionJob = try fields.decodeIfPresent(VideoTranscriptionJob.self, forKey: .transcriptionJob)
        videoRole = try fields.decodeIfPresent(VideoRole.self, forKey: .videoRole) ?? .unassigned
        timelineNotes = try fields.decodeIfPresent([VideoTimelineNote].self, forKey: .timelineNotes) ?? []
        locationOverride = try fields.decodeIfPresent(PhotoCoordinates.self, forKey: .locationOverride)
        adjustments = try fields.decodeIfPresent(PhotoAdjustments.self, forKey: .adjustments) ?? PhotoAdjustments()
        editHistory = try fields.decodeIfPresent([DevelopHistoryStep].self, forKey: .editHistory) ?? []
        guard adjustments.valid, historyValid, catalogValid, locationOverride?.valid != false else { throw NotesError.invalid }
    }

}

struct NotesSnapshot: Codable, Sendable, Equatable {
    let notes: PhotoNotes
    let revision: Data?
}

nonisolated enum NotesError: LocalizedError {
    case invalid, newerVersion, conflict, unsafeLink
    var errorDescription: String? {
        switch self {
        case .invalid: "This sidecar has invalid data. It was left unchanged."
        case .newerVersion: "This sidecar uses a newer format. It was left unchanged."
        case .conflict: "The sidecar changed outside fStop. Your draft is kept. Refresh, review the saved notes, then discard and reapply your draft before saving."
        case .unsafeLink: "The sidecar is a symbolic link. fStop won’t write through it."
        }
    }
}

actor NotesStore {
    static let shared = NotesStore()

    nonisolated static let fileExtension = "fstop"

    nonisolated static func sidecar(for photo: URL) -> URL { photo.appendingPathExtension(fileExtension) }

    nonisolated static func read(_ photo: URL) throws -> NotesSnapshot {
        let url = sidecar(for: photo)
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == nil else { throw NotesError.unsafeLink }
        guard FileManager.default.fileExists(atPath: url.path) else { return NotesSnapshot(notes: PhotoNotes(), revision: nil) }
        let data = try Data(contentsOf: url)
        let object = try validate(data, photo: photo)
        let fields = try JSONSerialization.data(withJSONObject: object)
        let notes = try JSONDecoder().decode(PhotoNotes.self, from: fields)
        guard (0...5).contains(notes.rating) else { throw NotesError.invalid }
        return NotesSnapshot(notes: notes, revision: data)
    }

    nonisolated private static func validate(_ data: Data, photo: URL) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = object["version"] as? Int else { throw NotesError.invalid }
        guard version == 1 else { throw NotesError.newerVersion }
        guard object["photo"] as? String == photo.lastPathComponent,
              object["rating"] is Int, object["flag"] is String,
              object["keywords"] is [String], object["caption"] is String else { throw NotesError.invalid }
        return object
    }

    func save(_ notes: PhotoNotes, photo: URL, access: URL, expected: Data?) throws -> NotesSnapshot {
        let scoped = access.startAccessingSecurityScopedResource()
        defer { if scoped { access.stopAccessingSecurityScopedResource() } }
        guard notes.adjustments.valid, notes.historyValid, notes.catalogValid, notes.locationOverride?.valid != false, (0...5).contains(notes.rating), SessionPaths.relative(photo, to: access) != nil,
              (try? photo.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              (try? FileManager.default.destinationOfSymbolicLink(atPath: photo.path)) == nil else { throw NotesError.invalid }
        let current = try Self.read(photo)
        if current.revision != nil && current.notes == notes { return current }
        guard current.revision == expected else { throw NotesError.conflict }
        // Preserve fields added by other compatible versions of fStop.
        var object = try current.revision.map { try Self.validate($0, photo: photo) } ?? [:]
        object["version"] = 1
        object["photo"] = photo.lastPathComponent
        object["rating"] = notes.rating
        object["flag"] = notes.flag.rawValue
        object["keywords"] = notes.keywords
        object["caption"] = notes.caption
        if notes.videoRole != .unassigned || object["videoRole"] != nil { object["videoRole"] = notes.videoRole.rawValue }
        if !notes.timelineNotes.isEmpty || object["timelineNotes"] != nil {
            object["timelineNotes"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(notes.timelineNotes))
        }
        if let index = notes.visualIndex {
            object["visualIndex"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(index))
        } else { object.removeValue(forKey: "visualIndex") }
        if let suggestions = notes.keywordSuggestions {
            object["keywordSuggestions"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(suggestions))
        } else { object.removeValue(forKey: "keywordSuggestions") }
        if let transcript = notes.transcript {
            object["transcript"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(transcript))
        } else { object.removeValue(forKey: "transcript") }
        if let job = notes.transcriptionJob {
            object["transcriptionJob"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job))
        } else { object.removeValue(forKey: "transcriptionJob") }
        object["locationOverride"] = notes.locationOverride.map {
            ["latitude": $0.latitude, "longitude": $0.longitude]
        }
        var adjustmentFields = object["adjustments"] as? [String: Any] ?? [:]
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(notes.adjustments)) as! [String: Any]
        for (key, value) in encoded { adjustmentFields[key] = value }
        if notes.adjustments.presetID == nil { adjustmentFields.removeValue(forKey: "presetID") }
        object["adjustments"] = adjustmentFields
        if notes.editHistory.isEmpty {
            object.removeValue(forKey: "editHistory")
        } else {
            object["editHistory"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(notes.editHistory))
        }
        object["updatedAt"] = ISO8601DateFormatter().string(from: Date())
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: Self.sidecar(for: photo), options: .atomic)
        return NotesSnapshot(notes: notes, revision: data)
    }
}

enum PhotoFormatFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all, raw, jpeg, heic, tiff, png, video, other
    nonisolated var id: String { rawValue }
    nonisolated var title: String { self == .all ? "All Formats" : self == .video ? "Video" : rawValue.uppercased() }
    nonisolated func matches(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        let raw = ["nef", "nrw", "dng", "arw", "cr2", "cr3", "raf", "orf", "rw2", "pef", "srw"]
        switch self {
        case .all: return true
        case .raw: return raw.contains(ext)
        case .jpeg: return ["jpg", "jpeg"].contains(ext)
        case .heic: return ["heic", "heif", "hif"].contains(ext)
        case .tiff: return ["tif", "tiff"].contains(ext)
        case .png: return ext == "png"
        case .video: return PhotoScanner.isVideo(url)
        case .other: return !PhotoScanner.isVideo(url) && !raw.contains(ext) && !["jpg", "jpeg", "heic", "heif", "hif", "tif", "tiff", "png"].contains(ext)
        }
    }
}

struct NotesFilter: Codable, Sendable {
    var minimumRating = 0
    var flag: PhotoFlag?
    var format: PhotoFormatFilter = .all
    var keyword = ""
    var videoRole: VideoRole?
    var rejectedOnly = false
    nonisolated var active: Bool { minimumRating > 0 || rejectedOnly || flag != nil || format != .all || videoRole != nil || !keyword.isEmpty }
    nonisolated func matches(_ photo: PhotoFile, notes: PhotoNotes) -> Bool {
        notes.rating >= minimumRating && (!rejectedOnly || notes.isRejected) &&
        (flag == nil || (flag == .pick ? notes.isPick : flag == .reject ? notes.isRejected : notes.rating == 0 && !notes.isRejected)) && format.matches(photo.url) &&
        (videoRole == nil || (photo.isVideo && notes.videoRole == videoRole)) &&
        (keyword.isEmpty || notes.catalogKeywords.contains { $0.localizedCaseInsensitiveContains(keyword) })
    }
}


extension NotesStore {
    func changeKeywords(_ changes: [KeywordChange], access: URL) throws -> [URL: NotesSnapshot] {
        let scoped = access.startAccessingSecurityScopedResource()
        defer { if scoped { access.stopAccessingSecurityScopedResource() } }
        for change in changes {
            guard try Self.read(change.photo).revision == change.expected else { throw NotesError.conflict }
        }
        var written: [URL: NotesSnapshot] = [:]
        do {
            for change in changes {
                written[change.photo] = try save(change.notes, photo: change.photo, access: access, expected: change.expected)
            }
            return written
        } catch {
            var notRestored = 0
            for change in changes where written[change.photo] != nil {
                do {
                    guard try Self.read(change.photo).revision == written[change.photo]?.revision else {
                        notRestored += 1; continue
                    }
                    if let original = change.expected { try original.write(to: Self.sidecar(for: change.photo), options: .atomic) }
                    else { try FileManager.default.removeItem(at: Self.sidecar(for: change.photo)) }
                } catch { notRestored += 1 }
            }
            if notRestored > 0 {
                throw NSError(domain: "fStop", code: 2, userInfo: [NSLocalizedDescriptionKey:
                    "Keyword changes could not finish. \(notRestored) photos changed again and need review. Refresh the library before retrying."])
            }
            throw error
        }
    }
}
