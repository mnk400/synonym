import Foundation
import FoundationModels
import ImageIO

/// Suggests a new name for an image, without the extension. `again`: the image was renamed
/// before and is being named again. A plain function, so tests and previews can hand in a fake one.
public typealias Namer = @Sendable (_ url: URL, _ again: Bool) async throws -> String

public enum NamingError: LocalizedError {
    case declined, unreadable
    /// Asked too often, while Synonym isn't in front: try again then (or in a minute).
    case rateLimited(until: Date?)
    public var errorDescription: String? {
        switch self {
        case .declined: "the model declined it"
        case .unreadable: "not a readable image"
        case .rateLimited: "the model is busy, try again in a moment"
        }
    }
}

extension Naming {
    public enum Unavailable: Sendable {
        case off         // Apple Intelligence is turned off
        case preparing   // the model is still downloading or getting ready (also right after launch)
        case ineligible  // this Mac can't run it
    }

    private static let launched = Date.now   // set by the first check, at launch

    /// Why this Mac's on-device model can't name images right now; nil when it can.
    public static var onDeviceUnavailable: Unavailable? {
        let settling = Date.now < launched + 60   // right after launch, an unclear state may still settle
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available where model.capabilities.contains(.vision): return nil
        case .unavailable(.appleIntelligenceNotEnabled): return .off
        case .unavailable(.modelNotReady): return .preparing
        case .unavailable(.deviceNotEligible): return .ineligible
        default: return settling ? .preparing : .ineligible
        }
    }

    /// The on-device model captions the image; the rules do the rest. Named again, an image starts
    /// from its first original name (the current one is the model's own work) and always gets a new caption.
    public static let onDevice: Namer = { url, again in
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw NamingError.unreadable   // an image's extension, but not an image
        }
        let old = again ? Files.mark(of: url).map { ($0 as NSString).deletingPathExtension } : nil
        let kept = keep(old ?? url.deletingPathExtension().lastPathComponent, capture: Files.isScreenCapture(url))
        let session = LanguageModelSession(model: .default, instructions: "You help name image files so a person can find them later.")
        do {
            // Greedy the first time: the same image gets the same answer, so a review doesn't change on a second look.
            // Named again, it varies: the same answer back would be no use.
            let answer = try await session.respond(generating: Answer.self, options: again ? GenerationOptions() : GenerationOptions(samplingMode: .greedy)) {
                if !kept.words.isEmpty { "The file is currently named: \(kept.words)" }
                Attachment(imageURL: url)
            }.content
            return name(kept, caption: answer.caption, nameIsEnough: !again && answer.nameIsEnough, again: again)
        } catch {
            switch error as? LanguageModelError {
            case .guardrailViolation: throw NamingError.declined
            case .rateLimited(let limit): throw NamingError.rateLimited(until: limit.resetDate)
            default: break
            }
            throw error
        }
    }
}

@Generable
private struct Answer {
    @Guide(description: "A short caption for the image, 3 to 8 words, like the title of a photo rather than a sentence. For a screenshot, name the app or website and what it is about. Only what you can see.")
    var caption: String
    @Guide(description: "True only if the file's current name already says what the image is and matches what you see, such as an artwork's title and artist. False if the name describes something that isn't in the image.")
    var nameIsEnough: Bool
}
