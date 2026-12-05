import SwiftUI

enum DevelopHistorySelection: Equatable {
    case original
    case existing
    case step(UUID)
}

struct DevelopView: View {
    @ObservedObject var library: LibraryModel
    @State private var filmstripAnchor: URL?
    @State private var actualPixels = false
    @State private var historyVisible = false
    @Binding var rendered: DevelopImage?
    let publishing: Bool
    @EnvironmentObject private var settings: DevelopSettings
    @State private var renderedPhoto: PhotoFile?
    @State private var renderedAdjustments = PhotoAdjustments()
    @State private var loading = false
    @State private var failed = false
    private var photo: PhotoFile? { library.photos.first { $0.id == library.selection.id } }
    private struct Request: Equatable { let photo: PhotoFile?; let full: Bool; let epoch: Int; let adjustments: PhotoAdjustments; let interactive: Bool }

    private var photoNotes: PhotoNotes { photo.map { library.draft(for: $0.id) } ?? PhotoNotes() }

    var body: some View {
        HStack(spacing: 0) {
            workspaceContent
            if historyVisible && !publishing {
                Divider()
                DevelopHistoryPanel(notes: photoNotes, hasPhoto: photo?.isVideo == false,
                                    selection: settings.historyPreview, select: selectHistory,
                                    draft: settings.historyDraft, edit: editHistory,
                                    finish: finishHistoryGroup,
                                    rewrite: { steps, destination in
                                        guard let photo else { return false }
                                        return library.rewriteEditHistory(for: photo.id, steps: steps, destination: destination)
                                    })
                    .frame(width: 244)
            }
        }
    }

