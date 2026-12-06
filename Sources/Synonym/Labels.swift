import Foundation

/// "1 image", "7 images".
func plural(_ count: Int, _ word: String) -> String {
    "\(count) \(word)\(count == 1 ? "" : "s")"
}

/// The folder's name when there's one, else "12 images".
func folderTitle(_ folders: [URL], images: Int) -> String {
    folders.count == 1 ? FileManager.default.displayName(atPath: folders[0].path) : plural(images, "image")
}

/// "Today at 10:31 AM", "Yesterday at…", "Dec 3, 2026 at…"; lowercase in the middle of a sentence.
func when(_ date: Date, midSentence: Bool = false) -> String {
    (midSentence ? inSentence : standalone).string(from: date)
}

private let standalone = relative(.standalone)
private let inSentence = relative(.middleOfSentence)
private func relative(_ context: Formatter.Context) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    formatter.doesRelativeDateFormatting = true
    formatter.formattingContext = context
    return formatter
}
