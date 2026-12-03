import Foundation

/// A project's choice of captioning profile for the Auto-caption wand and bulk captioning.
/// Two levels, like category order and generation settings: the project may inherit the
/// app default (`CaptionerDefault.appDefaultKey`), ask every time, or name a profile.
nonisolated enum CaptionerDefault: Codable, Hashable, Sendable {
    case inherit
    case ask
    case profile(UUID)

    /// UserDefaults key for the app default: a profile UUID string, or empty for "ask".
    static let appDefaultKey = "defaultCaptionProfileID"

    /// The profile to use without asking, or nil to ask. A profile that no longer exists
    /// resolves to nil rather than an error.
    func resolvedProfileID(appDefault: String, available: Set<UUID>) -> UUID? {
        let id: UUID?
        switch self {
        case .inherit: id = UUID(uuidString: appDefault)
        case .ask: id = nil
        case .profile(let profileID): id = profileID
        }
        guard let id, available.contains(id) else { return nil }
        return id
    }

    /// The profile `resolvedProfileID` picks, from the given list.
    @MainActor func resolve(appDefault: String, profiles: [SDOllamaProfile]) -> SDOllamaProfile? {
        guard let id = resolvedProfileID(appDefault: appDefault, available: Set(profiles.map(\.id))) else {
            return nil
        }
        return profiles.first { $0.id == id }
    }

    /// The app default from UserDefaults.
    @MainActor static var appDefault: String {
        UserDefaults.standard.string(forKey: appDefaultKey) ?? ""
    }
}
