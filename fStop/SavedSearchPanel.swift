import SwiftUI

struct SavedSearchPanel: View {
    @ObservedObject var library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Saved Searches").font(.title2.bold())
            Text("Remember an episode folder, search words, filters, and sort order. Results update as you catalog your footage.")
                .foregroundStyle(.secondary)
            Text("Current folder: \(library.selectedFolder?.lastPathComponent ?? "No library")").font(.callout)
            HStack {
                TextField("Name this search", text: $name).textFieldStyle(.roundedBorder)
                Button("Save Current View") {
                    if library.saveCurrentSearch(named: name) { name = "" }
                }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || library.isScanning || library.libraryUnavailable)
            }
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if library.savedSearches.isEmpty {
                        Text("No saved searches in this library yet.").foregroundStyle(.secondary)
                    }
                    ForEach(library.savedSearches) { saved in
                        SavedSearchRow(saved: saved, rename: { library.renameSavedSearch(saved.id, name: $0) }, run: {
                            library.runSavedSearch(saved.id); dismiss()
                        }, delete: { library.deleteSavedSearch(saved.id) })
                    }
                }
            }.frame(minHeight: 160, maxHeight: 320)
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(20).frame(width: 540)
    }
}

private struct SavedSearchRow: View {
    let saved: SavedLibrarySearch
    let rename: (String) -> Void
    let run: () -> Void
    let delete: () -> Void
    @State private var name: String

    init(saved: SavedLibrarySearch, rename: @escaping (String) -> Void, run: @escaping () -> Void, delete: @escaping () -> Void) {
        self.saved = saved; self.rename = rename; self.run = run; self.delete = delete
        _name = State(initialValue: saved.name)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                TextField("Search name", text: $name).textFieldStyle(.roundedBorder)
                    .onSubmit { rename(name) }
                    .onChange(of: name) { _, value in rename(value) }
                Button("Run", action: run)
                Button("Delete", systemImage: "trash", action: delete).labelStyle(.iconOnly)
                    .help("Delete this saved search")
            }
            Text((saved.folder.isEmpty ? "Entire library" : saved.folder) + (saved.query.isEmpty ? "" : " · " + saved.query))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
