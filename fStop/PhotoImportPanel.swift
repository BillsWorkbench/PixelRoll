import SwiftUI

struct PhotoImportPanel: View {
    @ObservedObject var library: LibraryModel
    let request: PhotoImportRequest
    @Binding var selection: Set<URL>
    @Binding var duplicates: Set<URL>
    @Binding var isCopying: Bool
    @Binding var isCheckingDuplicates: Bool
    let dismiss: () -> Void
    let didImport: (ImportReport) -> Void

    @State private var photos: [ImportPhoto]?
    @State private var useCaptureDates = true
    @State private var manualDate = Date()
    @State private var event = ""
    @State private var folders: [String: [String]] = [:]
    @State private var existing: [String: String] = [:]
    @State private var report: ImportReport?
    @State private var duplicateResult: ImportDuplicateResult?

    private var root: URL { request.root }
    private var access: URL { request.access }
    private var selectedPhotos: [ImportPhoto] { photos?.filter { selection.contains($0.url) } ?? [] }
    private var missingDates: Int { selectedPhotos.filter { $0.captureDay == nil }.count }
    private var needsManualDate: Bool { !selectedPhotos.isEmpty && (!useCaptureDates || missingDates > 0) }
    private var manualDay: String? { needsManualDate ? PhotoImporter.day(manualDate) : nil }
    private var days: Set<String> {
        var dates = useCaptureDates ? Set(selectedPhotos.compactMap(\.captureDay)) : []
        if let manualDay { dates.insert(manualDay) }
        return dates
    }

