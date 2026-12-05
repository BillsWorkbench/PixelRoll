import Foundation

struct SavedLibrarySearch: Codable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var folder: String
    var query: String
    var filters: NotesFilter
    var includesSubfolders: Bool
    var sort: String
    var ascending: Bool
}
