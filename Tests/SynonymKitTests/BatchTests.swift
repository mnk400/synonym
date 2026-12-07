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
        #expect(again.items.count == 1 && again.previous.count == 4)   // IMG_3 was skipped, so it's new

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

    @Test func undoingARestoreToATakenNameKeepsTheFirstName() throws {
        let image = folder.appendingPathComponent("Coast.jpg")
        try Data().write(to: image)
        Files.mark(image, as: "IMG_1.jpg")   // and IMG_1.jpg is another image now
        let restore = Batch(restoring: [image])
        #expect(restore.items[0].status == .proposed(folder.appendingPathComponent("IMG_1 2.jpg")))
        restore.rename()
        restore.putBackAll()
        #expect(Files.mark(of: image) == "IMG_1.jpg")
    }

    @Test func aNameAnotherImageIsLeavingIsFree() async throws {
        let first = folder.appendingPathComponent("A_1.jpg"), sky = folder.appendingPathComponent("Sky.jpg")
        try Data().write(to: first)
        try Data().write(to: sky)
        // Named first, A_1 wants "Sky", which Sky.jpg still has; Sky.jpg is named after it, and moves away.
        let batch = Batch([first, sky]) { url, _ in url.lastPathComponent == "Sky.jpg" ? "Clouds" : "Sky" }
        await batch.name()
        #expect(batch.items.map { describe($0.status) } == ["→ Sky.jpg", "→ Clouds.jpg"])

        batch.items[1].included = false   // Sky.jpg stays: its name isn't free after all
        batch.settle()
        #expect(describe(batch.items[0].status) == "→ Sky 2.jpg")
        batch.items[1].included = true
        batch.settle()

        batch.rename()   // Sky.jpg moves first, so A_1 gets the name
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Clouds.jpg").path))
        #expect(Files.mark(of: sky) == "A_1.jpg")
        batch.putBackAll()   // and back, in the opposite order
        #expect(Files.mark(of: first) == nil && Files.mark(of: sky) == nil)
        #expect(FileManager.default.fileExists(atPath: first.path) && FileManager.default.fileExists(atPath: sky.path))
    }

    @Test func anImageAtTheSecondOfItsNameTakesTheFirstOnceFree() async throws {
        let dog = folder.appendingPathComponent("Dog.jpg"), dog2 = folder.appendingPathComponent("Dog 2.jpg")
        try Data().write(to: dog)
        try Data().write(to: dog2)
        // Dog 2 is a dog, Dog is a cat: Dog 2 first stays put ("Dog" is taken), until settling sees Dog is leaving.
        let batch = Batch([dog, dog2]) { url, _ in url.lastPathComponent == "Dog.jpg" ? "Kitten" : "Dog" }
        await batch.name()
        #expect(batch.items.map { describe($0.status) } == ["→ Kitten.jpg", "→ Dog.jpg"])
        batch.rename()
        #expect(Files.mark(of: dog) == "Dog 2.jpg" && Files.mark(of: folder.appendingPathComponent("Kitten.jpg")) == "Dog.jpg")
    }

    @Test func aRestoreToATakenNameKeepsTheMark() throws {
        let sky = folder.appendingPathComponent("Sky.jpg"), sky2 = folder.appendingPathComponent("Sky 2.jpg")
        try Data().write(to: sky)
        try Data().write(to: sky2)
        Files.mark(sky2, as: "Sky.jpg")   // was Sky.jpg; another image has that name now
        let restore = Batch(restoring: [sky2])
        #expect(describe(restore.items[0].status) == "skipped: its original name is taken")
        restore.rename()
        #expect(Files.mark(of: sky2) == "Sky.jpg")   // the way back isn't lost
    }

    // MARK: History

    /// A batch from history, as the popover opens it.
    func reopen(_ history: History, _ n: Int = 0) throws -> Batch {
        history.refresh()
        return Batch(try #require(history.records.dropFirst(n).first), history: history)
    }

    func originals() -> [String?] { (try? names())?.map { Files.mark(of: folder.appendingPathComponent($0)) } ?? [] }

    @Test func historyKeepsWhatWasRenamedAcrossLaunches() async throws {
        let file = folder.appendingPathComponent(".history.json")
        let history = History(file: file)
        let batch = Batch([folder], namer: namer)
        batch.history = history
        await batch.name()
        #expect(history.records.isEmpty)   // nothing until something is renamed
        batch.rename()

        let record = try #require(History(file: file).records.first)   // read back from disk
        #expect(record.id == batch.id && record.count == 2)
        #expect(record.folders.map(\.lastPathComponent) == [folder.lastPathComponent])
        #expect(Files.batch(of: folder.appendingPathComponent("Fog 2.jpg")) == batch.id)
        #expect(Files.batch(of: folder.appendingPathComponent("Cat.jpg")) == nil)   // already right: marked, but not renamed

        batch.putBack(batch.items[1].id)
        #expect(history.records.first?.count == 1)
        #expect(Files.batch(of: folder.appendingPathComponent("IMG_1.jpg")) == nil)
        batch.putBackAll()
        #expect(history.records.isEmpty && History(file: file).records.isEmpty)
    }

    @Test func aBatchFromHistoryFindsItsImagesWhateverTheyreCalled() async throws {
        let history = History(file: nil)
        let batch = Batch([folder], namer: namer)
        batch.history = history
        await batch.name()
        batch.rename()   // IMG_1 → Fog, IMG_2 → Fog 2
        try FileManager.default.moveItem(at: folder.appendingPathComponent("Fog 2.jpg"), to: folder.appendingPathComponent("Sea.jpg"))   // as Finder would

        let reopened = try reopen(history)
        #expect(reopened.reopened && reopened.phase == .done && reopened.id == batch.id)
        #expect(reopened.items.map { "\($0.id.lastPathComponent) → \($0.url.lastPathComponent)" } == ["IMG_1.jpg → Fog.jpg", "IMG_2.jpg → Sea.jpg"])
        await reopened.name()   // the view starts naming whatever it shows
        #expect(reopened.phase == .done)

        try FileManager.default.removeItem(at: folder.appendingPathComponent("Fog.jpg"))
        #expect(try reopen(history).items.count == 1 && history.records.first?.count == 1)

        try reopen(history).putBackAll()
        #expect(try names() == ["Cat.jpg", "IMG_2.jpg", "IMG_3.jpg", "IMG_4.jpg"])
        #expect(history.records.isEmpty)
    }

    /// Renamed, then renamed again: the images move to the newer batch, and putting that one back
    /// from history takes them all the way to their original names.
    @Test func renamingAgainMovesImagesToTheNewerBatch() async throws {
        let history = History(file: nil)
        let first = Batch([folder], namer: namer)
        first.history = history
        await first.name()
        first.rename()   // IMG_1 → Fog, IMG_2 → Fog 2
        let untouched = ["Cat.jpg", "IMG_1.jpg", "IMG_2.jpg", "IMG_3.jpg", "IMG_4.jpg"]

        let again = Batch([folder], namer: namer)
        again.history = history
        again.addPrevious()
        await again.name()
        again.rename()   // Cat, Fog 2, Fog, IMG_4 → Mist…; IMG_3 is declined again
        history.refresh()
        #expect(history.records.map(\.id) == [again.id] && history.records[0].count == 4)   // the first has none left

        try reopen(history).putBackAll()
        #expect(try names() == untouched && originals().allSatisfy { $0 == nil })
        #expect(history.records.isEmpty)
    }

    @Test func undoingARenameAgainGivesTheImagesBack() async throws {
        let history = History(file: nil)
        let first = Batch([folder], namer: namer)
        first.history = history
        await first.name()
        first.rename()
        let again = Batch([folder], namer: namer)
        again.history = history
        again.addPrevious()
        await again.name()
        again.rename()
        again.putBackAll()   // ⌘Z right away: one step back, to Fog and Fog 2

        #expect(try names() == ["Cat.jpg", "Fog 2.jpg", "Fog.jpg", "IMG_3.jpg", "IMG_4.jpg"])
        history.refresh()
        #expect(history.records.map(\.id) == [first.id] && history.records[0].count == 2)
    }

    @Test func restoringTakesImagesOutOfHistory() async throws {
        let history = History(file: nil)
        let batch = Batch([folder], namer: namer)
        batch.history = history
        await batch.name()
        batch.rename()
        let restore = Batch(restoring: Batch([folder], namer: namer).previous)
        restore.history = history
        restore.rename()
        #expect(history.records.count == 1)   // restores aren't kept

        // ⌘Z while the restore is on screen (history only refreshes once it's gone): names, marks and batch come back.
        restore.putBackAll()
        history.refresh()
        #expect(history.records.map(\.id) == [batch.id] && history.records[0].count == 2)

        restore.rename()
        history.refresh()
        #expect(history.records.isEmpty)   // restored images are in no batch
    }

    @Test func historyLeavesAFolderOutOfReachAlone() async throws {
        let history = History(file: nil)
        let batch = Batch([folder], namer: namer)
        batch.history = history
        await batch.name()
        batch.rename()

        chmod(folder.path, 0)   // like an unmounted drive or no access
        history.refresh()
        chmod(folder.path, 0o755)
        #expect(history.records.first?.count == 2)

        try FileManager.default.removeItem(at: folder)   // gone for good
        history.refresh()
        #expect(history.records.isEmpty)
    }

    @Test func historyKeepsOnlyFoldersWithRenamedImages() async throws {
        let other = folder.appendingPathComponent("Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data().write(to: other.appendingPathComponent("IMG_9.jpg"))
        let history = History(file: nil)
        let batch = Batch([folder, other], namer: namer)
        batch.history = history
        await batch.name()
        func inOther(_ item: Batch.Item) -> Bool { item.id.deletingLastPathComponent().lastPathComponent == "Other" }
        for i in batch.items.indices { batch.items[i].included = inOther(batch.items[i]) }
        batch.rename()
        #expect(history.records.first?.folders.map(\.lastPathComponent) == ["Other"])   // nothing renamed in the first

        batch.putBackAll()
        for i in batch.items.indices { batch.items[i].included = true }
        batch.rename()
        #expect(history.records.first?.folders.count == 2)
        batch.putBack(try #require(batch.items.first(where: inOther)).id)
        #expect(history.records.first?.folders.map(\.lastPathComponent) == [folder.lastPathComponent])
    }

    @Test func aFinderCopyIsNotASecondImage() async throws {
        let history = History(file: nil)
        let batch = Batch([folder], namer: namer)
        batch.history = history
        await batch.name()
        batch.rename()
        try FileManager.default.copyItem(at: folder.appendingPathComponent("Fog.jpg"), to: folder.appendingPathComponent("Fog copy.jpg"))   // keeps the attributes

        #expect(try reopen(history).items.count == 2 && history.records.first?.count == 2)
    }

    @Test func undoingARestoreOfAnImageAtItsFirstNameKeepsItsBatch() async throws {
        let history = History(file: nil)
        let batch = Batch([folder], namer: namer)
        batch.history = history
        await batch.name()
        batch.rename()
        try FileManager.default.moveItem(at: folder.appendingPathComponent("Fog.jpg"), to: folder.appendingPathComponent("IMG_1.jpg"))   // named back by hand

        let restore = Batch(restoring: Batch([folder], namer: namer).previous)
        restore.rename()
        restore.putBackAll()
        history.refresh()
        #expect(history.records.first?.count == 2)
    }

    @Test func redoKeepsTheEntrysDate() async throws {
        let history = History(file: nil)
        let batch = Batch([folder], namer: namer)
        batch.history = history
        await batch.name()
        batch.rename()
        let date = try #require(history.records.first?.date)
        batch.putBackAll()
        batch.rename()
        #expect(history.records.first?.date == date)
    }

    @Test func anUnreadableHistoryFileIsKeptAside() throws {
        let file = folder.appendingPathComponent("History.json")
        try Data("not json".utf8).write(to: file)
        #expect(History(file: file).records.isEmpty)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("History-unreadable.json").path))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}

