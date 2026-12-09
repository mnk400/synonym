import Foundation

/// Renames new images in watched folders as they arrive (§10). It's handed paths (by the watcher, or tests) and
/// takes an image once it has stopped changing, and only once: it's marked seen before it's named.
@MainActor
public final class Runner {
    /// One automation's folder, and what in it counts as new.
    public struct Rule: Sendable, Equatable {
        public var folder: URL
        /// Images added to the folder before this are left alone.
        public var since: Date
        public var screenCapturesOnly: Bool

        public init(folder: URL, since: Date, screenCapturesOnly: Bool) {
            self.folder = folder
            self.since = since
            self.screenCapturesOnly = screenCapturesOnly
        }
    }

    /// By automation id.
    public var rules: [UUID: Rule] = [:] {
        didSet {
            // Several may watch one folder (screenshots moved to a watched folder): screen captures' first, as the narrower.
            folders = [:]
            let order = rules.sorted { a, b in
                a.value.screenCapturesOnly != b.value.screenCapturesOnly ? a.value.screenCapturesOnly : a.key.uuidString < b.key.uuidString
            }
            for (id, rule) in order { folders[rule.folder.resolvingSymlinksInPath().path, default: []].append(id) }
        }
    }
    /// An automation renamed an image; it's at the URL now.
    public var renamed: (UUID, URL) -> Void = { _, _ in }
    /// Nothing is waiting or being named any more.
    public var idle: () -> Void = {}

    private let namer: Namer
    private let queue: NamingQueue?
    private let settle: Duration
    private var folders: [String: [UUID]] = [:]   // the rules by folder, as resolved paths
    private var waiting: [String: Waiting] = [:]
    /// Images waiting or in line, not seen yet, by inode: one that turns up under a new name was renamed by hand.
    private var unseen: [UInt64: String] = [:]
    /// Images this runner marked seen and is naming: a retry after a rate limit doesn't take them for seen before.
    private var claimed: Set<String> = []
    private var naming = 0
    private var ticking: Task<Void, Never>?

    /// How an image looked last, and since when; when it came, so images go to be named in the order they came.
    private struct Waiting {
        let rule: UUID
        let inode: UInt64
        let came: ContinuousClock.Instant
        var size: Int
        var modified: Date
        var since: ContinuousClock.Instant
    }

    private struct Skip: Error {}

    /// `namer` is the model; `queue` gives it its turns (nil: straight to it).
    public init(namer: @escaping Namer = Naming.onDevice, queue: NamingQueue? = .shared, settle: Duration = .seconds(2)) {
        self.namer = namer
        self.queue = queue
        self.settle = settle
    }

    public var isIdle: Bool { waiting.isEmpty && naming == 0 }

    /// Something changed at these paths. Images directly inside a watched folder wait to settle; the rest go.
    public func look(at paths: some Sequence<String>) {
        for path in paths where waiting[path] == nil {
            let url = URL(filePath: path)
            guard let ids = folders[url.deletingLastPathComponent().resolvingSymlinksInPath().path],
                  let (size, modified, inode) = Self.state(of: path) else { continue }
            if let before = unseen[inode], before != path, !FileManager.default.fileExists(atPath: before) {
                // Renamed by hand before its turn: the name it was given stays.
                waiting[before] = nil
                unseen[inode] = nil
                _ = Files.markSeen(url)
                continue
            }
            guard let id = ids.first(where: { rules[$0].map { Self.wanted(url, by: $0) } ?? false }) else { continue }
            waiting[path] = Waiting(rule: id, inode: inode, came: .now, size: size, modified: modified, since: .now)
            unseen[inode] = path
        }
        tick()
    }

    /// Checks the waiting images a few times per settle time, while there are any.
    private func tick() {
        guard ticking == nil, !waiting.isEmpty else { return }
        ticking = Task { [settle] in
            while !waiting.isEmpty {
                try? await Task.sleep(for: settle / 4)
                check()
            }
            ticking = nil
            if isIdle { idle() }
        }
    }

    /// Images still for the settle time go to be named; ones that changed start over; ones gone are forgotten.
    private func check() {
        for (path, image) in waiting.sorted(by: { $0.value.came < $1.value.came }) {
            guard let (size, modified, _) = Self.state(of: path) else {
                waiting[path] = nil
                if unseen[image.inode] == path { unseen[image.inode] = nil }
                continue
            }
            if size != image.size || modified != image.modified {
                waiting[path]!.size = size
                waiting[path]!.modified = modified
                waiting[path]!.since = .now
            } else if ContinuousClock.now - image.since >= settle {
                waiting[path] = nil
                naming += 1
                Task { await name(URL(filePath: path), image.inode, by: image.rule) }
            }
        }
    }

    /// Names and renames one image, by §2 and §3. It's marked seen when its turn comes, not while it waits in line:
    /// quit with images in line, they're still new at the next launch. Whatever goes wrong after, it stays as it is.
    private func name(_ url: URL, _ inode: UInt64, by id: UUID) async {
        defer {
            naming -= 1
            claimed.remove(url.path)
            if unseen[inode] == url.path { unseen[inode] = nil }
            if isIdle { idle() }
        }
        let model = namer
        let inTurn: Namer = { [weak self] url, again in
            guard await self?.claim(url, inode, by: id) == true else { throw Skip() }
            return try await model(url, again)
        }
        let turn = queue.map { $0.namer(.automation, inTurn) } ?? inTurn
        while true {
            do {
                let name = try await turn(url, false)
                guard rules[id] != nil else { return }   // turned off meanwhile
                guard let target = Files.target(for: url, named: name) else {
                    Files.mark(url, as: url.lastPathComponent)   // already well named
                    return
                }
                try Files.rename(url, to: target)   // gone by now (deleted): it just fails
                renamed(id, target)
            } catch NamingError.rateLimited(let until) {
                try? await Task.sleep(for: .seconds(max(1, until?.timeIntervalSinceNow ?? 60)))
                continue   // the next turn checks the automation is still there
            } catch {}
            return
        }
    }

    /// Its turn: still wanted, and its automation still on? Then it's seen from now on.
    private func claim(_ url: URL, _ inode: UInt64, by id: UUID) -> Bool {
        if unseen[inode] == url.path { unseen[inode] = nil }
        guard let rule = rules[id] else { return false }
        if claimed.contains(url.path) { return true }
        guard Self.wanted(url, by: rule), Files.markSeen(url) else { return false }
        claimed.insert(url.path)
        return true
    }

    /// New to `rule`: an image directly in its folder, added after it began, downloaded, never renamed or seen.
    static func wanted(_ url: URL, by rule: Rule) -> Bool {
        guard !url.lastPathComponent.hasPrefix("."), Files.isImage(url), !Files.isDataless(url),
              Files.mark(of: url) == nil, !Files.seen(url),
              let added = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate,
              added >= rule.since else { return false }
        return !rule.screenCapturesOnly || Files.isScreenCapture(url)
    }

    private static func state(of path: String) -> (size: Int, modified: Date, inode: UInt64)? {
        guard let info = try? FileManager.default.attributesOfItem(atPath: path), let size = info[.size] as? Int,
              let modified = info[.modificationDate] as? Date, let inode = info[.systemFileNumber] as? UInt64 else { return nil }
        return (size, modified, inode)
    }

    /// Until nothing is waiting or being named: for tests.
    func settled() async {
        while !isIdle { try? await Task.sleep(for: .milliseconds(5)) }
    }
}
