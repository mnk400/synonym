import SwiftUI
import SynonymKit

@main
struct SynonymApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        Window("Synonym", id: "main") {
            ContentView()
                .environment(appDelegate.inbox)
                .environment(appDelegate.history)
                .windowFullScreenBehavior(.disabled)   // a small window with one width: nothing to fill a screen with
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 560, height: 352)
        .restorationBehavior(.disabled)   // always opens as the empty window
        .windowToolbarStyle(.unified)
        .commands { MenuCommands() }
    }
}

/// File ▸ Open… and History, so their shortcuts show up somewhere. The window says when each can run.
private struct MenuCommands: Commands {
    @FocusedValue(\.choose) private var choose
    @FocusedValue(\.showHistory) private var showHistory

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { choose?.perform() }
                .keyboardShortcut("o")
                .disabled(choose == nil)
            Button("History") { showHistory?.perform() }
                .keyboardShortcut("y")
                .disabled(showHistory == nil)
        }
    }
}

/// A menu command a window can run right now. Equal by name and window: a closure can't be compared,
/// and the menu would otherwise refresh on every update of the window.
struct MenuAction: Equatable {
    let name: String
    let window: UUID
    let perform: () -> Void
    static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.window == b.window }
}

extension FocusedValues {
    @Entry var choose: MenuAction?
    @Entry var showHistory: MenuAction?
}

/// Images handed over by Finder (Open With, drops on the Dock icon) until the window takes them.
/// With the window closed, SwiftUI opens it again for them.
@Observable final class Inbox {
    var urls: [URL] = []
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let inbox = Inbox()
    let history = History()

    func application(_ application: NSApplication, open urls: [URL]) {
        inbox.urls += urls
    }

    /// History makes the app worth keeping around: closing the window doesn't quit it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
