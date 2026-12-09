import Foundation
import Observation

/// One batch of images: named one at a time, reviewed, then renamed. The window shows one at a time.
/// A restore batch is the same thing with each image's first original name as its proposal.
/// A batch from history is rebuilt in the done phase, so it can be undone the same way.
@MainActor @Observable
public final class Batch {
    public enum Phase { case naming, ready, done }
    public enum Kind { case rename, restore }

    public enum Status: Equatable, Sendable {
        case pending
        case proposed(URL)   // where it would go
        case unchanged       // the name it has is already right
        case skipped(String)
        case renamed
        case undone(URL)     // renamed, then put back; where it had gone
        case failed(String)
    }

    public struct Item: Identifiable, Sendable {
        public let id: URL   // where it was found
        public var url: URL  // where it is now
        public var status = Status.pending
        public var included = true
        public var again = false   // renamed before, added back to be named again
        var formerBatch: UUID?     // the batch it was in before this one renamed it, for undo
        public var original: String?   // restoring: the first name, from its mark; undo puts it back
        var wanted: String?   // the name it was given, before " 2" and the like

        /// Where it would go, while it's proposed.
        public var target: URL? { if case .proposed(let target) = status { target } else { nil } }
        public var isProposed: Bool { target != nil }
    }

    public let id: UUID
    public let kind: Kind
    /// When it last renamed something.
    public private(set) var date: Date?
    /// Rebuilt from history.
    public let reopened: Bool
    public var items: [Item] = []
    public private(set) var phase = Phase.naming
    /// Images handled before (they carry the mark), left out unless added back.
    public private(set) var previous: [URL] = []
    /// Goes up when images are added, so the view starts naming again.
    public private(set) var round = 0
    /// Where the batch keeps what it renamed.
    public var history: History?
    private let namer: Namer

    public init(_ urls: [URL], namer: @escaping Namer = NamingQueue.shared.namer(.window)) {
        id = UUID()
        kind = .rename
        reopened = false
        self.namer = namer
        add(urls)
    }

    /// Puts images back to the names in their marks, after review like any batch.
    public init(restoring urls: [URL]) {
        id = UUID()
        kind = .restore
        reopened = false
        namer = { _, _ in throw CancellationError() }
        for url in urls {
            let original = (Files.mark(of: url) ?? url.lastPathComponent) as NSString
            let status = original.lowercased == url.lastPathComponent.lowercased() ? .unchanged   // already at its first name
                : Files.target(for: url, named: original.deletingPathExtension, avoiding: taken).map(Status.proposed)
                    ?? .skipped("its original name is taken")   // it's at "… 2" of it already; the mark stays
            items.append(Item(id: url, url: url, status: status, original: original as String, wanted: original.deletingPathExtension))
        }
        phase = .ready
        settle()
    }

    /// A past batch: the images in its folders that still carry its id, whatever they're called now.
    /// Putting one back takes it to its original name, the one in its mark.
    public init(_ record: History.Record, history: History) {
        id = record.id
        kind = .rename
        date = record.date
        reopened = true
        namer = { _, _ in throw CancellationError() }
        self.history = history
        var seen = Set<URL>()
        items = Files.images(in: record.folders).compactMap { url in
            guard Files.batch(of: url) == record.id else { return nil }
            let original = url.deletingLastPathComponent().appendingPathComponent(Files.mark(of: url) ?? url.lastPathComponent)
            guard seen.insert(original).inserted else { return nil }   // a Finder copy carries the same attributes
            return Item(id: original, url: url, status: .renamed)
        }
        phase = .done
    }

    /// New images can join while it waits for review. A restore or a batch from history can't name any.
    public var takesImages: Bool { kind == .rename && !reopened && phase != .done }

    /// The image being named right now: naming goes in order, one at a time.
    public var current: Item.ID? { phase == .naming ? items.first { $0.status == .pending }?.id : nil }

    /// Adds the images among `urls`; those handled before wait in `previous` unless `again`.
    public func add(_ urls: [URL], again: Bool = false) {
        let known = Set(items.map(\.id) + previous)
        for url in Files.images(in: urls) where !known.contains(url) || again {
            if !again && Files.mark(of: url) != nil {
                previous.append(url)
            } else if !items.contains(where: { $0.id == url }) {
                items.append(Item(id: url, url: url, again: again))
            }
        }
        phase = items.contains { $0.status == .pending } ? .naming : .ready
        round += 1
    }

