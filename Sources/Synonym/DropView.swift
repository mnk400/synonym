import SwiftUI

/// The empty window: a drop zone for images and folders.
struct DropView: View {
    let dragging: Bool
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(dragging ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .padding(.bottom, 8)
            if dragging {
                Text("Drop to name them")
                    .font(.headline)
                    .foregroundStyle(.tint)
            } else {
                Text("Drop images or folders")
                    .font(.headline)
                Text("or paste them with ⌘V")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Choose…", action: choose)
                    .keyboardShortcut("o")
                    .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dragging ? AnyShapeStyle(.tint.quaternary) : AnyShapeStyle(.fill.quinary), in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(dragging ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary),
                              style: StrokeStyle(lineWidth: dragging ? 2 : 1.5, dash: dragging ? [] : [4, 8]))
        }
        .padding([.horizontal, .bottom], 16)
        .animation(.smooth(duration: 0.15), value: dragging)
    }
}
