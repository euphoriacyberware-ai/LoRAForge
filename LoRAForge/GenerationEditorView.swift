import SwiftUI
import DTConfigEditorKit
import DTConfigBridge
import DrawThingsClient

struct GenerationEditorView: View {
    @Binding var entry: EntryDocument
    let referenceImages: [ReferenceImageDocument]
    let macros: [ProjectMacro]
    let bundleURL: URL
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(GenerationPresetRepository.self) private var presetRepo
    @State private var selectedTab: EditorTab = .prompt
    @State private var showingRefPicker = false
    @State private var refPickerSlot = 0
    @State private var configModel: ConfigEditorModel?
    @State private var presets: [SDGenerationPreset] = []
    @State private var showingExpandedPreview = false

    private enum EditorTab: Hashable {
        case prompt, configuration, configurationJSON
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // The name applies to the whole entry, so it sits above the tabs. The tab
                // picker is inline rather than a .principal toolbar item: macOS sheets
                // don't render principal toolbar items.
                // Equal flexible columns either side keep the picker centred; the spacing
                // keeps the name field clear of it in a narrow sheet.
                HStack(spacing: 24) {
                    HStack(spacing: 8) {
                        Text("Name")
                            .foregroundStyle(.secondary)
                        TextField("Name", text: $entry.name)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 320)
                            .onChange(of: entry.name) { onChanged() }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Picker("", selection: $selectedTab) {
                        Text("Prompt").tag(EditorTab.prompt)
                        Text("Configuration").tag(EditorTab.configuration)
                        Text("Configuration JSON").tag(EditorTab.configurationJSON)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: 0)
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 6)

                Divider()

