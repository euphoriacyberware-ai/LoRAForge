import Foundation
import TaggingCore
import DTConfigEditorKit
import DTConfigBridge
import DrawThingsClient

// Project-wide edits from the Dataset Builder's Bulk actions menu. Kept apart from the views
// so the rules are unit-tested: each edit can report what it would change (for the warning
// shown before applying) and apply itself to the project's entries.

// MARK: - Demotion

nonisolated enum BulkDemotion: CaseIterable, Sendable {
    case finalToShortlist
    case shortlistToCandidate
    case candidateToDiscarded

    var from: ImageRank {
        switch self {
        case .finalToShortlist: .final
        case .shortlistToCandidate: .shortlist
        case .candidateToDiscarded: .candidate
        }
    }

    var to: ImageRank {
        switch self {
        case .finalToShortlist: .shortlist
        case .shortlistToCandidate: .candidate
        case .candidateToDiscarded: .discarded
        }
    }

    /// Images in the `from` rank across all entries.
    func count(in entries: [EntryDocument]) -> Int {
        entries.reduce(0) { $0 + $1.images.filter { $0.rank == from }.count }
    }

    /// Entries holding at least one image in the `from` rank.
    func entryCount(in entries: [EntryDocument]) -> Int {
        entries.filter { $0.images.contains { $0.rank == from } }.count
    }

    func apply(to entries: inout [EntryDocument]) {
        for e in entries.indices {
            for i in entries[e].images.indices where entries[e].images[i].rank == from {
                entries[e].images[i].rank = to
            }
        }
    }
}

// MARK: - Tags

nonisolated struct BulkTagEdit: Sendable {
    enum Instruction: Equatable, Sendable {
        /// Add these tags (single-select categories: replace with the first).
        case apply([UUID])
        /// Remove every tag in the category.
        case removeAll
    }

    struct Summary: Equatable, Sendable {
        /// Unlocked entries whose tags will change.
        var changed: Int
        /// Of those, Tagged-mode entries: their captions are re-rendered.
        var captionsRewritten: Int
        /// Locked entries that would otherwise have changed, left as they are.
        var lockedSkipped: Int
    }

    /// Instructions per category ID.
    var instructions: [UUID: Instruction]
    /// The categories the instructions refer to, for their select mode.
    var categories: [TagCategory]
    /// Tag ID → category ID, for finding an entry's assignments in a category.
    var tagCategory: [UUID: UUID]

    var isEmpty: Bool { instructions.isEmpty }

    /// The entry's assignments after the edit.
    func edited(_ assignments: [AssignmentDocument]) -> [AssignmentDocument] {
        var result = assignments
        for category in categories {
            guard let instruction = instructions[category.id] else { continue }
            let inCategory = { (a: AssignmentDocument) in tagCategory[a.tagID] == category.id }
            switch instruction {
            case .removeAll:
                result.removeAll(where: inCategory)
            case .apply(let tagIDs):
                guard !tagIDs.isEmpty else { continue }
                if category.selectMode == .single {
                    let tagID = tagIDs[0]
                    let current = result.filter(inCategory)
                    guard current.map(\.tagID) != [tagID] else { continue }
                    result.removeAll(where: inCategory)
                    result.append(AssignmentDocument(tagID: tagID, selectionOrder: 0))
                } else {
                    let existing = Set(result.filter(inCategory).map(\.tagID))
                    var order = (result.filter(inCategory).map(\.selectionOrder).max() ?? -1) + 1
                    for tagID in tagIDs where !existing.contains(tagID) {
                        result.append(AssignmentDocument(tagID: tagID, selectionOrder: order))
                        order += 1
                    }
                }
            }
        }
        return result
    }

    private func wouldChange(_ entry: EntryDocument) -> Bool {
        let before = entry.assignments
        let after = edited(before)
        return before.map(\.tagID) != after.map(\.tagID)
            || before.map(\.selectionOrder) != after.map(\.selectionOrder)
    }

    func summary(of entries: [EntryDocument]) -> Summary {
        var summary = Summary(changed: 0, captionsRewritten: 0, lockedSkipped: 0)
        for entry in entries where wouldChange(entry) {
            if entry.isLocked {
                summary.lockedSkipped += 1
            } else {
                summary.changed += 1
                if entry.captionMode == .tagged { summary.captionsRewritten += 1 }
            }
        }
        return summary
    }

    /// Edits unlocked entries; locked entries are left exactly as they are. Returns the IDs of
    /// the entries that changed.
    @discardableResult
    func apply(to entries: inout [EntryDocument]) -> Set<UUID> {
        var changed = Set<UUID>()
        for i in entries.indices where !entries[i].isLocked && wouldChange(entries[i]) {
            entries[i].assignments = edited(entries[i].assignments)
            changed.insert(entries[i].id)
        }
        return changed
    }
}

// MARK: - Generation settings

@MainActor
struct BulkGenerationEdit {
    /// Configuration keys and the values to write; every other key is left alone.
    var values: [(key: String, value: JSONValue)]

    var isEmpty: Bool { values.isEmpty }

    init(values: [(key: String, value: JSONValue)]) {
        self.values = values
    }

    /// The settings the bulk form offers, in form order, with their display names.
    static let settings: [(key: String, name: String)] = [
        ("model", "Model"), ("sampler", "Sampler"), ("steps", "Steps"), ("guidanceScale", "CFG"),
        ("width", "Width"), ("height", "Height"),
        ("resolutionDependentShift", "Resolution dependent shift"), ("shift", "Shift"),
        ("loras", "LoRAs"), ("refinerModel", "Refiner model"), ("refinerStart", "Refiner start"),
        ("colorCalibration", "Color calibration"),
    ]

