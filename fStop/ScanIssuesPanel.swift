import SwiftUI

struct ScanIssuesPanel: View {
    @ObservedObject var library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Folders Needing Attention").font(.title2.bold())
            Text("The available files are shown in the library. Automatic updates are paused until you retry. These locations were not fully scanned; previously known items are retained. No originals or sidecars were deleted.").foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(library.scanIssues) { issue in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(issue.folder.path).font(.callout.bold())
                            if !issue.item.isEmpty { Text(issue.item).font(.caption) }
                            Text(issue.message).font(.callout).foregroundStyle(.secondary)
                        }.textSelection(.enabled)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(minHeight: 180, maxHeight: 400)
            HStack {
                Button("Retry Scan", action: library.retryScanIssues).disabled(library.isScanning || library.isRefreshing)
                Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width: 650)
    }
}
