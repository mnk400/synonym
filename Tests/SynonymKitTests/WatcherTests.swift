import Foundation
import Testing
@testable import SynonymKit

/// Real FSEvents, in a temp folder.
@MainActor
struct WatcherTests {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("SynonymWatcher-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    final class Seen {
        var paths: Set<String> = []
        var last: UInt64 = 0
    }

    func watch(since: UInt64?, _ seen: Seen) -> Watcher {
        Watcher([folder], since: since, latency: 0.05, ignoringSelf: false) { change in
            seen.paths.formUnion(change.paths.map { URL(filePath: $0).resolvingSymlinksInPath().path })   // FSEvents says /private/var
            seen.last = change.last
        }
    }

    func wait(for path: URL, in seen: Seen) async {
        for _ in 0..<200 where !seen.paths.contains(path.resolvingSymlinksInPath().path) { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func seesNewFiles() async throws {
        let seen = Seen()
        let watcher = watch(since: nil, seen)
        let image = folder.appendingPathComponent("IMG_1.png")
        try Data("x".utf8).write(to: image)
        await wait(for: image, in: seen)
        #expect(seen.paths.contains(image.resolvingSymlinksInPath().path))
        #expect(watcher.last == seen.last && seen.last > 0)
    }

    @Test func catchesUpOnWhatChangedWhileItWasOff() async throws {
        let first = Seen()
        var watcher: Watcher? = watch(since: nil, first)
        let before = folder.appendingPathComponent("IMG_1.png")
        try Data("x".utf8).write(to: before)
        await wait(for: before, in: first)
        let saved = first.last
        watcher = nil   // quit

        let image = folder.appendingPathComponent("IMG_2.png")
        try Data("x".utf8).write(to: image)
        try await Task.sleep(for: .milliseconds(100))

        let second = Seen()
        watcher = watch(since: saved, second)   // launched again
        await wait(for: image, in: second)
        #expect(second.paths.contains(image.resolvingSymlinksInPath().path))
        _ = watcher
    }
}
