import SynonymKit
import Foundation

/// "1 image", "7 images".
func plural(_ count: Int, _ word: String) -> String {
    "\(count) \(word)\(count == 1 ? "" : "s")"
}

/// "Trip", "Trip and Beach", "Trip and 2 more".
func folderTitle(_ folders: [URL]) -> String {
    let names = folders.map { FileManager.default.displayName(atPath: $0.path) }
    switch names.count {
    case 0: return "Images"
    case 1: return names[0]
    case 2: return "\(names[0]) and \(names[1])"
    default: return "\(names[0]) and \(names.count - 1) more"
    }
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

/// "today", "yesterday", "on Dec 6": an automation's day in History, mid-sentence.
func onDay(_ date: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return "today" }
    if calendar.isDateInYesterday(date) { return "yesterday" }
    let thisYear = calendar.isDate(date, equalTo: .now, toGranularity: .year)
    return "on " + date.formatted(thisYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year())
}

extension Automations {
    /// "Screenshots", or the folder's name.
    func title(_ automation: Automation) -> String {
        automation.kind == .screenshots ? "Screenshots" : FileManager.default.displayName(atPath: automation.folder.path)
    }

    /// Where it watches, as Finder's path bar says it: "iCloud Drive › Downloads", "Pictures › Screenshots".
    func location(_ automation: Automation) -> String {
        let names = FileManager.default.componentsToDisplay(forPath: automation.folder.path) ?? [automation.folder.lastPathComponent]
        return names.suffix(2).joined(separator: " › ")
    }
}
