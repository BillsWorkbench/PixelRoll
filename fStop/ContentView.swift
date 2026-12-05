import SwiftUI
import AppKit

struct ContentView: View {
    @Binding var appearance: AppAppearance
    @State private var importRequest: PhotoImportRequest?
    @State private var selectedImportURLs: Set<URL> = []
    @State private var importDuplicates: Set<URL> = []
    @State private var isCheckingImportDuplicates = false
    @State private var isImporting = false
    @State private var scanningImportFolder = false
    @State private var aspectRatios: [URL: Double] = [:]
    @State private var mapFocus: URL?
    @State private var mapRequest = UUID()
    @State private var layoutBeforeMap: LibraryLayout = .bento
    @AppStorage("fStop.libraryLayout") private var layout: LibraryLayout = .bento
    @StateObject private var library = LibraryModel()
    @StateObject private var exportController = ExportController()
    @StateObject private var developSettings = DevelopSettings()
    @Environment(\.undoManager) private var undoManager
    @State private var workspace: WorkspaceTab = .library
    @State private var developedImage: DevelopImage?
    @State private var showingKeywords = false
    @State private var showingPendingSaves = false
    @State private var showingCache = false
    @State private var showingSiriHelp = false
    @State private var showingSavedSearches = false
    @State private var editingKeyword = false
    @FocusState private var searchFocused: Bool
    @FocusState private var browserFocused: Bool
    @FocusState private var folderSidebarFocused: Bool
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: library.thumbnailSize, maximum: library.thumbnailSize + 60), spacing: 20)]
    }

    var body: some View {
        VStack(spacing: 0) {
            windowHeader
            Divider()
            HSplitView {
                sidebar
                switch workspace {
                case .importPhotos:
                    PhotoImportPreview(urls: importRequest?.urls ?? [], sourceFolder: importRequest?.sourceFolder,
                                       isScanning: scanningImportFolder, selection: $selectedImportURLs,
                                       duplicates: importDuplicates, selectionLocked: isImporting || isCheckingImportDuplicates)
                    .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
                case .library: browser
                case .develop, .publish:
                    DevelopView(library: library, rendered: $developedImage, publishing: workspace == .publish)
                }
            }
            .inspector(isPresented: Binding(
                get: { workspace == .library && library.workspace.showingInformation },
                set: { if workspace == .library { library.workspace.showingInformation = $0 } }
            )) {
                PhotoInfoPanel(library: library, photo: selectedPhoto, root: library.root)
                    .inspectorColumnWidth(min: 280, ideal: 320, max: 460)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(Color("WorkspaceBackground"))
        .background {
            RatingKeyboardShortcuts { character in
                guard workspace != .importPhotos, !isImporting, !isCheckingImportDuplicates else { return false }
                return library.applyRatingShortcut(character)
            }.frame(width: 0, height: 0)
        }
        .background(SearchIntentWindow(library: library).frame(width: 0, height: 0))
        .onChange(of: library.voiceSearchNavigation) { _, _ in workspace = .library }
        .environmentObject(developSettings)
        .task(id: library.root) { await developSettings.load(root: library.root) }
        .task {
            library.undoManager = undoManager
            library.restoreSession()
            if !library.searchQuery.isEmpty { library.workspace.showingSearch = true }
        }
        .onChange(of: library.selectedFolder?.path) { _, _ in
            mapFocus = nil
            mapRequest = UUID()
        }
        .onChange(of: library.root) { _, root in
            if importRequest?.root != root { clearImportReview() }
        }
        .alert("fStop", isPresented: Binding(get: { library.operationError != nil }, set: { if !$0 { library.operationError = nil } })) {
            Button("OK") { library.operationError = nil }
        } message: { Text(library.operationError ?? "") }
        .sheet(isPresented: Binding(get: { developSettings.presetPhoto != nil }, set: { if !$0 { developSettings.presetPhoto = nil } })) {
            if let photo = developSettings.presetPhoto { SavePresetSheet(library: library, photo: photo) }
        }
        .sheet(isPresented: $showingSiriHelp) { SiriSearchHelp() }
        .sheet(isPresented: $library.showingVisualSearch) { VisualSearchPanel(library: library) }
        .sheet(isPresented: $library.showingKeywordReview) { KeywordReviewPanel(library: library) }
        .sheet(isPresented: $library.showingTranscriptions) { TranscriptionPanel(library: library) }
        .sheet(isPresented: $showingSavedSearches) { SavedSearchPanel(library: library) }
        .sheet(isPresented: $showingKeywords) { KeywordManager(library: library) }
        .sheet(isPresented: $showingPendingSaves) { PendingSavesPanel(library: library) }
        .sheet(isPresented: $showingCache) { LibraryCachePanel(library: library) }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            Picker("Workspace", selection: $workspace) {
                ForEach(WorkspaceTab.allCases) { tab in Text(tab.rawValue).tag(tab) }
            }
            .pickerStyle(.segmented).labelsHidden().padding(10)
            .help("Switch between Import, Library, Develop, and Publish")
            .disabled(isImporting || isCheckingImportDuplicates)
            Divider()
            librarySwitcher
            Divider()
            switch workspace {
            case .importPhotos:
                if let request = importRequest {
                    PhotoImportPanel(library: library, request: request,
                                     selection: $selectedImportURLs, duplicates: $importDuplicates,
                                     isCopying: $isImporting, isCheckingDuplicates: $isCheckingImportDuplicates,
                                     dismiss: clearImportReview, didImport: openImportDestination)
                    .id(request.id)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Import Photos").font(.headline)
                        if let root = library.root, !library.libraryUnavailable {
                            Text("Copy photos into \(root.lastPathComponent).").foregroundStyle(.secondary)
                            if scanningImportFolder {
                                ProgressView("Finding photos in the folder…")
                            } else {
                                Button("Choose Folder…", action: chooseImportFolder)
                                    .buttonStyle(.borderedProminent)
                                    .disabled(library.isScanning)
                            }
                        } else {
                            Text("Open the library folder where you want to copy photos.").foregroundStyle(.secondary)
                            Button("Open Library…", action: library.chooseFolder)
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            case .library: FolderSidebar(library: library, focused: $folderSidebarFocused, showOnMap: { folder in
                library.selectFolder(folder)
                showMap()
            })
            case .develop: DevelopControls(library: library, rendered: developedImage)
            case .publish: PublishControls(library: library, export: exportController)
            }
        }
        .frame(minWidth: 300, idealWidth: 330, maxWidth: 400, maxHeight: .infinity, alignment: .top)
        .background(Color("WorkspaceChrome"))
    }

    private var librarySwitcher: some View {
        Menu {
            Button("Open Another Library…", action: library.chooseFolder)
                .keyboardShortcut("o", modifiers: .command)
            if !library.recentLibraries.isEmpty {
                Divider()
                ForEach(library.recentLibraries) { entry in
                    Button {
                        library.switchLibrary(entry)
                    } label: {
                        let current = library.root?.resolvingSymlinksInPath().standardizedFileURL.path == entry.id
                        Label("\(entry.name) — \(entry.id)", systemImage: current ? "checkmark" : "folder")
                    }
                }
            }
        } label: {
            HStack {
                Image(systemName: "books.vertical")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Switch Library").font(.caption).foregroundStyle(.secondary)
                    Text(library.root?.lastPathComponent ?? "Open a Library").lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Image(systemName: "chevron.down").font(.caption)
            }.padding(.vertical, 4)
        }
        .menuStyle(.borderlessButton)
        .padding(12)
        .disabled(isImporting || isCheckingImportDuplicates || !library.canSwitchLibraries)
        .help("Switch between recent libraries or open another photo or video folder")
    }

    private var windowHeader: some View {
        ZStack {
            HStack(spacing: 0) {
                Text("ƒ").font(.system(size: 33, weight: .semibold, design: .serif).italic())
                    .foregroundStyle(Color("BrandOrange"))
                    .accessibilityHidden(true)
                Text("Stop").font(.system(size: 24, weight: .semibold)).tracking(-0.7)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("fStop")
            .padding(.leading, 82)
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 7) {
                Button {
                    appearance = appearance.opposite
                } label: {
                    Label(appearance.opposite.rawValue, systemImage: appearance.opposite.symbol)
                }
                .accessibilityLabel("Switch to \(appearance.opposite.rawValue) mode")
                .accessibilityValue(appearance.rawValue)
                .toolbarTooltip("Switch to \(appearance.opposite.rawValue) mode")

                if workspace == .library {
                    libraryTools
                } else if workspace == .develop || workspace == .publish {
                    Button { library.revealInFinder() } label: { Label("Reveal in Finder", systemImage: "folder") }
                        .disabled(selectedPhoto == nil || library.libraryUnavailable)
                        .toolbarTooltip("Reveal the selected original photo or video in Finder")
                    Button(action: library.chooseFolder) { Label("Open Folder", systemImage: "folder.badge.plus") }
                        .toolbarTooltip("Open another photo or video library")
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .controlSize(.large)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
        }
        .frame(height: 52)
        .toolbarTooltipHost()
        .zIndex(10)
        .background {
            Rectangle().fill(.bar).gesture(WindowDragGesture())
        }
    }

    private var browser: some View {
        VStack(spacing: 0) {
            if let notice = library.sessionNotice {
                Text(notice).font(.callout).foregroundStyle(.secondary).padding()
                Divider()
            }
            if library.workspace.showingSearch {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search files, notes, transcripts, keywords…", text: Binding(get: { library.searchQuery }, set: { library.beginUserNavigation(); library.searchQuery = $0 }))
                        .textFieldStyle(.roundedBorder)
                        .focused($searchFocused)
                        .onKeyPress(.escape) { closeSearch(); return .handled }
                    Button("Done") { searchFocused = false; browserFocused = true }
                    Button { closeSearch() } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).help("Clear and close file search")
                }
                .padding()
                Divider()
            }
            if let folder = library.selectedFolder {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Label(folder.lastPathComponent, systemImage: "folder")
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                            .help(folder.path)
                        Picker("Library layout", selection: $layout) {
                            ForEach(LibraryLayout.allCases) { value in Text(value.rawValue).tag(value) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                        .help("Choose Grid, Bento, or Map to browse this library")
                        .onChange(of: layout) { old, new in
                            if new == .map && old != .map { layoutBeforeMap = old }
                            if new != .map { mapFocus = nil; browserFocused = true }
                        }
                        Toggle("Subfolders", isOn: $library.includesSubfolders)
                            .toggleStyle(.checkbox).fixedSize()
                            .disabled(library.isScanning || !library.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .help("Include photos and videos from subfolders")
                        Picker("Sort", selection: $library.sortOrder) {
                            ForEach(PhotoSortOrder.allCases) { order in Text(order.title).tag(order) }
                        }.labelsHidden().frame(width: 125).accessibilityLabel("Sort")
                        .help("Choose how photos and videos are sorted")
                        Button { library.sortAscending.toggle() } label: {
                            Image(systemName: library.sortAscending ? "arrow.up" : "arrow.down")
                        }.help(library.sortAscending ? "Ascending — click for descending" : "Descending — click for ascending")
                    }
                    .frame(height: 28)
                    HStack(spacing: 8) {
                        Menu {
                            ForEach(library.savedSearches) { saved in
                                Button(saved.name) { library.runSavedSearch(saved.id) }
                            }
                            if !library.savedSearches.isEmpty { Divider() }
                            Button("Save or Manage Searches…") { showingSavedSearches = true }
                        } label: { Label("Saved Searches", systemImage: "bookmark") }
                        .fixedSize()
                        .help("Save this folder, search, and filters, or reopen a saved search")
                        Spacer()
                        Image(systemName: "square.grid.2x2").foregroundStyle(.secondary)
                        Slider(value: $library.thumbnailSize, in: 120...300, step: 20)
                            .frame(width: 85).accessibilityLabel("Thumbnail Size")
                            .help("Make library thumbnails smaller or larger")
                        ProgressView().controlSize(.mini).frame(width: 12)
                            .opacity(library.isScanning || library.isSearching || library.isSorting || library.isMaintainingCache ? 1 : 0)
                            .help(library.isSearching ? "Searching metadata: \(library.searchedCount) of \(library.searchTotal)" : library.isSorting ? "Reading dates: \(library.datedCount) of \(library.dateTotal)" : "Updating library")
                        Text(library.isMaintainingCache ? (library.cacheTotal > 0 ? "Indexing \(library.cacheProgress)/\(library.cacheTotal)" : "Clearing cache…") : library.isSorting ? "Indexing \(library.datedCount)/\(library.dateTotal)" : library.isSearching ? "Searching \(library.searchedCount)/\(library.searchTotal)" : library.isRefreshing ? "Updating…" : "\(library.photos.count) photos")
                            .monospacedDigit().foregroundStyle(.secondary)
                            .font(.caption).lineLimit(1)
                            .help("\(library.photos.count) photos in this view")
                    }
                    .frame(height: 20)
                    if library.workspace.showingFilters { LibraryFilterBar(library: library, editingKeyword: $editingKeyword) }
                }
                .font(.callout).padding(.horizontal, 12).padding(.vertical, 8)
                .disabled(library.libraryUnavailable)
                Divider()
            }

            if library.libraryUnavailable {
                ContentUnavailableView {
                    Label("Library Unavailable", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("Reconnect the original drive or restore the library folder to its original location. Pending changes stay on this Mac and resume saving when the photos return.")
                } actions: {
                    Button("Check Again", action: library.checkAvailability)
                    Button("Open Another Library…", action: library.chooseFolder)
                }
            } else if library.isScanning && !library.isRefreshing {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("Finding photos and videos in this folder and its subfolders…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let root = library.root {
                if layout == .map {
                    LibraryMapView(library: library, root: root, focus: mapFocus) { photo in
                        library.beginUserNavigation()
                        library.selection.id = photo.id
                        library.workspace.showingPreview = true
                        layout = layoutBeforeMap
                    }.id(mapRequest)
                } else if library.photos.isEmpty && library.notesFilter.active {
                    ContentUnavailableView("No Items Match These Filters", systemImage: "line.3.horizontal.decrease.circle",
                                           description: Text("Clear the filters to see the other items in this folder."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if library.photos.isEmpty {
                    ContentUnavailableView(
                        !library.searchQuery.isEmpty ? (library.isSearching ? "Searching Library…" : "No Matching Items") : (library.unreadableItems > 0 ? "Folder Couldn’t Be Fully Read" : "No Photos or Videos Found"),
                        systemImage: "photo.on.rectangle.angled",
                        description: Text(library.isSearching ? "Camera and other metadata matches will appear as photos are checked." : !library.searchQuery.isEmpty ? "Try a filename, folder, camera, lens, keyword, caption, timeline note, or spoken words. Search includes this folder and its subfolders." : library.unreadableItems > 0
                                          ? "Check folder access permissions and try Refresh."
                                          : "Choose another folder or enable Include Subfolders.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    GeometryReader { geometry in
                        let rows = layout == .bento ? bentoRows(width: geometry.size.width) : []
                        ZStack {
                            if library.workspace.showingPreview, let photo = selectedPhoto, photo.isVideo {
                                VideoPreview(library: library, photo: photo, root: root)
                                    .id(photo.id)
                            } else if library.workspace.showingPreview, let photo = selectedPhoto {
                                PhotoPreview(photo: photo, root: root, adjustments: library.draft(for: photo.id).adjustments) {
                                    library.workspace.showingPreview = false
                                    browserFocused = true
                                }
                                    .contextMenu {
                                        ExternalEditorMenu(library: library, file: photo.url)
                                        Button("Select All") { library.selection.selectAll(in: library.photos) }
                                        Button("Reveal in Finder") { library.revealInFinder(photo.url) }
                                        Button("Show on Map") { showMap(photo) }
                                    }
                                    .id(photo.id)
                                    .contentShape(Rectangle())
                                    .accessibilityAction(named: Text("Return to Grid")) {
                                        library.workspace.showingPreview = false
                                        browserFocused = true
                                    }
                            } else {
                                photoGrid(root: root, rows: rows)
                            }
                        }
                        .focusable()
                        .focusEffectDisabled()
                        .focused($browserFocused)
                        .onKeyPress(.leftArrow, phases: .down) { key in move(-1, extending: key.modifiers.contains(.shift)); return .handled }
                        .onKeyPress(.rightArrow, phases: .down) { key in move(1, extending: key.modifiers.contains(.shift)); return .handled }
                        .onKeyPress(.upArrow, phases: .down) { key in move(library.workspace.showingPreview ? -1 : verticalOffset(up: true, width: geometry.size.width, rows: rows), extending: key.modifiers.contains(.shift)); return .handled }
                        .onKeyPress(.downArrow, phases: .down) { key in move(library.workspace.showingPreview ? 1 : verticalOffset(up: false, width: geometry.size.width, rows: rows), extending: key.modifiers.contains(.shift)); return .handled }
                        .onKeyPress(characters: CharacterSet(charactersIn: "xXaA")) { key in
                            if key.modifiers.contains(.command), key.characters.lowercased() == "a" {
                                library.selection.selectAll(in: library.photos)
                                return .handled
                            }
                            guard key.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
                            if key.characters.lowercased() == "x" {
                                library.rejectSelection(!library.selectedPhotos.allSatisfy { library.draft(for: $0.id).isRejected })
                                return .handled
                            }
                            return .ignored
                        }
                        .onKeyPress(.space) {
                            if library.workspace.showingPreview && selectedPhoto?.isVideo == true { return .ignored }
                            library.workspace.showingPreview.toggle()
                            return .handled
                        }
                        .onKeyPress(.return) { library.workspace.showingPreview = true; return .handled }
                        .onKeyPress(.escape) {
                            guard library.workspace.showingPreview else { return .ignored }
                            library.workspace.showingPreview = false
                            return .handled
                        }
                    }
                    Divider()
                    HStack {
                        if let photo = selectedPhoto {
                            Text(photo.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(library.selection.ids.count > 1 ? "\(library.selection.ids.count) selected · \(library.photos.count) items" : "\(selectedIndex + 1) of \(library.photos.count)")
                        }
                        if !library.currentPendingIDs.isEmpty {
                            Button("\(library.currentPendingIDs.count) unsaved") { showingPendingSaves = true }
                                .buttonStyle(.link).help("Review unsaved changes across this library")
                        }
                        let previewHint = selectedPhoto?.isVideo == true ? "0–5: rate · 9: reject · Esc: library" : "0–5: rate · 9: reject · Scroll: zoom · Esc: library"
                        Text(library.workspace.showingPreview ? previewHint : "0–5: rate · 9: reject · Space: preview")
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .padding(12)
                }
            } else {
                VStack(spacing: 18) {
                    Image(systemName: "photo.stack")
                        .font(.system(size: 56, weight: .light))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Your photos. Your folders.").font(.title)
                    Text("Open a folder to browse its photos and subfolders.\nYour originals stay exactly where they are.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button("Open Photo Folder…", action: library.chooseFolder)
                        .buttonStyle(.borderedProminent)
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if library.unreadableItems > 0 && !library.isScanning {
                Divider()
                Text("\(library.unreadableItems) items couldn’t be read. Check folder permissions and try Refresh.")
                    .font(.caption).foregroundStyle(.secondary).padding(10)
            }
        }
        .frame(minWidth: 700, maxWidth: .infinity, minHeight: 460, maxHeight: .infinity, alignment: .top)
        .onChange(of: library.photos) { old, photos in
            if photos.isEmpty { library.workspace.showingPreview = false }
            else if old.isEmpty && !searchFocused && !editingKeyword && !folderSidebarFocused { browserFocused = true }
        }
    }

    @ViewBuilder private var libraryTools: some View {
        Button {
            if library.workspace.showingSearch { closeSearch() }
            else { library.workspace.showingSearch = true; searchFocused = true }
        } label: {
            Label("Search Files", systemImage: "magnifyingglass")
        }
        .keyboardShortcut("f", modifiers: .command)
        .disabled(library.root == nil || library.isScanning)
        .toolbarTooltip("Search filenames, notes, transcripts, keywords, and metadata in this folder and its subfolders (Command-F)")
        if !library.photos.isEmpty && !library.isScanning {
            Button {
                library.workspace.showingPreview.toggle()
                browserFocused = true
            } label: {
                Label(library.workspace.showingPreview ? "Show Library" : "Show Preview", systemImage: library.workspace.showingPreview ? "square.grid.2x2" : "photo")
            }
            .toolbarTooltip(library.workspace.showingPreview ? "Return to the library layout (Escape)" : "Preview selected item (Space)")
            Button { move(-1); browserFocused = true } label: {
                Label("Previous Item", systemImage: "chevron.left")
            }
            .disabled(selectedIndex <= 0)
            .toolbarTooltip("Select the previous photo or video (Left Arrow)")
            Button { move(1); browserFocused = true } label: {
                Label("Next Item", systemImage: "chevron.right")
            }
            .disabled(selectedIndex >= library.photos.count - 1)
            .toolbarTooltip("Select the next photo or video (Right Arrow)")
        }
        Button { library.workspace.showingFilters.toggle(); editingKeyword = false; browserFocused = true } label: {
            Label(library.workspace.showingFilters ? "Hide Filters" : "Show Filters", systemImage: library.notesFilter.active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .toolbarTooltip(library.notesFilter.active ? "Filters are active. Show or hide the filter bar." : "Show or hide the filter bar")
        Button { showingPendingSaves = true } label: {
            Label("Unsaved Changes (\(library.currentPendingIDs.count))", systemImage: library.currentPendingIDs.isEmpty ? "checkmark.circle" : "exclamationmark.circle.fill")
        }.toolbarTooltip(library.currentPendingIDs.isEmpty ? "All changes saved — view save status" : "Review and retry unsaved changes across the library")
        .disabled(library.root == nil)
        Button { library.prepareTranscription(library.selectedPhotos.filter(\.isVideo)) } label: {
            Label(library.isTranscribing ? "Transcription Progress" : "Transcribe Videos", systemImage: "text.bubble")
        }
        .disabled(library.root == nil || library.libraryUnavailable)
        .toolbarTooltip(library.isTranscribing ? "View transcription progress or cancel the batch" : "Transcribe selected videos or videos in the current view and create SRT captions")
        Menu {
            Button("Visual Video Search…") { library.prepareVisualSearch(library.selectedPhotos) }
            Button("Search with Siri…") { showingSiriHelp = true }
            Button("Suggested Keywords…") { library.prepareKeywordReview(library.selectedPhotos) }
        } label: { Label("Video Search and Keywords", systemImage: "sparkle.magnifyingglass") }
        .disabled(library.root == nil || library.libraryUnavailable)
        .toolbarTooltip("Search video pictures or review keywords suggested from transcripts")
        Button { showingCache = true } label: { Label("Library Cache", systemImage: "internaldrive") }
            .toolbarTooltip("View cache size, clear cached data, or rebuild the library index")
        Button { showingKeywords = true } label: {
            Label("Manage Keywords", systemImage: "tag")
        }
        .disabled(library.root == nil || library.libraryUnavailable)
        .toolbarTooltip("Rename, merge, or delete saved fStop keywords across this library")
        Button {
            library.workspace.showingInformation.toggle()
        } label: {
            Label(library.workspace.showingInformation ? "Hide Photo Information" : "Show Photo Information", systemImage: "info.circle")
        }
        .keyboardShortcut("i", modifiers: [.command, .option])
        .toolbarTooltip("Show or hide information, notes, and keywords for the selected photo or video (Option-Command-I)")
        Button { library.revealInFinder() } label: {
            Label("Reveal in Finder", systemImage: "folder.badge.questionmark")
        }
        .keyboardShortcut("r", modifiers: [.command, .shift])
        .disabled(selectedPhoto == nil || library.libraryUnavailable)
        .toolbarTooltip("Reveal selected original in Finder (Shift-Command-R)")
        Button { workspace = .importPhotos } label: {
            Label("Import Workspace", systemImage: "square.and.arrow.down")
        }
        .keyboardShortcut("i", modifiers: [.command, .shift])
        .toolbarTooltip("Open Import to copy photos and videos into this library (Shift-Command-I)")
        Button(action: library.chooseFolder) { Label("Open Folder", systemImage: "folder.badge.plus") }
            .keyboardShortcut("o", modifiers: .command)
            .toolbarTooltip("Open another photo or video library (Command-O)")
            .disabled(!library.canSwitchLibraries)
        Button(action: library.refresh) { Label("Refresh", systemImage: "arrow.clockwise") }
            .disabled(library.root == nil || library.isScanning)
            .toolbarTooltip("Refresh the library to find added files and updated sidecar notes")
    }

    private func chooseImportFolder() {
        guard let root = library.root else { return }
        library.ensureWriteAccess { allowed in
            guard allowed, library.root == root, let access = library.writeAccessURL else { return }
            let panel = NSOpenPanel()
            panel.title = "Choose a Folder to Import"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.prompt = "Review Import"
            panel.begin { response in
                guard response == .OK, library.root == root, let folder = panel.url else { return }
                scanningImportFolder = true
                Task {
                    let result = await Task.detached(priority: .userInitiated) {
                        PhotoScanner.scan(folder, includeNotes: false)
                    }.value
                    scanningImportFolder = false
                    guard library.root == root else { return }
                    let urls = result.photos.map(\.url)
                    selectedImportURLs = Set(urls)
                    importDuplicates = []
                    importRequest = PhotoImportRequest(root: root, access: access, urls: urls,
                                                       sourceFolder: folder, unreadableItems: result.unreadableItems)
                }
            }
        }
    }

    private func openImportDestination(_ report: ImportReport) {
        guard let photo = report.firstImportedPhoto else { return }
        let count = report.copied == 1 ? "1 photo imported" : "\(report.copied) photos imported"
        let duplicates = report.duplicates == 0 ? "" : " · \(report.duplicates) duplicates skipped"
        library.openImportedPhoto(photo, summary: count + duplicates)
        clearImportReview()
        workspace = .library
        if !report.failures.isEmpty {
            library.operationError = report.failures.joined(separator: "\n")
        }
    }

    private func clearImportReview() {
        importRequest = nil
        selectedImportURLs = []
        importDuplicates = []
    }

    private func closeSearch() {
        library.beginUserNavigation()
        library.searchQuery = ""
        library.workspace.showingSearch = false
        searchFocused = false
        browserFocused = true
    }

    private var selectedIndex: Int {
        library.photos.firstIndex(where: { $0.id == library.selection.id }) ?? 0
    }

    private var selectedPhoto: PhotoFile? {
        library.photos.first(where: { $0.id == library.selection.id })
    }

    private func move(_ offset: Int, extending: Bool = false) {
        library.beginUserNavigation()
        library.selection.move(by: offset, in: library.photos, extending: extending)
    }

    private func selectPhoto(_ photo: PhotoFile, modifiers: NSEvent.ModifierFlags = NSEvent.modifierFlags) {
        library.beginUserNavigation()
        library.selection.select(photo.id, in: library.photos,
                                 extending: modifiers.contains(.shift), toggling: modifiers.contains(.command))
        browserFocused = true
    }

    private func columnCount(_ width: CGFloat) -> Int {
        max(1, Int((width - 48 + 20) / (library.thumbnailSize + 20)))
    }

    private func bentoRows(width: Double) -> [BentoRow] {
        let ratios = library.photos.map { photo in
            let adjustments = library.draft(for: photo.id).adjustments
            let sourceRatio = aspectRatios[photo.id] ?? 1.5
            let ratio = adjustments.clockwiseTurns.isMultiple(of: 2) ? sourceRatio : 1 / sourceRatio
            return ratio * adjustments.crop.width / adjustments.crop.height
        }
        return BentoRow.pack(ratios, width: width - 16, targetHeight: library.thumbnailSize * 0.76)
    }

    private func verticalOffset(up: Bool, width: Double, rows: [BentoRow]) -> Int {
        if layout == .grid { return up ? -columnCount(width) : columnCount(width) }
        let index = selectedIndex
        guard let rowIndex = rows.firstIndex(where: { $0.photos.contains(index) }) else { return 0 }
        let destination = rowIndex + (up ? -1 : 1)
        guard rows.indices.contains(destination) else { return 0 }

        func center(_ row: BentoRow, at position: Int) -> Double {
            row.widths.prefix(position).reduce(0, +) + Double(position) * BentoRow.gap + row.widths[position] / 2
        }
        let column = center(rows[rowIndex], at: index - rows[rowIndex].photos.lowerBound)
        let adjacent = rows[destination]
        let nearest = adjacent.widths.indices.min { abs(center(adjacent, at: $0) - column) < abs(center(adjacent, at: $1) - column) } ?? 0
        return adjacent.photos.lowerBound + nearest - index
    }

    private func photoGrid(root: URL, rows: [BentoRow]) -> some View {
        ScrollViewReader { scroll in
            if layout == .bento {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: BentoRow.gap) {
                        ForEach(rows) { row in
                            HStack(alignment: .top, spacing: BentoRow.gap) {
                                ForEach(row.photos, id: \.self) { index in
                                    libraryTile(library.photos[index], root: root, height: row.height,
                                                bentoWidth: row.widths[index - row.photos.lowerBound],
                                                stackedFooter: row.widths.contains { $0 < 162 })
                                }
                            }
                            .id(library.photos[row.id].id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(8)
                }
                .task(id: library.photos) {
                    let ratios = await PhotoAspectIndex.shared.ratios(for: library.photos, root: root)
                    if !Task.isCancelled { aspectRatios = ratios }
                }
                .scrollPosition(id: Binding(get: { bentoAnchor(for: library.scrollAnchor, rows: rows) }, set: { id in
                    if let id, id != bentoAnchor(for: library.scrollAnchor, rows: rows) { library.scrollAnchor = id }
                }), anchor: .top)
                .onChange(of: library.selection.id) { _, id in
                    if library.shouldFollowSelection, let anchor = bentoAnchor(for: id, rows: rows) { scroll.scrollTo(anchor) }
                }
                .onAppear {
                    if let anchor = bentoAnchor(for: library.scrollAnchor ?? library.selection.id, rows: rows) { scroll.scrollTo(anchor) }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(library.photos) { photo in
                            libraryTile(photo, root: root, height: library.thumbnailSize * 0.8)
                                .id(photo.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(24)
                }
                .scrollPosition(id: Binding(get: { library.scrollAnchor }, set: { if library.scrollAnchor != $0 { library.scrollAnchor = $0 } }), anchor: .top)
                .onChange(of: library.selection.id) { _, id in
                    if library.shouldFollowSelection, let id { scroll.scrollTo(id) }
                }
                .onAppear {
                    if let id = library.scrollAnchor ?? library.selection.id { scroll.scrollTo(id) }
                }
            }
        }
    }

    private func bentoAnchor(for photo: URL?, rows: [BentoRow]) -> URL? {
        guard let photo, let index = library.photos.firstIndex(where: { $0.id == photo }),
              let row = rows.first(where: { $0.photos.contains(index) }) else { return nil }
        return library.photos[row.id].id
    }

    private func showMap(_ photo: PhotoFile? = nil) {
        library.workspace.showingPreview = false
        if let photo { library.selection.id = photo.id }
        mapFocus = photo?.id
        mapRequest = UUID()
        layout = .map
    }

    private func libraryTile(_ photo: PhotoFile, root: URL, height: Double, bentoWidth: Double? = nil,
                             stackedFooter: Bool = false) -> some View {
        PhotoGridItem(library: library, photo: photo, root: root, selected: library.selection.ids.contains(photo.id),
                      height: height, bentoWidth: bentoWidth, stackedFooter: stackedFooter,
                      notes: library.draft(for: photo.id), cacheEpoch: library.thumbnailEpoch,
                      canRate: !library.libraryUnavailable && !library.isManagingKeywords && library.noteErrors[photo.id] == nil,
                      select: { selectPhoto(photo, modifiers: $0) },
                      open: {
                          library.beginUserNavigation()
                          library.selection.id = photo.id
                          library.workspace.showingPreview = true
                          browserFocused = true
                      },
                      selectAll: { library.selection.selectAll(in: library.photos) },
                      reveal: { library.revealInFinder(photo.url) },
                      showOnMap: { showMap(photo) })
            .equatable()
    }
}

// Keep the lazy grid's item construction small; metadata progress should not rebuild every menu and thumbnail.
private struct PhotoGridItem: View, Equatable {
    let library: LibraryModel
    let photo: PhotoFile
    let root: URL
    let selected: Bool
    let height: Double
    let bentoWidth: Double?
    let stackedFooter: Bool
    let notes: PhotoNotes
    let cacheEpoch: Int
    let canRate: Bool
    let select: (NSEvent.ModifierFlags) -> Void
    let open: () -> Void
    let selectAll: () -> Void
    let reveal: () -> Void
    let showOnMap: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.photo == rhs.photo && lhs.root == rhs.root && lhs.selected == rhs.selected &&
        lhs.height == rhs.height && lhs.bentoWidth == rhs.bentoWidth && lhs.stackedFooter == rhs.stackedFooter && lhs.canRate == rhs.canRate && lhs.notes == rhs.notes && lhs.cacheEpoch == rhs.cacheEpoch
    }

    var body: some View {
        if let bentoWidth {
            VStack(spacing: 3) {
                clickablePhoto
                footer(stacked: stackedFooter)
            }
            .padding(BentoRow.frame)
            .frame(width: bentoWidth)
            .background(.quaternary)
            .overlay {
                Rectangle().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        } else {
            VStack(spacing: 3) {
                clickablePhoto
                footer(stacked: true)
            }
        }
    }

    private func footer(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1)) : AnyLayout(HStackLayout(spacing: 3))
        return layout {
            Text(photo.url.lastPathComponent)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(photo.url.lastPathComponent)
            ratingStars
                .frame(maxWidth: stacked ? .infinity : nil, alignment: .trailing)
        }
        .frame(minHeight: 19)
    }

    private var ratingStars: some View {
        HStack(spacing: 1) {
            if notes.isRejected {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
                    .accessibilityLabel("Rejected")
            }
            Button {
                library.rotatePhotoClockwise(photo.id)
            } label: {
                Image(systemName: "rotate.right")
                    .frame(width: 15, height: 16)
            }
            .buttonStyle(.plain)
            .disabled(photo.isVideo)
            .help("Rotate 90° clockwise")
            .accessibilityLabel("Rotate \(photo.url.lastPathComponent) clockwise")
            ForEach(1...5, id: \.self) { value in
                Button {
                    library.ratePhotos([photo.id], rating: notes.rating == value && !notes.isRejected ? 0 : value)
                } label: {
                    Image(systemName: value <= notes.rating ? "star.fill" : "star")
                        .foregroundStyle(value <= notes.rating ? Color("BrandOrange") : Color.secondary)
                        .frame(width: 12, height: 16)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rate \(photo.url.lastPathComponent) \(value) \(value == 1 ? "star" : "stars")")
                .accessibilityValue(notes.rating == value ? "Selected" : "")
            }
        }
        .font(.caption2)
        .disabled(!canRate)
    }

    private var clickablePhoto: some View {
        PhotoCell(photo: photo, root: root, selected: selected, height: height, bento: bentoWidth != nil, showsGridDetails: false, notes: notes, cacheEpoch: cacheEpoch)
            .contentShape(Rectangle())
            .overlay {
                PhotoClickTarget { modifiers, count in
                    if count == 2 { open() } else { select(modifiers) }
                }.accessibilityHidden(true)
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { select(NSEvent.modifierFlags) }
            .accessibilityAction(named: Text("Open Preview"), open)
            .contextMenu {
                if photo.isVideo {
                    Button("Visual Video Search…") { library.prepareVisualSearch([photo]) }
                    Button("Transcribe Video…") { library.prepareTranscription([photo]) }
                    Button("Suggested Keywords…") { library.prepareKeywordReview([photo]) }
                        .disabled(library.draft(for: photo.id).transcript?.cues.isEmpty != false)
                    if library.selectedPhotos.filter(\.isVideo).count > 1 {
                        Button("Transcribe Selected Videos…") { library.prepareTranscription(library.selectedPhotos) }
                    }
                    Divider()
                }
                ExternalEditorMenu(library: library, file: photo.url)
                Button("Select All", action: selectAll)
                Button("Reveal in Finder", action: reveal)
                if !photo.isVideo { Button("Show on Map", action: showOnMap) }
                Divider()
                AdjustmentContextMenu(library: library, photo: photo.id)
            }
    }
}

struct PhotoCell: View {
    @EnvironmentObject private var developSettings: DevelopSettings
    let photo: PhotoFile
    let root: URL
    let selected: Bool
    let height: Double
    var bento = false
    var showsGridDetails = true
    let notes: PhotoNotes
    let cacheEpoch: Int
    @State private var renderedEpoch = -1
    private struct ThumbnailRequest: Equatable { let photo: PhotoFile?; let epoch: Int; let adjustments: PhotoAdjustments; let interacting: Bool }
    @State private var renderedAdjustments = PhotoAdjustments()
    @State private var thumbnail: CGImage?
    @State private var finished = false
    @State private var visible = false
    @State private var renderedPhoto: PhotoFile?

    var body: some View {
        Group {
            if bento { thumbnailArea }
            else { gridTile }
        }
        .help(photo.url.path)
        .accessibilityElement(children: .combine)
        .accessibilityValue((selected ? "Selected. " : "") + "\(notes.rating) stars. \(notes.isRejected ? "Rejected" : "")")
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .task(id: ThumbnailRequest(photo: visible ? photo : nil, epoch: cacheEpoch, adjustments: notes.adjustments.visual, interacting: developSettings.interacting)) {
            let values = notes.adjustments.visual
            guard visible, !developSettings.interacting,
                  renderedPhoto != photo || renderedEpoch != cacheEpoch || renderedAdjustments != values else { return }
            if renderedPhoto == photo && values.hasEdits {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            let decoded = await AdjustedThumbnailService.shared.thumbnail(photo: photo, root: root, adjustments: values)
            guard !Task.isCancelled else { return }
            thumbnail = decoded
            renderedPhoto = photo
            renderedAdjustments = values
            renderedEpoch = cacheEpoch
            finished = true
        }
    }

    private var thumbnailArea: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(.quaternary)
            if let thumbnail {
                GeometryReader { geometry in
                    Image(decorative: thumbnail, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .frame(width: max(0, geometry.size.width - (bento ? 0 : 24)),
                               height: max(0, geometry.size.height - (bento ? 0 : 24)))
                        .clipped()
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                }
            } else if finished {
                Image(systemName: photo.isVideo ? "film" : "photo.badge.exclamationmark")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if photo.isVideo {
                Image(systemName: "play.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
                    .padding(5)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: bento ? 0 : 6))
    }

    private var gridTile: some View {
        VStack(spacing: 5) {
            thumbnailArea
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 3) {
                    if showsGridDetails && notes.rating > 0 {
                        ForEach(0..<notes.rating, id: \.self) { _ in
                            Image(systemName: "star.fill").foregroundStyle(Color("BrandOrange"))
                        }
                    }
                    if showsGridDetails && notes.isRejected { Image(systemName: "xmark.circle.fill").foregroundStyle(.red) }
                }
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 5).frame(height: 20)
                .background(Color(white: 0.16).opacity(0.96), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.65), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                .opacity(showsGridDetails && (notes.rating > 0 || notes.isRejected) ? 1 : 0)
                .padding(6)
                .allowsHitTesting(false)
            }
            if showsGridDetails {
                Text(photo.url.lastPathComponent)
                    .font(.caption).lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(6)
        .background(selected ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2)
        }
    }

}

private struct PhotoPreview: View {
    let photo: PhotoFile
    let root: URL
    let adjustments: PhotoAdjustments
    let close: () -> Void
    private struct Request: Equatable { let photo: PhotoFile; let adjustments: PhotoAdjustments }
    @State private var image: CGImage?
    @State private var finished = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.94)
            if let image {
                DevelopCanvas(image: image, actualPixels: false, photoID: photo.id, doubleClick: close)
                    .accessibilityLabel(photo.url.lastPathComponent)
            } else if finished {
                ContentUnavailableView("Preview Unavailable", systemImage: "photo.badge.exclamationmark",
                                       description: Text("macOS couldn’t decode this photo. You can continue to the next image."))
                    .foregroundStyle(.white)
            } else {
                ProgressView("Loading preview…").tint(.white).foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: Request(photo: photo, adjustments: adjustments.visual)) {
            let decoded: CGImage?
            if adjustments.hasEdits || (adjustments.enhancedRaw && PhotoScanner.rawExtensions.contains(photo.url.pathExtension.lowercased())) {
                decoded = await DevelopRenderer.shared.render(photo: photo, root: root, fullSize: false, adjustments: adjustments).map(\.image)
            } else { decoded = await PreviewService.shared.image(for: photo.url, root: root) }
            guard !Task.isCancelled else { return }
            image = decoded
            finished = true
        }
    }
}

#Preview {
    ContentView(appearance: .constant(.light))
}

enum WorkspaceTab: String, CaseIterable, Identifiable {
    case importPhotos = "Import", library = "Library", develop = "Develop", publish = "Publish"
    var id: String { rawValue }
}

struct AdjustmentContextMenu: View {
    @ObservedObject var library: LibraryModel
    let photo: URL
    @ObservedObject private var clipboard = AdjustmentClipboard.shared
    @EnvironmentObject private var settings: DevelopSettings
    var body: some View {
        Button("Copy Adjustments") { clipboard.values = library.draft(for: photo).adjustments }
            .disabled(library.noteErrors[photo] != nil)
        Button("Paste Adjustments to Selected Photos") {
            guard let values = clipboard.values else { return }
            let targets = library.selection.ids.contains(photo) ? Array(library.selection.ids) : [photo]
            library.setAdjustments(values, for: targets, action: "Paste Adjustments")
        }.disabled(settings.isPreviewingHistory || clipboard.values == nil || !library.canEditSelection)
        Button("Save Adjustments as Preset…") { settings.error = nil; settings.presetPhoto = photo }
            .disabled(library.noteErrors[photo] != nil || library.libraryUnavailable)
    }
}

private enum LibraryLayout: String, CaseIterable, Identifiable {
    case grid = "Grid", bento = "Bento", map = "Map"
    var id: Self { self }
}
