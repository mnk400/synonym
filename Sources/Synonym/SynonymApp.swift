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
@Observable final class Inbox {
    var urls: [URL] = []
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let inbox = Inbox()
    let history = History()

    /// For trying the app without clicking: `SYNONYM_OPEN=<folder> Synonym.app/Contents/MacOS/Synonym`
    /// opens the folder shortly after launch, the way a drop would.
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let path = ProcessInfo.processInfo.environment["SYNONYM_OPEN"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.inbox.urls = [URL(fileURLWithPath: path)] }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        inbox.urls += urls
    }

    /// History makes the app worth keeping around: closing the window doesn't quit it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
