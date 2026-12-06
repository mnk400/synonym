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
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 560, height: 352)
        .restorationBehavior(.disabled)   // always opens as the empty window
        .windowToolbarStyle(.unified)
    }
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