    public func addPrevious() {
        let urls = previous
        previous = []
        add(urls, again: true)
    }

    /// Names every pending image, one at a time, in order. Stops when the task is cancelled.
    public func name() async {
        guard phase == .naming else { return }   // a restore or a batch from history has nothing to name
        while let i = items.firstIndex(where: { $0.status == .pending }) {
            let url = items[i].url
            let status: Status
            do {
                let name = try await namer(url, items[i].again)
                items[i].wanted = name
                status = Files.target(for: url, named: name, avoiding: taken).map(Status.proposed) ?? .unchanged
            } catch {
                status = .skipped(error.localizedDescription)
            }
            if Task.isCancelled { return }
            items[i].status = status
        }
        settle()
        phase = .ready
    }

    /// Works out where every proposal goes, all together. Named one at a time, an image can't know that
    /// the name it wants belongs to one named later that's moving away: a name a checked image is
    /// leaving is free. Two images never get the same name. Runs again when what's checked changes.
    /// Images kept at "… 2" of their name (`.unchanged`) are looked at again too: the name may be free now.
    public func settle() {
        let leaving = Set(items.filter { $0.included && $0.isProposed }.map { $0.url.path.lowercased() })
        let onDisk = Set(folders.flatMap { folder in   // each folder read once, not each name checked on disk
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { folder.appendingPathComponent($0).path.lowercased() }
        })
        var promised = Set<String>()
        for included in [true, false] {   // checked ones first: they're the ones that will move
            for i in items.indices where (items[i].isProposed || items[i].status == .unchanged) && items[i].included == included {
                guard let wanted = items[i].wanted else { continue }
                let target = Files.target(for: items[i].url, named: wanted, avoiding: promised, freeing: leaving, onDisk: onDisk)
                items[i].status = target.map(Status.proposed) ?? .unchanged
                if included, let target { promised.insert(target.path.lowercased()) }
            }
        }
    }

    /// Moves images one by one, each only once the name it wants is free: an image holding it in this
    /// batch goes first. Left with a swap (each wants the other's name), the first goes anyway and takes " 2".
    private func inTurn(_ indices: [Int], wanting want: (Int) -> URL, _ move: (Int) -> Void) {
        var waiting = indices
        while !waiting.isEmpty {
            let free = waiting.filter { i in !waiting.contains { j in j != i && Files.same(items[j].url, want(i)) } }
            let now = free.isEmpty ? [waiting[0]] : free
            now.forEach(move)
            waiting.removeAll(where: now.contains)
        }
    }

    /// Renames what's included, never overwriting. Images whose name was already right get the mark too.
    /// One undo step: undoing it puts every name back and returns to review.
    public func rename() {
        let moving = items.indices.filter { items[$0].included && items[$0].isProposed }
        inTurn(moving, wanting: { self.items[$0].target ?? self.items[$0].url }) { i in
            guard let target = items[i].target else { return }
            do { try apply(i, to: target) } catch { items[i].status = .failed(error.localizedDescription) }
        }
        for i in items.indices {
            switch items[i].status {
            case .unchanged where kind == .restore:
                items[i].formerBatch = Files.batch(of: items[i].url)
                Files.removeMark(items[i].url)   // already at its first name: it just counts as new again
            case .unchanged:
                Files.mark(items[i].url, as: items[i].url.lastPathComponent)
            default:
                break
            }
        }
        phase = .done
        if date == nil { date = .now }   // redo keeps an entry where it was in history
        history?.record(self)
        register(kind == .restore ? "Restore" : "Rename", opposite: "Put Back Names") { $0.putBackAll() }
    }