    /// The chosen keys with their values taken from `config`, written the way the form writes them.
    init(keys: Set<String>, from config: DrawThingsConfiguration) {
        values = Self.settings.compactMap { setting in
            guard keys.contains(setting.key) else { return nil }
            let value: JSONValue
            switch setting.key {
            case "model": value = .string(config.model)
            case "sampler": value = GenerationSettingsWriter.sampler(config.sampler)
            case "steps": value = GenerationSettingsWriter.int(Int(config.steps))
            case "guidanceScale": value = GenerationSettingsWriter.float(config.guidanceScale)
            case "width": value = GenerationSettingsWriter.int(Int(config.width))
            case "height": value = GenerationSettingsWriter.int(Int(config.height))
            case "resolutionDependentShift": value = .bool(config.resolutionDependentShift)
            case "shift": value = GenerationSettingsWriter.float(config.shift)
            case "loras": value = GenerationSettingsWriter.loras(config.loras)
            case "refinerModel": value = GenerationSettingsWriter.refinerModel(config.refinerModel)
            case "refinerStart": value = GenerationSettingsWriter.float(config.refinerStart)
            case "colorCalibration": value = GenerationSettingsWriter.colorCalibration(config.colorCalibration == .lab)
            default: return nil
            }
            return (setting.key, value)
        }
    }

    /// Display names of the settings being applied, in form order.
    var settingNames: [String] {
        let keys = Set(values.map(\.key))
        return Self.settings.filter { keys.contains($0.key) }.map(\.name)
    }

    /// The entry's configuration JSON after the edit. An empty configuration starts from the
    /// same defaults the entry editor uses.
    func edited(_ json: String) -> String {
        let model: ConfigEditorModel
        if json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model = ConfigEditorModel(DrawThingsConfiguration(), style: .nonDefaultOnly)
        } else {
            model = ConfigEditorModel(text: json)
        }
        for (key, value) in values {
            model.set(key, to: value)
        }
        return model.text
    }

    /// Entries whose configuration would change.
    func changedCount(in entries: [EntryDocument]) -> Int {
        entries.filter { edited($0.generationConfigJSON) != $0.generationConfigJSON }.count
    }

    /// Applies to every entry, locked or not: locking freezes the caption, not the settings.
    func apply(to entries: inout [EntryDocument]) {
        for i in entries.indices {
            entries[i].generationConfigJSON = edited(entries[i].generationConfigJSON)
        }
    }
}

// MARK: - Captioning

nonisolated enum BulkCaption {
    enum Scope: Hashable, Sendable {
        /// Entries without a caption: Tagged entries whose only tags are Subject tags, and
        /// Manual or Auto entries with empty text.
        case uncaptioned
        /// Every eligible entry, replacing its caption.
        case all
    }

    enum SkipReason: CaseIterable, Hashable, Sendable {
        case excluded
        case locked
        case noFinalImage
        case noSubjectTag
        case alreadyCaptioned
    }

    struct Plan: Equatable, Sendable {
        /// Entry IDs to caption, in position order.
        var entryIDs: [UUID]
        var skipped: [SkipReason: Int]
        /// Entries considered: the whole project.
        var total: Int

        func skippedCount(_ reason: SkipReason) -> Int { skipped[reason] ?? 0 }
    }

    /// Whether a failure means the server itself is unusable, so the rest of the run would
    /// fail the same way. Problems with one entry's caption let the run continue.
    static func stopsRun(_ error: Error) -> Bool {
        if error is URLError { return true }
        switch error as? CaptionError {
        case .invalidEndpoint, .invalidResponse, .serverError: return true
        default: return false
        }
    }

    /// Whether the entry counts as uncaptioned (see `Scope.uncaptioned`).
    static func isUncaptioned(_ entry: EntryDocument, subjectTagIDs: Set<UUID>) -> Bool {
        switch entry.captionMode {
        case .tagged:
            entry.assignments.allSatisfy { subjectTagIDs.contains($0.tagID) }
        case .manual, .ollama:
            entry.manualCaptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Which entries a run would caption, and why the others are skipped. Each skipped
    /// entry is counted once, under the first reason that applies, in `SkipReason` order.
    static func plan(entries: [EntryDocument], scope: Scope, subjectTagIDs: Set<UUID>,
                     needsTrigger: Bool) -> Plan {
        var plan = Plan(entryIDs: [], skipped: [:], total: entries.count)
        for entry in entries.sorted(by: { $0.position < $1.position }) {
            let reason: SkipReason?
            if entry.isExcluded {
                reason = .excluded
            } else if entry.isLocked {
                reason = .locked
            } else if entry.finalImage == nil {
                reason = .noFinalImage
            } else if needsTrigger && !entry.assignments.contains(where: { subjectTagIDs.contains($0.tagID) }) {
                reason = .noSubjectTag
            } else if scope == .uncaptioned && !isUncaptioned(entry, subjectTagIDs: subjectTagIDs) {
                reason = .alreadyCaptioned
            } else {
                reason = nil
            }
            if let reason {
                plan.skipped[reason, default: 0] += 1
            } else {
                plan.entryIDs.append(entry.id)
            }
        }
        return plan
    }
}
