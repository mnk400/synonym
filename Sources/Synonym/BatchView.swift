import QuickLook
import SwiftUI
import SynonymKit

/// The list of images in a batch, with the bar that moves it along.
struct BatchView: View {
    @Bindable var batch: Batch
    let close: () -> Void
    let restore: () -> Void
    @State private var selection: URL?
    @State private var preview: URL?
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        List(selection: $selection) {
            ForEach($batch.items) { $item in
                ItemRow(item: $item, kind: batch.kind, phase: batch.phase, busy: batch.current == item.id, selected: selection == item.id) {
                    if !batch.putBack(item.id) { NSSound.beep() }
                }
            }
            if !batch.previous.isEmpty && batch.phase != .done {
                PreviousRow(images: batch.previous, alone: batch.items.isEmpty, restore: restore) {
                    withAnimation(ContentView.motion) { batch.addPrevious() }
                }
                .listRowSeparator(.hidden)
            }
        }
        .defaultScrollAnchor(.top, for: .initialOffset)
        .defaultScrollAnchor(.top, for: .sizeChanges)   // the window grows from the top: the first rows stay in view
        .scrollContentBackground(.hidden)   // the window's material shows through
        .onKeyPress(.space) {
            preview = batch.items.first { $0.id == selection }?.url
            return .handled
        }
        .quickLookPreview($preview, in: batch.items.map(\.url))
        .safeAreaBar(edge: .bottom) {
            if !batch.items.isEmpty { BatchBar(batch: batch, close: close) }   // only previously renamed: nothing to do here
        }
        .toolbar {
            ToolbarItem(placement: .navigation) { BackButton(action: close) }
            ToolbarSpacer(.flexible)   // a toolbar, so the title and subtitle stack like Mail's
        }
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .task(id: batch.round) { await batch.name() }
        .onAppear { batch.undoManager = undoManager }
    }

    private var title: String { folderTitle(batch.folders) }

    private var subtitle: String {
        if batch.reopened, batch.phase == .done, let date = batch.date {
            return "Renamed \(when(date, midSentence: true))"
        }
        if batch.kind == .restore { return "Back to original names" }   // looks like a rename otherwise
        return plural(batch.total, "image")
    }
}

/// Progress while naming, counts while reviewing, the outcome once renamed.
private struct BatchBar: View {
    let batch: Batch
    let close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            status
                .lineLimit(1)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            switch batch.phase {
            case .naming:
                EmptyView()   // Back stops it
            case .ready:
                // Images are only ever marked by renaming something; with nothing checked, Back is the way out.
                Button(batch.kind == .restore ? "Restore \(toApply)" : "Rename \(toApply)") { batch.rename() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(toApply == 0)
            case .done:
                if batch.renamed + batch.unchanged > 0 {   // unchanged ones were marked; Undo All takes that off too
                    Button("Undo All") { batch.putBackAll() }
                }
                Button("Done", action: close)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
        .frame(minHeight: 28)   // a large button's height, so the bar doesn't move when one appears
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var verb: String { batch.kind == .restore ? "Restored" : "Renamed" }

    /// A restore also counts images already at their original name: restoring takes their mark off.
    private var toApply: Int { batch.toRename + (batch.kind == .restore ? batch.unchanged : 0) }
    private var applied: Int { batch.renamed + (batch.kind == .restore ? batch.unchanged : 0) }

    @ViewBuilder private var status: some View {
        switch batch.phase {
        case .naming:
            HStack(spacing: 10) {
                Text("Naming \(min(batch.named + 1, batch.items.count)) of \(batch.items.count)…")
                ProgressView(value: Double(batch.named), total: Double(max(batch.items.count, 1)))
                    .frame(width: 120)
            }
        case .ready:
            Text([
                batch.unchanged == 0 ? nil
                    : batch.kind == .restore ? (batch.unchanged == 1 ? "1 has its original name" : String(localized: "\(batch.unchanged) have their original names"))
                    : String(localized: "\(batch.unchanged) already well named"),
                batch.skipped > 0 ? String(localized: "\(batch.skipped) skipped") : nil,
            ].compactMap(\.self).joined(separator: " · "))
        case .done where batch.reopened:
            Text("\(batch.renamed) renamed")   // a count, not an outcome: nothing just happened
        case .done:
            Label {
                if batch.failed == 0 {
                    Text("\(verb) \(plural(applied, "image"))")
                } else {
                    Text("\(verb) \(applied) of \(plural(applied + batch.failed, "image"))")
                }
            } icon: {
                Image(systemName: batch.failed == 0 ? "checkmark" : "exclamationmark.triangle")
                    .foregroundStyle(batch.failed == 0 ? .green : .orange)
            }
        }
    }
}
