import AppKit
import Observation
import SynonymKit

/// Where Synonym can be found (§11). In the menu bar while it has automations, which run with the window closed;
/// in the Dock while its window is open. With neither it stays in the Dock, so it never runs out of sight.
@Observable final class Presence {
    /// The window says when it opens and closes. It opens at every launch (closed again at login), and an app
    /// that starts in the Dock is brought to the front by whatever opened it: one that starts out of it isn't.
    var windowOpen = true
    /// Taken out of the menu bar by hand (⌘-drag, System Settings): the Dock icon stays, until the next launch.
    var removedFromMenuBar = false
    var inMenuBar: Bool { !automations.list.isEmpty && !removedFromMenuBar }
    var inDock: Bool { windowOpen || !inMenuBar }

    @ObservationIgnored private let automations: Automations

    init(automations: Automations) {
        self.automations = automations
        let dock = Observations { [weak self] in self?.inDock }
        Task {
            var shown = true   // it starts in the Dock
            for await inDock in dock {
                guard let inDock else { return }
                guard inDock != shown else { continue }   // any change to the list comes through, not only this
                shown = inDock
                NSApp.setActivationPolicy(inDock ? .regular : .accessory)
                if inDock { NSApp.activate() }   // back in the Dock for a window opened from the menu bar: in front, with its menus
            }
        }
    }
}
