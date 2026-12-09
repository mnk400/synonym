import SwiftUI
import SynonymKit

/// The menu bar item's menu (§11): each automation, checked while on, and the ways into the window. What was
/// renamed is History's, in the window: the menu only switches automations and opens it.
struct StatusMenu: View {
    let automations: Automations
    let inbox: Inbox
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section("Automations") {
            ForEach(automations.list) { automation in
                Toggle(automations.title(automation), isOn: Binding(get: { automation.on }, set: { automations.set(automation.id, on: $0) }))
            }
        }
        Divider()
        Button("Open Synonym") { show() }
        Button("Show History") { show(.history) }
        Divider()
        Button("Quit Synonym") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    /// The window, in front, with `tray` open when it shows the drop zone.
    private func show(_ tray: Tray? = nil) {
        inbox.tray = tray
        openWindow(id: "main")
        NSApp.activate()
    }
}
