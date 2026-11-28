import Foundation
import Photos

actor PhotosLibrarySender {
    enum Copy: Sendable { case original, edited }

    nonisolated static var editedFormat: ExportOptions.Format {
        ExportOptions.Format.heif.available ? .heif : .jpeg
    }

    nonisolated struct Result: Sendable {
        var added: Int
        var errors: [String]
        var summary: String {
            "\(added) added to Apple Photos" + (errors.isEmpty ? "." : " · \(errors.count) issues.")
        }
    }

    func send(_ items: [ExportPhoto], root: URL, copy: Copy) async -> Result {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return Result(added: 0, errors: ["Allow fStop to add photos in System Settings → Privacy & Security → Photos."])
        }
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        if copy == .edited {
            do { try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false) }
            catch { return Result(added: 0, errors: [error.localizedDescription]) }
        }
        defer { if copy == .edited { try? FileManager.default.removeItem(at: staging) } }
        let exporter = PhotoExporter()
        let editedOptions = ExportOptions(format: Self.editedFormat)
        var result = Result(added: 0, errors: [])
        for item in items {
            do {
                let input: URL
                if copy == .edited {
                    guard case let .saved(url) = try await exporter.export(item, root: root, destination: staging, options: editedOptions)
                    else { throw ExportError.encode }
                    input = url
                } else {
                    guard let fingerprint = item.fingerprint, PhotoFingerprint.read(item.photo.url) == fingerprint else {
                        throw ExportError.changed
                    }
                    input = item.photo.url
                }
                defer { if copy == .edited { try? FileManager.default.removeItem(at: input) } }
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: input, options: nil)
                }
                result.added += 1
            } catch {
                result.errors.append("\(item.photo.url.lastPathComponent) · \(error.localizedDescription)")
            }
        }
        return result
    }
}
