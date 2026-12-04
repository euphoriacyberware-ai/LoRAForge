import Testing
import Foundation
@testable import LoRAForge
import TaggingCore

@MainActor
struct BulkCaptionTests {

    private let subject = UUID(), outfit = UUID()

    private func entry(position: Int, mode: CaptionMode = .tagged, text: String = "",
                       tags: [UUID] = [], final: Bool = true, locked: Bool = false) -> EntryDocument {
        var e = EntryDocument(name: "E\(position)", position: position)
        e.captionMode = mode
        e.manualCaptionText = text
        e.assignments = tags.enumerated().map { AssignmentDocument(tagID: $1, selectionOrder: $0) }
        e.images = [ImageDocument(filename: "\(position).png", rank: final ? .final : .candidate)]
        if locked { e.lockedCaptionText = "locked" }
        return e
    }

    // MARK: - Captioner default

    @Test func defaultResolution() {
        let a = UUID(), b = UUID()
        let available: Set<UUID> = [a, b]
        #expect(CaptionerDefault.inherit.resolvedProfileID(appDefault: a.uuidString, available: available) == a)
        #expect(CaptionerDefault.inherit.resolvedProfileID(appDefault: "", available: available) == nil)
        #expect(CaptionerDefault.ask.resolvedProfileID(appDefault: a.uuidString, available: available) == nil)
        #expect(CaptionerDefault.profile(b).resolvedProfileID(appDefault: a.uuidString, available: available) == b)
    }

    @Test func deletedProfileResolvesToAsk() {
        let gone = UUID()
        #expect(CaptionerDefault.profile(gone).resolvedProfileID(appDefault: "", available: []) == nil)
        #expect(CaptionerDefault.inherit.resolvedProfileID(appDefault: gone.uuidString, available: []) == nil)
    }

