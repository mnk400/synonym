import SwiftUI

/// The empty window: a drop zone for images and folders.
struct DropView: View {
    let dragging: Bool
    let notice: String?   // why the last images given didn't open
    let choose: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    /// The accent, lifted toward the text color so it stands out on glass that's tinted by what's behind:
    /// lighter in dark mode, a little deeper in light mode.
    private var accent: Color { .accentColor.mix(with: colorScheme == .dark ? .white : .black, by: 0.3) }

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(dragging ? AnyShapeStyle(accent) : AnyShapeStyle(.secondary))
                .padding(.bottom, 8)
            if dragging {
                Text("Drop to name them")
                    .font(.headline)
                    .foregroundStyle(accent)
            } else {
                Text("Drop images or folders")
                    .font(.headline)
                Text(notice ?? "or paste them with ⌘V")
                    .font(.callout)
                    .foregroundStyle(notice == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    .contentTransition(.opacity)
                Button("Choose…", action: choose)   // ⌘O is File ▸ Open…
                    .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dragging ? AnyShapeStyle(accent.opacity(0.15)) : AnyShapeStyle(.fill.quinary), in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(dragging ? AnyShapeStyle(accent) : AnyShapeStyle(.tertiary),
                              style: StrokeStyle(lineWidth: dragging ? 2 : 1.5, dash: dragging ? [] : [4, 8]))
        }
        .padding([.horizontal, .bottom], 16)
        .animation(.smooth(duration: 0.15), value: dragging)
        .animation(.smooth(duration: 0.25), value: notice)
    }
}
