import Foundation
import CoreGraphics
import CoreImage

@MainActor enum AdjustmentChecks {
    static func run(base: URL, imageData: Data) async throws {
        let root = base.appendingPathComponent("Editing")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let first = root.appendingPathComponent("First.jpg"), second = root.appendingPathComponent("Second.jpg")
        try imageData.write(to: first); try imageData.write(to: second)
        var notes = PhotoNotes(rating: 4, keywords: ["Travel"], caption: "Keep caption")
        var adjustments = PhotoAdjustments(); adjustments.exposure = 1.25; adjustments.contrast = 12; adjustments.shadows = 20
        adjustments.whiteBalance = .custom; adjustments.temperature = 7200; adjustments.tint = 8
        adjustments.sharpening = 45; adjustments.luminanceNoise = 25; adjustments.colorNoise = 35
        adjustments.crop = PhotoCrop(x: 0.1, y: 0.1, width: 0.7, height: 0.8, angle: 3, aspect: .free)
        adjustments.texture = 25; adjustments.clarity = -20; adjustments.dehaze = 15
        adjustments.lensProfile = .disabled; adjustments.distortion = 12; adjustments.vignette = 15
        adjustments.redFringe = 2.5; adjustments.blueFringe = -1.5
        notes.adjustments = adjustments
        let saved = try await NotesStore.shared.save(notes, photo: first, access: root, expected: nil)
        let read = try NotesStore.read(first)
        precondition(read.notes == notes)
        var object = try JSONSerialization.jsonObject(with: saved.revision!) as! [String: Any]
        var fields = object["adjustments"] as! [String: Any]; fields["futureAdjustment"] = 42
        object["adjustments"] = fields
        try JSONSerialization.data(withJSONObject: object).write(to: NotesStore.sidecar(for: first))
        let unknown = try NotesStore.read(first)
        var reset = unknown.notes; reset.adjustments = PhotoAdjustments()
        let resetSaved = try await NotesStore.shared.save(reset, photo: first, access: root, expected: unknown.revision)
        let resetObject = try JSONSerialization.jsonObject(with: resetSaved.revision!) as! [String: Any]
        precondition((resetObject["adjustments"] as! [String: Any])["futureAdjustment"] as? Int == 42)
        object.removeValue(forKey: "adjustments")
        try JSONSerialization.data(withJSONObject: object).write(to: NotesStore.sidecar(for: first))
        let legacy = try NotesStore.read(first)
        precondition(legacy.notes.adjustments == PhotoAdjustments())
        var invalid = adjustments; invalid.exposure = 100
        var invalidNotes = notes; invalidNotes.adjustments = invalid
        do { _ = try await NotesStore.shared.save(invalidNotes, photo: second, access: root, expected: nil); preconditionFailure("Invalid adjustments accepted") }
        catch { precondition(error is NotesError) }
        print("PASS: adjustment sidecar round trip, legacy defaults, unknown adjustment preservation, range validation and reset")

        let presets = PresetStore()
        let empty = try await presets.read(root: root)
        let preset = DevelopPreset(name: "Warm Travel", adjustments: adjustments)
        let stored = try await presets.save([preset], root: root, expected: empty.revision)
        let oldPresetURL = root.appendingPathComponent(".pixelroll-presets.json")
        try FileManager.default.moveItem(at: PresetStore.url(root), to: oldPresetURL)
        let fresh = try await PresetStore().read(root: root)
        precondition(fresh.presets == [preset])
        do { _ = try await presets.save([], root: root, expected: nil); preconditionFailure("Preset conflict ignored") } catch { precondition(error is NotesError) }
        _ = try await presets.save([DevelopPreset(id: preset.id, name: preset.name, adjustments: PhotoAdjustments())], root: root, expected: stored.revision)
        let renamedPresets = try await presets.read(root: root)
        precondition(renamedPresets.presets.first?.adjustments == PhotoAdjustments())
        let untouchedOldPreset = try Data(contentsOf: oldPresetURL)
        precondition(untouchedOldPreset == stored.revision)
        print("PASS: portable presets read legacy files, save under the new name and protect concurrent writes")

        let suite = "fStop.adjustments.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryModel(defaults: defaults)
        let undo = UndoManager(); undo.groupsByEvent = false; model.undoManager = undo
        model.open(root)
        for _ in 0..<400 { if !model.isScanning { break }; try await Task.sleep(for: .milliseconds(20)) }
        precondition(model.photos.count == 2)
        let firstID = model.photos.first { $0.url.lastPathComponent == "First.jpg" }!.id
        let secondID = model.photos.first { $0.url.lastPathComponent == "Second.jpg" }!.id
        undo.beginUndoGrouping()
        model.setAdjustments(adjustments, for: [firstID, secondID], action: "Paste Adjustments")
        undo.endUndoGrouping()
        precondition(model.draft(for: firstID).adjustments == adjustments && model.draft(for: secondID).adjustments == adjustments)
        precondition(model.draft(for: firstID).caption == "Keep caption" && model.draft(for: secondID).rating == 0)
        undo.undo()
        precondition(model.draft(for: firstID).adjustments == PhotoAdjustments() && model.draft(for: secondID).adjustments == PhotoAdjustments())
        undo.redo()
        for _ in 0..<400 { if model.currentPendingIDs.isEmpty { break }; try await Task.sleep(for: .milliseconds(20)) }
        precondition(model.currentPendingIDs.isEmpty)
        let reopened = try NotesStore.read(second)
        precondition(reopened.notes.adjustments == adjustments)
        precondition(reopened.notes.editHistory.map(\.title) == ["Paste Adjustments"])
        print("PASS: batch adjustment paste preserves notes, grouped undo/redo and automatic sidecar saving")

        let renderer = DevelopRenderer()
        let original = await renderer.render(photo: PhotoFile(url: first), root: root, fullSize: false)!
        undo.beginUndoGrouping()
        model.rotatePhotoClockwise(firstID)
        undo.endUndoGrouping()
        let rotatedCrop = model.draft(for: firstID).adjustments
        precondition(rotatedCrop.clockwiseTurns == 1 && rotatedCrop.crop.width == adjustments.crop.height)
        precondition(rotatedCrop.crop.height == adjustments.crop.width && rotatedCrop.exposure == adjustments.exposure)
        precondition(model.draft(for: firstID).editHistory.map(\.title) == ["Paste Adjustments", "Rotate Clockwise"])
        undo.undo()
        precondition(model.draft(for: firstID).adjustments == adjustments)
        precondition(model.draft(for: firstID).editHistory.map(\.title) == ["Paste Adjustments"])
        undo.redo()
        precondition(model.draft(for: firstID).editHistory.last?.adjustments == rotatedCrop)
        undo.undo()

        var quarterTurn = PhotoAdjustments()
        quarterTurn.clockwiseTurns = 1
        let rotated = await renderer.render(photo: PhotoFile(url: first), root: root, fullSize: false, adjustments: quarterTurn)!
        precondition(rotated.image.width == original.image.height && rotated.image.height == original.image.width)
        precondition(try! JSONDecoder().decode(PhotoAdjustments.self, from: JSONEncoder().encode(quarterTurn)) == quarterTurn)
        print("PASS: Library rotation swaps dimensions, retains crop and exposure, supports undo and round-trips through JSON")

        var redEye = PhotoAdjustments()
        redEye.redEyeSpots = [RedEyeSpot(x: 0.5, y: 0.5, radius: 0.075)]
        let red = CIImage(color: CIColor(red: 1, green: 0.2, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
        let corrected = DevelopRenderer.adjust(red, settings: redEye, raw: false)
        let context = CIContext()
        var pupil = [UInt8](repeating: 0, count: 4)
        var outside = pupil
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        context.render(corrected, toBitmap: &pupil, rowBytes: 4, bounds: CGRect(x: 16, y: 16, width: 1, height: 1), format: .RGBA8, colorSpace: colorSpace)
        context.render(corrected, toBitmap: &outside, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: colorSpace)
        precondition(abs(Int(pupil[0]) - Int(pupil[1])) < 10 && outside[0] > outside[1] + 100)
        redEye.redEyeSpots[0].darkening = 0.8
        let darkened = DevelopRenderer.adjust(red, settings: redEye, raw: false)
        var darkPupil = [UInt8](repeating: 0, count: 4)
        var darkOutside = darkPupil
        context.render(darkened, toBitmap: &darkPupil, rowBytes: 4, bounds: CGRect(x: 16, y: 16, width: 1, height: 1), format: .RGBA8, colorSpace: colorSpace)
        context.render(darkened, toBitmap: &darkOutside, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: colorSpace)
        precondition(darkPupil[1] < pupil[1] && darkOutside == outside)
        let oldSpot = try JSONDecoder().decode(RedEyeSpot.self, from: Data(#"{"x":0.5,"y":0.5,"radius":0.02}"#.utf8))
        precondition(oldSpot.valid && oldSpot.darkening == nil)
        let redEyeRoundTrip = try JSONDecoder().decode(PhotoAdjustments.self, from: JSONEncoder().encode(redEye))
        precondition(redEyeRoundTrip == redEye)
        print("PASS: red-eye correction neutralizes selected pixels, preserves outside pixels, and round-trips")

        let changed = await renderer.render(photo: PhotoFile(url: first), root: root, fullSize: false, adjustments: adjustments)!
        precondition(original.histogram != changed.histogram && original.image.width > changed.image.width)
        for key in [\PhotoAdjustments.exposure, \.contrast, \.highlights, \.shadows, \.whites, \.blacks, \.temperature, \.tint] {
            var one = PhotoAdjustments()
            one[keyPath: key] = key == \.exposure ? 1 : key == \.temperature ? 8500 : 40
            if key == \.temperature || key == \.tint { one.whiteBalance = .custom }
            let result = await renderer.render(photo: PhotoFile(url: first), root: root, fullSize: false, adjustments: one)!
            precondition(result.histogram != original.histogram, "Each active control must affect pixels")
        }
        let before = await renderer.render(photo: PhotoFile(url: first), root: root, fullSize: false)!
        precondition(before.histogram == original.histogram)
        let color = CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        color.setFillColor(CGColor(red: 0.6, green: 0.4, blue: 0.3, alpha: 1)); color.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        let gains = GrayBalance.gains(image: color.makeImage()!, x: 0.5, y: 0.5)!
        precondition(gains.0 < gains.1 && gains.1 < gains.2)
        color.setFillColor(CGColor(gray: 0, alpha: 1)); color.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        precondition(GrayBalance.gains(image: color.makeImage()!, x: 0.5, y: 0.5) == nil)
        let firstBytes = try Data(contentsOf: first), secondBytes = try Data(contentsOf: second)
        precondition(firstBytes == imageData && secondBytes == imageData)
        print("PASS: adjustments change rendered pixels/histogram, before restores baseline, gray sampling corrects channel bias, originals unchanged")

        let historyFile = root.appendingPathComponent("History.jpg")
        try imageData.write(to: historyFile)
        var existing = PhotoAdjustments()
        existing.exposure = 1
        var history = PhotoNotes(adjustments: existing)
        let prior = try await NotesStore.shared.save(history, photo: historyFile, access: root, expected: nil)
        precondition(prior.notes.editHistory.isEmpty)
        let slider = UUID()
        var current = existing
        for exposure in [1.2, 1.4, 1.8] {
            current.exposure = exposure
            history.recordAdjustments(current, action: "Exposure", group: slider)
        }
        current.clockwiseTurns = 1
        history.recordAdjustments(current, action: "Rotate Clockwise")
        _ = try await NotesStore.shared.save(history, photo: historyFile, access: root, expected: prior.revision)
        let savedHistory = try NotesStore.read(historyFile)
        precondition(savedHistory.notes == history)
        precondition(history.editHistory.map(\.title) == ["Existing Adjustments", "Exposure", "Rotate Clockwise"])
        precondition(history.editHistory.map { $0.adjustments.exposure } == [1, 1.8, 1.8])
        let file = PhotoFile(url: historyFile)
        let earlier = await renderer.render(photo: file, root: root, fullSize: false, adjustments: history.editHistory[1].adjustments)!
        let latest = await renderer.render(photo: file, root: root, fullSize: false, adjustments: history.adjustments)!
        precondition(earlier.image.width == latest.image.height && earlier.image.height == latest.image.width)
        let afterPreview = try NotesStore.read(historyFile)
        precondition(afterPreview == savedHistory)
        print("PASS: ordered edit history, legacy starting state, grouped slider steps, reopen, undo/redo and read-only historical renders")

        // Moving a repeated adjustment after another step changes which value wins.
        var reordered = savedHistory.notes
        let exposure = reordered.editHistory[1].id
        var later = reordered.adjustments
        later.exposure = 2.5
        reordered.recordAdjustments(later, action: "Exposure Again")
        let laterID = reordered.editHistory.last!.id
        try reordered.rewriteHistory(exposure, destination: laterID)
        precondition(reordered.editHistory.last?.id == exposure && reordered.adjustments.exposure == 1.8)
        precondition(reordered.adjustments.clockwiseTurns == 1 && reordered.editHistory.first?.adjustments == existing)

        // Persist patches so an operation remains reversible even if it was a no-op in an intermediate order.
        let reorderedSave = try await NotesStore.shared.save(reordered, photo: historyFile, access: root, expected: savedHistory.revision)
        reordered = try NotesStore.read(historyFile).notes
        let rotation = reordered.editHistory.first { $0.title == "Rotate Clockwise" }!.id
        try reordered.rewriteHistory(exposure, destination: rotation)
        precondition(reordered.adjustments.exposure == 2.5)
        try reordered.rewriteHistory(laterID, destination: nil)
        precondition(reordered.adjustments.exposure == 1.8 && reordered.adjustments.clockwiseTurns == 1)
        try reordered.rewriteHistory(exposure, destination: nil)
        precondition(reordered.adjustments.exposure == existing.exposure && reordered.adjustments.clockwiseTurns == 1)
        _ = try await NotesStore.shared.save(reordered, photo: historyFile, access: root, expected: reorderedSave.revision)
        let afterDelete = try NotesStore.read(historyFile)
        precondition(afterDelete.notes == reordered)
        print("PASS: history reorder, deletion, legacy baseline, and operation persistence across reopen")


        var grouped = PhotoNotes()
        var groupValues = PhotoAdjustments()
        for value in [0.25, 0.5, 0.75, 1, 1.25] {
            groupValues.exposure = value
            grouped.recordAdjustments(groupValues, action: "Exposure")
        }
        groupValues.texture = 10
        grouped.recordAdjustments(groupValues, action: "Texture")
        groupValues.exposure = 2
        grouped.recordAdjustments(groupValues, action: "Exposure")
        precondition(grouped.historyGroups.map(\.section) == [.tone, .presence, .tone])
        precondition(grouped.historyGroups.map { $0.steps.count } == [5, 1, 1])
        let individual = grouped.editableHistory[0]
        var editedStep = individual.adjustments
        editedStep.exposure = 0.35
        try grouped.editHistoryGroup(endingAt: individual.id, section: .tone,
                                     original: individual.adjustments, updated: editedStep, individualStep: true)
        precondition(grouped.editableHistory.count == 7 && grouped.editableHistory[0].adjustments.exposure == 0.35)
        precondition(grouped.adjustments.exposure == 2)
        let firstTone = grouped.historyGroups[0]
        let endpoint = firstTone.steps.last!
        var editedTone = endpoint.adjustments
        editedTone.shadows = 12
        editedTone.exposure = 1.5
        try grouped.editHistoryGroup(endingAt: endpoint.id, section: .tone,
                                     original: endpoint.adjustments, updated: editedTone)
        precondition(grouped.historyGroups[0].steps.count == 6)
        precondition(grouped.historyGroups[0].steps.last?.adjustments == editedTone)
        precondition(grouped.adjustments.exposure == 2 && grouped.adjustments.shadows == 12 && grouped.adjustments.texture == 10)
        let moving = grouped.historyGroups[0].steps.map(\.id)
        try grouped.rewriteHistory(moving, destination: grouped.historyGroups[1].id)
        precondition(Array(grouped.editableHistory.dropFirst().prefix(moving.count)).map(\.id) == moving)
        precondition(grouped.adjustments.exposure == 2 && grouped.adjustments.shadows == 12)
        print("PASS: consecutive Develop groups, in-place group editing, later override, and moving grouped steps together")
    }
}
