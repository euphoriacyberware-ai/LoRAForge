import SwiftUI
import TaggingCore

/// Auto-captions every eligible entry in the project with one profile, one entry at a time.
///
/// Each caption is written into the project as it arrives, so captions already received
/// survive Stop. Locked entries are never changed.
struct BulkCaptionView: View {
    @Binding var document: ProjectDocument
    let bundleURL: URL
    let onChanged: () -> Void

    @Environment(TagRepository.self) private var tagRepo
    @Environment(OllamaRepository.self) private var captionRepo
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CaptionerDefault.appDefaultKey) private var appDefaultProfileID = ""

    @State private var profiles: [SDOllamaProfile] = []
    @State private var subjectTags: [Tag] = []
    @State private var profileID: UUID?
    @State private var scope: BulkCaption.Scope = .uncaptioned
    @State private var confirmingAll = false
    @State private var run: Run?

    /// Progress of a run, and its results once finished.
    struct Run {
        var entryIDs: [UUID]
        var current = 0
        var currentName = ""
        var lastCaption: String?
        var captioned: [Int] = []
        var refused: [Int] = []
        var failed: [(position: Int, message: String)] = []
        var stopReason: String?
        var finished = false
        var startedAt = Date()
        var task: Task<Void, Never>?
    }

    private var profile: SDOllamaProfile? {
        profiles.first { $0.id == profileID }
    }

    private var subjectTagIDs: Set<UUID> { Set(subjectTags.map(\.id)) }

    private var plan: BulkCaption.Plan {
        BulkCaption.plan(
            entries: document.entries, scope: scope, subjectTagIDs: subjectTagIDs,
            needsTrigger: profile.map(AutoCaptioner.needsTrigger) ?? false
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if let run {
                    progressView(run)
                } else {
                    setupForm
                }
            }
            .navigationTitle("Bulk caption")
            .toolbar { toolbar }
        }
        .frame(minWidth: 620, idealWidth: 680, minHeight: 440, idealHeight: 500)
        .interactiveDismissDisabled(run.map { !$0.finished } ?? false)
        .onAppear(perform: load)
        .alert("Replace existing captions?", isPresented: $confirmingAll) {
            Button("Replace", role: .destructive) { start() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(plan.entryIDs.count) entr\(plan.entryIDs.count == 1 ? "y" : "ies") will be captioned, replacing their Manual, Auto and Tagged captions. Tagged entries switch to Auto mode and keep their tags. Locked entries are not changed.")
        }
    }

    // MARK: - Setup

    private var setupForm: some View {
        Form {
            Section {
                Picker("Captioner", selection: $profileID) {
                    Text("Choose a profile").tag(UUID?.none)
                    ForEach(profiles) { profile in
                        Text("\(profile.name) — \(profile.api.shortName)").tag(Optional(profile.id))
                    }
                }
                if profiles.isEmpty {
                    Text("No captioning profiles configured. Add one in Settings → Captioning.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Captions to write") {
                Picker("Captions to write", selection: $scope) {
                    Text("Only entries without a caption").tag(BulkCaption.Scope.uncaptioned)
                    Text("All entries, replacing existing captions").tag(BulkCaption.Scope.all)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Text(scope == .uncaptioned
                     ? "An entry has no caption when it is in Tagged mode with only a Subject tag, or in Manual or Auto mode with empty text."
                     : "Tagged entries switch to Auto mode and keep their tags, so switching back restores the tag caption.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Summary") {
                Text(summaryText)
                if profile != nil, plan.entryIDs.count > 0 {
                    Text("Entries are captioned one at a time. With reasoning on, expect around 20 seconds each.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var summaryText: String {
        guard profile != nil else { return "Choose a captioner." }
        let plan = plan
        var text = "Will caption \(plan.entryIDs.count) of \(plan.total) entries in this project."
        let parts: [String] = BulkCaption.SkipReason.allCases.compactMap { reason in
            let count = plan.skippedCount(reason)
            guard count > 0 else { return nil }
            switch reason {
            case .excluded: return "\(count) excluded from the dataset"
            case .locked: return "\(count) locked"
            case .noFinalImage: return "\(count) without a final image"
            case .noSubjectTag: return "\(count) without a Subject tag (this profile uses {trigger})"
            case .alreadyCaptioned: return "\(count) already captioned"
            }
        }
        if !parts.isEmpty { text += " Skipping " + parts.joined(separator: ", ") + "." }
        return text
    }

    // MARK: - Progress

    private func progressView(_ run: Run) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if run.finished {
                Text(run.stopReason == nil ? "Finished" : "Stopped")
                    .font(.headline)
                if let reason = run.stopReason {
                    Text(reason).foregroundStyle(.secondary)
                }
                resultLine("Captioned", run.captioned)
                resultLine("Declined by the model", run.refused)
                if !run.failed.isEmpty {
                    Text("Failed: \(run.failed.count)").font(.subheadline.weight(.semibold))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(run.failed.enumerated()), id: \.offset) { _, failure in
                                Text("\(String(format: "%03d", failure.position)): \(failure.message)")
                                    .font(.caption)
                                    .textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)
                }
            } else {
                ProgressView(value: Double(run.current), total: Double(max(run.entryIDs.count, 1)))
                Text("Captioning \(min(run.current + 1, run.entryIDs.count)) of \(run.entryIDs.count) · \(run.currentName)")
                TimelineView(.periodic(from: run.startedAt, by: 1)) { context in
                    Text("Elapsed \(Duration.seconds(context.date.timeIntervalSince(run.startedAt)).formatted(.time(pattern: .minuteSecond)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let last = run.lastCaption {
                    Text("Last caption").font(.caption).foregroundStyle(.secondary)
                    Text(last)
                        .font(.callout)
                        .textSelection(.enabled)
                        .lineLimit(6)
                }
            }
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func resultLine(_ label: String, _ positions: [Int]) -> some View {
        if !positions.isEmpty {
            Text("\(label): \(positions.count) (\(positions.map { String(format: "%03d", $0) }.joined(separator: ", ")))")
                .textSelection(.enabled)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let run {
            if run.finished {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            } else {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Stop") { run.task?.cancel() }
                }
            }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Caption") {
                    if scope == .all { confirmingAll = true } else { start() }
                }
                .disabled(profile == nil || plan.entryIDs.isEmpty)
            }
        }
    }

    // MARK: - Running

    private func load() {
        profiles = (try? captionRepo.allProfiles()) ?? []
        subjectTags = (try? tagRepo.tags(in: BuiltInCategory.subject.id)) ?? []
        profileID = document.captionerDefault.resolve(appDefault: appDefaultProfileID, profiles: profiles)?.id
    }

    private func start() {
        guard let profile else { return }
        var newRun = Run(entryIDs: plan.entryIDs)
        newRun.task = Task { await captionAll(profile: profile) }
        run = newRun
    }

    private func captionAll(profile: SDOllamaProfile) async {
        guard let ids = run?.entryIDs else { return }
        for (index, id) in ids.enumerated() {
            if Task.isCancelled { break }
            guard let entry = document.entries.first(where: { $0.id == id }) else { continue }
            run?.current = index
            run?.currentName = "\(String(format: "%03d", entry.position)) · \(entry.name)"
            do {
                let caption = try await AutoCaptioner.caption(
                    entry: entry, bundleURL: bundleURL, profile: profile,
                    trigger: AutoCaptioner.trigger(for: entry, subjectTags: subjectTags)
                )
                // Re-find the entry: never write into a locked one, and the index may have moved.
                if let i = document.entries.firstIndex(where: { $0.id == id }), !document.entries[i].isLocked {
                    AutoCaptioner.apply(caption, to: &document.entries[i])
                    onChanged()
                    run?.captioned.append(entry.position)
                    run?.lastCaption = caption
                }
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError {
                    break
                }
                if case CaptionError.refused = error {
                    run?.refused.append(entry.position)
                } else if BulkCaption.stopsRun(error) {
                    run?.failed.append((entry.position, error.localizedDescription))
                    run?.stopReason = "The captioning server failed, so the remaining entries were not sent."
                    break
                } else {
                    run?.failed.append((entry.position, error.localizedDescription))
                }
            }
        }
        if Task.isCancelled && run?.stopReason == nil {
            run?.stopReason = "Stopped before all entries were captioned. Captions already received were kept."
        }
        run?.current = ids.count
        run?.finished = true
    }
}
