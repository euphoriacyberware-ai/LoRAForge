import Foundation
import TaggingCore

struct ProjectDocument: Codable {
    let id: UUID
    var name: String
    let createdAt: Date
    var categoryOrder: [UUID]
    var categoryEnabled: [UUID: Bool]
    var lastExportBaseName: String?
    var entries: [EntryDocument]
    var referenceImages: [ReferenceImageDocument]
    var defaultGenerationConfigJSON: String
    /// Named prompt snippets referenced from entry prompts as `<Name>`.
    var macros: [ProjectMacro]
    /// Which captioning profile the Auto-caption wand and bulk captioning start with.
    var captionerDefault: CaptionerDefault = .inherit
    /// Whether the last export wrote caption sidecars; the export dialog starts with it.
    var exportCaptions = true

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, categoryOrder, categoryEnabled, lastExportBaseName
        case entries, referenceImages, defaultGenerationConfigJSON, macros, captionerDefault
        case exportCaptions
    }

    init(name: String, categories: [TagCategory]) {
        self.id = UUID()
        self.name = name
        self.createdAt = Date()
        self.categoryOrder = categories.sorted { $0.position < $1.position }.map(\.id)
        self.categoryEnabled = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.isEnabled) })
        self.entries = []
        self.referenceImages = []
        self.defaultGenerationConfigJSON = UserDefaults.standard.string(forKey: "defaultGenerationConfig") ?? ""
        self.macros = []
    }

    init(
        id: UUID,
        name: String,
        createdAt: Date,
        categoryOrder: [UUID],
        categoryEnabled: [UUID: Bool],
        entries: [EntryDocument],
        referenceImages: [ReferenceImageDocument],
        defaultGenerationConfigJSON: String,
        lastExportBaseName: String? = nil,
        macros: [ProjectMacro] = []
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.categoryOrder = categoryOrder
        self.categoryEnabled = categoryEnabled
        self.entries = entries
        self.referenceImages = referenceImages
        self.defaultGenerationConfigJSON = defaultGenerationConfigJSON
        self.lastExportBaseName = lastExportBaseName
        self.macros = macros
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        categoryOrder = try c.decode([UUID].self, forKey: .categoryOrder)
        categoryEnabled = try c.decode([UUID: Bool].self, forKey: .categoryEnabled)
        lastExportBaseName = try c.decodeIfPresent(String.self, forKey: .lastExportBaseName)
        entries = try c.decode([EntryDocument].self, forKey: .entries)
        referenceImages = try c.decode([ReferenceImageDocument].self, forKey: .referenceImages)
        defaultGenerationConfigJSON = try c.decode(String.self, forKey: .defaultGenerationConfigJSON)
        // Projects created before macros existed have no key
        macros = try c.decodeIfPresent([ProjectMacro].self, forKey: .macros) ?? []
        // Projects created before captioner defaults existed use the app default
        captionerDefault = try c.decodeIfPresent(CaptionerDefault.self, forKey: .captionerDefault) ?? .inherit
        exportCaptions = try c.decodeIfPresent(Bool.self, forKey: .exportCaptions) ?? true
    }

    var totalImageCount: Int {
        entries.reduce(0) { $0 + $1.activeImageCount }
    }

    var discardedImageCount: Int {
        entries.reduce(0) { $0 + $1.images.filter { $0.rank == .discarded }.count }
    }
}

enum CaptionMode: String, Codable, Sendable {
    case tagged
    case manual
    case ollama
}

struct EntryDocument: Codable, Identifiable {
    let id: UUID
    var name: String
    var position: Int
    var images: [ImageDocument]
    var assignments: [AssignmentDocument]
    var captionMode: CaptionMode
    var manualCaptionText: String
    var lockedCaptionText: String?
    var captionPreviewText: String
    var driftDetected: Bool
    var generationPrompt: String
    var generationNegativePrompt: String
    var generationSeed: Int64?
    var useCustomSeed: Bool
    var generationConfigJSON: String
    var referenceImageIDs: [UUID]
    /// Kept in the project but left out of the dataset: finals-only export, the audit,
    /// Highlight missing and bulk captioning skip it (design §2.5).
    var isExcluded: Bool

    /// App-level limit on reference images per entry (design §5.1).
    static let maxReferenceImages = 6

    var isLocked: Bool { lockedCaptionText != nil }

    // Legacy key kept for decoding existing projects
    private enum CodingKeys: String, CodingKey {
        case id, name, position, images, assignments, captionMode
        case manualCaptionText, lockedCaptionText, captionPreviewText, driftDetected
        case generationPrompt, generationNegativePrompt
        case generationSeed, useCustomSeed
        case generationConfigJSON, useCustomConfig
        case referenceImageIDs
        case isExcluded
    }

