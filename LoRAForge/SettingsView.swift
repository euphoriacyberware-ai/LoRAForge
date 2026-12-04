import SwiftUI
import UniformTypeIdentifiers

struct GeneralSettingsPanel: View {
    @Environment(LibraryManager.self) private var library
    @State private var showingFolderPicker = false
    @State private var isMigrating = false
    @State private var migrationError: String?

    var body: some View {
        Form {
            Section("Library folder") {
                LabeledContent("Location") {
                    Text(library.libraryURL.path(percentEncoded: false))
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Projects") {
                    Text("\(library.projects.count)")
                }
                HStack {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: library.libraryURL.path(percentEncoded: false))
                    }
                    Button("Change location\u{2026}") {
                        showingFolderPicker = true
                    }
                    .disabled(isMigrating)
                    if isMigrating {
                        ProgressView()
                            .controlSize(.small)
                        Text("Moving projects\u{2026}")
                            .foregroundStyle(.secondary)
                    }
                }
                if let migrationError {
                    Text(migrationError)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("General")
        .fileImporter(
            isPresented: $showingFolderPicker,
            allowedContentTypes: [.folder]
        ) { result in
            switch result {
            case .success(let url):
                guard url.startAccessingSecurityScopedResource() else {
                    migrationError = "Could not access the selected folder."
                    return
                }
                migrateToFolder(url)
            case .failure(let error):
                migrationError = error.localizedDescription
            }
        }
    }

    private func migrateToFolder(_ destination: URL) {
        migrationError = nil
        isMigrating = true
        Task.detached {
            do {
                try await MainActor.run {
                    try library.migrateLibrary(to: destination)
                }
                await MainActor.run {
                    isMigrating = false
                }
            } catch {
                await MainActor.run {
                    migrationError = error.localizedDescription
                    isMigrating = false
                }
            }
        }
    }
}

struct ConnectionsSettingsPanel: View {
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Draw Things")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .padding(.horizontal)
                    .padding(.top, 12)
                DrawThingsConnectionPane()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text("Captioning")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .padding(.horizontal)
                    .padding(.top, 12)
                OllamaConnectionPane()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Connections")
    }
}

struct DrawThingsConnectionPane: View {
    @Environment(GenerationService.self) private var generation
    @Environment(ConnectionProfileRepository.self) private var profileRepo
    @State private var profiles: [SDConnectionProfile] = []
    @AppStorage("defaultConnectionProfileID") private var defaultProfileID: String = ""
    @AppStorage("autoConnectOnLaunch") private var autoConnectOnLaunch: Bool = false
    @State private var editingProfile: SDConnectionProfile?
    @State private var showingSaveSheet = false
    @State private var saveProfileName = ""
    @State private var showingSwitchAlert = false
    @State private var pendingSwitchProfile: SDConnectionProfile?

    private var defaultUUID: UUID? {
        UUID(uuidString: defaultProfileID)
    }

