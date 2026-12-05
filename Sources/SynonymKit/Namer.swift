import Foundation
import FoundationModels

/// Suggests a new name for an image, without the extension.
/// A plain function, so tests and previews can hand in a fake one.
public typealias Namer = @Sendable (URL) async throws -> String

public enum NamingError: LocalizedError {
    case declined
    public var errorDescription: String? { "the model declined it" }
}

extension Naming {
    /// Whether this Mac's on-device model is on and can read images.
    public static var onDeviceAvailable: Bool {
        let model = SystemLanguageModel.default
        return model.isAvailable && model.capabilities.contains(.vision)
    }

    /// The on-device model captions the image; the rules do the rest.
    public static let onDevice: Namer = { url in
        let kept = keep(url.deletingPathExtension().lastPathComponent)
        let session = LanguageModelSession(model: .default, instructions: "You help name image files so a person can find them later.")
        do {
            let answer = try await session.respond(generating: Answer.self) {
                if !kept.words.isEmpty { "The file is currently named: \(kept.words)" }
                Attachment(imageURL: url)
            }.content
            return name(kept, caption: answer.caption, nameIsEnough: answer.nameIsEnough)
        } catch {
            if case .guardrailViolation = error as? LanguageModelError { throw NamingError.declined }
            throw error
        }
    }
}

@Generable
private struct Answer {
    @Guide(description: "A short caption for the image, 3 to 8 words, like the title of a photo rather than a sentence. For a screenshot, name the app or website and what it is about. Only what you can see.")
    var caption: String
    @Guide(description: "True if the file's current name already says what the image is, such as an artwork's title and artist.")
    var nameIsEnough: Bool
}