    init(name: String, position: Int, defaultConfigJSON: String = "") {
        self.id = UUID()
        self.name = name
        self.position = position
        self.images = []
        self.assignments = []
        self.captionMode = .tagged
        self.manualCaptionText = ""
        self.lockedCaptionText = nil
        self.captionPreviewText = ""
        self.driftDetected = false
        self.generationPrompt = ""
        self.generationNegativePrompt = ""
        self.generationSeed = nil
        self.useCustomSeed = false
        self.generationConfigJSON = defaultConfigJSON
        self.referenceImageIDs = []
        self.isExcluded = false
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        position = try c.decode(Int.self, forKey: .position)
        images = try c.decode([ImageDocument].self, forKey: .images)
        assignments = try c.decode([AssignmentDocument].self, forKey: .assignments)
        captionMode = try c.decode(CaptionMode.self, forKey: .captionMode)
        manualCaptionText = try c.decode(String.self, forKey: .manualCaptionText)
        lockedCaptionText = try c.decodeIfPresent(String.self, forKey: .lockedCaptionText)
        captionPreviewText = try c.decodeIfPresent(String.self, forKey: .captionPreviewText) ?? ""
        driftDetected = try c.decodeIfPresent(Bool.self, forKey: .driftDetected) ?? false
        generationPrompt = try c.decode(String.self, forKey: .generationPrompt)
        generationNegativePrompt = try c.decode(String.self, forKey: .generationNegativePrompt)
        generationSeed = try c.decodeIfPresent(Int64.self, forKey: .generationSeed)
        useCustomSeed = try c.decode(Bool.self, forKey: .useCustomSeed)
        generationConfigJSON = try c.decode(String.self, forKey: .generationConfigJSON)
        // useCustomConfig is decoded and discarded for backwards compatibility
        _ = try? c.decode(Bool.self, forKey: .useCustomConfig)
        referenceImageIDs = try c.decode([UUID].self, forKey: .referenceImageIDs)
        isExcluded = try c.decodeIfPresent(Bool.self, forKey: .isExcluded) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(position, forKey: .position)
        try c.encode(images, forKey: .images)
        try c.encode(assignments, forKey: .assignments)
        try c.encode(captionMode, forKey: .captionMode)
        try c.encode(manualCaptionText, forKey: .manualCaptionText)
        try c.encodeIfPresent(lockedCaptionText, forKey: .lockedCaptionText)
        try c.encode(captionPreviewText, forKey: .captionPreviewText)
        try c.encode(driftDetected, forKey: .driftDetected)
        try c.encode(generationPrompt, forKey: .generationPrompt)
        try c.encode(generationNegativePrompt, forKey: .generationNegativePrompt)
        try c.encodeIfPresent(generationSeed, forKey: .generationSeed)
        try c.encode(useCustomSeed, forKey: .useCustomSeed)
        try c.encode(generationConfigJSON, forKey: .generationConfigJSON)
        try c.encode(referenceImageIDs, forKey: .referenceImageIDs)
        try c.encode(isExcluded, forKey: .isExcluded)
    }

    var finalImage: ImageDocument? {
        images.first { $0.rank == .final }
    }

    var activeImageCount: Int {
        images.filter { $0.rank != .discarded }.count
    }
}

struct ImageDocument: Codable, Identifiable {
    let id: UUID
    let filename: String
    var rank: ImageRank
    let addedAt: Date
    var provenance: ImageProvenance?

    init(filename: String, rank: ImageRank = .candidate, provenance: ImageProvenance? = nil) {
        self.id = UUID()
        self.filename = filename
        self.rank = rank
        self.addedAt = Date()
        self.provenance = provenance
    }

    init(id: UUID, filename: String, rank: ImageRank, addedAt: Date, provenance: ImageProvenance?) {
        self.id = id
        self.filename = filename
        self.rank = rank
        self.addedAt = addedAt
        self.provenance = provenance
    }
}

struct ImageProvenance: Codable {
    let prompt: String
    let negativePrompt: String
    let seed: Int64
    var configJSON: String?
    var referenceImageIDs: [UUID]?
    /// Prompt as written in the entry, before macro expansion. Nil when it
    /// matched `prompt` or the image predates macros.
    var sourcePrompt: String? = nil
    var sourceNegativePrompt: String? = nil

    /// The entry-side prompt to restore on recall or clone.
    var editablePrompt: String { sourcePrompt ?? prompt }
    var editableNegativePrompt: String { sourceNegativePrompt ?? negativePrompt }
}

struct ProjectMacro: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var text: String

    init(id: UUID = UUID(), name: String, text: String = "") {
        self.id = id
        self.name = name
        self.text = text
    }
}

struct ReferenceImageDocument: Codable, Identifiable {
    let id: UUID
    let filename: String
    let contentHash: String
    let addedAt: Date

    init(filename: String, contentHash: String) {
        self.id = UUID()
        self.filename = filename
        self.contentHash = contentHash
        self.addedAt = Date()
    }

    init(id: UUID, filename: String, contentHash: String, addedAt: Date) {
        self.id = id
        self.filename = filename
        self.contentHash = contentHash
        self.addedAt = addedAt
    }
}

enum ImageRank: String, Codable, CaseIterable, Sendable {
    case `final`
    case shortlist
    case candidate
    case discarded

    var label: String {
        switch self {
        case .final: return "Final"
        case .shortlist: return "Shortlist"
        case .candidate: return "Candidate"
        case .discarded: return "Discarded"
        }
    }

    var badgeIcon: String? {
        switch self {
        case .final: return "star.fill"
        case .shortlist: return "star"
        case .candidate: return nil
        case .discarded: return "trash"
        }
    }

    var visibleByDefault: Bool {
        self != .discarded
    }
}

struct AssignmentDocument: Codable {
    let tagID: UUID
    let selectionOrder: Int
}

struct SchemaSnapshot: Codable {
    var categories: [CategorySnapshot]
    var tags: [TagSnapshot]

    struct CategorySnapshot: Codable, Identifiable {
        let id: UUID
        let name: String
        let selectMode: String
        let prefix: String?
        let highThreshold: Int
        let lowThreshold: Int
    }

    struct TagSnapshot: Codable, Identifiable {
        let id: UUID
        let canonicalString: String
        let categoryID: UUID
    }

    init(categories: [TagCategory], tags: [Tag]) {
        self.categories = categories.map {
            CategorySnapshot(
                id: $0.id, name: $0.name, selectMode: $0.selectMode.rawValue,
                prefix: $0.prefix, highThreshold: $0.highThreshold, lowThreshold: $0.lowThreshold
            )
        }
        self.tags = tags.map {
            TagSnapshot(id: $0.id, canonicalString: $0.canonicalString, categoryID: $0.categoryID)
        }
    }
}