    var body: some View {
        @Bindable var generation = generation
        Form {
            Section("Profiles") {
                ForEach(profiles) { profile in
                    HStack(spacing: 10) {
                        Image(systemName: isActive(profile) ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(isActive(profile) ? Color.accentColor : Color.secondary)
                            .imageScale(.large)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(profile.name).font(.headline)
                                if profile.id == defaultUUID {
                                    Text("Default")
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Color.secondary.opacity(0.15), in: Capsule())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(profile.address)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(isActive(profile) ? "Reconnect" : "Connect") {
                            connectToProfile(profile)
                        }
                        .buttonStyle(.bordered)
                    }
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Connect") {
                            connectToProfile(profile)
                        }
                        Divider()
                        if profile.id == defaultUUID {
                            Button("Clear default") {
                                defaultProfileID = ""
                            }
                        } else {
                            Button("Set as default") {
                                defaultProfileID = profile.id.uuidString
                            }
                        }
                        Divider()
                        Button("Edit\u{2026}") {
                            editingProfile = profile
                        }
                        Button("Delete", role: .destructive) {
                            if profile.id == defaultUUID {
                                defaultProfileID = ""
                            }
                            try? profileRepo.deleteProfile(profile)
                            refresh()
                        }
                    }
                }
                if profiles.isEmpty {
                    Text("No profiles saved.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Active connection") {
                TextField("Address", text: $generation.serverAddress)
                Toggle("Use TLS", isOn: $generation.useTLS)
                TextField("Shared secret", text: $generation.sharedSecret)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    if generation.isConnected {
                        Label("Connected", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("Disconnected", systemImage: "xmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(generation.isConnected ? "Disconnect" : "Connect") {
                        if generation.isConnected {
                            generation.disconnect()
                        } else {
                            generation.connect()
                        }
                    }
                }
                if let error = generation.lastError {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
                Button("Save current as profile\u{2026}") {
                    saveProfileName = ""
                    showingSaveSheet = true
                }
            }

            Section("Server models") {
                switch generation.serverCatalog {
                case .available(let models, let loras, let controlNets):
                    LabeledContent("Models") { Text("\(models)") }
                    LabeledContent("LoRAs") { Text("\(loras)") }
                    LabeledContent("ControlNets") { Text("\(controlNets)") }
                case .browsingDisabled:
                    Label("Model browsing is disabled on the server", systemImage: "eye.slash")
                        .foregroundStyle(.orange)
                    Text("Turn on Enable Model Browsing in Draw Things' API server settings to see what's installed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .sharedSecretMissing:
                    Label("Model list unavailable: the server requires a shared secret.", systemImage: "lock")
                        .foregroundStyle(.orange)
                case .unavailable:
                    Text("Connect to see the server's models.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Queue") {
                LabeledContent("Pending") { Text("\(generation.pendingCount)") }
                LabeledContent("Processing") { Text(generation.isProcessing ? "Yes" : "No") }
                if generation.isPaused {
                    Label("Paused", systemImage: "pause.circle")
                        .foregroundStyle(.orange)
                }
            }

            Section("Startup") {
                Toggle("Auto-connect on launch", isOn: $autoConnectOnLaunch)
                if autoConnectOnLaunch {
                    if let uuid = defaultUUID,
                       let profile = profiles.first(where: { $0.id == uuid }) {
                        Text("Will connect to: \(profile.name)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No default profile set. Auto-connect will not activate.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .sheet(item: $editingProfile) { profile in
            ConnectionProfileEditor(profile: profile, repo: profileRepo, onSave: refresh)
        }
        .alert("Save profile", isPresented: $showingSaveSheet) {
            TextField("Profile name", text: $saveProfileName)
            Button("Save") { saveCurrentAsProfile() }
            Button("Cancel", role: .cancel) { }
        }
        .alert(
            "Switch server?",
            isPresented: $showingSwitchAlert,
            presenting: pendingSwitchProfile
        ) { profile in
            Button("Switch", role: .destructive) {
                generation.clearPending()
                generation.applyProfile(profile)
                pendingSwitchProfile = nil
            }
            Button("Cancel", role: .cancel) {
                pendingSwitchProfile = nil
            }
        } message: { profile in
            Text("You have \(generation.pendingCount) items queued. Connecting to \(profile.name) will discard them.")
        }
    }

    /// The profile whose settings match the active connection fields, if any.
    private func isActive(_ profile: SDConnectionProfile) -> Bool {
        profile.address == generation.serverAddress
            && profile.useTLS == generation.useTLS
            && profile.sharedSecret == generation.sharedSecret
    }

    private func refresh() {
        profiles = (try? profileRepo.allProfiles()) ?? []
    }

    private func connectToProfile(_ profile: SDConnectionProfile) {
        if generation.pendingCount > 0 {
            pendingSwitchProfile = profile
            showingSwitchAlert = true
        } else {
            generation.applyProfile(profile)
        }
    }

    private func saveCurrentAsProfile() {
        let name = saveProfileName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        _ = try? profileRepo.addProfile(
            name: name,
            address: generation.serverAddress,
            useTLS: generation.useTLS,
            sharedSecret: generation.sharedSecret
        )
        refresh()
    }
}

struct ConnectionProfileEditor: View {
    let profile: SDConnectionProfile
    let repo: ConnectionProfileRepository
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var address: String
    @State private var useTLS: Bool
    @State private var sharedSecret: String

    init(profile: SDConnectionProfile, repo: ConnectionProfileRepository, onSave: @escaping () -> Void) {
        self.profile = profile
        self.repo = repo
        self.onSave = onSave
        _name = State(initialValue: profile.name)
        _address = State(initialValue: profile.address)
        _useTLS = State(initialValue: profile.useTLS)
        _sharedSecret = State(initialValue: profile.sharedSecret)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Address", text: $address)
                Toggle("Use TLS", isOn: $useTLS)
                TextField("Shared secret", text: $sharedSecret)
            }
            .formStyle(.grouped)
            .navigationTitle("Edit profile")
            #if os(macOS)
            .frame(minWidth: 380, minHeight: 280)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        profile.name = name
                        profile.address = address
                        profile.useTLS = useTLS
                        profile.sharedSecret = sharedSecret
                        try? repo.updateProfile(profile)
                        onSave()
                        dismiss()
                    }
                }
            }
        }
    }
}

struct OllamaConnectionPane: View {
    @Environment(OllamaRepository.self) private var repo
    @State private var profiles: [SDOllamaProfile] = []
    @State private var editingProfile: SDOllamaProfile?
    @State private var addingProfile = false
    @AppStorage(CaptionerDefault.appDefaultKey) private var defaultProfileID = ""

    /// The stored default, shown as "Ask every time" once its profile is deleted.
    private var defaultSelection: Binding<String> {
        Binding(
            get: { profiles.contains { $0.id.uuidString == defaultProfileID } ? defaultProfileID : "" },
            set: { defaultProfileID = $0 }
        )
    }

    var body: some View {
        Form {
            Section {
                Picker("Default captioner", selection: defaultSelection) {
                    Text("Ask every time").tag("")
                    if !profiles.isEmpty { Divider() }
                    ForEach(profiles) { profile in
                        Text(profile.name).tag(profile.id.uuidString)
                    }
                }
            } footer: {
                Text("The profile the Auto-caption wand and bulk captioning use. Each project can override it in Project Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Profiles") {
                ForEach(profiles) { profile in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(profile.name).font(.headline)
                            Text("\(profile.api.shortName) · \(profile.model.isEmpty ? "server's model" : profile.model) — \(profile.endpoint)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") { editingProfile = profile }
                        Button(role: .destructive) {
                            try? repo.deleteProfile(profile)
                            refresh()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                    }
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Edit\u{2026}") { editingProfile = profile }
                        Button("Delete", role: .destructive) {
                            try? repo.deleteProfile(profile)
                            refresh()
                        }
                    }
                }
                if profiles.isEmpty {
                    Text("No profiles configured.")
                        .foregroundStyle(.secondary)
                }
                Button("Add profile\u{2026}") { addingProfile = true }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .sheet(item: $editingProfile) { profile in
            OllamaProfileEditor(profile: profile, repo: repo, onSave: refresh)
        }
        .sheet(isPresented: $addingProfile) {
            OllamaProfileEditor(profile: nil, repo: repo, onSave: refresh)
        }
    }

    private func refresh() {
        profiles = (try? repo.allProfiles()) ?? []
    }
}

/// Creates a captioning profile, or edits one when `profile` is given.
struct OllamaProfileEditor: View {
    let profile: SDOllamaProfile?
    let repo: OllamaRepository
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var api: CaptionAPIType
    @State private var endpoint: String
    @State private var model: String
    @State private var disablesReasoning: Bool
    @State private var instruction: String

    init(profile: SDOllamaProfile?, repo: OllamaRepository, onSave: @escaping () -> Void) {
        self.profile = profile
        self.repo = repo
        self.onSave = onSave
        _name = State(initialValue: profile?.name ?? "")
        _api = State(initialValue: profile?.api ?? .ollama)
        _endpoint = State(initialValue: profile?.endpoint ?? CaptionAPIType.ollama.defaultEndpoint)
        _model = State(initialValue: profile?.model ?? "llava")
        _disablesReasoning = State(initialValue: profile?.disablesReasoning ?? true)
        _instruction = State(initialValue: profile?.instruction ?? "Describe this image in detail.")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    Picker("API", selection: $api) {
                        ForEach(CaptionAPIType.allCases) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .onChange(of: api) { old, new in
                        // Swap in the new type's default address unless one was typed.
                        if endpoint == old.defaultEndpoint { endpoint = new.defaultEndpoint }
                    }
                    TextField("Endpoint", text: $endpoint)
                    TextField("Model", text: $model, prompt: Text(api == .ollama ? "Required" : "Optional"))
                    if api == .openAICompatible {
                        Toggle("Turn off reasoning", isOn: $disablesReasoning)
                    }
                } footer: {
                    if api == .openAICompatible {
                        Text("The endpoint includes /v1. Local Code ignores the model name and uses the model selected in the app. Turning reasoning off makes captions much faster; with it on, a reasoning model can run out of tokens before answering.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    TextEditor(text: $instruction)
                        .font(.body.monospaced())
                        .frame(minHeight: 240)
                } header: {
                    Text("Instruction")
                } footer: {
                    Text("Sent with every image. {trigger} is replaced with the entry's Subject tag.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(profile == nil ? "New captioning profile" : "Edit captioning profile")
            #if os(macOS)
            .frame(minWidth: 640, idealWidth: 720, minHeight: 600, idealHeight: 700)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(profile == nil ? "Add" : "Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        if let profile {
            profile.name = name
            profile.api = api
            profile.endpoint = endpoint
            profile.model = model
            profile.disablesReasoning = disablesReasoning
            profile.instruction = instruction
            try? repo.updateProfile(profile)
        } else {
            _ = try? repo.addProfile(
                name: name, endpoint: endpoint, model: model, instruction: instruction,
                apiType: api, disablesReasoning: disablesReasoning
            )
        }
        onSave()
        dismiss()
    }
}
