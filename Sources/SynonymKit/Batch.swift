import Foundation
import Observation

/// One batch of images: named one at a time, reviewed, then renamed. The window shows one at a time.
/// A restore batch is the same thing with each image's first original name as its proposal.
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
        case failed(String)
    }

    public struct Item: Identifiable, Sendable {
        public let id: URL   // where it was found
        public var url: URL  // where it is now
        public var status = Status.pending
        public var included = true

        public var isProposed: Bool { if case .proposed = status { true } else { false } }
    }

    public let kind: Kind
    public var items: [Item] = []
    public private(set) var phase = Phase.naming
    /// Images handled before (they carry the mark), left out unless added back.
    public private(set) var previous: [URL] = []
    /// Goes up when images are added, so the view starts naming again.
    public private(set) var round = 0
    private let namer: Namer

    public init(_ urls: [URL], namer: @escaping Namer = Naming.onDevice) {
        kind = .rename
        self.namer = namer
        add(urls)
    }

    /// Puts images back to the names in their marks, after review like any batch.
    public init(restoring urls: [URL]) {
        kind = .restore
        namer = { _ in throw CancellationError() }
        for url in urls {
            let original = (Files.mark(of: url) ?? url.lastPathComponent) as NSString
            let status = Files.target(for: url, named: original.deletingPathExtension, avoiding: taken).map(Status.proposed) ?? .unchanged
            items.append(Item(id: url, url: url, status: status))
        }
        phase = .ready
    }

    /// Everything given was renamed before.
    public var isNothingNew: Bool { items.isEmpty && !previous.isEmpty }

    /// Adds the images among `urls`; those handled before wait in `previous` unless `again`.
    public func add(_ urls: [URL], again: Bool = false) {
        let known = Set(items.map(\.id) + previous)
        for url in Files.images(in: urls) where !known.contains(url) || again {
            if !again && Files.mark(of: url) != nil {
                previous.append(url)
            } else if !items.contains(where: { $0.id == url }) {
                items.append(Item(id: url, url: url))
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
        while let i = items.firstIndex(where: { $0.status == .pending }) {
            let url = items[i].url
            let status: Status
            do {
                let name = try await namer(url)
                status = Files.target(for: url, named: name, avoiding: taken).map(Status.proposed) ?? .unchanged
            } catch {
                status = .skipped(error.localizedDescription)
            }
            if Task.isCancelled { return }
            items[i].status = status
        }
        phase = .ready
    }

    /// Renames what's included, never overwriting. Images whose name was already right get the mark too.
    public func rename() {
        for i in items.indices {
            switch items[i].status {
            case .proposed(let target) where items[i].included:
                do {
                    if kind == .restore {
                        items[i].url = try Files.restore(items[i].url)
                    } else {
                        try Files.rename(items[i].url, to: target)
                        items[i].url = target
                    }
                    items[i].status = .renamed
                } catch {
                    items[i].status = .failed(error.localizedDescription)
                }
            case .unchanged where kind == .restore:
                Files.removeMark(items[i].url)   // already at its first name: it just counts as new again
            case .unchanged:
                Files.mark(items[i].url, as: items[i].url.lastPathComponent)
            default:
                break
            }
        }
        phase = .done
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
        Set(items.compactMap { if case .proposed(let target) = $0.status { target.path.lowercased() } else { nil } })
    }
}