    private var workspaceContent: some View {
        VStack(spacing: 0) {
                viewerBar
                Divider()
                ZStack {
                    Color(white: 0.09)
                    if let photo, photo.isVideo, let root = library.root, !library.libraryUnavailable {
                        VideoPreview(library: library, photo: photo, root: root).id(photo.id)
                    } else if let rendered {
                        DevelopCanvas(image: rendered.image, actualPixels: actualPixels, photoID: photo?.id ?? URL(fileURLWithPath: "/"), crop: !loading && renderedPhoto == photo ? settings.cropDraft : nil, cropChanged: { settings.cropDraft = $0 }, sample: sampleAction(rendered.image), redEyeRadius: settings.correctingRedEye ? settings.redEyeRadius : nil, redEyeDraft: settings.redEyeDraft, changeRedEyeDraft: { settings.redEyeDraft = $0 })
                    }
                    if library.libraryUnavailable {
                        ContentUnavailableView("Library Unavailable", systemImage: "externaldrive.badge.exclamationmark", description: Text("Reconnect the photo drive, then return to Library to check again."))
                    } else if photo == nil {
                        ContentUnavailableView("Select a Photo", systemImage: "photo", description: Text("Choose a photo in Library to begin developing."))
                    } else if failed {
                        ContentUnavailableView("Image Unavailable", systemImage: "photo.badge.exclamationmark", description: Text("macOS couldn’t decode this photo. Select another photo to continue."))
                    }
                    if loading && rendered == nil {
                        ProgressView(actualPixels ? "Loading full resolution…" : "Developing image…")
                            .padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contextMenu {
                    if let photo, photo.isVideo || renderedPhoto == photo {
                        ExternalEditorMenu(library: library, file: photo.url)
                        Button("Open in Finder") { library.revealInFinder(photo.url) }
                    }
                }
                Divider()
                filmstrip
            }
        .frame(minWidth: 460)
        .frame(minHeight: 500)
        .task(id: Request(photo: photo, full: actualPixels, epoch: library.thumbnailEpoch, adjustments: renderAdjustments, interactive: settings.interacting)) {
            if renderedPhoto != photo { rendered = nil }; failed = false
            guard let photo, !photo.isVideo, let root = library.root, !library.libraryUnavailable else { loading = false; return }
            loading = true
            let adjustments = renderAdjustments
            do { try await Task.sleep(for: .milliseconds(settings.interacting ? 16 : 60)) } catch { return }
            let result = await DevelopRenderer.shared.render(photo: photo, root: root, fullSize: actualPixels, adjustments: adjustments, interactive: settings.interacting)
            guard !Task.isCancelled else { return }
            rendered = result; renderedPhoto = photo; renderedAdjustments = adjustments; failed = result == nil; loading = false
        }
        .onChange(of: photoNotes.editHistory) { _, history in
            if case let .step(id) = settings.historyPreview, !history.contains(where: { $0.id == id }) {
                settings.historyDraft = nil; settings.historyPreview = nil
            }
        }
        .onChange(of: publishing) { _, _ in settings.historyDraft = nil; settings.historyPreview = nil }
        .onChange(of: photo?.id) { _, _ in settings.historyDraft = nil; settings.historyPreview = nil; settings.before = false; settings.pickingGray = false; settings.correctingRedEye = false; settings.cropDraft = nil }
        .onDisappear { settings.historyDraft = nil; settings.historyPreview = nil; settings.pickingGray = false; settings.correctingRedEye = false; settings.before = false; settings.cropDraft = nil; settings.interacting = false }
        .onKeyPress(.escape) {
            if settings.pickingGray {
                settings.pickingGray = false
                settings.error = nil
                return .handled
            }
            if settings.historyPreview != nil {
                settings.historyDraft = nil; settings.historyPreview = nil
                return .handled
            }
            if settings.redEyeDraft != nil {
                settings.redEyeDraft = nil
                return .handled
            }
            settings.pickingGray = false; settings.correctingRedEye = false; settings.cropDraft = nil; settings.interacting = false; return .handled }
    }

    private func select(_ photo: PhotoFile, modifiers: NSEvent.ModifierFlags) {
        library.beginUserNavigation()
        library.selection.select(photo.id, in: library.photos, extending: modifiers.contains(.shift), toggling: modifiers.contains(.command))
    }

    private func editHistory(_ step: DevelopHistoryStep, section: DevelopHistorySection, individual: Bool) {
        selectHistory(.step(step.id))
        settings.historyDraft = DevelopHistoryDraft(step: step.id, section: section,
                                                   original: step.adjustments, individualStep: individual, adjustments: step.adjustments)
    }

    private func finishHistoryGroup(_ apply: Bool) {
        if apply, let draft = settings.historyDraft, let photo, draft.adjustments != draft.original {
            guard library.updateHistoryGroup(for: photo.id, draft: draft) else { return }
        }
        selectHistory(apply ? nil : settings.historyPreview)
    }

    private func selectHistory(_ selection: DevelopHistorySelection?) {
        settings.historyDraft = nil
        settings.before = false
        settings.pickingGray = false
        settings.correctingRedEye = false
        settings.cropDraft = nil
        settings.historyPreview = selection
    }

    private var renderAdjustments: PhotoAdjustments {
        if settings.pickingGray { return PhotoAdjustments() }
        if let draft = settings.historyDraft { return draft.adjustments }
        let notes = photoNotes
        switch settings.historyPreview {
        case .original: return PhotoAdjustments()
        case .existing: return notes.adjustments
        case let .step(id):
            return notes.editHistory.first { $0.id == id }?.adjustments ?? notes.adjustments
        case nil: break
        }
        if settings.before { return PhotoAdjustments() }
        var values = notes.adjustments
        if settings.correctingRedEye {
            // The mouse places corrections in the original image geometry.
            values.clockwiseTurns = 0
            values.crop = PhotoCrop()
            values.distortion = 0
            if let draft = settings.redEyeDraft { values.redEyeSpots.append(draft) }
            return values
        }
        if let crop = settings.cropDraft { values.crop = crop.preview }
        return values
    }
    private func sampleAction(_ image: CGImage) -> ((CGPoint) -> Void)? {
        guard !loading, renderedPhoto == photo, renderedAdjustments.visual == renderAdjustments.visual else { return nil }
        if settings.pickingGray { return { sampleGray(image, point: $0) } }
        if settings.correctingRedEye && settings.redEyeDraft == nil { return { placePupil(at: $0) } }
        return nil
    }

    private func placePupil(at point: CGPoint) {
        guard let photo, !photo.isVideo else { return }
        let values = library.draft(for: photo.id).adjustments
        guard values.redEyeSpots.count < 32 else {
            settings.error = "This photo already has 32 red-eye corrections."
            return
        }
        settings.redEyeDraft = RedEyeSpot(x: point.x, y: point.y, radius: settings.redEyeRadius)
        settings.error = nil
    }

    private func sampleGray(_ image: CGImage, point: CGPoint) {
        guard let photo else { return }
        guard let gains = GrayBalance.gains(image: image, x: point.x, y: point.y) else {
            settings.error = "Choose a midtone gray area away from clipped highlights and deep shadows."; return
        }
        var values = settings.historyDraft?.adjustments ?? library.draft(for: photo.id).adjustments
        values.whiteBalance = .gray; values.redGain = gains.0; values.greenGain = gains.1; values.blueGain = gains.2
        if settings.historyDraft?.section == .whiteBalance {
            settings.historyDraft?.adjustments = values
        } else {
            library.setAdjustments(values, for: [photo.id], action: "Pick Gray")
        }
        settings.pickingGray = false; settings.error = nil
    }

    private var index: Int { library.photos.firstIndex { $0.id == library.selection.id } ?? 0 }
    private func move(_ offset: Int) {
        library.beginUserNavigation()
        library.selection.move(by: offset, in: library.photos)
    }

    private var viewerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(photo?.url.lastPathComponent ?? "Develop").font(.headline).lineLimit(1).truncationMode(.middle)
                Text(rendered.map { "\($0.status) · \($0.image.width) × \($0.image.height)" } ?? (loading ? "Loading image…" : "Original photos stay unchanged"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if loading { ProgressView().controlSize(.mini) }
            if settings.pickingGray {
                Text("Click neutral gray").font(.caption).foregroundStyle(.secondary)
                Button("Cancel") { settings.pickingGray = false }.keyboardShortcut(.cancelAction)
            }
            else if settings.correctingRedEye { Text(settings.redEyeDraft == nil ? "Click a red pupil" : "Drag to move or resize the circle").font(.caption.bold()) }
            else if settings.cropDraft != nil { Text("Crop Preview").font(.caption.bold()) }
            else if settings.before { Text("Before").font(.caption.bold()) }
            else if settings.isPreviewingHistory { Text("History Preview").font(.caption.bold()) }
            Spacer(minLength: 6)
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(index <= 0).keyboardShortcut(.leftArrow, modifiers: []).help("Select the previous photo or video (Left Arrow)")
            Button { move(1) } label: { Image(systemName: "chevron.right") }
                .disabled(index >= library.photos.count - 1).keyboardShortcut(.rightArrow, modifiers: []).help("Select the next photo or video (Right Arrow)")
            Picker("Zoom", selection: $actualPixels) {
                Text("Fit").tag(false)
                Text("100%").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 120)
                .disabled(photo == nil || photo?.isVideo == true || library.libraryUnavailable)
                .help("Fit the photo to the window or view it at 100% for pixel-level detail")
            Button(settings.before ? "Show After" : "Show Before", systemImage: "rectangle.lefthalf.inset.filled") {
                settings.historyDraft = nil; settings.historyPreview = nil
                settings.cropDraft = nil; settings.pickingGray = false; settings.correctingRedEye = false; settings.before.toggle()
            }.labelStyle(.iconOnly).disabled(photo == nil || photo?.isVideo == true)
                .tint(settings.before ? .accentColor : .primary)
                .help(settings.before ? "Show your adjustments" : "Show the original without adjustments")
            if !publishing {
                Button("Edit History", systemImage: "clock.arrow.circlepath") {
                    historyVisible.toggle()
                    if !historyVisible { settings.historyDraft = nil; settings.historyPreview = nil }
                }
                .labelStyle(.iconOnly)
                .tint(historyVisible ? .accentColor : .primary)
                .accessibilityValue(historyVisible ? "Shown" : "Hidden")
                .help(historyVisible ? "Hide Edit History" : "Show Edit History")
            }
        }.padding(12).frame(height: 64)
    }

    private var filmstrip: some View {
        VStack(spacing: 0) {
            HStack {
                Text(library.selectedFolder?.lastPathComponent ?? "Filmstrip").lineLimit(1)
                Spacer()
                Text("\(library.photos.count) photos · Library order & filters").foregroundStyle(.secondary)
            }.font(.caption).padding(.horizontal, 12).padding(.top, 8)
            ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(library.photos) { photo in
                            PhotoCell(photo: photo, root: library.root ?? photo.url.deletingLastPathComponent(),
                                      selected: library.selection.ids.contains(photo.id), height: 76,
                                      notes: library.draft(for: photo.id), cacheEpoch: library.thumbnailEpoch)
                                .frame(width: 112)
                                .contentShape(Rectangle())
                                .overlay {
                                    PhotoClickTarget { modifiers, _ in select(photo, modifiers: modifiers) }
                                        .accessibilityHidden(true)
                                }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction { select(photo, modifiers: []) }
                                .id(photo.id)
                                .contextMenu {
                                    ExternalEditorMenu(library: library, file: photo.url)
                                    Button("Open in Finder") { library.revealInFinder(photo.url) }
                                    Button("Select All") { library.selection.selectAll(in: library.photos) }
                                    Divider()
                                    AdjustmentContextMenu(library: library, photo: photo.id)
                                }
                        }
                    }.scrollTargetLayout().padding(10)
            }
            .scrollPosition(id: $filmstripAnchor, anchor: .center)
            .onChange(of: library.selection.id) { _, id in filmstripAnchor = id }
            .onChange(of: library.photos) { _, _ in filmstripAnchor = library.selection.id }
            .onAppear { filmstripAnchor = library.selection.id }
        }.frame(height: 142).background(.bar)
    }
}


