import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ExternalEditorMenu: View {
    let library: LibraryModel
    let file: URL
    @AppStorage("fStop.externalEditors.v1") private var savedEditors = Data()

    private struct Editor: Codable, Identifiable {
        let url: URL
        let bundleIdentifier: String?
        let name: String

        var id: String { bundleIdentifier ?? url.path }

        var installedURL: URL? {
            if FileManager.default.fileExists(atPath: url.path) { return url }
            return bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        }
    }

    private var editors: [Editor] {
        (try? JSONDecoder().decode([Editor].self, from: savedEditors)) ?? []
    }

    var body: some View {
        applicationMenu("Open In", withEdits: false)
        if !PhotoScanner.isVideo(file) {
            applicationMenu("Open With Edits In", withEdits: true)
        }
    }

    private func applicationMenu(_ title: String, withEdits: Bool) -> some View {
        Menu(title) {
            ForEach(editors) { editor in
                let installed = editor.installedURL
                Button(editor.name) {
                    if let installed { handOff(to: installed, withEdits: withEdits) }
                }.disabled(installed == nil)
            }
            if !editors.isEmpty { Divider() }
            Button("Choose Application…") { chooseApplication(withEdits: withEdits) }
        }.disabled(library.libraryUnavailable)
    }

    private func chooseApplication(withEdits: Bool) {
        let panel = NSOpenPanel()
        panel.title = "Choose an Application"
        panel.prompt = "Open In"
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false

        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let chosen = panel.url else { return }
            let name = FileManager.default.displayName(atPath: chosen.path)
            let editor = Editor(url: chosen, bundleIdentifier: Bundle(url: chosen)?.bundleIdentifier,
                                name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
            let updated = [editor] + editors.filter { $0.id != editor.id }
            if let encoded = try? JSONEncoder().encode(updated) { savedEditors = encoded }
            Task { @MainActor in handOff(to: chosen, withEdits: withEdits) }
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: finish) }
        else { panel.begin(completionHandler: finish) }
    }

    private func handOff(to application: URL, withEdits: Bool) {
        guard let root = library.root, !library.libraryUnavailable,
              SessionPaths.relative(file, to: root) != nil else {
            library.operationError = "The library file is no longer available."
            return
        }
        if !withEdits {
            Task { await open(file, in: application, access: root) }
            return
        }

        guard library.noteErrors[file] == nil else {
            library.operationError = "Resolve this photo’s sidecar error before opening a copy with edits."
            return
        }
        library.ensureWriteAccess { allowed in
            guard allowed, library.root == root, !library.libraryUnavailable,
                  let access = library.writeAccessURL else { return }
            guard library.noteErrors[file] == nil else {
                library.operationError = "Resolve this photo’s sidecar error before opening a copy with edits."
                return
            }

            let folder = file.deletingLastPathComponent()
            let notes = library.draft(for: file)
            Task {
                let scoped = access.startAccessingSecurityScopedResource()
                defer { if scoped { access.stopAccessingSecurityScopedResource() } }
                do {
                    let item = ExportPhoto(photo: PhotoFile(url: file), notes: notes)
                    let result = try await PhotoExporter().export(item, root: root, destination: folder,
                                                                  options: ExportOptions(format: .tiff))
                    guard case let .saved(copy) = result else { throw ExportError.names }
                    await open(copy, in: application, access: access, savedCopy: true)
                } catch {
                    library.operationError = "Couldn’t save the edited TIFF beside the original: \(error.localizedDescription)"
                }
            }
        }
    }

    private func open(_ target: URL, in application: URL, access: URL, savedCopy: Bool = false) async {
        let scoped = access.startAccessingSecurityScopedResource()
        defer { if scoped { access.stopAccessingSecurityScopedResource() } }
        do {
            _ = try await NSWorkspace.shared.open([target], withApplicationAt: application, configuration: .init())
        } catch {
            let detail = "Couldn’t open “\(target.lastPathComponent)”: \(error.localizedDescription)"
            library.operationError = savedCopy ? detail + "\nThe edited TIFF is saved at \(target.path)." : detail
        }
    }
}
