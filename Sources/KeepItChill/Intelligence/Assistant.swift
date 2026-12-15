import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Whether Apple Intelligence's on-device model can be used right now.
enum AIStatus: Equatable {
    case available, notEnabled, notReady, unsupported

    var message: String {
        switch self {
        case .available: "On-device. Nothing you ask leaves your Mac."
        case .notEnabled: "Turn on Apple Intelligence in System Settings to use this."
        case .notReady: "Apple Intelligence is still getting ready. Try again in a little while."
        case .unsupported: "Needs macOS 26 or later on an Apple silicon Mac with Apple Intelligence."
        }
    }
}

enum AssistantError: LocalizedError {
    case unavailable
    var errorDescription: String? { "Apple Intelligence isn't available right now." }
}

/// A thin layer over Apple's on-device foundation model. Only the on-device model is used, so questions and the
/// numbers they're answered from never leave the Mac. The model is small: it gets the facts handed to it, and is
/// told to stick to them, rather than being trusted to look things up or to know what every process is.
enum Assistant {
    static var status: AIStatus {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .available
            case .unavailable(.appleIntelligenceNotEnabled): return .notEnabled
            case .unavailable(.modelNotReady): return .notReady
            default: return .unsupported
            }
        }
        #endif
        return .unsupported
    }

    /// Streams a reply, calling `update` with the text so far. Returns the full reply.
    @MainActor
    static func stream(instructions: String, prompt: String, update: @escaping @MainActor (String) -> Void) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard status == .available else { throw AssistantError.unavailable }
            let session = LanguageModelSession(instructions: instructions)
            var latest = ""
            for try await snapshot in session.streamResponse(to: prompt, options: GenerationOptions(temperature: 0.3)) {
                latest = snapshot.content
                update(latest)
            }
            return latest
        }
        #endif
        throw AssistantError.unavailable
    }

    /// A short, readable reason for a failure.
    static func describe(_ error: Error) -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), let error = error as? LanguageModelSession.GenerationError {
            switch error {
            case .exceededContextWindowSize: return "That was too much for the on-device model. Try a shorter question, or clear the conversation."
            case .guardrailViolation: return "Apple Intelligence declined to answer that."
            case .unsupportedLanguageOrLocale: return "Apple Intelligence doesn't support this language yet."
            default: break
            }
        }
        #endif
        return "Apple Intelligence couldn't answer: \(error.localizedDescription)"
    }
}

enum Prompts {
    static let ask = """
    You answer questions about this Mac inside Keep It Chill, a Mac menu bar app. \
    You get facts measured on this Mac just now, then the question.
    - Answer from the facts only, using the real app names and numbers. Never guess what an unfamiliar process is.
    - Start with the direct answer. If the health score is 85 or more and nothing in the facts points to a problem, \
    say the Mac looks fine.
    - Then give up to 3 short sentences or list items with the details that matter most.
    - If the facts don't cover the question, say so in one short sentence.
    - Plain English, no jargon, no headings. Don't suggest where to click: the app shows buttons for that.
    - You can't take actions, so never say you did something.
    """

    static let explain = """
    You explain one app or process on a Mac, using only the facts given. In 2 or 3 short sentences:
    1. What it is, but only if the facts make that clear (from its name, path, bundle ID, command line or the app that started it). \
    If they don't, say it isn't clear what it is. Don't guess.
    2. What it's doing right now.
    3. Whether its resource use looks normal, or is worth doing something about, judged by the "For scale" line.
    Plain English. No preamble, no headings. Don't repeat its file path.
    """

    static let summary = """
    Summarise how this Mac's recent stretch went in at most 2 short sentences, using only the facts given. \
    Name the busiest app and any rough patches with their times. Plain English, no preamble.
    """
}
