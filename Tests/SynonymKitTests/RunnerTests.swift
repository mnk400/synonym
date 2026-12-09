import Foundation
import Testing
@testable import SynonymKit

@MainActor
struct RunnerTests {
    let folder: URL
    let id = UUID()
    let since: Date

    /// What the fake model was asked to name, and in what state.
    final class Calls: @unchecked Sendable {
        var names: [String] = []
        var contents: [String] = []
    }

    init() throws {
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("SynonymRunner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        folder = made
        try Data("x".utf8).write(to: made.appendingPathComponent("Old.png"))   // there before the automation: left alone
        since = .now
    }

    func url(_ name: String) -> URL { folder.appendingPathComponent(name) }
    func write(_ name: String, _ text: String = "x") throws { try Data(text.utf8).write(to: url(name)) }
    func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    /// Names an image after what's in it.
    func namer(_ calls: Calls, wait: Duration = .zero, _ fail: (@Sendable (String) throws -> Void)? = nil) -> Namer {
        { url, _ in
            calls.names.append(url.lastPathComponent)
            calls.contents.append((try? String(contentsOf: url, encoding: .utf8)) ?? "")
            try? await Task.sleep(for: wait)
            try fail?(url.lastPathComponent)
            return (try? String(contentsOf: url, encoding: .utf8)) ?? "?"
        }
    }

    func runner(_ namer: @escaping Namer, screenCapturesOnly: Bool = false, queue: NamingQueue? = nil) -> Runner {
        let runner = Runner(namer: namer, queue: queue, settle: .milliseconds(60))
        runner.rules = [id: .init(folder: folder, since: since, screenCapturesOnly: screenCapturesOnly)]
        return runner
    }

    func look(_ runner: Runner, at names: String...) async {
        runner.look(at: names.map { url($0).path })
        await runner.settled()
    }

    @Test func renamesNewImagesOnly() async throws {
        let calls = Calls(), runner = runner(namer(calls))
        var renamed: [String] = []
        runner.renamed = { renamed.append($1.lastPathComponent); #expect($0 == id) }
        try write("Screenshot 1.png", "Fog")
        try write(".Screenshot 2.png", "Mist")   // hidden: still being written
        try write("Notes.txt", "Rain")
        try FileManager.default.createDirectory(at: url("Inner"), withIntermediateDirectories: true)
        try Data("Snow".utf8).write(to: url("Inner/IMG_1.png"))   // not directly inside
        await look(runner, at: "Screenshot 1.png", ".Screenshot 2.png", "Notes.txt", "Old.png", "Inner/IMG_1.png", "Gone.png")
        #expect(calls.names == ["Screenshot 1.png"])
        #expect(renamed == ["Fog.png"])
        #expect(Files.mark(of: url("Fog.png")) == "Screenshot 1.png" && Files.seen(url("Fog.png")))
        #expect(!Files.seen(url("Old.png")))
    }

    @Test func screenCapturesOnly() async throws {
        let calls = Calls(), runner = runner(namer(calls), screenCapturesOnly: true)
        try write("Screen Shot 2026-12-08 at 10.31.22.png", "Fog")
        try write("IMG_0001.png", "Mist")
        await look(runner, at: "Screen Shot 2026-12-08 at 10.31.22.png", "IMG_0001.png")
        #expect(calls.names == ["Screen Shot 2026-12-08 at 10.31.22.png"])
    }

    @Test func waitsForAnImageToStopChanging() async throws {
        let calls = Calls(), runner = runner(namer(calls))
        try write("IMG_1.png", "Fo")
        runner.look(at: [url("IMG_1.png").path])
        try await Task.sleep(for: .milliseconds(40))
        try write("IMG_1.png", "Fog")   // still being written
        await runner.settled()
        #expect(calls.contents == ["Fog"])
        #expect(try names() == ["Fog.png", "Old.png"])
    }

    @Test func putBackStaysPutBack() async throws {
        let calls = Calls(), runner = runner(namer(calls))
        try write("IMG_1.png", "Fog")
        await look(runner, at: "IMG_1.png")
        try Files.undo(url("Fog.png"), to: "IMG_1.png")   // History's Put Back
        #expect(Files.mark(of: url("IMG_1.png")) == nil)
        await look(runner, at: "IMG_1.png")   // the event the put back sets off
        #expect(calls.names == ["IMG_1.png"])
        #expect(try names() == ["IMG_1.png", "Old.png"])
    }

    @Test func aFailureIsntTriedAgain() async throws {
        let calls = Calls(), runner = runner(namer(calls) { _ in throw NamingError.declined })
        try write("IMG_1.png", "Fog")
        await look(runner, at: "IMG_1.png")
        await look(runner, at: "IMG_1.png")
        #expect(calls.names == ["IMG_1.png"])
        #expect(try names() == ["IMG_1.png", "Old.png"] && Files.seen(url("IMG_1.png")))
    }

    @Test func renamedByHandWhileNamingIsLeftAlone() async throws {
        let calls = Calls(), runner = runner(namer(calls, wait: .milliseconds(100)))
        try write("IMG_1.png", "Fog")
        runner.look(at: [url("IMG_1.png").path])
        while calls.names.isEmpty { try await Task.sleep(for: .milliseconds(5)) }   // being named
        try FileManager.default.moveItem(at: url("IMG_1.png"), to: url("Mine.png"))
        await runner.settled()
        await look(runner, at: "Mine.png")   // the event the rename by hand sets off
        #expect(try names() == ["Mine.png", "Old.png"])
        #expect(calls.names == ["IMG_1.png"])
    }

    @Test func waitsOutARateLimit() async throws {
        let calls = Calls()
        let runner = runner(namer(calls) { _ in
            if calls.names.count == 1 { throw NamingError.rateLimited(until: .now) }
        })
        try write("IMG_1.png", "Fog")
        await look(runner, at: "IMG_1.png")
        #expect(calls.names == ["IMG_1.png", "IMG_1.png"])
        #expect(try names() == ["Fog.png", "Old.png"])
    }

    @Test func namedInTheOrderTheyCame() async throws {
        let calls = Calls(), runner = runner(namer(calls))
        for name in ["IMG_3.png", "IMG_1.png", "IMG_2.png", "IMG_5.png", "IMG_4.png"] {
            try write(name, "Fog")
            runner.look(at: [url(name).path])
        }
        await runner.settled()
        #expect(calls.names == ["IMG_3.png", "IMG_1.png", "IMG_2.png", "IMG_5.png", "IMG_4.png"])
        #expect(Files.mark(of: url("Fog.png")) == "IMG_3.png")   // the first to come gets the name
    }

    /// Holds `queue` for a while, as a window batch would.
    func busy(_ queue: NamingQueue, for wait: Duration) -> Task<Void, Never> {
        let hold = queue.namer(.window) { _, _ in try? await Task.sleep(for: wait); return "" }
        return Task { _ = try? await hold(URL(filePath: "/held"), false) }
    }

    @Test func seenOnlyWhenItsTurnComes() async throws {
        let calls = Calls(), queue = NamingQueue(), runner = runner(namer(calls), queue: queue)
        let held = busy(queue, for: .milliseconds(400))
        try await Task.sleep(for: .milliseconds(20))
        try write("IMG_1.png", "Fog")
        runner.look(at: [url("IMG_1.png").path])
        try await Task.sleep(for: .milliseconds(200))   // settled, in line
        #expect(!Files.seen(url("IMG_1.png")))
        runner.rules = [:]   // removed (or quit) while it waits: never seen, so it's still new
        await held.value
        await runner.settled()
        #expect(calls.names.isEmpty && !Files.seen(url("IMG_1.png")))
    }

    @Test func renamedByHandWhileInLineIsLeftAlone() async throws {
        let calls = Calls(), queue = NamingQueue(), runner = runner(namer(calls), queue: queue)
        let held = busy(queue, for: .milliseconds(400))
        try await Task.sleep(for: .milliseconds(20))
        try write("IMG_1.png", "Fog")
        runner.look(at: [url("IMG_1.png").path])
        try await Task.sleep(for: .milliseconds(200))   // in line
        try FileManager.default.moveItem(at: url("IMG_1.png"), to: url("Mine.png"))
        runner.look(at: [url("Mine.png").path])   // the event the rename sets off
        await held.value
        await runner.settled()
        #expect(calls.names.isEmpty)
        #expect(try names() == ["Mine.png", "Old.png"] && Files.seen(url("Mine.png")))
    }

    @Test func renamedByHandWhileSettlingIsLeftAlone() async throws {
        let calls = Calls(), runner = runner(namer(calls))
        try write("IMG_1.png", "Fog")
        runner.look(at: [url("IMG_1.png").path])
        try FileManager.default.moveItem(at: url("IMG_1.png"), to: url("Mine.png"))
        await look(runner, at: "Mine.png")
        #expect(calls.names.isEmpty && Files.seen(url("Mine.png")))
    }

    @Test func aScreenshotInAnotherLanguage() async throws {
        let calls = Calls(), runner = runner(namer(calls), screenCapturesOnly: true)
        let name = "Bildschirmfoto 2026-12-08 um 10.31.22.png"
        try write(name, "Fog")
        try write("Foto.png", "Mist")
        let flag = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        _ = flag.withUnsafeBytes { setxattr(url(name).path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, flag.count, 0, 0) }
        await look(runner, at: name, "Foto.png")
        #expect(calls.names == [name])
        #expect(Naming.keep("Bildschirmfoto 2026-12-08 um 10.31.22", capture: true) == .init(date: "2026-12-08", words: ""))
    }

    @Test func twoAutomationsOnOneFolder() async throws {
        let calls = Calls(), runner = runner(namer(calls)), screenshots = UUID()
        runner.rules[screenshots] = .init(folder: folder, since: since, screenCapturesOnly: true)
        var by: [String: UUID] = [:]
        runner.renamed = { by[$1.lastPathComponent] = $0 }
        try write("Screenshot 1.png", "Fog")
        try write("IMG_1.png", "Mist")
        await look(runner, at: "Screenshot 1.png", "IMG_1.png")
        #expect(by == ["Fog.png": screenshots, "Mist.png": id])
    }

    @Test func alreadyWellNamedIsMarked() async throws {
        let calls = Calls(), runner = runner(namer(calls))
        try write("Fog.png", "Fog")
        await look(runner, at: "Fog.png")
        #expect(Files.mark(of: url("Fog.png")) == "Fog.png")
    }

    @Test func historyGetsOneEntryPerBatch() throws {
        let history = History(file: nil), batch = UUID()
        try write("A.png"); try write("B.png")
        for name in ["A.png", "B.png"] {
            Files.mark(url(name), as: "IMG_\(name)")
            Files.setBatch(url(name), batch)
            history.add(batch, folder: folder, automation: UUID())
        }
        #expect(history.records.count == 1 && history.records[0].count == 2 && history.records[0].folders == [folder])
        #expect(Batch(history.records[0], history: history).items.count == 2)   // opens like any batch
    }
}
