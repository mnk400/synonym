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

    /// `[date - ][words - ]caption`, or `[date - ]words` when the old name already says enough.
    static func name(_ kept: Kept, caption: String, nameIsEnough: Bool) -> String {
        // "A screenshot of a terminal." → "Terminal"
        var caption = caption.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            .replacingOccurrences(of: #"^((an?|the|screenshot of|photo of|image of)\s+)+"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
        caption = caption.prefix(1).uppercased() + caption.dropFirst()
        var name = kept.words.isEmpty ? caption : nameIsEnough ? kept.words : "\(kept.words) - \(caption)"
        if let date = kept.date { name = "\(date) - \(name)" }
        return name.replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression)
    }
}
