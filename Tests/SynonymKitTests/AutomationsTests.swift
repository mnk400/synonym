import Foundation
import Testing
@testable import SynonymKit

/// The store's glue: changes in, History and the file out. Changes are handed in directly: FSEvents leaves out
/// Synonym's own writes, and the watcher has its own tests.
@MainActor
struct AutomationsTests {
    let folder: URL
    let file: URL
    let history = History(file: nil)
    let runner = Runner(namer: { url, _ in "Fog" }, queue: nil, settle: .milliseconds(30))

    init() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("SynonymAutomations-\(UUID().uuidString)")
        folder = base.appendingPathComponent("Inbox")
        file = base.appendingPathComponent("Automations.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appendingPathComponent("Old.png"))
    }

    func automations() -> Automations { Automations(history: history, file: file, runner: runner, opensAtLogin: false) }

    func arrive(_ name: String, in automations: Automations, event: UInt64) async throws {
        let url = folder.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        automations.changed(.init(paths: [url.path], lost: false, last: event))
        await runner.settled()
    }

    @Test func renamesIntoTodaysBatchInHistory() async throws {
        let automations = automations()
        automations.add(.folder, folder: folder)
        try await arrive("IMG_1.png", in: automations, event: 10)
        try await arrive("IMG_2.png", in: automations, event: 11)

        #expect(history.records.count == 1 && history.records[0].count == 2)
        #expect(history.records[0].automation == automations.list[0].id)   // shown as the automation's day
        let batch = Batch(history.records[0], history: history)   // put back like any batch
        #expect(Set(batch.items.map(\.url.lastPathComponent)) == ["Fog.png", "Fog 2.png"])
        #expect(batch.putBack(batch.items[0].id))
        #expect(history.records[0].count == 1 && history.records[0].automation != nil)   // put back: no longer counted
        #expect(automations.alreadyHere(automations.list[0].id).map(\.lastPathComponent) == ["Old.png"])
    }

    @Test func puttingBackFromHistoryKeepsLaterRenames() async throws {
        let automations = automations()
        automations.add(.folder, folder: folder)
        try await arrive("IMG_1.png", in: automations, event: 10)
        let opened = Batch(history.records[0], history: history)   // History open on today's entry
        try await arrive("IMG_2.png", in: automations, event: 11)   // renamed while it's open
        opened.putBackAll()
        #expect(history.records.count == 1 && history.records[0].count == 1)   // IMG_2's rename is still there
    }

    @Test func keptAcrossLaunches() async throws {
        let first = automations()
        first.add(.folder, folder: folder)
        try await arrive("IMG_1.png", in: first, event: 42)

        let again = automations()
        #expect(again.list.map(\.folder) == [folder])
        let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        #expect(saved?["lastEvent"] as? UInt64 == 42)   // the next launch starts after it
        let more = folder.appendingPathComponent("IMG_2.png")
        try Data("x".utf8).write(to: more)
        again.changed(.init(paths: [more.path], lost: false, last: 43))
        await runner.settled()
        #expect(history.records.count == 1 && history.records[0].count == 2)   // still today's one entry
    }

    @Test func offRenamesNothing() async throws {
        let automations = automations()
        automations.add(.folder, folder: folder)
        automations.set(automations.list[0].id, on: false)
        try await arrive("IMG_1.png", in: automations, event: 10)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("IMG_1.png").path))
        #expect(history.records.isEmpty)
    }

    @Test func oneAutomationPerFolder() {
        let automations = automations()
        #expect(automations.add(.folder, folder: folder))
        #expect(!automations.add(.folder, folder: folder.appendingPathComponent(".")))   // the same folder, spelled otherwise
        #expect(automations.list.count == 1)
        automations.remove(automations.list[0].id)
        #expect(automations.list.isEmpty)
    }
}
