import SwiftUI
import TaggingCore
import DTConfigEditorKit
import DTConfigBridge
import DrawThingsClient

struct ProjectSettingsView: View {
    @Binding var document: ProjectDocument
    let onChanged: () -> Void

    @Environment(TagRepository.self) private var repo
    @Environment(GenerationPresetRepository.self) private var presetRepo
    @Environment(OllamaRepository.self) private var captionRepo
    @AppStorage(CaptionerDefault.appDefaultKey) private var appDefaultProfileID = ""
    @State private var captionProfiles: [SDOllamaProfile] = []

    @State private var categories: [TagCategory] = []
    @State private var presets: [SDGenerationPreset] = []
    @State private var configModel: ConfigEditorModel?
    @State private var showingApplyAllAlert = false
    @State private var showingApplyOrderAlert = false
    @State private var selectedTab: SettingsTab = .categories

    private enum SettingsTab: Hashable {
        case categories, configuration, configurationJSON, captioning
    }

    var body: some View {
        VStack(spacing: 0) {
            // Inline: the toolbar's principal position already holds the
            // project tabs.
            Picker("", selection: $selectedTab) {
                Text("Categories").tag(SettingsTab.categories)
                Text("Configuration").tag(SettingsTab.configuration)
                Text("Configuration JSON").tag(SettingsTab.configurationJSON)
                Text("Captioning").tag(SettingsTab.captioning)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 8)
            .padding(.bottom, 4)

            Divider()

            switch selectedTab {
            case .categories:
                leftPane
            case .configuration:
                configurationPane(showsJSON: false)
            case .configurationJSON:
                configurationPane(showsJSON: true)
            case .captioning:
                captioningPane
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(document.name)
        .onAppear {
            categories = (try? repo.allCategories()) ?? []
            presets = (try? presetRepo.allPresets()) ?? []
            captionProfiles = (try? captionRepo.allProfiles()) ?? []
            initConfigModel()
        }
    }

    // MARK: - Categories tab

    private var leftPane: some View {
        List {
            Section("Category order and enabled state") {
                Text("These settings are independent of the app defaults.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(orderedCategories) { cat in
                    Toggle(isOn: Binding(
                        get: { document.categoryEnabled[cat.id] ?? true },
                        set: {
                            document.categoryEnabled[cat.id] = $0
                            onChanged()
                        }
                    )) {
                        VStack(alignment: .leading) {
                            Text(cat.name)
                            if let prefix = cat.prefix, !prefix.isEmpty {
                                Text(prefix)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
                .onMove(perform: moveCategories)
            }

            Section {
                Button("Re-render all captions", role: .destructive) {
                    showingApplyOrderAlert = true
                }
                .help("Re-render caption previews for all unlocked tagged entries using the current category order.")
            }
        }
        .listStyle(.sidebar)
        .alert("Re-render all captions?", isPresented: $showingApplyOrderAlert) {
            Button("Re-render", role: .destructive) { reRenderAllCaptions() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will re-render caption previews for all unlocked tagged entries using the current category order and enabled state. Locked and manual captions are not affected.")
        }
    }

    // MARK: - Captioning tab

    private var appDefaultName: String {
        captionProfiles.first { $0.id.uuidString == appDefaultProfileID }?.name ?? "Ask every time"
    }

    private var captioningPane: some View {
        Form {
            Section {
                Picker("Captioner", selection: Binding(
                    get: { document.captionerDefault },
                    set: {
                        document.captionerDefault = $0
                        onChanged()
                    }
                )) {
                    Text("Use app default (\(appDefaultName))").tag(CaptionerDefault.inherit)
                    Text("Ask every time").tag(CaptionerDefault.ask)
                    if !captionProfiles.isEmpty { Divider() }
                    ForEach(captionProfiles) { profile in
                        Text(profile.name).tag(CaptionerDefault.profile(profile.id))
                    }
                    if case .profile(let id) = document.captionerDefault,
                       !captionProfiles.contains(where: { $0.id == id }) {
                        Text("Deleted profile (asks every time)").tag(document.captionerDefault)
                    }
                }
            } footer: {
                Text("The profile the Auto-caption wand and bulk captioning use in this project. Profiles are managed in Settings → Captioning.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Configuration tabs

    /// Both configuration tabs share the preset menu, notes and actions; only the editor
    /// in the middle differs. They edit the same `ConfigEditorModel`.
    private func configurationPane(showsJSON: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Default generation configuration")
                .font(.headline)
            Text("Entries in this project use this config unless they override it.")
                .font(.caption)
                .foregroundStyle(.secondary)

            // Preset picker
            if !presets.isEmpty {
                HStack {
                    Text("Load preset:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Menu("Presets") {
                        ForEach(presets) { preset in
                            Button(preset.name) { loadPreset(preset) }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            if let configModel {
                Group {
                    if showsJSON {
                        ConfigEditorPanel(model: configModel)
                    } else {
                        GenerationSettingsForm(model: configModel)
                    }
                }
                .onChange(of: configModel.text) {
                    document.defaultGenerationConfigJSON = configModel.text
                    onChanged()
                }
            }

            Text("Seed and batch size are overridden by the app.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Divider()

            Button("Apply to all entries", role: .destructive) {
                showingApplyAllAlert = true
            }
            .help("Overwrite the generation configuration of every entry in this project with the current default.")
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .alert("Apply default configuration to all entries?", isPresented: $showingApplyAllAlert) {
            Button("Apply to all", role: .destructive) { applyConfigToAllEntries() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will overwrite the generation configuration for all \(document.entries.count) entries in this project. This cannot be undone.")
        }
    }

    // MARK: - Helpers

    private var orderedCategories: [TagCategory] {
        document.categoryOrder.compactMap { catID in
            categories.first { $0.id == catID }
        }
    }

    private func moveCategories(from source: IndexSet, to destination: Int) {
        var order = document.categoryOrder
        order.move(fromOffsets: source, toOffset: destination)
        if let subjectIdx = order.firstIndex(of: BuiltInCategory.subject.id), subjectIdx != 0 {
            return
        }
        document.categoryOrder = order
        onChanged()
    }

    private func initConfigModel() {
        let json = document.defaultGenerationConfigJSON
        if json.trimmingCharacters(in: .whitespaces).isEmpty {
            configModel = ConfigEditorModel(DrawThingsConfiguration(), style: .nonDefaultOnly)
            document.defaultGenerationConfigJSON = configModel?.text ?? ""
        } else {
            configModel = ConfigEditorModel(text: json)
        }
    }

    private func loadPreset(_ preset: SDGenerationPreset) {
        configModel = ConfigEditorModel(text: preset.configJSON)
        document.defaultGenerationConfigJSON = preset.configJSON
        onChanged()
    }

    private func applyConfigToAllEntries() {
        let config = document.defaultGenerationConfigJSON
        for index in document.entries.indices {
            document.entries[index].generationConfigJSON = config
        }
        onChanged()
    }

    private func reRenderAllCaptions() {
        CaptionRefresher(document: document, repo: repo).refresh(&document.entries)
        onChanged()
    }
}
