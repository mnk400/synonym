import QuickLookThumbnailing
import SwiftUI
import SynonymKit

/// One image: checkbox, thumbnail, the new name over the old one.
struct ItemRow: View {
    @Binding var item: Batch.Item
    let phase: Batch.Phase
    @State private var thumbnail: NSImage?
    @Environment(\.displayScale) private var scale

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
        }
        .frame(height: 44)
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
        case .pending:
            Text("A name on its way here").redacted(reason: .placeholder)
        case .proposed(let target) where phase != .done:
            fileName(target)
        default:
            fileName(item.url)
        }
    }

    private var subtitle: Text {
        switch item.status {
        case .pending: Text(item.id.lastPathComponent)
        case .proposed: Text(phase == .done ? "Not renamed" : item.id.lastPathComponent)
        case .unchanged: Text("Already well named")
        case .skipped(let reason): Text("Skipped · \(reason)")
        case .renamed: Text("was \(item.id.lastPathComponent)")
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
        case .unchanged, .skipped: true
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
