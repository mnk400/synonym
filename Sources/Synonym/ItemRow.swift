import QuickLookThumbnailing
import SwiftUI
import SynonymKit

/// One image: checkbox, thumbnail, the new name over the old one.
struct ItemRow: View {
    @Binding var item: Batch.Item
    let phase: Batch.Phase
    let busy: Bool   // being named right now
    let selected: Bool
    let putBack: () -> Void
    @State private var thumbnail: NSImage?
    @State private var hovering = false
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            leading
                .frame(width: 16)
            Image(nsImage: thumbnail ?? NSImage())
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .background(.fill.tertiary)
                .clipShape(.rect(cornerRadius: 7))
                .opacity(dimmed ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 3) {
                title
                    .font(.body.weight(.medium))
                subtitle
                    .font(.subheadline)
                    .foregroundStyle(warning ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .opacity(dimmed ? 0.5 : 1)
            Spacer(minLength: 0)
            if item.status == .renamed {
                // Shows on hover, or when the row is selected for the keyboard.
                Button("Put Back \(item.id.lastPathComponent)", systemImage: "arrow.uturn.backward", action: putBack)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Put back \(item.id.lastPathComponent)")
                    .opacity(hovering || selected ? 1 : 0)
                    .animation(.easeOut(duration: 0.12), value: hovering)
            }
        }
        .frame(height: 44)
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .task(id: item.url) { thumbnail = await loadThumbnail() }
    }

    @ViewBuilder private var leading: some View {
        if item.status == .renamed {
            Image(systemName: "checkmark")
                .fontWeight(.semibold)
                .foregroundStyle(.green)
        } else if item.isProposed && phase != .done {
            Toggle("Rename \(item.id.lastPathComponent)", isOn: $item.included)
                .toggleStyle(.checkbox)
                .labelsHidden()
        } else {
            Color.clear   // holds the column, so thumbnails line up
        }
    }

    @ViewBuilder private var title: some View {
        switch item.status {
        case .pending where busy && !reduceMotion:
            placeholder   // pulses while the model looks at this one
                .phaseAnimator([1, 0.35]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.9) }
        case .pending:
            placeholder
        case .proposed(let target) where phase != .done:
            fileName(target)
        default:
            fileName(item.url)
        }
    }

    private var placeholder: some View {
        Text("A name on its way here").redacted(reason: .placeholder)
    }

    private var subtitle: Text {
        switch item.status {
        case .pending: Text(item.id.lastPathComponent)
        case .proposed: Text(phase == .done ? "Not renamed" : item.id.lastPathComponent)
        case .unchanged: Text("Already well named")
        case .skipped(let reason): Text("Skipped · \(reason)")
        case .renamed: Text("was \(item.id.lastPathComponent)")
        case .undone: Text("Name put back")
        case .failed(let reason): Text("Couldn't rename · \(reason)")
        }
    }

    /// The name, with its extension dimmed.
    private func fileName(_ url: URL) -> Text {
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        return ext.isEmpty ? Text(base) : Text("\(base)\(Text(".\(ext)").foregroundStyle(.secondary).fontWeight(.regular))")
    }

    private var dimmed: Bool {
        switch item.status {
        case .unchanged, .skipped, .undone: true
        case .proposed: !item.included || phase == .done
        default: false
        }
    }

    private var warning: Bool {
        switch item.status {
        case .skipped, .failed: true
        default: false
        }
    }

    private func loadThumbnail() async -> NSImage? {
        let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 40, height: 40), scale: scale, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}
