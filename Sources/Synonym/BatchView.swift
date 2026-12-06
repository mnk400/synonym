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
                ItemRow(item: $item, phase: batch.phase, busy: batch.current == item.id, selected: selection == item.id) {
                    if !batch.putBack(item.id) { NSSound.beep() }
                }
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
        .safeAreaBar(edge: .bottom) { BatchBar(batch: batch, close: close) }
        .toolbar {
            ToolbarItem(placement: .navigation) { BackButton(action: close) }
            ToolbarSpacer(.flexible)   // a toolbar, so the title and subtitle stack like Mail's
        }
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .task(id: batch.round) { await batch.name() }
        .onAppear { batch.undoManager = undoManager }
    }

    private var title: String { folderTitle(batch.folders, images: batch.total) }

    private var subtitle: String {
        if batch.reopened, batch.phase == .done, let date = batch.date {
            return "Renamed \(when(date, midSentence: true))"
        }
        return batch.folders.count == 1 ? plural(batch.total, "image") : plural(batch.folders.count, "folder")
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

    @ViewBuilder private var status: some View {
        switch batch.phase {
        case .naming:
            HStack(spacing: 10) {
                Text("Naming \(min(batch.named + 1, batch.items.count)) of \(batch.items.count)…")
                ProgressView(value: Double(batch.named), total: Double(max(batch.items.count, 1)))
                    .frame(width: 120)
            }
        case .ready:
            HStack(spacing: 4) {
                let notes = [
                    batch.unchanged > 0 ? String(localized: "\(batch.unchanged) already well named") : nil,
                    batch.skipped > 0 ? String(localized: "\(batch.skipped) skipped") : nil,
                ].compactMap(\.self)
                if !notes.isEmpty {
                    Text(notes.joined(separator: " · ") + (batch.previous.isEmpty ? "" : " ·"))
                }
                if !batch.previous.isEmpty {
                    RenameAgain(count: batch.previous.count) { batch.addPrevious() }
                        .padding(.leading, notes.isEmpty ? -6 : 0)   // the text lines up; only the highlight sticks out
                }
            }
        case .done where batch.reopened:
            Text("\(batch.renamed) renamed")   // a count, not an outcome: nothing just happened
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

/// "18 previously renamed", which turns into "Rename Again" while the pointer is over it.
private struct RenameAgain: View {
    let count: Int
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {   // both laid out, so the width doesn't jump
                Text("\(count) previously renamed")
                    .opacity(hovering ? 0 : 1)
                Label("Rename Again", systemImage: "arrow.clockwise")
                    .foregroundStyle(.primary)
                    .opacity(hovering ? 1 : 0)
            }
        }
        .buttonStyle(Highlight(on: hovering))
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.2), value: hovering)
        .help("Name these \(plural(count, "image")) again and add them to the list")
        .accessibilityLabel("Rename \(plural(count, "previously renamed image")) again")
    }

    private struct Highlight: ButtonStyle {
        let on: Bool
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background {
                    Capsule()
                        .fill(configuration.isPressed ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.fill.tertiary))
                        .opacity(on || configuration.isPressed ? 1 : 0)
                }
                .contentShape(.capsule)
        }
    }
}
