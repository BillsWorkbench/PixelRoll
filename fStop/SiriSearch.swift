import AppIntents
import AppKit
import SwiftUI

nonisolated enum FStopVoiceSearchKind: String, Sendable { case pictures, catalog }

nonisolated enum FStopVoiceSearchError: LocalizedError {
    case unavailable(String)
    var errorDescription: String? { if case .unavailable(let message) = self { return message }; return nil }
}

/// Routes an intent to the foreground window's library. No catalog or query is put in shared defaults.
@MainActor final class FStopSearchRouter {
    static let shared = FStopSearchRouter()
    private final class Destination {
        weak var window: NSWindow?
        weak var library: LibraryModel?
        init(window: NSWindow, library: LibraryModel) { self.window = window; self.library = library }
    }
    private var destinations: [Destination] = []
    func register(window: NSWindow, library: LibraryModel) {
        destinations.removeAll { $0.window == nil || $0.library == nil || $0.window === window }
        destinations.append(Destination(window: window, library: library))
    }
    func search(_ query: String, kind: FStopVoiceSearchKind) async throws {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 2_000 else { throw FStopVoiceSearchError.unavailable("Give a short description of what you want to find.") }
        var library: LibraryModel?
        for _ in 0..<200 {
            try Task.checkCancellation()
            destinations.removeAll { $0.window == nil || $0.library == nil }
            library = destinations.first { $0.window === NSApp.keyWindow }?.library
                ?? destinations.first { $0.window === NSApp.mainWindow }?.library
                ?? destinations.last?.library
            if library != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard let library else { throw FStopVoiceSearchError.unavailable("Open an fStop window and try the shortcut again.") }
        if let window = destinations.first(where: { $0.library === library })?.window,
           window.attachedSheet != nil, !library.showingVisualSearch {
            throw FStopVoiceSearchError.unavailable("Close the current panel in fStop, then try your shortcut again.")
        }
        if library.root == nil { library.restoreSession() }
        guard let root = library.root else { throw FStopVoiceSearchError.unavailable("Open a library in fStop before searching.") }
        for _ in 0..<600 {
            try Task.checkCancellation()
            if !library.isScanning { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard library.root == root, !library.isScanning else { throw FStopVoiceSearchError.unavailable("The library is still opening or has changed. Try again when it is ready.") }
        try library.performVoiceSearch(clean, kind: kind)
    }
}

struct FindFStopVideoPictures: AppIntent {
    static let title: LocalizedStringResource = "Search Video Pictures in fStop"
    static let description = IntentDescription("Find indexed video frames by describing what you can see. Opens matching timestamps in the current fStop library. Videos are searched locally.")
    static let openAppWhenRun = true
    @Parameter(title: "Description", requestValueDialog: "What would you like to see in your videos?") var query: String
    static var parameterSummary: some ParameterSummary { Summary("Find video pictures matching \(\.$query)") }
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await FStopSearchRouter.shared.search(query, kind: .pictures)
        return .result(dialog: "Showing video picture search in fStop.")
    }
}

struct SearchFStopCatalog: AppIntent {
    static let title: LocalizedStringResource = "Search Notes and Transcripts in fStop"
    static let description = IntentDescription("Search filenames, notes, keywords, and spoken transcript words in the current fStop library. Opens the matching items in fStop.")
    static let openAppWhenRun = true
    @Parameter(title: "Words", requestValueDialog: "What words should I search for?") var query: String
    static var parameterSummary: some ParameterSummary { Summary("Search fStop for \(\.$query)") }
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await FStopSearchRouter.shared.search(query, kind: .catalog)
        return .result(dialog: "Showing matching catalog items in fStop.")
    }
}

struct SearchIntentWindow: NSViewRepresentable {
    let library: LibraryModel
    func makeNSView(context: Context) -> Bridge { Bridge(library: library) }
    func updateNSView(_ view: Bridge, context: Context) { view.library = library; view.register() }
    final class Bridge: NSView {
        weak var library: LibraryModel?
        init(library: LibraryModel) { self.library = library; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); register() }
        func register() { if let window, let library { FStopSearchRouter.shared.register(window: window, library: library) } }
    }
}

struct SiriSearchHelp: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Search fStop with Siri", systemImage: "mic").font(.title2.bold())
            Text("Create a shortcut once, then use Siri to describe the video pictures you want to find.")
            Text("1. Open Shortcuts and create a new shortcut named Search fStop.\n\n2. Add the fStop action Search Video Pictures in fStop. Set Description to Ask Each Time, then close this help panel.\n\n3. Say ‘Siri, Search fStop’ and answer with a description such as ‘hands connecting a battery’.")
            Text("For spoken words, notes, and keywords, use Search Notes and Transcripts in fStop in another shortcut. Searches use your currently open library and include its subfolders.").foregroundStyle(.secondary)
            Text("Index videos first for picture searches. fStop processes search locally; Siri's voice processing follows your Mac's Siri settings. You can also use macOS Dictation in either search field.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Open Shortcuts") { NSWorkspace.shared.open(URL(string: "shortcuts://")!) }
                Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(24).frame(width: 580)
    }
}
