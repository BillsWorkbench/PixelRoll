import SwiftUI

struct LibraryFilterBar: View {
    @ObservedObject var library: LibraryModel
    @Binding var editingKeyword: Bool
    @FocusState private var keywordFocused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button("Clear Filters") { library.notesFilter = NotesFilter() }
                    .disabled(!library.notesFilter.active).fixedSize()
                    .help("Clear rating, format, category, and keyword filters")
                Text("Minimum").font(.caption).foregroundStyle(.secondary).fixedSize()
                StarRatingControl(rating: $library.notesFilter.minimumRating,
                                  rejected: $library.notesFilter.rejectedOnly, compact: true).fixedSize()
                    .help("Filter by minimum star rating or rejected items")
                Spacer(minLength: 0)
                Picker("Format", selection: $library.notesFilter.format) {
                    ForEach(PhotoFormatFilter.allCases) { format in Text(format.title).tag(format) }
                }.labelsHidden().frame(width: 120).accessibilityLabel("Format")
                .help("Show all file formats or limit the library to a format such as Video")
            }
            HStack(spacing: 10) {
                Picker("Video category", selection: $library.notesFilter.videoRole) {
                    Text("All Categories").tag(Optional<VideoRole>.none)
                    ForEach(VideoRole.allCases) { role in Text(role.title).tag(Optional(role)) }
                }.labelsHidden().frame(width: 130).accessibilityLabel("Video category")
                .help("Filter videos by A-roll, B-roll, Published, or Unassigned")
                TextField("Filter keywords", text: $library.notesFilter.keyword)
                    .textFieldStyle(.roundedBorder).frame(minWidth: 90, maxWidth: .infinity)
                    .help("Filter by clip keywords or keywords on timeline notes")
                    .focused($keywordFocused)
                    .onChange(of: keywordFocused) { _, focused in editingKeyword = focused }
            }
        }
        .font(.callout)
        .disabled(library.libraryUnavailable || library.isScanning)
    }
}