    /// Puts back every name this batch changed and returns to review, with the same images checked.
    public func putBackAll() {
        inTurn(items.indices.filter { items[$0].status == .renamed }, wanting: { self.items[$0].id }) { i in
            let target = items[i].url
            if (try? revert(i)) != nil { items[i].status = .proposed(target) }
        }
        for i in items.indices {
            switch items[i].status {
            case .undone(let target):
                items[i].status = .proposed(target)
                items[i].included = false
            case .unchanged where kind == .restore:
                Files.mark(items[i].url, as: items[i].url.lastPathComponent)
                if let former = items[i].formerBatch { Files.setBatch(items[i].url, former) }
            case .unchanged:
                _ = try? Files.undo(items[i].url, to: items[i].url.lastPathComponent)   // only takes the mark off
            default:
                break
            }
        }
        phase = .ready
        history?.record(self)
        register("Put Back Names", opposite: kind == .restore ? "Restore" : "Rename") { $0.rename() }
    }

    /// Puts back one image's name, as its own undo step. False when the file can't be moved back.
    @discardableResult
    public func putBack(_ id: Item.ID) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].status == .renamed else { return false }
        let target = items[i].url
        guard (try? revert(i)) != nil else { return false }
        items[i].status = .undone(target)
        history?.record(self)
        register("Put Back Name", opposite: "Rename Image") { $0.redo(id) }
        return true
    }

    private func redo(_ id: Item.ID) {
        guard let i = items.firstIndex(where: { $0.id == id }), case .undone(let target) = items[i].status,
              (try? apply(i, to: target)) != nil else { return }
        history?.record(self)
        register("Rename Image", opposite: "Put Back Name") { _ = $0.putBack(id) }
    }

    /// Renames (or restores) one image; a renamed one now belongs to this batch. The target is checked
    /// again: something may have taken it since.
    private func apply(_ i: Int, to target: URL) throws {
        items[i].formerBatch = Files.batch(of: items[i].url)
        if kind == .restore {
            items[i].url = try Files.restore(items[i].url)   // the mark goes, and the batch with it
        } else {
            // Settled before, but something may have taken it since: then the given name again, as "… 3", never "… 2 2".
            let settled = target.deletingPathExtension().lastPathComponent
            var free = Files.target(for: items[i].url, named: settled) ?? target
            if free != target { free = Files.target(for: items[i].url, named: items[i].wanted ?? settled) ?? target }
            try Files.rename(items[i].url, to: free)
            items[i].url = free
            Files.setBatch(free, id)
        }
        items[i].status = .renamed
    }

    /// Moves an image back to the name it had in this batch, and into the batch it was in before.
    /// Undoing a restore puts its mark back too.
    private func revert(_ i: Int) throws {
        items[i].url = try Files.undo(items[i].url, to: items[i].id.lastPathComponent)
        if kind == .restore, let original = items[i].original { Files.mark(items[i].url, as: original) }   // not where it landed: that may be "… 2"
        if let former = items[i].formerBatch, Files.mark(of: items[i].url) != nil {
            Files.setBatch(items[i].url, former)
        } else {
            Files.removeBatch(items[i].url)
        }
    }

    /// The window's undo manager, so ⌘Z and the Edit menu work.
    public weak var undoManager: UndoManager?

    /// Registers the way back from what just happened. `name` is what the Edit menu calls it; while
    /// undoing, the step registered is the redo of the `opposite` action, so it takes that name.
    private func register(_ name: String, opposite: String, _ back: @escaping @MainActor (Batch) -> Void) {
        guard let undoManager else { return }
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { batch in MainActor.assumeIsolated { back(batch) } }
        undoManager.setActionName(undoManager.isUndoing ? opposite : name)
        undoManager.endUndoGrouping()
    }

    // MARK: Counts and labels

    public var total: Int { items.count + previous.count }
    public var named: Int { items.count { $0.status != .pending } }
    public var toRename: Int { items.count { $0.included && $0.isProposed } }
    public var unchanged: Int { items.count { $0.status == .unchanged } }
    public var skipped: Int { items.count { if case .skipped = $0.status { true } else { false } } }
    public var renamed: Int { items.count { $0.status == .renamed } }
    public var failed: Int { items.count { if case .failed = $0.status { true } else { false } } }

    /// The folders the images came from, for the window's title.
    public var folders: [URL] {
        var seen = Set<URL>()
        return (items.map(\.id) + previous).map { $0.deletingLastPathComponent() }.filter { seen.insert($0).inserted }
    }

    /// Paths already promised to an image in this batch.
    private var taken: Set<String> {
        Set(items.compactMap { $0.target?.path.lowercased() })
    }
}
