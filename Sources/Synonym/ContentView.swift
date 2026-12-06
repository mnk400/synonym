import SwiftUI
import SynonymKit

/// The window: the drop zone, or the batch being named. Every way in ends at `open`.
/// The window keeps one width and fits its height to what it shows, growing and shrinking from the top.
struct ContentView: View {
    @State private var batch: Batch?
    @State private var choosing = false
    @State private var dragging = false
    @Environment(Inbox.self) private var inbox

    var body: some View {
        Group {
            if let batch, batch.isNothingNew {
                NothingNewView(batch: batch, back: { show(nil) }, restore: { show(Batch(restoring: batch.previous)) }) {
                    withAnimation(Self.motion) { batch.addPrevious() }
                }
                .transition(.opacity)
            } else if let batch {
                BatchView(batch: batch) { show(nil) }
                    .transition(.opacity)
            } else {
                DropView(dragging: dragging) { choosing = true }
                    .toolbar(removing: .title)
                    .toolbar {
                        ToolbarSpacer(.flexible)
                        ToolbarItem {
                            Button("History", systemImage: "clock.arrow.circlepath") {}
                        }
                    }
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 300, maxHeight: .infinity)
        .background(WindowFit(height: fit.height, width: fit.width))
        .dropDestination(for: URL.self) { urls, _ in
            open(urls)
            return true
        } isTargeted: { dragging = $0 }
        .pasteDestination(for: URL.self) { open($0) }
        .onChange(of: inbox.urls, initial: true) {
            guard !inbox.urls.isEmpty else { return }
            open(inbox.urls)
            inbox.urls = []
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image, .folder], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { open(urls) }
        }
    }

    /// The drop zone and Nothing new are a fixed 560 × 300. The list is as tall as its rows, up to ten,
    /// never shorter than that, and keeps whatever width the person gave it.
    private var fit: (height: CGFloat, width: CGFloat?) {
        guard let batch, !batch.isNothingNew else { return (300, 560) }
        return (max(300, CGFloat(min(batch.items.count, 10)) * 52 + 84), nil)
    }

    /// The one motion: a smooth spring, no bounce.
    static let motion = Animation.smooth(duration: 0.35)

    private func show(_ new: Batch?) {
        if let batch { batch.undoManager?.removeAllActions(withTarget: batch) }   // its undo steps go with it
        withAnimation(Self.motion) { batch = new }
    }

    /// While a batch waits for review, new images join it; otherwise they start a new one.
    private func open(_ urls: [URL]) {
        if let batch, batch.phase != .done {
            withAnimation(Self.motion) { batch.add(urls) }
            return
        }
        let new = Batch(urls)
        guard new.total > 0 else { return NSSound.beep() }
        show(new)
    }
}
