import SwiftUI

struct FolderSidebar: View {
    @ObservedObject var library: LibraryModel
    var focused: FocusState<Bool>.Binding
    let showOnMap: (URL) -> Void
    @State private var mergeRequest: MergeFolderRequest?

    private struct MergeFolderRequest: Identifiable {
        let source: URL
        let destinations: [URL]
        let preferred: URL
        var id: URL { source }
    }

    private var rows: [VisibleFolder] { library.folderTree?.visibleRows(expanded: library.expandedFolders) ?? [] }

    var body: some View {
        ScrollViewReader { scroll in
            List {
                Section("Folders") {
                    if library.folderTree != nil {
                        ForEach(rows) { row in
                            folderRow(row)
                        }
                    } else if library.isScanning {
                        ProgressView("Finding folders…")
                    } else {
                        Text("Open a photo folder to get started.").foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.sidebar)
            .focusable()
            .focused(focused)
            .onKeyPress(.upArrow) { move(-1) }
            .onKeyPress(.downArrow) { move(1) }
            .onChange(of: library.selectedFolder) { _, folder in
                if let folder { scroll.scrollTo(folder) }
            }
            .disabled(library.isScanning)
            .onChange(of: library.highlightedFolder) { _, folder in
                if let folder { scroll.scrollTo(folder) }
            }
            .onChange(of: library.expandedFolders) { _, _ in
                if let folder = library.highlightedFolder { scroll.scrollTo(folder) }
            }
        }
        .sheet(item: $mergeRequest) { request in
            MergeFolderSheet(source: request.source, destinations: request.destinations, preferred: request.preferred,
                             library: library)
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 250, max: 380)
    }

    private func move(_ offset: Int) -> KeyPress.Result {
        let visible = rows
        guard !library.isScanning, !visible.isEmpty else { return .ignored }
        let current = visible.firstIndex { $0.folder.url.path == library.selectedFolder?.path }
        let next = current.map { $0 + offset } ?? (offset > 0 ? 0 : visible.count - 1)
        if visible.indices.contains(next) {
            library.selectFolder(visible[next].folder.url)
        }
        return .handled
    }

    private func startMerge(_ source: URL) {
        guard let root = library.root, let tree = library.folderTree else { return }
        func folders(_ folder: PhotoFolder) -> [URL] {
            [folder.url] + (folder.children ?? []).flatMap(folders)
        }
        let destinations = folders(tree).filter { FolderMerger.canMerge(source: source, into: $0, library: root) }
        guard let fallback = destinations.first else { return }
        let visible = rows.map(\.folder.url)
        let previous = visible.firstIndex(of: source).flatMap { $0 > 0 ? visible[$0 - 1] : nil }
        mergeRequest = MergeFolderRequest(source: source, destinations: destinations,
                                          preferred: previous.flatMap { destinations.contains($0) ? $0 : nil } ?? fallback)
    }

    private func folderRow(_ row: VisibleFolder) -> some View {
        let folder = row.folder
        let browsing = library.selectedFolder?.path == folder.url.path
        let containsPhoto = library.highlightedFolder?.path == folder.url.path
        return HStack(spacing: 6) {
            if folder.children != nil {
                Button {
                    if library.expandedFolders.contains(folder.id) {
                        library.expandedFolders.remove(folder.id)
                    } else {
                        library.expandedFolders.insert(folder.id)
                    }
                } label: {
                    Image(systemName: library.expandedFolders.contains(folder.id) ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold)).frame(width: 14, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel((library.expandedFolders.contains(folder.id) ? "Collapse " : "Expand ") + folder.url.lastPathComponent)
            } else {
                Color.clear.frame(width: 14, height: 24)
            }
            Button {
                focused.wrappedValue = true
                library.selectFolder(folder.url)
            } label: {
                HStack(spacing: 6) {
                    Label(folder.url.lastPathComponent.isEmpty ? folder.url.path : folder.url.lastPathComponent, systemImage: "folder")
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if containsPhoto {
                        Image(systemName: "photo").font(.caption)
                            .help("Contains the selected photo")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Browse " + folder.url.lastPathComponent)
            .accessibilityValue(browsing ? "Selected browsing folder" : (containsPhoto ? "Contains selected photo" : ""))
            .help("Browse and search " + folder.url.path + " and its subfolders")
        }
        .padding(.leading, CGFloat(row.depth) * 14)
        .listRowBackground(browsing ? Color.accentColor.opacity(0.2) : (containsPhoto ? Color.accentColor.opacity(0.08) : Color.clear))
        .contextMenu {
            Button("Rename Folder…") { library.requestRename(folder.url) }
                .disabled(library.libraryUnavailable || library.isScanning || !library.savingNoteIDs.isEmpty)
            Button("Merge Into…") { startMerge(folder.url) }
                .disabled(library.libraryUnavailable || library.isScanning || library.root == folder.url)
            Button("Show Folder on Map") { showOnMap(folder.url) }
            Button("Reveal in Finder") { library.revealInFinder(folder.url) }
        }
        .id(folder.id)
    }
}

private struct MergeFolderSheet: View {
    let source: URL
    let destinations: [URL]
    @ObservedObject var library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var destination: URL
    @State private var merging = false
    @State private var error: String?

    init(source: URL, destinations: [URL], preferred: URL, library: LibraryModel) {
        self.source = source
        self.destinations = destinations
        self.library = library
        _destination = State(initialValue: preferred)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Merge Folder").font(.title2)
            LabeledContent("Source", value: source.lastPathComponent)
            Picker("Destination", selection: $destination) {
                ForEach(destinations, id: \.self) { folder in
                    Text(destinationName(folder)).tag(folder)
                }
            }
            Text("Moves all files and .fstop sidecars. Subfolders are preserved. If a name is taken, both files are kept and the incoming file gets a number.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                if merging { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Merge") {
                    merging = true
                    error = nil
                    Task {
                        if await library.mergeFolder(source, into: destination) { dismiss() }
                        else {
                            error = library.operationError
                            library.operationError = nil
                        }
                        merging = false
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .disabled(merging)
        }
        .disabled(merging)
        .interactiveDismissDisabled(merging)
        .padding(20)
        .frame(width: 480)
    }

    private func destinationName(_ folder: URL) -> String {
        guard let root = library.root, let path = SessionPaths.relative(folder, to: root), !path.isEmpty else {
            return folder.lastPathComponent
        }
        return path
    }
}
