import Foundation

/// The naming rules, as in `mac-image-name.swift`. The model only captions the image; everything
/// here is plain code, because a small model can't tell IDs from words and invents dates.
public enum Naming {
    /// What an old name brings to the new one: a date to lead with, and the real words in it.
    struct Kept: Equatable {
        var date: String?
        var words: String
    }

    /// `oldName` is without its extension. Screen captures ("Screen Shot …", "Screenshot …",
    /// Windows "Annotation …") have nothing worth keeping but the date.
    static func keep(_ oldName: String, capture: Bool = false) -> Kept {
        let found = oldName.range(of: datePattern, options: .regularExpression)
        let date = found.map { String(oldName[$0]).replacingOccurrences(of: #"^(\d{4})-?(\d\d)-?(\d\d)$"#, with: "$1-$2-$3", options: .regularExpression) }
        let isCapture = capture || isScreenCapture(oldName)   // a screenshot named in another language says so on the file
        // The date goes; a name without spaces keeps its look ("beach-sunset-20230714"), so its dashes still become spaces.
        let rest = found.map { oldName.replacingCharacters(in: $0, with: oldName.contains(" ") ? " " : "-") } ?? oldName
        let words = isCapture ? "" : cleanWords(rest)
        return Kept(date: date, words: words)
    }

    /// A screen capture's name (without its extension): "Screen Shot …", "Screenshot …", Windows "Annotation …".
    static func isScreenCapture(_ name: String) -> Bool {
        name.range(of: "^(screen ?shot|annotation)", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A real date, on its own: 2023-07-14, or 20230714 as cameras and phones write it (IMG_20230714_153012).
    /// Not 2023-13-45, and not inside a longer number or an ID.
    private static let datePattern = #"(?<![\dA-Za-z])(19|20)\d\d(-?)(0[1-9]|1[0-2])\2(0[1-9]|[12]\d|3[01])(?![\dA-Za-z])"#

    /// "the-metropolitan-museum-of-art-ImbDWisyDtE-unsplash" → "The Metropolitan Museum of Art"
    static func cleanWords(_ old: String) -> String {
        var s = old.replacingOccurrences(of: "_", with: " ")
        if !s.contains(" ") { s = s.replacingOccurrences(of: "-", with: " ") }
        // A camera's counter goes, even one that looks like a year: "IMG 2001".
        s = s.replacingOccurrences(of: #"(?i)\b(img|dscf?|pxl) ?\d+"#, with: " ", options: .regularExpression)
        let noise: Set = ["img", "dsc", "dscf", "pxl", "unsplash", "esrnet", "copy", "final"]
        let words = s.split(separator: " ").filter { w in
            let core = String(w).trimmingCharacters(in: .punctuationCharacters)
            if core.isEmpty { return w == "-" }                               // keep " - " separators
            let letters = core.contains(where: \.isLetter), digits = core.contains(where: \.isNumber)
            if letters && digits { return false }                             // IDs, "4x", "IMG0211"
            if digits { return core.range(of: #"^(1[5-9]|20)\d\d$"#, options: .regularExpression) != nil } // years only
            let humps = zip(core, core.dropFirst()).filter { $0.isLowercase && $1.isUppercase }.count
            return humps < 2 && !noise.contains(core.lowercased())            // "ImbDWisyDtE"
        }
        let name = words.joined(separator: " ")
            .replacingOccurrences(of: #"^[\s-]+|[\s-]+$|(\s-)+(?=\s-)"#, with: "", options: .regularExpression)
        // all lowercase ("the metropolitan museum of art") reads better capitalized
        return name == name.lowercased() ? name.capitalized.replacingOccurrences(of: " Of ", with: " of ") : name
    }

    /// Longest name, in bytes: a file name can have 255, and the extension and a " 2" need room.
    static let maxBytes = 200

    /// `[date - ][words - ]caption`, or `[date - ]words` when the old name already says enough.
    /// Too long, the kept words are cut short first: they're what the person already has.
    /// Named `again`, the caption always stays: that's what was asked for.
    static func name(_ kept: Kept, caption: String, nameIsEnough: Bool, again: Bool = false) -> String {
        // "A screenshot of a terminal." → "Terminal"
        var caption = caption.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            .replacingOccurrences(of: #"^((an?|the|screenshot of|photo of|image of)\s+)+"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
        caption = caption.prefix(1).uppercased() + caption.dropFirst()
        let date = kept.date.map { "\($0) - " } ?? ""
        let room = maxBytes - date.utf8.count
        let fitted = fit(caption, bytes: room)
        let words = fit(kept.words, bytes: nameIsEnough ? room : room - fitted.utf8.count - 3)   // 3: " - "
        // When one says no more than the other, the longer one is enough: "Blue pattern - Blue pattern on sand".
        let echo = words.isEmpty || nameIsEnough ? nil
            : !again && covers(kept.words, fitted) ? fit(kept.words, bytes: room)   // no caption after it, so all the room
            : covers(fitted, words) ? fitted : nil
        let name = echo ?? (words.isEmpty ? fitted : nameIsEnough ? words : "\(words) - \(fitted)")
        return (date + name).replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression)
    }

    /// Whether every word that matters in `short` is also in `long`, plurals and case aside.
    static func covers(_ long: String, _ short: String) -> Bool {
        func words(_ s: String) -> Set<String> {
            let filler: Set = ["a", "an", "the", "of", "with", "and", "in", "on", "at", "over", "by", "for", "to", "from"]
            return Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map { stem(String($0)) }.filter { !filler.contains($0) })
        }
        let needed = words(short)
        return !needed.isEmpty && needed.isSubset(of: words(long))
    }

    /// "trees" → "tree", "glasses" → "glass"; "glass" stays.
    private static func stem(_ word: String) -> String {
        if word.count > 4, word.hasSuffix("es"), ["s", "x", "z", "ch", "sh"].contains(where: word.dropLast(2).hasSuffix) { return String(word.dropLast(2)) }
        if word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") { return String(word.dropLast()) }
        return word
    }

    /// `text` cut at a word boundary to fit in `bytes` of UTF-8.
    static func fit(_ text: String, bytes: Int) -> String {
        guard text.utf8.count > bytes else { return text }
        var cut = ""
        for word in text.split(separator: " ") {
            let next = cut.isEmpty ? String(word) : "\(cut) \(word)"
            guard next.utf8.count <= bytes else { break }
            cut = next
        }
        guard cut.isEmpty else { return cut.replacingOccurrences(of: #"[\s-]+$"#, with: "", options: .regularExpression) }   // no dangling " -"
        for character in text {   // one long word: cut through it
            guard cut.utf8.count + String(character).utf8.count <= bytes else { break }
            cut.append(character)
        }
        return cut
    }
}
