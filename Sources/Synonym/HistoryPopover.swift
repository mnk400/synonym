import SwiftUI
import SynonymKit

/// Past batches, newest first. Picking one opens it as it was left.
struct HistoryPopover: View {
    let history: History
    let open: (History.Record) -> Void

    var body: some View {
        list.onAppear { history.refresh() }   // images may have left their batches since
    }

    @ViewBuilder private var list: some View {
        if history.records.isEmpty {
            ContentUnavailableView("No History Yet", systemImage: "clock",
                                   description: Text("Images you rename show up here, so you can put their original names back later."))
                .frame(width: 300, height: 200)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(history.records) { record in
                        Row(record: record) { open(record) }
                    }
                }
                .padding(6)
            }
            .frame(width: 320)
            .frame(maxHeight: 400)
            .fixedSize(horizontal: false, vertical: true)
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text(folderTitle(record.folders, images: record.count))
                            .font(.body.weight(.medium))
                        Text("\(record.count) renamed · \(when(record.date))")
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
        }
    }
}
