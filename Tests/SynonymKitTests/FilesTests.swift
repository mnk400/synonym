import Foundation
import Testing
@testable import SynonymKit

/// Each test gets its own empty folder.
struct FilesTests {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("SynonymTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    @discardableResult
    func file(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(name.utf8).write(to: url)
        return url
    }

    func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    @Test func findsImagesOneLevelDeepInFinderOrder() throws {
        try file("IMG_10.jpg"); try file("IMG_9.HEIC"); try file("notes.txt"); try file(".hidden.png")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub.png"), withIntermediateDirectories: true)
        let loose = try file("sub.png/deep.png")
        let found = Files.images(in: [folder, loose, folder.appendingPathComponent("IMG_9.HEIC")])
        #expect(found.map(\.lastPathComponent) == ["IMG_9.HEIC", "IMG_10.jpg", "deep.png"])
    }

    @Test func picksAFreeName() throws {
        let src = try file("IMG_0219.HEIC")
        try file("Fog over Sutro Tower.HEIC")
        let taken: Set = [folder.appendingPathComponent("Fog over Sutro Tower 2.HEIC").path.lowercased()]
        #expect(Files.target(for: src, named: "Fog over Sutro Tower", avoiding: taken)?.lastPathComponent == "Fog over Sutro Tower 3.HEIC")
        #expect(Files.target(for: src, named: "img_0219") == nil)   // only case differs: unchanged
    }

    @Test func renamesMarksAndNeverOverwrites() throws {
        let src = try file("IMG_1.jpg"), taken = try file("Cat.jpg")
        #expect(throws: Files.MoveError.self) { try Files.rename(src, to: taken) }
        let cat2 = folder.appendingPathComponent("Cat 2.jpg")
        try Files.rename(src, to: cat2)
        #expect(try names() == ["Cat 2.jpg", "Cat.jpg"])
        #expect(Files.mark(of: cat2) == "IMG_1.jpg")
        #expect(try String(contentsOf: taken, encoding: .utf8) == "Cat.jpg")
    }

    @Test func keepsTheFirstOriginalNameThroughRenames() throws {
        let a = try file("IMG_1.jpg"), b = folder.appendingPathComponent("Cat.jpg"), c = folder.appendingPathComponent("Tabby cat.jpg")
        try Files.rename(a, to: b)
        try Files.rename(b, to: c)
        #expect(Files.mark(of: c) == "IMG_1.jpg")
        // Undo one step: still renamed once, so the mark stays.
        let back = try Files.undo(c, to: "Cat.jpg")
        #expect(back.lastPathComponent == "Cat.jpg" && Files.mark(of: back) == "IMG_1.jpg")
        // Back at the first name: the mark goes, and the image counts as new.
        let original = try Files.restore(back)
        #expect(original.lastPathComponent == "IMG_1.jpg" && Files.mark(of: original) == nil)
    }

    @Test func undoNeverOverwritesEither() throws {
        let renamed = try file("Cat.jpg")
        Files.mark(renamed, as: "IMG_1.jpg")
        try file("IMG_1.jpg")   // something new took the old name
        let back = try Files.restore(renamed)
        #expect(back.lastPathComponent == "IMG_1 2.jpg")
        #expect(Files.mark(of: back) == "IMG_1.jpg")   // not at its first name, so still marked
    }
}
