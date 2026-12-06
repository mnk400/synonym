import SwiftUI
import SynonymKit

/// The window: the drop zone, or the batch being named. Every way in ends at `open`.
/// The window keeps one width and fits its height to what it shows, growing and shrinking from the top.
struct ContentView: View {
    @State private var batch: Batch?
    @State private var choosing = false
    @State private var dragging = false
    @State private var showingHistory = false
    @State private var unavailable = Naming.onDeviceUnavailable
    @Environment(Inbox.self) private var inbox
    @Environment(History.self) private var history

    var body: some View {
        Group {
            if let batch {
                BatchView(batch: batch, close: { show(nil) }) {
                    show(Batch(restoring: batch.previous))
                }
                .transition(.opacity)
            } else {
                Group {
                    if let unavailable { UnavailableView(reason: unavailable) } else { DropView(dragging: dragging) { choosing = true } }
                }
                    .toolbar(removing: .title)
                    .toolbar {
                        ToolbarSpacer(.flexible)
                        ToolbarItem {
                            Button("History", systemImage: "clock.arrow.circlepath") { showingHistory.toggle() }
                                .keyboardShortcut("y")
                                .popover(isPresented: $showingHistory, arrowEdge: .bottom) {
                                    HistoryPopover(history: history) { record in
                                        let batch = Batch(record, history: history)
                                        guard !batch.items.isEmpty else { return NSSound.beep() }   // its folder is out of reach
                                        show(batch)
                                    }
                                }
                        }
                    }
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: fit.height, maxHeight: .infinity)
        .modifier(GlassWindow())
        .background(WindowFit(height: fit.height, width: fit.width))
        .dropDestination(for: URL.self) { urls, _ in
            open(urls)
            return true
        } isTargeted: { dragging = $0 }
        .pasteDestination(for: URL.self) { open($0) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            unavailable = Naming.onDeviceUnavailable   // back from System Settings, maybe
        }
        .onChange(of: inbox.urls, initial: true) {
            guard !inbox.urls.isEmpty else { return }
            open(inbox.urls)
            inbox.urls = []
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image, .folder], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { open(urls) }
        }
    }

    /// The drop zone is a fixed 560 × 300. The list is as tall as its rows, up to ten, and the previously
    /// renamed row; never shorter than 300 unless that row is all there is. It keeps the width it was given.
    private var fit: (height: CGFloat, width: CGFloat?) {
        guard let batch else { return (300, 560) }
        if batch.items.isEmpty { return (100, nil) }   // only the previously renamed row, and no bar
        let rows = CGFloat(min(batch.items.count, 10)) * 52 + (batch.previous.isEmpty ? 0 : 76)
        return (max(300, rows + 84), nil)
    }

    /// The one motion: a smooth spring, no bounce.
    static let motion = Animation.smooth(duration: 0.35)

    private func show(_ new: Batch?) {
        if let batch { batch.undoManager?.removeAllActions(withTarget: batch) }   // its undo steps go with it
        new?.history = history
        showingHistory = false
        withAnimation(Self.motion) { batch = new }
    }

    /// While a batch waits for review, new images join it; otherwise they start a new one.
    private func open(_ urls: [URL]) {
        guard unavailable == nil else { return NSSound.beep() }
        if let batch, batch.takesImages {
            withAnimation(Self.motion) { batch.add(urls) }
            return
        }
        let new = Batch(urls)
        guard new.total > 0 else { return NSSound.beep() }
        show(new)
    }
}

/// Liquid Glass for the window's background, toned a quarter of the way away from the text color:
/// darker in dark mode, lighter in light mode, so names stay clear over any wallpaper.
private struct GlassWindow: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background {
                Rectangle().fill(.clear)
                    .glassEffect(.regular.tint((colorScheme == .dark ? Color.black : .white).opacity(0.25)), in: .rect)
                    .ignoresSafeArea()
            }
            .containerBackground(.clear, for: .window)
    }
}
