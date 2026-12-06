import SwiftUI

/// Back to the empty window, from any other screen. Escape too. Nothing is lost that wasn't renamed:
/// naming stops, proposals are dropped, and what was renamed stays, in history.
struct BackButton: View {
    let action: () -> Void

    var body: some View {
        Button("Back", systemImage: "chevron.left", action: action)
            .keyboardShortcut(.cancelAction)
            .help("Back")
    }
}
