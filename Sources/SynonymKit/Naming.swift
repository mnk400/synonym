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
    static func keep(_ oldName: String) -> Kept {
        let date = oldName.range(of: #"(19|20)\d\d-\d\d-\d\d"#, options: .regularExpression).map { String(oldName[$0]) }
        let isCapture = oldName.range(of: "^(screen ?shot|annotation)", options: [.regularExpression, .caseInsensitive]) != nil
        let words = isCapture ? "" : cleanWords(date.map { oldName.replacingOccurrences(of: $0, with: " ") } ?? oldName)
        return Kept(date: date, words: words)
    }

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
    static func name(_ kept: Kept, caption: String, nameIsEnough: Bool) -> String {
        // "A screenshot of a terminal." → "Terminal"
        var caption = caption.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            .replacingOccurrences(of: #"^((an?|the|screenshot of|photo of|image of)\s+)+"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
        caption = caption.prefix(1).uppercased() + caption.dropFirst()
        let date = kept.date.map { "\($0) - " } ?? ""
        let room = maxBytes - date.utf8.count
        let fitted = fit(caption, bytes: room)
        let words = fit(kept.words, bytes: nameIsEnough ? room : room - fitted.utf8.count - 3)   // 3: " - "
        let name = words.isEmpty ? fitted : nameIsEnough ? words : "\(words) - \(fitted)"
        return (date + name).replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression)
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
