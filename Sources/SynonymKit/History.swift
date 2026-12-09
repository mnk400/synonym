import Foundation
import Observation

/// Past renames, so they can be looked at and taken back to the original names later.
/// Newest first, the last 100, in one JSON file. Which images a batch holds is read from the images:
/// each carries the id of the batch that last renamed it, so a batch shares none with another.
@MainActor @Observable
public final class History {
    public struct Record: Codable, Identifiable, Sendable {
        public let id: UUID
        public var date: Date
        /// Where its images are. The images themselves carry the batch's id (`Files.batchKey`).
        public var folders: [URL]
        public var count: Int
        /// The automation whose renames for a day this is; nil for a batch from the window.
        public var automation: UUID? = nil
    }

    public private(set) var records: [Record] = []
    private let file: URL?
    static let limit = 100

    public nonisolated static var defaultFile: URL { .applicationSupportDirectory.appending(path: "Synonym/History.json") }

    /// `file: nil` keeps history in memory only.
    public init(file: URL? = History.defaultFile) {
        self.file = file
        guard let file, let data = try? Data(contentsOf: file) else { return }
        do {
            records = try Self.decoder.decode([Record].self, from: data)
        } catch {   // kept aside, not overwritten by the next save
            try? FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appending(path: "History-unreadable.json"))
        }
    }

    /// Keeps `batch`, replacing what was kept for it before. A batch with nothing renamed (any more) leaves
    /// history. Restores aren't kept: they're already the way back.
    func record(_ batch: Batch) {
        guard batch.kind == .rename else { return }
        // Reopened from history, its list is from then: an automation may have added to its entry since. Counted from disk.
        if batch.reopened { return refresh(only: batch.id) }
        let known = records.first { $0.id == batch.id }?.folders ?? []   // kept, even one that can't be read now
        let renamed = batch.items.filter { $0.status == .renamed }.map { $0.url.deletingLastPathComponent() }
        records.removeAll { $0.id == batch.id }
        if let date = batch.date, batch.renamed > 0 {
            // Folders it no longer has renamed images in go; ones it can't see now (not in this batch) stay.
            var folders = known.filter { renamed.contains($0) || !batch.folders.contains($0) }
            for folder in renamed where !folders.contains(folder) { folders.append(folder) }
            records.append(Record(id: batch.id, date: date, folders: folders, count: batch.renamed))
            records.sort { $0.date > $1.date }
            records = Array(records.prefix(Self.limit))
        }
        save()
    }

    /// One more image renamed by `automation`'s batch for the day, in `folder`. Its entry stays on top while it's in use.
    func add(_ id: UUID, folder: URL, automation: UUID, date: Date = .now) {
        if let i = records.firstIndex(where: { $0.id == id }) {
            records[i].count += 1
            records[i].automation = automation
            records[i].date = date
            if !records[i].folders.contains(folder) { records[i].folders.append(folder) }
        } else {
            records.append(Record(id: id, date: date, folders: [folder], count: 1, automation: automation))
        }
        records.sort { $0.date > $1.date }
        records = Array(records.prefix(Self.limit))
        save()
    }

    /// Counts each batch's images again, and keeps only the folders they're in; entries with none left go. Images leave a batch when they're
    /// put back, restored, renamed by a later batch, moved out of the folder or deleted.
    /// An entry with a folder out of reach (an unmounted drive, no access) is left as it is. Each folder is read once.
    public func refresh(only id: UUID? = nil) {
        var scans: [URL: [UUID: Set<String>]] = [:]
        for folder in Set(records.filter { id == nil || $0.id == id }.flatMap(\.folders)) { scans[folder] = Self.scan(folder) }
        for i in records.indices where id == nil || records[i].id == id {
            let found = records[i].folders.map { scans[$0] }
            guard !found.contains(where: { $0 == nil }) else { continue }
            records[i].count = found.reduce(0) { $0 + ($1?[records[i].id]?.count ?? 0) }
            let id = records[i].id
            records[i].folders.removeAll { scans[$0]?[id] == nil }   // only folders it still has images in
        }
        records.removeAll { $0.count == 0 }
        save()
    }

    /// The original names of a folder's images by batch (copies count once), or nil when the folder can't be
    /// read right now. A folder that's gone, from a parent that's still there, is empty.
    private static func scan(_ folder: URL) -> [UUID: Set<String>]? {
        let files = FileManager.default
        guard (try? files.contentsOfDirectory(atPath: folder.path)) != nil else {
            let gone = !files.fileExists(atPath: folder.path) && files.fileExists(atPath: folder.deletingLastPathComponent().path)
            return gone ? [:] : nil
        }
        var found: [UUID: Set<String>] = [:]
        for url in Files.images(in: [folder]) {
            if let id = Files.batch(of: url) { found[id, default: []].insert(Files.mark(of: url) ?? url.lastPathComponent) }
        }
        return found
    }

    private func save() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Self.encoder.encode(records).write(to: file, options: .atomic)
    }

    private static let encoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e }()
    private static let decoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
