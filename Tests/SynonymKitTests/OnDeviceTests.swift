import Foundation
import Testing
@testable import SynonymKit

/// Runs the real on-device model; slow, so only when asked: `SYNONYM_LIVE=1 swift test`.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SYNONYM_LIVE"] != nil))
func namesARealImage() async throws {
    #expect(Naming.onDeviceUnavailable == nil)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SynonymLive-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let image = folder.appendingPathComponent("IMG_0001.heic")
    try FileManager.default.copyItem(at: URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails/Big Sur Coastline.heic"), to: image)
    let name = try await Naming.onDevice(image, false)
    print("IMG_0001.heic →", name)
    #expect(!name.isEmpty && !name.contains("IMG"))

    // Named again, it starts from the first name in the mark, not the model's own name.
    let renamed = folder.appendingPathComponent("\(name).heic")
    try Files.rename(image, to: renamed)
    let again = try await Naming.onDevice(renamed, true)
    print("\(name).heic, again →", again)
    #expect(!again.isEmpty && !again.contains("IMG"))
}
