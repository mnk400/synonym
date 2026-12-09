import CoreServices
import Foundation

/// One FSEvents stream for every watched folder (§10). An event only says "look at this path": FSEvents merges
/// what happened, so its flags aren't trusted. Started from a saved event id, it first replays what changed
/// since, even across quits and restarts. Idle, it costs nothing.
@MainActor
public final class Watcher {
    public struct Change: Sendable {
        /// Paths something happened to, directly inside a folder or not.
        public var paths: [String]
        /// FSEvents lost track (dropped events, ids wrapped): the folders need a look of their own.
        public var lost: Bool
        /// The newest event in it: saved, it's where the next stream starts.
        public var last: UInt64
    }

    /// The newest event seen.
    public private(set) var last: UInt64
    private var stream: FSEventStreamRef?
    private let box: Box

    /// `since`: an event id from before, or nil for only what happens from now on. `ignoringSelf`: Synonym's own
    /// renames don't come back (tests write their files themselves, so they don't ignore them).
    public init(_ folders: [URL], since: UInt64?, latency: TimeInterval = 1, ignoringSelf: Bool = true,
                changed: @escaping @MainActor (Change) -> Void) {
        last = since ?? FSEventsGetCurrentEventId()
        box = Box(changed)
        guard !folders.isEmpty else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(box).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer
            | (ignoringSelf ? kFSEventStreamCreateFlagIgnoreSelf : 0)
        stream = FSEventStreamCreate(nil, callback, &context, folders.map(\.path) as CFArray,
                                     since ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, FSEventStreamCreateFlags(flags))
        guard let stream else { return }
        box.watcher = self
        FSEventStreamSetDispatchQueue(stream, .main)   // events are few and small: handled where the runner lives
        FSEventStreamStart(stream)
    }

    isolated deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    fileprivate func receive(_ paths: [String], _ flags: [FSEventStreamEventFlags], _ ids: [FSEventStreamEventId]) {
        let lostFlags = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagEventIdsWrapped)
        let lost = flags.contains { $0 & lostFlags != 0 }
        let historyDone = FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone)
        let changed = zip(paths, flags).filter { $0.1 & historyDone == 0 }.map(\.0)
        last = max(last, ids.max() ?? last)
        guard lost || !changed.isEmpty else { return }
        box.changed(Change(paths: changed, lost: lost, last: last))
    }
}

/// What the stream's C callback reaches the watcher through.
@MainActor private final class Box {
    let changed: @MainActor (Watcher.Change) -> Void
    weak var watcher: Watcher?
    init(_ changed: @escaping @MainActor (Watcher.Change) -> Void) { self.changed = changed }
}

private let callback: FSEventStreamCallback = { _, info, count, paths, flags, ids in
    guard let info else { return }
    let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
    let paths = (unsafeBitCast(paths, to: NSArray.self) as? [String]) ?? []
    let flags = Array(UnsafeBufferPointer(start: flags, count: count))
    let ids = Array(UnsafeBufferPointer(start: ids, count: count))
    MainActor.assumeIsolated { box.watcher?.receive(paths, flags, ids) }   // the stream's queue is the main queue
}
