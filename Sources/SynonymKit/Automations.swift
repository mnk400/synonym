import Foundation
import Observation
import ServiceManagement

/// Folders whose new images are renamed as they arrive (§10), kept in one JSON file. Owns the watcher and the
/// runner; each automation's renames for a day are one batch in History, so they're put back like any other.
@MainActor @Observable
public final class Automations {
    public enum Kind: String, Codable, Sendable { case screenshots, folder }

    public struct Automation: Codable, Identifiable, Sendable {
        public let id: UUID
        public let kind: Kind
        /// For screenshots, where they were going when last looked.
        public internal(set) var folder: URL
        /// Turned on: images added to the folder before this are left alone.
        public internal(set) var since: Date
        public internal(set) var on = true
        /// Today's batch in History.
        var day: Day?
    }

    struct Day: Codable, Sendable {
        var date: Date
        var batch: UUID
    }

    private struct Saved: Codable {
        var automations: [Automation]
        var lastEvent: UInt64?
    }

    public private(set) var list: [Automation] = []
    public var hasScreenshots: Bool { list.contains { $0.kind == .screenshots } }

    /// Renamed today and still renamed: History's count for today's batch, so putting back takes them off.
    public func renamedToday(_ automation: Automation) -> Int {
        guard let day = automation.day, Calendar.current.isDateInToday(day.date) else { return 0 }
        return history.records.first { $0.id == day.batch }?.count ?? 0
    }

    @ObservationIgnored private let history: History
    @ObservationIgnored private let runner: Runner
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let opensAtLogin: Bool
    @ObservationIgnored private var watcher: Watcher?
    @ObservationIgnored private var watching: [URL] = []
    @ObservationIgnored private var lastEvent: UInt64?   // saved: where the next launch's stream starts
    @ObservationIgnored private var seenEvent: UInt64?   // the newest one in, saved once the runner is idle

    public nonisolated static var defaultFile: URL { .applicationSupportDirectory.appending(path: "Synonym/Automations.json") }

    /// `file: nil` keeps them in memory only. `opensAtLogin`: Synonym opens at login while there are any.
    public init(history: History, file: URL? = Automations.defaultFile, runner: Runner = Runner(), opensAtLogin: Bool = true) {
        self.history = history
        self.runner = runner
        self.file = file
        self.opensAtLogin = opensAtLogin
        if let file, let data = try? Data(contentsOf: file), let saved = try? Self.decoder.decode(Saved.self, from: data) {
            list = saved.automations
            lastEvent = saved.lastEvent
        }
        runner.renamed = { [weak self] id, url in self?.renamed(id, url) }
        runner.idle = { [weak self] in self?.caughtUp() }
        followScreenshots()
        update()
    }

    // MARK: Changing them

    /// Turned on from now: what's in the folder already is left alone. Reading it once makes macOS ask for access
    /// now (Desktop, Documents), not at login with no one there. False when the folder has one already.
    @discardableResult
    public func add(_ kind: Kind, folder: URL? = nil) -> Bool {
        guard let folder = kind == .screenshots ? Self.screenshotFolder : folder,
              !list.contains(where: { Self.same($0.folder, folder) }) else { return false }
        _ = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
        list.append(Automation(id: UUID(), kind: kind, folder: folder, since: .now))
        if list.count == 1 { openAtLogin(true) }   // only then: turned off in System Settings, it stays off
        update()
        return true
    }

    /// One automation per folder, however its path is spelled.
    private static func same(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().path.lowercased() == b.resolvingSymlinksInPath().path.lowercased()
    }

    public func remove(_ id: UUID) {
        list.removeAll { $0.id == id }
        if list.isEmpty { openAtLogin(false) }
        update()
    }

    /// Turned on again, it starts from now, like a new one.
    public func set(_ id: UUID, on: Bool) {
        guard let i = list.firstIndex(where: { $0.id == id }), list[i].on != on else { return }
        list[i].on = on
        if on { list[i].since = .now }
        update()
    }

    /// Images in the folder it never looked at (there before, or added while it was off), never renamed either:
    /// for Review Already Here. Ones it looked at (put back, failed) aren't offered again.
    public func alreadyHere(_ id: UUID) -> [URL] {
        guard let automation = list.first(where: { $0.id == id }) else { return [] }
        return Files.images(in: [automation.folder]).filter { url in
            guard Files.mark(of: url) == nil, !Files.seen(url) else { return false }
            return automation.kind == .folder || Naming.isScreenCapture(url.deletingPathExtension().lastPathComponent)
        }
    }

    /// The screenshot location may have moved (System Settings, the Screenshot app): looked at on launch and
    /// whenever the tray opens. Screenshots already in the new place are left alone, as for a new automation.
    public func followScreenshots() {
        let folder = Self.screenshotFolder
        guard let i = list.firstIndex(where: { $0.kind == .screenshots }), list[i].folder != folder else { return }
        list[i].folder = folder
        list[i].since = .now
        update()
    }

    /// Where screenshots go: the Screenshot app's choice, else the Desktop.
    public static var screenshotFolder: URL {
        let set = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let set, !set.isEmpty else { return home.appending(path: "Desktop") }
        return URL(filePath: (set as NSString).expandingTildeInPath, directoryHint: .isDirectory)
    }

    private func openAtLogin(_ open: Bool) {
        guard opensAtLogin else { return }
        _ = try? open ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
    }

    // MARK: Running

    /// After any change: the runner's rules, the watcher's folders, the file, opening at login.
    private func update() {
        let active = list.filter(\.on)
        var rules: [UUID: Runner.Rule] = [:]
        for automation in active {
            rules[automation.id] = Runner.Rule(folder: automation.folder, since: automation.since, screenCapturesOnly: automation.kind == .screenshots)
        }
        runner.rules = rules
        var folders: [URL] = []
        for automation in active where !folders.contains(automation.folder) { folders.append(automation.folder) }
        if folders != watching {
            // The first stream picks up from the last launch; a new one for changed folders, from where this one is.
            let since = watcher?.last ?? lastEvent
            watcher = nil
            watcher = folders.isEmpty ? nil : Watcher(folders, since: since) { [weak self] in self?.changed($0) }
            watching = folders
        }
        save()
    }

    func changed(_ change: Watcher.Change) {
        seenEvent = change.last
        runner.look(at: change.paths)
        if change.lost {   // FSEvents can't say what changed: look at everything in the folders
            runner.look(at: Files.images(in: watching).map(\.path))
        }
        if runner.isIdle { caughtUp() }
    }

    /// Nothing waiting or being named: everything up to the newest event is done, so a relaunch can start after it.
    private func caughtUp() {
        guard let seenEvent, seenEvent != lastEvent else { return }
        lastEvent = seenEvent
        save()
    }

    /// Into the automation's batch for today, in History.
    private func renamed(_ id: UUID, _ url: URL) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        if list[i].day.map({ !Calendar.current.isDateInToday($0.date) }) ?? true { list[i].day = Day(date: .now, batch: UUID()) }
        Files.setBatch(url, list[i].day!.batch)
        history.add(list[i].day!.batch, folder: url.deletingLastPathComponent())
        save()
    }

    private func save() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Self.encoder.encode(Saved(automations: list, lastEvent: lastEvent)).write(to: file, options: .atomic)
    }

    private static let encoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e }()
    private static let decoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
