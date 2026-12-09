import SwiftUI
import SynonymKit

/// Folders whose new images are renamed as they arrive, in the Automations tray (§10). Each row: what it
/// watches, today's count, a switch; the rest in its context menu. The tray sets the width.
struct AutomationsPanel: View {
    let automations: Automations
    /// Opens a batch of images already in a folder, to review like any other.
    let review: ([URL]) -> Void
    let addFolder: () -> Void
    /// Images in each folder it never looked at, read once as the tray opens, not on every redraw.
    @State private var here: [UUID: [URL]] = [:]

    var body: some View {
        VStack(spacing: 0) {
            if automations.list.isEmpty {
                ContentUnavailableView("No Automations", systemImage: Tray.automations.symbol,
                                       description: Text("Name new images as they arrive in a folder, like your screenshots. Every rename is kept in History."))
                    .frame(height: 180)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(automations.list) { automation in
                            Row(automation: automation, automations: automations, here: here[automation.id] ?? [], review: review)
                        }
                    }
                    .padding(6)
                }
            }
            HStack {
                if !automations.hasScreenshots {
                    Button("Add Screenshots") { if !automations.add(.screenshots) { NSSound.beep() } }   // its folder has one
                }
                Spacer()
                Button("Add Folder…", action: addFolder)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .task(id: automations.list.map(\.id)) {
            here = Dictionary(uniqueKeysWithValues: automations.list.map { ($0.id, automations.alreadyHere($0.id)) })
        }
    }

    private struct Row: View {
        let automation: Automations.Automation
        let automations: Automations
        let here: [URL]
        let review: ([URL]) -> Void

        var body: some View {
            HStack(spacing: 10) {
                icon.frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(automation.kind == .screenshots ? "Screenshots" : folderName)
                        .font(.body.weight(.medium))
                    Text(status)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Toggle(automation.kind == .screenshots ? "Screenshots" : folderName, isOn: Binding(
                    get: { automation.on },
                    set: { on in withAnimation(ContentView.motion) { automations.set(automation.id, on: on) } }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect)
            .help(automation.folder.path)
            .contextMenu {
                if !here.isEmpty {
                    Button("Review \(here.count) Already Here") { review(here) }
                }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([automation.folder]) }
                Divider()
                Button("Remove", role: .destructive) { withAnimation(ContentView.motion) { automations.remove(automation.id) } }
            }
        }

        private var folderName: String { FileManager.default.displayName(atPath: automation.folder.path) }

        /// Finder's icon for a folder; the Screenshot app's for screenshots, so both are full-color icons of one size.
        private var icon: some View {
            let screenshot = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.screenshot.launcher")
            let path = automation.kind == .screenshots ? screenshot?.path ?? automation.folder.path : automation.folder.path
            return Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
        }

        /// "Desktop · 14 renamed today" for screenshots, which can go anywhere (but not "Screenshots · …" twice);
        /// "Off" when off.
        private var status: String {
            guard automation.on else { return "Off" }
            let renamed = automations.renamedToday(automation)
            let today = renamed == 0 ? "Nothing new today" : "\(renamed) renamed today"
            let showFolder = automation.kind == .screenshots && folderName.localizedCaseInsensitiveCompare("Screenshots") != .orderedSame
            return showFolder ? "\(folderName) · \(today)" : today
        }
    }
}
