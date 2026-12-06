import SwiftUI
import SynonymKit

/// Everything given was renamed before: offer to put the original names back, or to name them again.
struct NothingNewView: View {
    let batch: Batch
    let back: () -> Void
    let restore: () -> Void
    let renameAgain: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "checkmark.circle")
        } description: {
            Text(batch.previous.count == 1 ? "It was renamed before." : "All \(batch.previous.count) images were renamed before.")
        } actions: {
            HStack {
                Button("Restore Original Names", action: restore)
                Button("Rename Again", action: renameAgain)
            }
            .fixedSize()
        }
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Back", systemImage: "chevron.left", action: back)
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private var title: String {
        batch.folders.count == 1 ? "Nothing new in \(FileManager.default.displayName(atPath: batch.folders[0].path))" : "Nothing new here"
    }
}