                switch selectedTab {
                case .prompt:
                    promptTab
                case .configuration:
                    configPanel(showsJSON: false)
                case .configurationJSON:
                    configPanel(showsJSON: true)
                }
            }
            .navigationTitle("\(String(format: "%03d", entry.position)) - Entry Editor")
            #if os(macOS)
            .frame(minWidth: 1200, idealWidth: 1400, minHeight: 800, idealHeight: 900)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear {
            presets = (try? presetRepo.allPresets()) ?? []
            initConfigModel()
        }
    }

    // MARK: - Prompt tab: prompts (flexible) + seed and references (fixed width)

    /// Reference tiles are a fixed size so the panel's height never depends on its width.
    /// Width-dependent tiles fed back through the scroll bar: a tall image overflowed the
    /// panel, the scroll bar narrowed it, the tiles shrank and fitted, the scroll bar went
    /// away, and the layout flickered between the two.
    private static let referenceTileSize: CGFloat = 160
    private static let referenceTileSpacing: CGFloat = 8
    private static let sidePanelWidth: CGFloat = referenceTileSize * 2 + referenceTileSpacing + 32

    private var promptTab: some View {
        HStack(spacing: 0) {
            promptPanel
                .frame(maxWidth: .infinity)
            Divider()
            ScrollView {
                seedAndReferencesPanel
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: Self.sidePanelWidth)
        }
    }

    // MARK: - Left: Prompts

    private var promptPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let promptExpansion = MacroExpander.expand(entry.generationPrompt, macros: macros)
                let negativeExpansion = MacroExpander.expand(entry.generationNegativePrompt, macros: macros)
                let warningLines = (promptExpansion.hasWarnings ? 1 : 0) + (negativeExpansion.hasWarnings ? 1 : 0)
                let available = max(geo.size.height - 56 - CGFloat(warningLines) * 20, 0)
                VStack(alignment: .leading, spacing: 4) {
                    promptHeader("Prompt", text: $entry.generationPrompt, showsPreview: true)
                    TextEditor(text: $entry.generationPrompt)
                        .font(.body)
                        .frame(height: available * 0.6)
                        .onChange(of: entry.generationPrompt) { onChanged() }
                    macroWarnings(promptExpansion)

                    promptHeader("Negative prompt", text: $entry.generationNegativePrompt, showsPreview: false)
                        .padding(.top, 8)
                    TextEditor(text: $entry.generationNegativePrompt)
                        .font(.body)
                        .frame(height: available * 0.4)
                        .onChange(of: entry.generationNegativePrompt) { onChanged() }
                    macroWarnings(negativeExpansion)
                }
            }
        }
        .padding()
    }

    // MARK: - Macros

    private func promptHeader(_ title: String, text: Binding<String>, showsPreview: Bool) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if showsPreview, !macros.isEmpty {
                Button("Preview expanded") { showingExpandedPreview = true }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .popover(isPresented: $showingExpandedPreview) { expandedPreview }
            }
            Menu {
                if macros.isEmpty {
                    Text("No macros in this project")
                } else {
                    ForEach(macros) { macro in
                        Button(macro.name) { insertReference(to: macro.name, in: text) }
                    }
                }
            } label: {
                Label("Insert macro", systemImage: "text.badge.plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func macroWarnings(_ expansion: MacroExpander.Expansion) -> some View {
        if expansion.hasWarnings {
            let parts = [
                expansion.unresolved.isEmpty ? nil
                    : "Undefined, sent as written: " + expansion.unresolved.map { "<\($0)>" }.joined(separator: ", "),
                expansion.empty.isEmpty ? nil
                    : "Empty: " + expansion.empty.map { "<\($0)>" }.joined(separator: ", "),
            ].compactMap { $0 }
            Label(parts.joined(separator: " · "), systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(parts.joined(separator: "\n"))
        }
    }

    private var expandedPreview: some View {
        let prompt = MacroExpander.expand(entry.generationPrompt, macros: macros).text
        let negative = MacroExpander.expand(entry.generationNegativePrompt, macros: macros).text
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Prompt as sent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(prompt.isEmpty ? "—" : prompt)
                    .textSelection(.enabled)
                if !negative.isEmpty {
                    Text("Negative prompt as sent")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                    Text(negative)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .frame(width: 420, height: 260)
    }

    /// Appends `<name>` to the prompt, separated from existing text by a space.
    private func insertReference(to name: String, in text: Binding<String>) {
        var value = text.wrappedValue
        if let last = value.last, !last.isWhitespace { value += " " }
        value += "<\(name)>"
        text.wrappedValue = value
    }

    // MARK: - Right: Seed + Reference Images

    private var seedAndReferencesPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Seed
            HStack {
                Text("Seed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("Use custom", isOn: $entry.useCustomSeed)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: entry.useCustomSeed) { onChanged() }
            }

            HStack {
                TextField("0", value: Binding(
                    get: { entry.generationSeed ?? 0 },
                    set: { entry.generationSeed = $0; onChanged() }
                ), format: .number)
                .textFieldStyle(.roundedBorder)
                .disabled(!entry.useCustomSeed)

                Button {
                    entry.generationSeed = Int64(Int.random(in: 0...Int(UInt32.max)))
                    onChanged()
                } label: {
                    Image(systemName: "dice")
                }
                .disabled(!entry.useCustomSeed)
            }

            Divider()

            // Reference images
            HStack {
                Text("Reference images")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(entry.referenceImageIDs.count)/\(EntryDocument.maxReferenceImages)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(Self.referenceTileSize), spacing: Self.referenceTileSpacing), count: 2),
                spacing: Self.referenceTileSpacing
            ) {
                ForEach(0..<EntryDocument.maxReferenceImages, id: \.self) { slot in
                    refSlotView(slot: slot)
                }
            }

            Spacer()
        }
        .padding()
        .sheet(isPresented: $showingRefPicker) {
            RefPickerSheet(
                referenceImages: referenceImages,
                bundleURL: bundleURL,
                alreadyAssigned: Set(entry.referenceImageIDs),
                onSelect: { refID in
                    if refPickerSlot < entry.referenceImageIDs.count {
                        entry.referenceImageIDs[refPickerSlot] = refID
                    } else {
                        entry.referenceImageIDs.append(refID)
                    }
                    onChanged()
                    showingRefPicker = false
                }
            )
        }
    }

    @ViewBuilder
    private func refSlotView(slot: Int) -> some View {
        let refID = slot < entry.referenceImageIDs.count ? entry.referenceImageIDs[slot] : nil
        let refImage = refID.flatMap { id in referenceImages.first { $0.id == id } }

        ZStack(alignment: .topTrailing) {
            if let refImage {
                let imageURL = bundleURL.appending(path: "references/\(refImage.filename)")
                #if os(macOS)
                if let nsImage = NSImage(contentsOf: imageURL) {
                    referenceTile {
                        Image(nsImage: nsImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    }
                } else {
                    emptySlot(slot: slot)
                }
                #else
                if let data = try? Data(contentsOf: imageURL),
                   let uiImage = UIImage(data: data) {
                    referenceTile {
                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    }
                } else {
                    emptySlot(slot: slot)
                }
                #endif

                Button {
                    if slot < entry.referenceImageIDs.count {
                        entry.referenceImageIDs.remove(at: slot)
                        onChanged()
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white, .red)
                }
                .buttonStyle(.plain)
                .padding(2)
            } else {
                emptySlot(slot: slot)
            }
        }
    }

    /// A fixed square tile; the image is fitted inside it whatever its proportions.
    private func referenceTile(@ViewBuilder _ image: () -> some View) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color.gray.opacity(0.1))
            .frame(width: Self.referenceTileSize, height: Self.referenceTileSize)
            .overlay { image().clipShape(RoundedRectangle(cornerRadius: 4)) }
    }

    private func emptySlot(slot: Int) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color.gray.opacity(0.1))
            .frame(width: Self.referenceTileSize, height: Self.referenceTileSize)
            .overlay {
                Image(systemName: "photo")
                    .foregroundStyle(.quaternary)
            }
            .onTapGesture {
                guard entry.referenceImageIDs.count < EntryDocument.maxReferenceImages || slot < entry.referenceImageIDs.count else { return }
                guard !referenceImages.isEmpty else { return }
                refPickerSlot = slot
                showingRefPicker = true
            }
    }

    // MARK: - Configuration tabs

    /// Both configuration tabs share the preset menu and note; only the editor in the
    /// middle differs. They edit the same `ConfigEditorModel`.
    private func configPanel(showsJSON: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Generation configuration")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !presets.isEmpty {
                    Menu("Load preset") {
                        ForEach(presets) { preset in
                            Button(preset.name) {
                                configModel = ConfigEditorModel(text: preset.configJSON)
                                entry.generationConfigJSON = preset.configJSON
                                onChanged()
                            }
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
                    entry.generationConfigJSON = configModel.text
                    onChanged()
                }
            }

            Text("Seed and batch size are overridden by the app.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding()
    }

    private func initConfigModel() {
        if entry.generationConfigJSON.trimmingCharacters(in: .whitespaces).isEmpty {
            configModel = ConfigEditorModel(DrawThingsConfiguration(), style: .nonDefaultOnly)
            entry.generationConfigJSON = configModel?.text ?? ""
        } else {
            configModel = ConfigEditorModel(text: entry.generationConfigJSON)
        }
    }
}

