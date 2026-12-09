import Foundation

/// Finding images, picking free names, renaming, and the mark that remembers an image's first name.
public enum Files {
    /// Holds an image's first original name. `#S`: iCloud Drive syncs it along with the file.
    /// The same key as `mac-rename-images.sh`, so the script and the app see each other's work.
    public static let markKey = "com.manik.renamed-from#S"
    /// The id of the batch that last renamed an image. History finds a batch's images by it, whatever
    /// they've been renamed to since. It goes with the mark: an image without a mark is in no batch.
    public static let batchKey = "com.manik.synonym-batch#S"
    /// An automation has looked at this image (§10): written just before it's named, never removed, so an image
    /// put back, renamed by hand, or that failed isn't taken again. No `#S`: it stays on this Mac. The value is the date.
    static let seenKey = "com.manik.synonym-seen"
    public static let imageExtensions: Set = ["png", "jpg", "jpeg", "heic", "webp", "gif", "tif", "tiff"]

    /// The images among `urls`. A folder gives the images directly inside it, in Finder's order.
    public static func images(in urls: [URL]) -> [URL] {
        var seen = Set<String>(), found: [URL] = []
        for url in urls {
            let inside = isFolder(url)
                ? ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                : [url]
            for file in inside where isImage(file) && seen.insert(file.standardizedFileURL.path).inserted {
                found.append(file)
            }
        }
        return found
    }

    /// Where `src` goes when named `name`: same folder and extension, with " 2", " 3"… while that
    /// name is taken on disk or in `taken` (lowercased paths). A file at one of `freeing` is about to move,
    /// so its name counts as free. `onDisk` (lowercased paths) stands in for the disk when given.
    /// Nil when it's the name it has, case aside.
    public static func target(for src: URL, named name: String, avoiding taken: Set<String> = [], freeing: Set<String> = [],
                              onDisk: Set<String>? = nil) -> URL? {
        let folder = src.deletingLastPathComponent(), ext = src.pathExtension
        func named(_ n: String) -> URL { folder.appendingPathComponent(ext.isEmpty ? n : "\(n).\(ext)") }
        func held(_ url: URL) -> Bool {
            let path = url.path.lowercased()
            let exists = onDisk.map { $0.contains(path) } ?? FileManager.default.fileExists(atPath: url.path)
            return taken.contains(path) || (exists && !freeing.contains(path))
        }
        var target = named(name), k = 2
        while !same(target, src) && held(target) {
            target = named("\(name) \(k)")
            k += 1
        }
        return same(target, src) ? nil : target
    }

    /// Renames without ever overwriting, and marks the image with the name it had.
    public static func rename(_ src: URL, to dst: URL) throws {
        try move(src, to: dst)
        mark(dst, as: src.lastPathComponent)
    }

    /// Puts back `previousName`, by the same free-name rules; returns where the image is now.
    /// Back at its first name, the mark goes too, so the image counts as new again.
    @discardableResult
    public static func undo(_ url: URL, to previousName: String) throws -> URL {
        let dst = target(for: url, named: (previousName as NSString).deletingPathExtension) ?? url
        if dst != url { try move(url, to: dst) }
        if let first = mark(of: dst), first.lowercased() == dst.lastPathComponent.lowercased() { removeMark(dst) }
        return dst
    }

    /// Back to the image's first original name, the one in its mark.
    @discardableResult
    public static func restore(_ url: URL) throws -> URL {
        guard let original = mark(of: url) else { return url }
        return try undo(url, to: original)
    }

    // MARK: The mark

    public static func mark(of url: URL) -> String? { read(markKey, of: url) }

    /// Marks an image as handled. An existing mark stays: it holds the first original name.
    public static func mark(_ url: URL, as name: String) {
        if mark(of: url) == nil { write(markKey, name, to: url) }
    }

    /// The image counts as new again, so it's in no batch either.
    static func removeMark(_ url: URL) {
        remove(markKey, from: url)
        remove(batchKey, from: url)
    }

    // MARK: Seen

    static func seen(_ url: URL) -> Bool { read(seenKey, of: url) != nil }

    /// False when it can't be written (exFAT, some shares): then the image can't be remembered, so it's left alone.
    static func markSeen(_ url: URL) -> Bool { write(seenKey, Date.now.ISO8601Format(), to: url) }

    // MARK: The batch

    /// Nil without a mark too, in case something else (like the script) took the mark off.
    public static func batch(of url: URL) -> UUID? {
        mark(of: url) == nil ? nil : read(batchKey, of: url).flatMap(UUID.init(uuidString:))
    }

    static func setBatch(_ url: URL, _ id: UUID) { write(batchKey, id.uuidString, to: url) }
    static func removeBatch(_ url: URL) { remove(batchKey, from: url) }

    // MARK: Extended attributes

    private static func read(_ key: String, of url: URL) -> String? {
        data(key, of: url).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func data(_ key: String, of url: URL) -> Data? {
        url.withUnsafeFileSystemRepresentation { path -> Data? in
            guard let path else { return nil }
            let size = getxattr(path, key, nil, 0, 0, 0)
            guard size >= 0 else { return nil }
            var bytes = [UInt8](repeating: 0, count: size)
            guard getxattr(path, key, &bytes, size, 0, 0) == size else { return nil }
            return Data(bytes)
        }
    }

    @discardableResult
    private static func write(_ key: String, _ value: String, to url: URL) -> Bool {
        let bytes = Array(value.utf8)
        return url.withUnsafeFileSystemRepresentation { setxattr($0!, key, bytes, bytes.count, 0, 0) } == 0
    }

    private static func remove(_ key: String, from url: URL) {
        _ = url.withUnsafeFileSystemRepresentation { removexattr($0!, key, 0) }
    }

    // MARK: Helpers

    /// `rename(2)` that fails rather than replace an existing file.
    static func move(_ src: URL, to dst: URL) throws {
        let error = src.withUnsafeFileSystemRepresentation { s in
            dst.withUnsafeFileSystemRepresentation { d in renamex_np(s!, d!, UInt32(RENAME_EXCL)) == 0 ? 0 : errno }   // read before anything resets it
        }
        if error != 0 { throw MoveError(code: POSIXErrorCode(rawValue: error) ?? .EIO) }
    }

    /// Why a rename didn't happen, said plainly: it ends "Couldn’t rename · …".
    struct MoveError: LocalizedError {
        let code: POSIXErrorCode
        var errorDescription: String? {
            switch code {
            case .ENOENT: "it’s no longer in this folder"
            case .EEXIST: "that name was just taken"
            case .ENAMETOOLONG: "the name is too long"
            case .EACCES, .EPERM, .EROFS: "no permission to rename it"
            default: POSIXError(code).localizedDescription
            }
        }
    }

    static func same(_ a: URL, _ b: URL) -> Bool { a.path.lowercased() == b.path.lowercased() }

    public static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// A screenshot: macOS says so on the file (`kMDItemIsScreenCapture`, whatever the name, in any language),
    /// or its name does (Windows' too).
    static func isScreenCapture(_ url: URL) -> Bool {
        if let data = data("com.apple.metadata:kMDItemIsScreenCapture", of: url),
           let flag = try? PropertyListSerialization.propertyList(from: data, format: nil) as? Bool, flag { return true }
        return Naming.isScreenCapture(url.deletingPathExtension().lastPathComponent)
    }

    /// Only a placeholder on disk, its contents still in the cloud (iCloud, other file providers).
    static func isDataless(_ url: URL) -> Bool {
        var info = stat()
        return stat(url.path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) != 0
    }

    static func isImage(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
            && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }
}