    var body: some View {
        ScrollView {
            options
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task {
            let inspected = await PhotoImporter.shared.inspect(request.urls, sourceFolder: request.sourceFolder)
            if !Task.isCancelled { photos = inspected }
        }
        .task(id: days) {
            let results = await PhotoImporter.shared.existingFolders(for: days, root: access)
            guard !Task.isCancelled else { return }
            folders = results
            existing = existing.filter { results[$0.key]?.contains($0.value) == true }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Photos").font(.title2)
            Label(request.sourceFolder.lastPathComponent, systemImage: "folder")
                .help(request.sourceFolder.path)
            if request.unreadableItems > 0 {
                Text("Some items in this folder couldn’t be read.").foregroundStyle(.secondary)
            }
            if let report {
                Text("\(report.copied) copied · \(report.duplicates) duplicates skipped · \(report.renamed) renamed")
                if !report.failures.isEmpty {
                    Text("\(report.failures.count) couldn’t be imported").font(.headline)
                    Text(report.failures.joined(separator: "\n"))
                        .textSelection(.enabled)
                }
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            } else if isCopying {
                ProgressView("Importing photos and videos…")
            } else if let photos {
                if photos.isEmpty {
                    Text("No supported photos or videos were found in this folder.").foregroundStyle(.secondary)
                    Button("Choose Another Source") { dismiss() }.keyboardShortcut(.cancelAction)
                } else {
                    reviewOptions(total: photos.count)
                }
            } else {
                ProgressView("Reading capture dates…")
            }
        }
    }

    private func reviewOptions(total: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(selection.count) of \(total) selected")
            if isCheckingDuplicates {
                ProgressView("Checking the library for duplicates…")
            } else {
                Button("Check for Duplicates", action: checkDuplicates)
                    .help("Find byte-for-byte matches in other library folders")
                    .disabled(library.root != root || library.libraryUnavailable)
                if let duplicateResult {
                    Text(duplicateResult.matches.isEmpty ? "No duplicates found." :
                        "\(duplicateResult.matches.count) already in the library. Matches were unchecked.")
                        .foregroundStyle(.secondary)
                    if duplicateResult.unreadableItems > 0 {
                        Text("Some files couldn’t be checked.").foregroundStyle(.secondary)
                    }
                }
            }
            Toggle("Use capture dates", isOn: $useCaptureDates)
            if needsManualDate {
                DatePicker(useCaptureDates ? "Fallback date" : "Import date", selection: $manualDate, displayedComponents: .date)
                if useCaptureDates {
                    Text(missingDates == 1 ? "One photo has no capture date and will use this date." :
                        "\(missingDates) items have no capture date and will use this date.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            TextField("Event name (optional)", text: $event)
            if days.contains(where: { folders[$0]?.isEmpty == false }) {
                ForEach(days.sorted(), id: \.self) { day in
                    if let names = folders[day], !names.isEmpty {
                        Picker(day, selection: Binding(
                            get: { existing[day] ?? "" },
                            set: { existing[day] = $0.isEmpty ? nil : $0 }
                        )) {
                            Text("Use date and event name").tag("")
                            ForEach(names, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }
            }
            if let day = days.min() {
                let name = event.trimmingCharacters(in: .whitespacesAndNewlines)
                let folder = existing[day] ?? (name.isEmpty ? day : "\(day) \(name)")
                LabeledContent("Destination") {
                    Text("\(root.lastPathComponent) / \(day.prefix(4)) / \(folder)")
                        .multilineTextAlignment(.trailing)
                }
                if days.count > 1 {
                    Text("Plus \(days.count - 1) other dated folders.").foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    .disabled(isCheckingDuplicates)
                Button("Import Photos") { copy(selectedPhotos) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection.isEmpty || isCheckingDuplicates || library.root != root || library.libraryUnavailable)
            }
            if selection.isEmpty {
                Text("Select a photo to import.").foregroundStyle(.secondary)
            }
        }
    }

    private func checkDuplicates() {
        isCheckingDuplicates = true
        Task {
            defer { isCheckingDuplicates = false }
            let result = await PhotoImporter.shared.findDuplicates(request.urls, library: root, sourceFolder: request.sourceFolder)
            guard library.root == root else { return }
            duplicateResult = result
            duplicates = result.matches
            selection.subtract(result.matches)
        }
    }

    private func copy(_ photos: [ImportPhoto]) {
        isCopying = true
        let capture = useCaptureDates
        let date = manualDay
        let eventName = event
        let destinations = existing
        Task {
            let result = await PhotoImporter.shared.copy(photos, into: root, access: access,
                                                         useCaptureDates: capture, manualDay: date,
                                                         event: eventName, existing: destinations,
                                                         sourceFolder: request.sourceFolder)
            isCopying = false
            if result.firstImportedPhoto != nil, library.root == root {
                didImport(result)
            } else {
                report = result
            }
        }
    }
}

struct PhotoImportRequest: Identifiable {
    let id = UUID()
    let root: URL
    let access: URL
    let urls: [URL]
    let sourceFolder: URL
    let unreadableItems: Int
}

struct PhotoImportPreview: View {
    let urls: [URL]
    let sourceFolder: URL?
    let isScanning: Bool
    @Binding var selection: Set<URL>
    let duplicates: Set<URL>
    let selectionLocked: Bool

    var body: some View {
        if isScanning {
            ProgressView("Finding photos and videos…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if urls.isEmpty {
            ContentUnavailableView("No Media Selected", systemImage: "photo.on.rectangle.angled",
                                   description: Text("Choose a folder in the Import panel to review its photos and videos here."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 18)], spacing: 18) {
                    ForEach(urls, id: \.self) { url in
                        ImportPreviewTile(url: url, source: sourceFolder ?? url, selected: Binding(
                            get: { selection.contains(url) },
                            set: { if $0 { selection.insert(url) } else { selection.remove(url) } }
                        ), isDuplicate: duplicates.contains(url))
                        .disabled(selectionLocked)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct ImportPreviewTile: View {
    let url: URL
    let source: URL
    @Binding var selected: Bool
    let isDuplicate: Bool
    @State private var image: CGImage?
    @State private var finished = false

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit().padding(6)
                } else if finished {
                    Image(systemName: PhotoScanner.isVideo(url) ? "film" : "photo.badge.exclamationmark").foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(height: 100)
            .overlay(alignment: .bottomTrailing) {
                Toggle("Include \(url.lastPathComponent)", isOn: $selected)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .padding(4)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                    .padding(5)
            }
            Text(url.lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle)
            if isDuplicate {
                Text("Already in library")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .help(url.lastPathComponent)
        .task(id: url) {
            let thumbnail = await ThumbnailService.shared.thumbnail(for: url, root: source)
            guard !Task.isCancelled else { return }
            image = thumbnail
            finished = true
        }
    }
}