// MARK: - Reference Image Picker Sheet

private struct RefPickerSheet: View {
    let referenceImages: [ReferenceImageDocument]
    let bundleURL: URL
    let alreadyAssigned: Set<UUID>
    let onSelect: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], spacing: 12) {
                    ForEach(referenceImages) { ref in
                        let isAssigned = alreadyAssigned.contains(ref.id)
                        Button { onSelect(ref.id) } label: {
                            refThumbnail(ref)
                                .opacity(isAssigned ? 0.4 : 1.0)
                        }
                        .buttonStyle(.plain)
                        .disabled(isAssigned)
                    }
                }
                .padding()
            }
            .navigationTitle("Choose reference image")
            #if os(macOS)
            .frame(minWidth: 400, minHeight: 300)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func refThumbnail(_ ref: ReferenceImageDocument) -> some View {
        let url = bundleURL.appending(path: "references/\(ref.filename)")
        #if os(macOS)
        if let nsImage = NSImage(contentsOf: url) {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 120, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                // Clipping only affects drawing: without this the filled image takes
                // clicks outside the square, and later tiles steal earlier tiles' clicks.
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        #else
        if let data = try? Data(contentsOf: url),
           let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 120, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                // Clipping only affects drawing: without this the filled image takes
                // clicks outside the square, and later tiles steal earlier tiles' clicks.
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        #endif
    }
}
