import Foundation
import Testing
@testable import SynonymKit

@MainActor
struct BatchTests {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("SynonymBatch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["IMG_1.jpg", "IMG_2.jpg", "Cat.jpg", "IMG_3.jpg", "IMG_4.jpg"] {
            try Data(name.utf8).write(to: folder.appendingPathComponent(name))
        }
        Files.mark(folder.appendingPathComponent("IMG_4.jpg"), as: "IMG_4.jpg")   // handled before
    }

    /// Two fogs (the second gets " 2"), one already right, one the model declines; named again, mist.
    let namer: Namer = { url, again in
        switch url.lastPathComponent {
        case _ where again: "Mist"
        case "Cat.jpg": "cat"
        case "IMG_3.jpg": throw NamingError.declined
        default: "Fog"
        }
    }

    /// Statuses by file name: the folder may be listed as /private/var or /var.
    func describe(_ status: Batch.Status) -> String {
        switch status {
        case .proposed(let target): "→ \(target.lastPathComponent)"
        case .skipped(let reason): "skipped: \(reason)"
        default: "\(status)"
        }
    }

    func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    @Test func namesReviewsAndRenames() async throws {
        let batch = Batch([folder], namer: namer)
        #expect(batch.items.map(\.id.lastPathComponent) == ["Cat.jpg", "IMG_1.jpg", "IMG_2.jpg", "IMG_3.jpg"])
        #expect(batch.previous.map(\.lastPathComponent) == ["IMG_4.jpg"])

        await batch.name()
        #expect(batch.phase == .ready)
        #expect(batch.items.map { describe($0.status) } == ["unchanged", "→ Fog.jpg", "→ Fog 2.jpg", "skipped: the model declined it"])

        batch.items[2].included = false
        #expect(batch.toRename == 1)
        batch.rename()
        #expect(batch.phase == .done && batch.renamed == 1)
        #expect(try names() == ["Cat.jpg", "Fog.jpg", "IMG_2.jpg", "IMG_3.jpg", "IMG_4.jpg"])
        #expect(Files.mark(of: folder.appendingPathComponent("Fog.jpg")) == "IMG_1.jpg")
        #expect(Files.mark(of: folder.appendingPathComponent("Cat.jpg")) == "Cat.jpg")   // already right: marked too
        #expect(Files.mark(of: folder.appendingPathComponent("IMG_2.jpg")) == nil)       // left out: not marked
    }

    @Test func previouslyRenamedCanBeAddedBack() async {
        let batch = Batch([folder], namer: namer)
        await batch.name()
        batch.addPrevious()
        #expect(batch.phase == .naming && batch.previous.isEmpty && batch.items.count == 5)
        await batch.name()
        #expect(batch.items.last.map { describe($0.status) } == "→ Mist.jpg")   // named as "again"
        #expect(batch.items.map(\.again) == [false, false, false, false, true])
    }

    @Test func restoresAfterReview() async throws {
        let batch = Batch([folder], namer: namer)
        await batch.name()
        batch.rename()   // IMG_1 → Fog, IMG_2 → Fog 2; Cat stays and is marked
        let again = Batch([folder], namer: namer)
        #expect(again.isNothingNew == false && again.previous.count == 4)   // IMG_3 was skipped, so it's new

        let restore = Batch(restoring: again.previous)
        #expect(restore.phase == .ready)
        #expect(restore.items.map { describe($0.status) } == ["unchanged", "→ IMG_2.jpg", "→ IMG_1.jpg", "unchanged"])   // Finder order: "Fog 2" before "Fog"
        restore.rename()
        #expect(try names() == ["Cat.jpg", "IMG_1.jpg", "IMG_2.jpg", "IMG_3.jpg", "IMG_4.jpg"])
        #expect(restore.items.allSatisfy { Files.mark(of: $0.url) == nil })
    }

    @Test func undoAndRedoThroughTheUndoManager() async throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let batch = Batch([folder], namer: namer)
        batch.undoManager = undo
        await batch.name()
        let untouched = try names()

        batch.rename()   // IMG_1 → Fog, IMG_2 → Fog 2, Cat marked
        #expect(undo.undoActionName == "Rename")
        #expect(batch.putBack(batch.items[1].id))   // IMG_1 back
        #expect(try names() == ["Cat.jpg", "Fog 2.jpg", "IMG_1.jpg", "IMG_3.jpg", "IMG_4.jpg"])
        #expect(Files.mark(of: folder.appendingPathComponent("IMG_1.jpg")) == nil)   // counts as new again
        #expect(undo.undoActionName == "Put Back Name")

        undo.undo()   // the put back: IMG_1 is Fog again
        #expect(try names().contains("Fog.jpg"))
        undo.undo()   // the rename: every name back, and review again
        #expect(batch.phase == .ready && batch.toRename == 2)
        #expect(try names() == untouched)
        #expect(Files.mark(of: folder.appendingPathComponent("Cat.jpg")) == nil)
        #expect(undo.redoActionName == "Rename")

        undo.redo()
        #expect(batch.phase == .done && batch.renamed == 2)
        #expect(try names() == ["Cat.jpg", "Fog 2.jpg", "Fog.jpg", "IMG_3.jpg", "IMG_4.jpg"])
    }

    @Test func undoingARestoreBringsBackTheMark() async throws {
        let batch = Batch([folder], namer: namer)
        await batch.name()
        batch.rename()
        let restore = Batch(restoring: Batch([folder], namer: namer).previous)
        restore.rename()
        #expect(Files.mark(of: folder.appendingPathComponent("IMG_1.jpg")) == nil)
        restore.putBackAll()
        #expect(try names() == ["Cat.jpg", "Fog 2.jpg", "Fog.jpg", "IMG_3.jpg", "IMG_4.jpg"])
        #expect(Files.mark(of: folder.appendingPathComponent("Fog.jpg")) == "IMG_1.jpg")
        #expect(Files.mark(of: folder.appendingPathComponent("Cat.jpg")) == "Cat.jpg")
    }
}
