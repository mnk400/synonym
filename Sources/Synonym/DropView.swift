import SwiftUI

/// The empty window: a drop zone for images and folders.
struct DropView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)
            Text("Drop images or folders")
                .font(.headline)
            Text("or paste them with ⌘V")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Choose…") {}
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.fill.quinary, in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 8]))
        }
        .padding([.horizontal, .bottom], 16)
        .frame(width: 480, height: 300)
    }
}
