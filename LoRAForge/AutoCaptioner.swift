import Foundation
import TaggingCore

/// The steps shared by the caption editor's wand and bulk captioning: send an entry's
/// final image to a profile, and write the answer into the entry as an Auto caption.
@MainActor
enum AutoCaptioner {

    /// Prefix of the refusal line the krea2 instructions ask for. A reply starting with it
    /// is not a caption and must not be written as one.
    nonisolated static let refusalPrefix = "SKIPPED:"

    /// The entry's trigger: the canonical string of its Subject tag.
    static func trigger(for entry: EntryDocument, subjectTags: [Tag]) -> String? {
        let assigned = Set(entry.assignments.map(\.tagID))
        return subjectTags.first { assigned.contains($0.id) }?.canonicalString
    }

    /// Whether the profile's instruction needs a trigger to be sent.
    static func needsTrigger(_ profile: SDOllamaProfile) -> Bool {
        profile.instruction.contains(CaptionInstruction.triggerPlaceholder)
    }

    nonisolated static func isRefusal(_ reply: String) -> Bool {
        reply.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(refusalPrefix)
    }

    /// Captions the entry's final image with the profile. Throws for a missing image or
    /// trigger, a server or network failure, an empty answer, or a refusal.
    static func caption(entry: EntryDocument, bundleURL: URL, profile: SDOllamaProfile,
                        trigger: String?) async throws -> String {
        guard let finalImage = entry.finalImage else { throw AutoCaptionError.noFinalImage }
        let imageURL = bundleURL.appending(path: "images/\(finalImage.filename)")
        guard let imageData = try? Data(contentsOf: imageURL) else { throw AutoCaptionError.unreadableImage }
        let instruction = try CaptionInstruction.resolve(profile.instruction, trigger: trigger)
        let settings = CaptionRequestSettings(
            api: profile.api, endpoint: profile.endpoint,
            model: profile.model, disablesReasoning: profile.disablesReasoning
        )
        let reply = try await CaptionClient.caption(settings: settings, instruction: instruction, imageData: imageData)
        if isRefusal(reply) { throw CaptionError.refused(reply) }
        return reply
    }

    /// Writes a caption into the entry as an Auto caption. Tag assignments are kept, so
    /// switching back to Tagged restores the tag caption.
    nonisolated static func apply(_ caption: String, to entry: inout EntryDocument) {
        entry.captionMode = .ollama
        entry.manualCaptionText = caption
        entry.captionPreviewText = caption
        entry.driftDetected = false
    }
}

nonisolated enum AutoCaptionError: Error, LocalizedError, Equatable {
    case noFinalImage
    case unreadableImage

    var errorDescription: String? {
        switch self {
        case .noFinalImage: "This entry has no final image."
        case .unreadableImage: "Could not load the final image."
        }
    }
}
