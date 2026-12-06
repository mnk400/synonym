import QuickLook
import SwiftUI
import SynonymKit

/// The list of images in a batch, with the bar that moves it along.
struct BatchView: View {
    @Bindable var batch: Batch
    let close: () -> Void
    @State private var selection: URL?
    @State private var preview: URL?
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        List(selection: $selection) {
            ForEach($batch.items) { $item in
                ItemRow(item: $item, phase: batch.phase, selected: selection == item.id) {
                    if !batch.putBack(item.id) { NSSound.beep() }
                }
            }
        }
        .onKeyPress(.space) {
            preview = batch.items.first { $0.id == selection }?.url
            return .handled
        }
        .quickLookPreview($preview, in: batch.items.map(\.url))
        .safeAreaBar(edge: .bottom) { BatchBar(batch: batch, close: close) }
        .toolbar { ToolbarSpacer(.flexible) }   // a toolbar, so the title and subtitle stack like Mail's
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .task(id: batch.round) { await batch.name() }
        .onAppear { batch.undoManager = undoManager }
    }

    private var title: String {
        batch.folders.count == 1 ? FileManager.default.displayName(atPath: batch.folders[0].path) : plural(batch.total, "image")
    }

    private var subtitle: String {
        batch.folders.count == 1 ? plural(batch.total, "image") : plural(batch.folders.count, "folder")
    }
}

/// Progress while naming, counts while reviewing, the outcome once renamed.
private struct BatchBar: View {
    let batch: Batch
    let close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            status
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            switch batch.phase {
            case .naming:
                Button("Cancel", action: close)
                    .keyboardShortcut(.cancelAction)
            case .ready:
                Button("Cancel", action: close)
                    .keyboardShortcut(.cancelAction)
                if batch.toRename > 0 {
                    Button(batch.kind == .restore ? "Restore \(batch.toRename)" : "Rename \(batch.toRename)") { batch.rename() }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { batch.rename(); close() }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                }
            case .done:
                Button("Undo All") { batch.putBackAll() }
                Button("Done", action: close)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var verb: String { batch.kind == .restore ? "Restored" : "Renamed" }

    @ViewBuilder private var status: some View {
        switch batch.phase {
        case .naming:
            HStack(spacing: 10) {
                Text("Naming \(min(batch.named + 1, batch.items.count)) of \(batch.items.count)…")
                ProgressView(value: Double(batch.named), total: Double(max(batch.items.count, 1)))
                    .frame(width: 120)
            }
        case .ready:
            HStack(spacing: 8) {
                let notes = [
                    batch.unchanged > 0 ? String(localized: "\(batch.unchanged) already well named") : nil,
                    batch.skipped > 0 ? String(localized: "\(batch.skipped) skipped") : nil,
                    batch.previous.isEmpty ? nil : String(localized: "\(batch.previous.count) previously renamed"),
                ].compactMap(\.self)
                Text(notes.joined(separator: " · "))
                if !batch.previous.isEmpty {
                    Button("Rename Again") { batch.addPrevious() }
                        .controlSize(.small)
                        .help("Name these \(plural(batch.previous.count, "image")) again and add them to the list")
                }
            }
        case .done:
            Label {
                if batch.failed == 0 {
                    Text("\(verb) \(plural(batch.renamed, "image"))")
                } else {
                    Text("\(verb) \(batch.renamed) of \(plural(batch.renamed + batch.failed, "image"))")
                }
            } icon: {
                Image(systemName: batch.failed == 0 ? "checkmark" : "exclamationmark.triangle")
                    .foregroundStyle(batch.failed == 0 ? .green : .orange)
            }
        }
    }
}

/// "1 image", "7 images".
func plural(_ count: Int, _ word: String) -> String {
    "\(count) \(word)\(count == 1 ? "" : "s")"
}
