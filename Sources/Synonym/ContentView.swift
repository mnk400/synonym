import SwiftUI
import SynonymKit
import UniformTypeIdentifiers

/// The window: the drop zone, or the batch being named. Every way in ends at `open`.
/// The window keeps one width and fits its height to what it shows, growing and shrinking from the top.
struct ContentView: View {
    @State private var batch: Batch?
    @State private var choosing = false
    @State private var picking = Picking.images   // what the open panel is for
    @State private var dragging = false
    @State private var trays = Trays()
    @State private var behind: Batch?   // the review a restore was opened from: Back returns to it
    @State private var unavailable = Naming.onDeviceUnavailable
    @State private var notice: String?
    @State private var id = UUID()   // this window, for its menu actions
    @Environment(Inbox.self) private var inbox
    @Environment(History.self) private var history
    @Environment(Automations.self) private var automations
    @Environment(Presence.self) private var presence

    var body: some View {
        Group {
            if let batch {
                BatchView(batch: batch, close: back) {
                    show(Batch(restoring: batch.previous), returningTo: batch)
                }
                .id(ObjectIdentifier(batch))   // a new view for each batch, so it starts naming and gets the undo manager
                .transition(.opacity)
            } else {
                Group {
                    if let unavailable { UnavailableView(reason: unavailable) } else { DropView(dragging: dragging, notice: notice) { choose(.images) } }
                }
                .trays(trays, willOpen: refresh) { tray in
                    switch tray {
                    case .automations:
                        AutomationsPanel(automations: automations, review: open) {
                            trays.close()
                            choose(.folder)
                        }
                    case .history:   // ⌘Y in the File menu
                        HistoryPanel(history: history) { record in
                            let batch = Batch(record, history: history)
                            guard !batch.items.isEmpty else { return NSSound.beep() }   // its folder is out of reach
                            show(batch)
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
        .task(id: unavailable) {   // it can come on by itself: a download finishes, a cold start settles
            while unavailable == .preparing, (try? await Task.sleep(for: .seconds(3))) != nil {
                unavailable = Naming.onDeviceUnavailable
            }
        }
        .onAppear { presence.windowOpen = true }
        .onDisappear { presence.windowOpen = false }
        .onChange(of: inbox.urls, initial: true) { openInbox() }
        .onChange(of: inbox.tray, initial: true) { openTray() }
        .onChange(of: unavailable) { openInbox() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: picking == .folder ? [.folder] : Self.openable,
                      allowsMultipleSelection: picking == .images) { result in
            guard case .success(let urls) = result else { return }
            switch picking {
            case .images: open(urls)
            case .folder: if let folder = urls.first, !automations.add(.folder, folder: folder) { NSSound.beep() }   // it has one
            }
        }
        .fileDialogMessage(picking == .folder ? "Choose a folder: new images in it will be named as they arrive."
                                              : "Choose images, or folders of images, to name.")
        .focusedSceneValue(\.choose, unavailable == nil && batch?.takesImages != false ? MenuAction(name: "Open", window: id) {   // only where images can join
            trays.close()
            choose(.images)
        } : nil)
        .focusedSceneValue(\.showHistory, batch == nil && !choosing ? MenuAction(name: "History", window: id) { trays.toggle(.history) } : nil)   // not over the file sheet
        .task(id: notice) {   // a note, not a state: it goes after a while
            guard notice != nil, (try? await Task.sleep(for: .seconds(6))) != nil else { return }
            notice = nil
        }
    }

    /// The one open panel: images to name, or a folder for an automation.
    enum Picking { case images, folder }

    private func choose(_ what: Picking) {
        picking = what
        choosing = true
    }

    /// What a tray shows may have changed while it was shut: images left their batches, screenshots moved.
    private func refresh(_ tray: Tray) {
        switch tray {
        case .automations: automations.followScreenshots()
        case .history: history.refresh()
        }
    }

    /// The drop zone is a fixed 560 × 300. The list is as tall as its rows, up to ten, and the previously
    /// renamed row; never shorter than 300 unless that row is all there is. It keeps the width it was given.
    private var fit: (height: CGFloat, width: CGFloat?) {
        guard let batch else { return (300, 560) }
        if batch.items.isEmpty { return (100, nil) }   // only the previously renamed row, and no bar
        let rows = CGFloat(min(batch.items.count, 10)) * 52 + (batch.previous.isEmpty || batch.phase == .done ? 0 : 76)   // that row goes once renamed
        return (max(300, rows + 84), nil)
    }

    /// The kinds of image Synonym names, and folders of them.
    static let openable = Files.imageExtensions.sorted().compactMap { UTType(filenameExtension: $0) } + [.folder]

    /// The one motion: a smooth spring, no bounce.
    static let motion = Animation.smooth(duration: 0.35)

    /// Shows `new`; Back from it returns to `review`. Batches left behind take their undo steps with them.
    private func show(_ new: Batch?, returningTo review: Batch? = nil) {
        for case let old? in [batch, behind] where old !== new && old !== review {
            old.undoManager?.removeAllActions(withTarget: old)
        }
        new?.history = history
        trays.close()
        notice = nil
        behind = review
        withAnimation(Self.motion) { batch = new }
    }

    /// Back to the review a restore came from, while nothing's restored yet; otherwise to the empty window.
    private func back() {
        show(batch?.phase != .done ? behind : nil)
    }

    /// A tray asked for from the menu bar item opens over the drop zone; a batch on screen, or the open panel, stays.
    /// Refreshed here: in a window that has only just opened, the tray's own `willOpen` may not be set yet.
    private func openTray() {
        guard let tray = inbox.tray else { return }
        inbox.tray = nil
        guard batch == nil, !choosing else { return }
        refresh(tray)
        trays.show(tray)
    }

    /// Images from Finder (Open With) wait until Apple Intelligence is ready, as on a cold start.
    private func openInbox() {
        guard !inbox.urls.isEmpty, unavailable == nil else { return }
        open(inbox.urls)
        inbox.urls = []
    }

    /// Whether `url` is a folder with folders in it, which aren't searched.
    private func hasSubfolders(_ url: URL) -> Bool {
        Files.isFolder(url) && ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []).contains(where: Files.isFolder)
    }

    /// While a batch waits for review, new images join it; otherwise they start a new one.
    private func open(_ urls: [URL]) {
        guard unavailable == nil else { return NSSound.beep() }
        if let batch, batch.takesImages {
            let before = batch.total
            withAnimation(Self.motion) { batch.add(urls) }
            if batch.total == before { NSSound.beep() }   // nothing new in them
            return
        }
        let new = Batch(urls)
        guard new.total > 0 else {
            if batch == nil { notice = urls.contains(where: hasSubfolders) ? "No images there. Subfolders aren’t searched." : "No images there." }
            return NSSound.beep()
        }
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