    @Test func projectWithoutTheKeyInheritsAndRoundTrips() throws {
        var project = ProjectDocument(name: "P", categories: [])
        project.captionerDefault = .profile(UUID())
        let data = try JSONEncoder().encode(project)
        #expect(try JSONDecoder().decode(ProjectDocument.self, from: data).captionerDefault == project.captionerDefault)

        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "captionerDefault")
        let old = try JSONSerialization.data(withJSONObject: json)
        #expect(try JSONDecoder().decode(ProjectDocument.self, from: old).captionerDefault == .inherit)
    }

    @Test func exportCaptionsChoiceRoundTripsAndDefaultsOn() throws {
        var project = ProjectDocument(name: "P", categories: [])
        #expect(project.exportCaptions)
        project.exportCaptions = false
        let data = try JSONEncoder().encode(project)
        #expect(try JSONDecoder().decode(ProjectDocument.self, from: data).exportCaptions == false)

        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "exportCaptions")
        let old = try JSONSerialization.data(withJSONObject: json)
        #expect(try JSONDecoder().decode(ProjectDocument.self, from: old).exportCaptions)
    }

    @Test func excludedFlagRoundTripsAndDefaultsOff() throws {
        var entry = EntryDocument(name: "E", position: 1)
        #expect(!entry.isExcluded)
        entry.isExcluded = true
        let data = try JSONEncoder().encode(entry)
        #expect(try JSONDecoder().decode(EntryDocument.self, from: data).isExcluded)

        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "isExcluded")
        let old = try JSONSerialization.data(withJSONObject: json)
        #expect(try !JSONDecoder().decode(EntryDocument.self, from: old).isExcluded)
    }

    // MARK: - Plan

    @Test func planSkipsExcludedFirst() {
        var excluded = entry(position: 1, tags: [subject])
        excluded.isExcluded = true
        var excludedAndLocked = entry(position: 2, tags: [subject], locked: true)
        excludedAndLocked.isExcluded = true
        let included = entry(position: 3, tags: [subject])
        let plan = BulkCaption.plan(entries: [excluded, excludedAndLocked, included], scope: .all,
                                    subjectTagIDs: [subject], needsTrigger: true)
        #expect(plan.entryIDs == [included.id])
        #expect(plan.skippedCount(.excluded) == 2)
        #expect(plan.skippedCount(.locked) == 0)
    }

    @Test func uncaptionedScopeDefinition() {
        let subjects: Set<UUID> = [subject]
        #expect(BulkCaption.isUncaptioned(entry(position: 1, tags: [subject]), subjectTagIDs: subjects))
        #expect(BulkCaption.isUncaptioned(entry(position: 1, tags: []), subjectTagIDs: subjects))
        #expect(!BulkCaption.isUncaptioned(entry(position: 1, tags: [subject, outfit]), subjectTagIDs: subjects))
        #expect(BulkCaption.isUncaptioned(entry(position: 1, mode: .manual, text: "  "), subjectTagIDs: subjects))
        #expect(!BulkCaption.isUncaptioned(entry(position: 1, mode: .ollama, text: "x"), subjectTagIDs: subjects))
    }

    @Test func planSkipsWithReasonsAndOrdersByPosition() {
        let entries = [
            entry(position: 6, tags: [subject]),                          // captioned (uncaptioned)
            entry(position: 1, tags: [subject], locked: true),            // locked
            entry(position: 2, tags: [subject], final: false),            // no final
            entry(position: 3, tags: []),                                 // no subject tag
            entry(position: 4, mode: .manual, text: "done", tags: [subject]), // already captioned
            entry(position: 5, mode: .ollama, text: "", tags: [subject]), // captioned
        ]
        let plan = BulkCaption.plan(entries: entries, scope: .uncaptioned, subjectTagIDs: [subject], needsTrigger: true)
        #expect(plan.entryIDs == [entries[5].id, entries[0].id])
        #expect(plan.total == 6)
        #expect(plan.skippedCount(.locked) == 1)
        #expect(plan.skippedCount(.noFinalImage) == 1)
        #expect(plan.skippedCount(.noSubjectTag) == 1)
        #expect(plan.skippedCount(.alreadyCaptioned) == 1)

        let all = BulkCaption.plan(entries: entries, scope: .all, subjectTagIDs: [subject], needsTrigger: true)
        #expect(all.entryIDs == [entries[4].id, entries[5].id, entries[0].id])
        #expect(all.skippedCount(.alreadyCaptioned) == 0)
    }

    @Test func noSubjectTagIsFineWithoutTrigger() {
        let entries = [entry(position: 1, tags: [])]
        let plan = BulkCaption.plan(entries: entries, scope: .all, subjectTagIDs: [subject], needsTrigger: false)
        #expect(plan.entryIDs == [entries[0].id])
    }

    @Test func allScopeIncludesTaggedEntriesWithTags() {
        let e = entry(position: 1, tags: [subject, outfit])
        let plan = BulkCaption.plan(entries: [e], scope: .all, subjectTagIDs: [subject], needsTrigger: true)
        #expect(plan.entryIDs == [e.id])
    }

    // MARK: - Applying and failures

    @Test func applySwitchesToAutoAndKeepsTags() {
        var e = entry(position: 1, tags: [subject, outfit])
        e.driftDetected = true
        AutoCaptioner.apply("KayleeQX, a woman.", to: &e)
        #expect(e.captionMode == .ollama)
        #expect(e.manualCaptionText == "KayleeQX, a woman.")
        #expect(e.captionPreviewText == "KayleeQX, a woman.")
        #expect(!e.driftDetected)
        #expect(e.assignments.map(\.tagID) == [subject, outfit])
    }

    @Test func refusalDetection() {
        #expect(AutoCaptioner.isRefusal("SKIPPED: subject may be a minor"))
        #expect(AutoCaptioner.isRefusal("  SKIPPED: reason\n"))
        #expect(!AutoCaptioner.isRefusal("KayleeQX, a woman. SKIPPED: nothing"))
    }

    @Test func serverFailuresStopTheRun() {
        #expect(BulkCaption.stopsRun(URLError(.cannotConnectToHost)))
        #expect(BulkCaption.stopsRun(CaptionError.serverError(.openAICompatible, 500, "")))
        #expect(BulkCaption.stopsRun(CaptionError.invalidResponse(.ollama)))
        #expect(!BulkCaption.stopsRun(CaptionError.emptyCaption))
        #expect(!BulkCaption.stopsRun(CaptionError.ranOutWhileReasoning))
        #expect(!BulkCaption.stopsRun(CaptionError.refused("SKIPPED: x")))
        #expect(!BulkCaption.stopsRun(AutoCaptionError.unreadableImage))
    }
}
