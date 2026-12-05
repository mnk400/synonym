import SwiftUI

@main
struct SynonymApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        Window("Synonym", id: "main") {
            DropView()
                .toolbar(removing: .title)
                .toolbar {
                    ToolbarSpacer(.flexible)
                    ToolbarItem {
                        Button("History", systemImage: "clock.arrow.circlepath") {}
                    }
                }
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// History makes the app worth keeping around: closing the window doesn't quit it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
