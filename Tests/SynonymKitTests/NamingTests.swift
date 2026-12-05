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
}