private struct DevelopHistoryPanel: View {
    let notes: PhotoNotes
    let hasPhoto: Bool
    let selection: DevelopHistorySelection?
    let select: (DevelopHistorySelection?) -> Void
    let draft: DevelopHistoryDraft?
    let edit: (DevelopHistoryStep, DevelopHistorySection, Bool) -> Void
    let finish: (Bool) -> Void
    let rewrite: ([UUID], UUID?) -> Bool
    @State private var expanded: Set<UUID> = []
    private enum HistoryFocus: Hashable { case group(UUID), step(UUID) }
    @FocusState private var focusedStep: HistoryFocus?

    private func move(_ id: UUID, by offset: Int) -> KeyPress.Result {
        let steps = notes.editableHistory
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return .ignored }
        let target = index + offset
        if steps.indices.contains(target), rewrite([id], steps[target].id) {
            select(.step(id))
            focusedStep = .step(id)
        }
        return .handled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Edit History").font(.headline).padding(14)
            Divider()
            if let draft {
                HStack {
                    Text("Editing " + draft.section.rawValue).font(.caption)
                    Spacer()
                    Button("Cancel") { finish(false) }
                    Button("Apply") { finish(true) }
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.small)
                .padding(8)
                Divider()
            }
            if hasPhoto {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            row("Original", selection: .original)
                            if notes.editHistory.isEmpty && notes.adjustments != PhotoAdjustments() {
                                row("Existing Adjustments", selection: .existing)
                            }
                            if notes.editHistory.count != notes.editableHistory.count, let baseline = notes.editHistory.first {
                                row(baseline.title, selection: .step(baseline.id))
                            }
                            ForEach(notes.historyGroups) { group in
                                if group.section != nil {
                                    groupRow(group)
                                    if expanded.contains(group.id) {
                                        ForEach(group.steps) { step in
                                            historyRow(step).padding(.leading, 14).id(step.id)
                                        }
                                    }
                                } else if let step = group.steps.first {
                                    historyRow(step).id(step.id)
                                }
                            }
                            row("Current Image", selection: nil).id("current")
                        }.padding(8).disabled(draft != nil)
                    }
                    .onChange(of: notes.editHistory.map(\.id)) { _, _ in
                        if case let .step(id) = selection { scroll.scrollTo(id) }
                        else if selection == nil { scroll.scrollTo("current", anchor: .bottom) }
                    }
                    .onAppear { scroll.scrollTo("current", anchor: .bottom) }
                }
            } else {
                Text("Select a photo to see its edit history.")
                    .font(.callout).foregroundStyle(.secondary).padding(14)
                Spacer()
            }
        }.frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color("WorkspaceChrome"))
    }

    private func groupRow(_ group: DevelopHistoryGroup) -> some View {
        let ids = group.steps.map(\.id)
        let last = ids.last!
        let title = group.section?.rawValue ?? ""
        let selected = ids.contains { selection == .step($0) }
        return HStack(spacing: 5) {
            Button(expanded.contains(group.id) ? "Collapse \(title)" : "Expand \(title)",
                   systemImage: expanded.contains(group.id) ? "chevron.down" : "chevron.right") {
                if !expanded.insert(group.id).inserted { expanded.remove(group.id) }
            }.labelStyle(.iconOnly).buttonStyle(.plain)
            Button {
                select(.step(last))
                focusedStep = .group(group.id)
            } label: {
                HStack(spacing: 4) {
                    Text(title).lineLimit(1)
                    Text("\(ids.count)").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable()
            .focused($focusedStep, equals: .group(group.id))
            .onKeyPress(.upArrow, phases: [.down, .repeat]) { _ in moveGroup(group, by: -1) }
            .onKeyPress(.downArrow, phases: [.down, .repeat]) { _ in moveGroup(group, by: 1) }

            Button("Edit \(title)", systemImage: "pencil") {
                if let section = group.section, let step = group.steps.last { edit(step, section, false) }
            }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Edit using the \(title) controls")
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary).frame(width: 19, height: 21)
                .contentShape(Rectangle())
                .draggable(ids.map(\.uuidString).joined(separator: ","))
                .help("Drag to reorder this group")
            Button("Delete \(title) group", systemImage: "trash") {
                if rewrite(ids, nil), selected { select(nil) }
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(selected ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { values, _ in
            guard let source = draggedSteps(values), let first = source.first else { return false }
            let order = notes.editableHistory.map(\.id)
            guard let sourceIndex = order.firstIndex(of: first), let targetIndex = order.firstIndex(of: group.id) else { return false }
            guard rewrite(source, sourceIndex < targetIndex ? last : group.id) else { return false }
            if let end = source.last { select(.step(end)) }
            return true
        }
    }

    private func moveGroup(_ group: DevelopHistoryGroup, by offset: Int) -> KeyPress.Result {
        let groups = notes.historyGroups
        if let index = groups.firstIndex(where: { $0.id == group.id }), groups.indices.contains(index + offset) {
            let target = groups[index + offset]
            let destination = offset > 0 ? target.steps.last?.id : target.id
            if let destination, rewrite(group.steps.map(\.id), destination) {
                if let last = group.steps.last { select(.step(last.id)) }
                focusedStep = .group(group.id)
            }
        }
        return .handled
    }

    private func draggedSteps(_ values: [String]) -> [UUID]? {
        guard values.count == 1 else { return nil }
        let parts = values[0].split(separator: ",")
        let ids = parts.compactMap { UUID(uuidString: String($0)) }
        return ids.isEmpty || ids.count != parts.count ? nil : ids
    }

    private func historyRow(_ step: DevelopHistoryStep) -> some View {
        HStack(spacing: 6) {
            Button {
                select(.step(step.id))
                focusedStep = .step(step.id)
            } label: {
                Text(step.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable()
            .focused($focusedStep, equals: .step(step.id))
            .onKeyPress(.upArrow, phases: [.down, .repeat]) { _ in move(step.id, by: -1) }
            .onKeyPress(.downArrow, phases: [.down, .repeat]) { _ in move(step.id, by: 1) }
            .accessibilityAddTraits(selection == .step(step.id) ? .isSelected : [])

            if let section = DevelopHistorySection(action: step.title) {
                Button("Edit \(step.title)", systemImage: "pencil") { edit(step, section, true) }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 21)
                .contentShape(Rectangle())
                .draggable(step.id.uuidString)
                .help("Drag to reorder")
            Button("Delete \(step.title)", systemImage: "trash") {
                if rewrite([step.id], nil), selection == .step(step.id) { select(nil) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .frame(width: 20)
            .help("Delete this edit")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(selection == .step(step.id) ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { values, _ in
            guard let ids = draggedSteps(values), let id = ids.last, rewrite(ids, step.id) else { return false }
            select(.step(id))
            focusedStep = .step(id)
            return true
        }
    }

    private func row(_ title: String, selection rowSelection: DevelopHistorySelection?) -> some View {
        let selected = selection == rowSelection
        return Button { select(rowSelection) } label: {
            HStack {
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                if selected { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(selected ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
