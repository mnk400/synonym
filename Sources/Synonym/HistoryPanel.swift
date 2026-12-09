import SwiftUI
import SynonymKit

/// Past batches, newest first, in the History tray. Picking one opens it as it was left. An automation's day
/// carries its badge and says the day, not a time: it grows until the day is over.
/// The tray sets the width and stops the list at the window's bottom edge.
struct HistoryPanel: View {
    let history: History
    let open: (History.Record) -> Void

    var body: some View {
        if history.records.isEmpty {
            ContentUnavailableView("No History Yet", systemImage: "clock",
                                   description: Text("Images you rename show up here, so you can put their original names back later."))
                .frame(height: 200)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(history.records) { record in
                        Row(record: record) { open(record) }
                    }
                }
                .padding(6)
            }
        }
    }

    private struct Row: View {
        let record: History.Record
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: record.folders.first?.path ?? "/"))
                        .resizable()
                        .frame(width: 32, height: 32)
                        .overlay(alignment: .bottomTrailing) {
                            if record.automation != nil { AutomationBadge() }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(folderTitle(record.folders))
                            .font(.body.weight(.medium))
                        Text(record.automation == nil ? "\(record.count) renamed · \(when(record.date))" : "\(record.count) renamed \(onDay(record.date)) · Automation")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.fill.tertiary.opacity(hovering ? 1 : 0), in: .rect(cornerRadius: 8))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(record.automation == nil ? "" : "Renamed by an automation as they arrived")
        }
    }

    /// The Automations tray's symbol, on the folder's corner.
    private struct AutomationBadge: View {
        var body: some View {
            Image(systemName: Tray.automations.symbol)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 16, height: 16)
                .background(.tint, in: .circle)
                .offset(x: 3, y: 2)
                .accessibilityLabel("Automation")
        }
    }
}
