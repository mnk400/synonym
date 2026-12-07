import Testing
@testable import SynonymKit

struct NamingTests {
    @Test(arguments: [
        ("the-metropolitan-museum-of-art-ImbDWisyDtE-unsplash", nil, "The Metropolitan Museum of Art"),
        ("Hiroshi Yoshida - Kumoi Cherry Trees", nil, "Hiroshi Yoshida - Kumoi Cherry Trees"),
        ("IMG_0211", nil, ""),
        ("DSCF4412", nil, ""),
        ("PXL_20261102_184455123", nil, ""),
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
