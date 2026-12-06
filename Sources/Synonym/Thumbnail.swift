import QuickLookThumbnailing
import SwiftUI

/// A square Quick Look thumbnail with rounded corners; a plain fill until it loads.
struct Thumbnail: View {
    let url: URL
    let size: CGFloat
    @State private var image: NSImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Image(nsImage: image ?? NSImage())
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .background(.fill.tertiary)
            .clipShape(.rect(cornerRadius: size * 0.175))
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: scale, representationTypes: .thumbnail)
                image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
            }
    }
}
