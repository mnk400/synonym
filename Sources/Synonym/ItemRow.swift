import SwiftUI
import SynonymKit

/// One image: thumbnail, the new name over the old one, and its state on the right: a checkbox
/// while reviewing, a checkmark once renamed that turns into Put Back on hover.
struct ItemRow: View {
    @Binding var item: Batch.Item
    let kind: Batch.Kind
    let phase: Batch.Phase
    let busy: Bool   // being named right now
    let selected: Bool
    let order: Int?   // its place in the list while rows move top to bottom; nil the rest of the time
    let putBack: () -> Void
    @State private var hovering = false
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(url: item.url, size: 40)
                .opacity(dimmed ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 3) {
                title
                    .font(.body.weight(.medium))
                    .help(fullName)   // in full, when the row cuts it short
                subtitle
                    .font(.subheadline)
                    .help(subtitle)
                    .foregroundStyle(warning ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .opacity(dimmed ? 0.5 : 1)
            .accessibilityElement(children: .combine)   // one element: the new name and the old
            .accessibilityActions {   // on the name, so VoiceOver offers it once
                if item.status == .renamed { Button("Put Back Name", action: putBack) }
            }
            Spacer(minLength: 8)
            trailing
                .frame(width: 20)
                .animation(.easeOut(duration: 0.12), value: hovering || selected)
        }
        .frame(height: 44)
        .contentShape(.rect)
        .onHover { hovering = $0 }
        // Names crossfade in as they arrive; renaming sweeps down the list, a row a moment after the one above.
        .animation(item.status == .renamed ? cascade(0.03) : ContentView.motion, value: item.status)
        .opacity(shown || order == nil ? 1 : 0)
        .onAppear { withAnimation(cascade(0.02)) { shown = true } }   // as the batch opens, rows fade in top to bottom
    }

    /// The one motion, started `step` later for each row above this one (the first ten), while rows cascade.
    private func cascade(_ step: Double) -> Animation {
        guard let order, !reduceMotion else { return ContentView.motion }
        return ContentView.motion.delay(Double(min(order, 9)) * step)
    }

    @ViewBuilder private var trailing: some View {
        if item.status == .renamed {
            if hovering || selected {   // or selected, for the keyboard
                Button("Put Back \(item.id.lastPathComponent)", systemImage: "arrow.uturn.backward", action: putBack)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Put back \(item.id.lastPathComponent)")
                    .transition(.opacity)
            } else {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.green)
                    .accessibilityLabel("Renamed")
                    .transition(.opacity)
            }
        } else if item.isProposed && phase != .done {
            Toggle(kind == .restore ? "Restore \(item.id.lastPathComponent)" : "Rename \(item.id.lastPathComponent)", isOn: $item.included)
                .toggleStyle(.checkbox)
                .labelsHidden()
        } else {
            Color.clear   // holds the column, so names don't shift as checkboxes come and go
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
        case .proposed where phase == .done: Text(kind == .restore ? "Not restored" : "Not renamed")
        case .proposed(let target) where kind == .restore && originalTaken(target):
            Text("\(item.id.lastPathComponent) · \(item.original ?? "") is taken")
        case .unchanged: Text(kind == .restore ? "Has its original name" : "Already well named")
        case .skipped(let reason): Text("Skipped · \(reason)")
        case .renamed: Text("was \(item.id.lastPathComponent)")
        case .undone: Text("Name put back")
        case .proposed: Text(item.id.lastPathComponent)
        case .failed(let reason): Text(kind == .restore ? "Couldn’t restore · \(reason)" : "Couldn’t rename · \(reason)")
        }
    }

    /// The name the row shows, uncut.
    private var fullName: String {
        if case .proposed(let target) = item.status, phase != .done { return target.lastPathComponent }
        return item.url.lastPathComponent
    }

    /// Restoring, another file has the original name, so this one gets " 2".
    private func originalTaken(_ target: URL) -> Bool {
        guard let original = item.original else { return false }
        return (original as NSString).deletingPathExtension.lowercased() != target.deletingPathExtension().lastPathComponent.lowercased()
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
}
