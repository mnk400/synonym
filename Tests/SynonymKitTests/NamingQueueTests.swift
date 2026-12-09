import Foundation
import Testing
@testable import SynonymKit

struct NamingQueueTests {
    /// What the fake model did, in order.
    actor Log {
        var events: [String] = []
        var running = 0, most = 0
        func start(_ name: String) { events.append(name); running += 1; most = max(most, running) }
        func end() { running -= 1 }
    }

    func namer(_ log: Log) -> Namer {
        { url, _ in
            await log.start(url.lastPathComponent)
            try? await Task.sleep(for: .milliseconds(80))
            await log.end()
            return url.lastPathComponent
        }
    }

    @Test func oneAtATimeAndTheWindowFirst() async throws {
        let queue = NamingQueue(), log = Log()
        let window = queue.namer(.window, namer(log)), automation = queue.namer(.automation, namer(log))
        async let a = automation(URL(filePath: "/a1"), false)
        try await Task.sleep(for: .milliseconds(20))   // a1 has the model
        async let b = automation(URL(filePath: "/a2"), false)
        try await Task.sleep(for: .milliseconds(20))
        async let c = window(URL(filePath: "/w1"), false)   // came last, goes before a2
        _ = try await (a, b, c)
        #expect(await log.events == ["a1", "w1", "a2"])
        #expect(await log.most == 1)
    }

    @Test func aWindowBatchKeepsItsTurns() async throws {
        let queue = NamingQueue(), log = Log()
        let window = queue.namer(.window, namer(log)), automation = queue.namer(.automation, namer(log))
        async let batch: Void = { for i in 1...3 { _ = try? await window(URL(filePath: "/w\(i)"), false) } }()   // one at a time, as Batch asks
        try await Task.sleep(for: .milliseconds(20))
        async let a = automation(URL(filePath: "/a1"), false)
        _ = try await (batch, a)
        #expect(await log.events == ["w1", "w2", "w3", "a1"])
    }

    @Test func aCancelledCallerLeavesTheLine() async throws {
        let queue = NamingQueue(), log = Log()
        let automation = queue.namer(.automation, namer(log))
        async let a = automation(URL(filePath: "/a1"), false)
        try await Task.sleep(for: .milliseconds(20))
        let waiting = Task { try await automation(URL(filePath: "/a2"), false) }
        try await Task.sleep(for: .milliseconds(20))
        waiting.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
        _ = try await a
        _ = try await automation(URL(filePath: "/a3"), false)   // the line still moves
        #expect(await log.events == ["a1", "a3"])
    }
}
