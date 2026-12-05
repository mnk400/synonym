import Foundation
import Testing
@testable import SynonymKit

/// Runs the real on-device model; slow, so only when asked: `SYNONYM_LIVE=1 swift test`.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SYNONYM_LIVE"] != nil))
func namesARealImage() async throws {
    #expect(Naming.onDeviceAvailable)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SynonymLive-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let image = folder.appendingPathComponent("IMG_0001.heic")
    try FileManager.default.copyItem(at: URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails/Big Sur Coastline.heic"), to: image)
    let name = try await Naming.onDevice(image)
    print("IMG_0001.heic →", name)
    #expect(!name.isEmpty && !name.contains("IMG"))
}
