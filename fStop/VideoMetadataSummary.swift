import SwiftUI

struct VideoMetadataSummary: View {
    let metadata: PhotoMetadata
    private static let keys = ["video.duration", "file.dimensions", "video.frameRate", "video.codec", "audio.tracks", "audio.0.codec", "audio.0.channels", "audio.0.sampleRate", "file.size"]
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
            ForEach(Self.keys, id: \.self) { key in
                if let field = metadata.allFields.first(where: { $0.id == key }) {
                    GridRow {
                        Text(field.label).foregroundStyle(.secondary)
                        Text(field.value).textSelection(.enabled)
                    }
                }
            }
        }.font(.callout)
    }
}
