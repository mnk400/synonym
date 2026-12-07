import Testing
@testable import SynonymKit

struct NamingTests {
    @Test(arguments: [
        ("the-metropolitan-museum-of-art-ImbDWisyDtE-unsplash", nil, "The Metropolitan Museum of Art"),
        ("Hiroshi Yoshida - Kumoi Cherry Trees", nil, "Hiroshi Yoshida - Kumoi Cherry Trees"),
        ("IMG_0211", nil, ""),
        ("DSCF4412", nil, ""),
        ("PXL_20261102_184455123", "2026-11-02", ""),
        ("IMG_20230714_153012", "2023-07-14", ""),
        ("IMG-20230714-WA0001", "2023-07-14", ""),
        ("Screenshot_20240301-101500", "2024-03-01", ""),
        ("Scan 20231399", nil, "Scan"),          // not a date: month 13
        ("Order 120230714", nil, "Order"),       // part of a longer number
        ("Part 2023-13-45", nil, "Part"),
        ("abc20230714def Cat", nil, "Cat"),      // inside an ID
        ("beach-sunset-20230714", "2023-07-14", "Beach Sunset"),
        ("wallpaper", nil, "Wallpaper"),
        ("download (3)", nil, "Download"),
        ("Holiday 1987 copy final", nil, "Holiday 1987"),
        ("IMG_2001", nil, ""),            // a camera's counter, not a year
        ("DSC 1999 copy", nil, ""),
        ("Paris 2019 IMG_3021", nil, "Paris 2019"),   // a real year stays
        ("2025-06-01 beach day", "2025-06-01", "Beach Day"),
        ("Screenshot 2026-11-14 at 09.41.22", "2026-11-14", ""),
        ("Screen Shot 2019-03-02 at 10.00.00 AM", "2019-03-02", ""),
        ("Annotation 2026-10-03 141522", "2026-10-03", ""),
    ] as [(String, String?, String)])
    func keepsDateAndRealWords(old: String, date: String?, words: String) {
        #expect(Naming.keep(old) == .init(date: date, words: words))
    }

    @Test func captionLosesFillerWords() {
        let none = Naming.Kept(date: nil, words: "")
        #expect(Naming.name(none, caption: "A screenshot of a terminal.", nameIsEnough: false) == "Terminal")
        #expect(Naming.name(none, caption: "photo of an orange cat", nameIsEnough: false) == "Orange cat")
    }

    @Test func putsTheNameTogether() {
        let kept = Naming.Kept(date: "2026-11-14", words: "Wallpaper")
        #expect(Naming.name(kept, caption: "Snowy peaks", nameIsEnough: false) == "2026-11-14 - Wallpaper - Snowy peaks")
        #expect(Naming.name(kept, caption: "Snowy peaks", nameIsEnough: true) == "2026-11-14 - Wallpaper")
        #expect(Naming.name(.init(date: nil, words: ""), caption: "AC/DC poster: live", nameIsEnough: false) == "AC-DC poster- live")
    }

    @Test func anOldNameAndCaptionThatSayTheSameAreNotRepeated() {
        func name(_ words: String, _ caption: String) -> String { Naming.name(.init(date: nil, words: words), caption: caption, nameIsEnough: false) }
        #expect(name("Abstract blue pattern", "Blue abstract patterns over a desert") == "Blue abstract patterns over a desert")
        #expect(name("Mountain valley at dusk with clouds and a lake", "Mountain valley at dusk") == "Mountain valley at dusk with clouds and a lake")
        #expect(name("Hiroshi Yoshida - Kumoi Cherry Trees", "Cherry trees in bloom") == "Hiroshi Yoshida - Kumoi Cherry Trees - Cherry trees in bloom")
        #expect(name("Holiday", "A beach at sunset") == "Holiday - Beach at sunset")
        #expect(name("Glass", "Glasses on a table") == "Glasses on a table")
        let again = Naming.name(.init(date: nil, words: "Hiroshi Yoshida - Kumoi Cherry Trees"), caption: "Cherry trees", nameIsEnough: false, again: true)
        #expect(again == "Hiroshi Yoshida - Kumoi Cherry Trees - Cherry trees")   // asked for a new name: the caption stays

        let long = (["Sunset beach"] + Array(repeating: "Lorem ipsum", count: 15) + ["Malibu"]).joined(separator: " ")
        #expect(name(long, "Sunset beach") == long)   // all of it: no caption needs the room
    }

    @Test func aLongNameIsCutShortKeepingTheCaption() {
        let long = Naming.Kept(date: "2026-11-14", words: Array(repeating: "Mountain", count: 40).joined(separator: " "))
        let name = Naming.name(long, caption: "Snowy peaks at dusk", nameIsEnough: false)
        #expect(name.utf8.count <= Naming.maxBytes)
        #expect(name.hasPrefix("2026-11-14 - Mountain Mountain") && name.hasSuffix(" Mountain - Snowy peaks at dusk"))

        let oneWord = Naming.name(.init(date: nil, words: String(repeating: "a", count: 300)), caption: "Rocks", nameIsEnough: false)
        #expect(oneWord.utf8.count <= Naming.maxBytes && oneWord.hasSuffix(" - Rocks"))
        #expect(Naming.fit(String(repeating: "é", count: 150), bytes: 9) == "éééé")   // never half a character
        #expect(Naming.fit("aéa" + String(repeating: "b", count: 20), bytes: 2) == "a")
        #expect(Naming.fit("Artist - Very Long Title", bytes: 9) == "Artist")   // no dangling dash

        let longCaption = String(repeating: "Rocks ", count: 50)
        for kept in [Naming.Kept(date: nil, words: "Trip"), .init(date: "2026-11-14", words: "")] {
            let name = Naming.name(kept, caption: longCaption, nameIsEnough: false)
            #expect(name.utf8.count <= Naming.maxBytes && !name.contains("- -") && !name.hasPrefix("-") && name.hasSuffix("Rocks"))
        }
    }
}
