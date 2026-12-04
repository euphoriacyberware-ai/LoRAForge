import SwiftUI
import CryptoKit
import UniformTypeIdentifiers
import TaggingCore

struct DatasetBuilderView: View {
    @Binding var document: ProjectDocument
    let bundleURL: URL
    let onChanged: () -> Void

    @State private var entryFilter = ""
    @State private var rankVisibility: Set<ImageRank> = [.final, .shortlist, .candidate]
    @State private var showingEmptyTrash = false
    @State private var discardFinalAlert: DiscardFinalAlert?
    @State private var showingFileImporter = false
    @State private var fileImportMode: FileImportMode?
    @State private var folderImportRequest: FolderImportRequest?
    @State private var captioningEntryID: UUID?
    @State private var showingExport = false
    @State private var importError: String?
    @State private var macroStubNotice: String?
    @State private var editingGenerationEntryID: UUID?
    @State private var showingAudit = false
    @State private var showingBulkTags = false
    @State private var showingBulkSettings = false
    @State private var showingBulkCaption = false
    @State private var pendingDemotion: BulkDemotion?
    @State private var highlightCategoryID: UUID?
    @State private var tagCategoryIndex: [UUID: UUID] = [:]
    @State private var enabledCategories: [TagCategory] = []
    @State private var showingSaveTemplate = false
    @State private var showingLoadTemplate = false
    @State private var selectedImageIDs: Set<UUID> = []
    /// The last plain- or ⌘-clicked image (or keyboard move): where shift-click ranges start.
    @State private var selectionAnchor: UUID?
    /// The selection when the anchor was set; shift-click ranges are added to it.
    @State private var shiftBase: Set<UUID> = []
    /// An entry to scroll into view, set by keyboard moves and closing the Image Viewer.
    @State private var revealEntryID: UUID?
    /// The entry being dragged to reorder, set when its drag starts.
    @State private var draggingEntryID: UUID?
    /// Where the insertion line is drawn during an entry drag.
    @State private var dropIndicator: EntryDropIndicator?
    @State private var lightboxTarget: LightboxTarget?
    @State private var viewerModel = ImageViewerModel()
    #if os(macOS)
    @State private var lightboxManager = LightboxWindowManager()
    #endif
    @AppStorage("thumbnailSize") private var thumbnailSize: Double = 160
    private static let thumbnailSizeRange: ClosedRange<Double> = 160...320
    @Environment(GenerationService.self) private var generation
    @Environment(TemplateManager.self) private var templateManager
    @Environment(LibraryManager.self) private var library
    @Environment(TagRepository.self) private var repo

    private var fileImportContentTypes: [UTType] {
        switch fileImportMode {
        case .folder: return [.folder]
        case .images, nil: return [.image]
        }
    }

    private var filteredEntries: [EntryDocument] {
        if entryFilter.isEmpty { return document.entries }
        let query = entryFilter.lowercased()
        return document.entries.filter {
            $0.name.lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            mainToolbar
            Divider()
            tagToolbar
            Divider()
            entryList
        }
        .onAppear {
            refreshDrift()
            refreshTagIndex()
        }
        .navigationTitle(document.name)
        .alert(
            pendingDemotion.map { "Demote all \($0.from.label.lowercased()) images?" } ?? "",
            isPresented: Binding(get: { pendingDemotion != nil }, set: { if !$0 { pendingDemotion = nil } }),
            presenting: pendingDemotion
        ) { demotion in
            Button("Demote", role: demotion == .finalToShortlist ? .destructive : nil) {
                demotion.apply(to: &document.entries)
                onChanged()
            }
            Button("Cancel", role: .cancel) {}
        } message: { demotion in
            Text(demotionMessage(demotion))
        }
        .sheet(isPresented: $showingBulkTags, onDismiss: {
            refreshDrift()
            refreshTagIndex()
        }) {
            BulkTagEditorView(document: $document, tagFrequency: bulkTagFrequency, onChanged: onChanged)
        }
        .sheet(isPresented: $showingBulkSettings) {
            BulkGenerationSettingsView(document: $document, onChanged: onChanged)
        }
        .sheet(isPresented: $showingBulkCaption, onDismiss: refreshDrift) {
            BulkCaptionView(document: $document, bundleURL: bundleURL, onChanged: onChanged)
        }
        .alert("Empty trash?", isPresented: $showingEmptyTrash) {
            Button("Empty trash", role: .destructive) { emptyTrash() }
            Button("Cancel", role: .cancel) {}
        } message: {
            let counts = trashCounts
            Text("\(counts.images) image\(counts.images == 1 ? "" : "s") across \(counts.entries) entr\(counts.entries == 1 ? "y" : "ies") will be permanently deleted.")
        }
        .alert(item: $discardFinalAlert) { alert in
            Alert(
                title: Text("Discard final image?"),
                message: Text("This entry will have no final image and will not be exported."),
                primaryButton: .destructive(Text("Discard")) {
                    setRank(imageID: alert.imageID, entryID: alert.entryID, to: .discarded)
                },
                secondaryButton: .cancel()
            )
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: fileImportContentTypes,
            allowsMultipleSelection: true
        ) { result in
            guard case .success(let urls) = result else { return }
            switch fileImportMode {
            case .images(let entryID):
                importImages(urls, to: entryID)
            case .folder:
                if let url = urls.first {
                    beginFolderImport(at: url)
                }
            case nil:
                break
            }
        }
        .sheet(item: $folderImportRequest) { request in
            FolderImportSheet(request: request, bundleURL: bundleURL) { summary in
                applyFolderImport(summary)
            }
            .onDisappear {
                if request.isScoped {
                    request.url.stopAccessingSecurityScopedResource()
                }
            }
        }
        .alert("Empty macros added", isPresented: .init(
            get: { macroStubNotice != nil },
            set: { if !$0 { macroStubNotice = nil } }
        )) {
            Button("OK") { macroStubNotice = nil }
        } message: {
            Text(macroStubNotice ?? "")
        }
        .alert("Import error", isPresented: .init(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK") { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .sheet(isPresented: $showingExport) {
            ExportDialogView(document: $document, bundleURL: bundleURL, onChanged: onChanged)
        }
        .sheet(isPresented: $showingAudit) {
            AuditView(document: document, bundleURL: bundleURL)
        }
        .sheet(isPresented: $showingSaveTemplate) {
            SaveTemplateSheet(
                entries: document.entries,
                projectName: document.name,
                templateManager: templateManager
            )
        }
        .sheet(isPresented: $showingLoadTemplate) {
            LoadTemplateSheet(
                templateManager: templateManager,
                onLoad: { template, replace in
                    loadTemplate(template, replace: replace)
                }
            )
        }
        .sheet(item: $editingGenerationEntryID) { entryID in
            if let idx = document.entries.firstIndex(where: { $0.id == entryID }) {
                GenerationEditorView(
                    entry: $document.entries[idx],
                    referenceImages: document.referenceImages,
                    macros: document.macros,
                    bundleURL: bundleURL,
                    onChanged: onChanged
                )
            }
        }
        .sheet(item: $captioningEntryID) { entryID in
            if let idx = document.entries.firstIndex(where: { $0.id == entryID }) {
                let localFrequency = document.entries
                    .flatMap(\.assignments)
                    .reduce(into: [UUID: Int]()) { $0[$1.tagID, default: 0] += 1 }
                // Current project counts 2x: once in global, once more as local boost
                let tagFrequency = library.tagFrequencyAcrossProjects()
                    .merging(localFrequency) { global, local in global + local }
                CaptionEditorView(
                    entry: $document.entries[idx],
                    bundleURL: bundleURL,
                    projectCategoryOrder: document.categoryOrder,
                    projectCategoryEnabled: document.categoryEnabled,
                    tagFrequency: tagFrequency,
                    captionerDefault: document.captionerDefault,
                    onChanged: onChanged
                )
                .onDisappear {
                    refreshDrift()
                    refreshTagIndex()
                }
            }
        }
    }

    // MARK: - Toolbar

    private var mainToolbar: some View {
        HStack(spacing: 12) {
            TextField("Filter entries", text: $entryFilter)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 200)

            Spacer()

            rankToggles

            HStack(spacing: 4) {
                Image(systemName: "photo").font(.caption2).foregroundStyle(.secondary)
                Slider(value: $thumbnailSize, in: Self.thumbnailSizeRange).frame(width: 100)
                Image(systemName: "photo").font(.caption).foregroundStyle(.secondary)
            }

            Spacer()
            
            if document.discardedImageCount > 0 {
                Button { showingEmptyTrash = true } label: {
                    Label("Delete Discarded (\(document.discardedImageCount))", systemImage: "trash")
                }
            }

            Button { showingExport = true } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            
            Menu {
                Button("Save entries as template...") {
                    showingSaveTemplate = true
                }
                .disabled(document.entries.isEmpty)

                Button("Load template into project...") {
                    showingLoadTemplate = true
                }
                .disabled(templateManager.templates.isEmpty)
            } label: {
                Label("Templates", systemImage: "doc.on.doc")
            }

            Button { fileImportMode = .folder; showingFileImporter = true } label: {
                Label("Import folder", systemImage: "folder.badge.plus")
            }
            .help("Import a folder of images as new entries")

            Button { addEntry() } label: {
                Label("New", systemImage: "plus")
            }
            .help("New Entry")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    /// Tag-related controls: highlight entries missing a category, and the audit.
    private var tagToolbar: some View {
        HStack(spacing: 12) {
            Picker("Highlight missing", selection: $highlightCategoryID) {
                Text("None").tag(UUID?.none)
                Divider()
                ForEach(enabledCategories) { category in
                    Text(category.name).tag(UUID?.some(category.id))
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("Highlight tagged entries that have no tag in this category")

            if let category = highlightedCategory {
                let tagged = document.entries.filter { $0.captionMode == .tagged && !$0.isExcluded }.count
                Text("\(missingEntryIDs.count) of \(tagged) tagged entr\(tagged == 1 ? "y has" : "ies have") no \(category.name)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            bulkActionsMenu

            Button { showingAudit = true } label: {
                Label("Audit", systemImage: "chart.bar")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    // MARK: - Bulk actions

    private var bulkActionsMenu: some View {
        Menu {
            Button("Bulk tag editor…", systemImage: "tag") { showingBulkTags = true }
                .disabled(document.entries.isEmpty)
            Button("Bulk generation settings…", systemImage: "slider.horizontal.3") { showingBulkSettings = true }
                .disabled(document.entries.isEmpty)
            Button("Bulk caption…", systemImage: "wand.and.stars") { showingBulkCaption = true }
                .disabled(document.entries.isEmpty)
            Menu("Demote all") {
                ForEach(BulkDemotion.allCases, id: \.self) { demotion in
                    let count = demotion.count(in: document.entries)
                    Button("\(demotion.from.label) → \(demotion.to.label) (\(count))") {
                        pendingDemotion = demotion
                    }
                    .disabled(count == 0)
                }
            }
        } label: {
            Label("Bulk actions", systemImage: "square.stack.3d.up")
        }
        .fixedSize()
        .help("Edit tags, generation settings, captions or ranks on every entry")
    }

    private func demotionMessage(_ demotion: BulkDemotion) -> String {
        let images = demotion.count(in: document.entries)
        let entries = demotion.entryCount(in: document.entries)
        let what = "\(images) \(demotion.from.label.lowercased()) image\(images == 1 ? "" : "s") across \(entries) entr\(entries == 1 ? "y" : "ies") will become \(demotion.to.label.lowercased())."
        switch demotion {
        case .finalToShortlist:
            return what + " Those entries will have no final image and will not be exported."
        case .shortlistToCandidate:
            return what
        case .candidateToDiscarded:
            return what + " Nothing is deleted until you empty the trash."
        }
    }

    private var bulkTagFrequency: [UUID: Int] {
        let local = document.entries
            .flatMap(\.assignments)
            .reduce(into: [UUID: Int]()) { $0[$1.tagID, default: 0] += 1 }
        return library.tagFrequencyAcrossProjects().merging(local) { global, local in global + local }
    }

    private var highlightedCategory: TagCategory? {
        guard let id = highlightCategoryID else { return nil }
        return enabledCategories.first { $0.id == id }
    }

    private var missingEntryIDs: Set<UUID> {
        guard let category = highlightedCategory else { return [] }
        return AuditEngine.entriesMissingCategory(
            category.id, in: document.entries, tagCategory: tagCategoryIndex
        )
    }

    /// Enabled categories in project order, and a tag → category lookup, for highlighting.
    private func refreshTagIndex() {
        let categories = (try? repo.allCategories()) ?? []
        enabledCategories = ProjectCategories.resolve(categories, order: document.categoryOrder, enabled: document.categoryEnabled)
            .filter(\.isEnabled)
        var index: [UUID: UUID] = [:]
        for category in categories {
            for tag in (try? repo.tags(in: category.id)) ?? [] {
                index[tag.id] = category.id
            }
        }
        tagCategoryIndex = index
        if let id = highlightCategoryID, !enabledCategories.contains(where: { $0.id == id }) {
            highlightCategoryID = nil
        }
    }

    private var rankToggles: some View {
        HStack(spacing: 4) {
            ForEach(ImageRank.allCases, id: \.self) { rank in
                Toggle(isOn: Binding(
                    get: { rankVisibility.contains(rank) },
                    set: { if $0 { rankVisibility.insert(rank) } else { rankVisibility.remove(rank) } }
                )) {
                    if let icon = rank.badgeIcon {
                        Image(systemName: icon)
                    } else {
                        Image(systemName: "circle")
                    }
                }
                .toggleStyle(.button)
                .help(rank.label)
            }
        }
    }

    // MARK: - Entry List

    private var selectedImageInfo: (entry: EntryDocument, image: ImageDocument)? {
        guard selectedImageIDs.count == 1, let imageID = selectedImageIDs.first else { return nil }
        for entry in document.entries {
            if let image = entry.images.first(where: { $0.id == imageID }) {
                return (entry, image)
            }
        }
        return nil
    }

    private var entryList: some View {
        HStack(spacing: 0) {
            entryListContent

            if let info = selectedImageInfo {
                Divider()
                ImageInspectorView(
                    image: info.image,
                    entry: info.entry,
                    referenceImages: document.referenceImages,
                    bundleURL: bundleURL,
                    onCloneToEntry: info.image.provenance != nil ? {
                        cloneImageToEntry(imageID: info.image.id, entryID: info.entry.id)
                    } : nil,
                    onAddToReferences: info.image.provenance != nil ? {
                        addImageToReferences(imageID: info.image.id, entryID: info.entry.id)
                    } : nil,
                    onRecallSettings: info.image.provenance != nil ? {
                        recallSettings(imageID: info.image.id, entryID: info.entry.id)
                    } : nil,
                    onExport: {
                        exportImages(Set([info.image.id]), fromEntryID: info.entry.id)
                    }
                )
                .frame(width: 280)
            }
        }
    }

    private var entryListContent: some View {
        ZStack(alignment: .bottom) {
            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    headerBar
                    let missing = missingEntryIDs
                    let highlightName = highlightedCategory?.name
                    ForEach(filteredEntries) { entry in
                        EntryRow(
                            entry: entry,
                            missingCategoryName: missing.contains(entry.id) ? highlightName : nil,
                            bundleURL: bundleURL,
                            visibleRanks: rankVisibility,
                            thumbnailSize: CGFloat(min(max(thumbnailSize, Self.thumbnailSizeRange.lowerBound), Self.thumbnailSizeRange.upperBound)),
                            captionPreview: entry.captionPreviewText.isEmpty ? "No caption" : entry.captionPreviewText,
                            selectedImageIDs: $selectedImageIDs,
                            onImport: { fileImportMode = .images(entryID: entry.id); showingFileImporter = true },
                            onCaption: { captioningEntryID = entry.id },
                            onEditGeneration: { editingGenerationEntryID = entry.id },
                            onGenerate: { generateForEntry(entry) },
                            onSweep: { sweepEntry(id: entry.id) },
                            onToggleExcluded: { toggleExcluded(id: entry.id) },
                            onInsertBefore: { insertEntry(before: entry.id) },
                            onInsertAfter: { insertEntry(after: entry.id) },
                            onSetRank: { imageID, rank in
                                setRankForSelection(imageID: imageID, entryID: entry.id, rank: rank)
                            },
                            onDeleteEntry: { deleteEntry(id: entry.id) },
                            onDoubleTapImage: { imageID in
                                lightboxTarget = LightboxTarget(entryID: entry.id, imageID: imageID)
                            },
                            onSelectImage: { imageID, modifiers in
                                select(imageID, modifiers: modifiers)
                            },
                            onCloneToEntry: { imageID in
                                cloneImageToEntry(imageID: imageID, entryID: entry.id)
                            },
                            onAddToReferences: { imageID in
                                addImageToReferences(imageID: imageID, entryID: entry.id)
                            },
                            onRecallSettings: { imageID in
                                recallSettings(imageID: imageID, entryID: entry.id)
                            },
                            onExport: { imageID in
                                exportImages(Set([imageID]), fromEntryID: entry.id)
                            },
                            onDragStarted: { draggingEntryID = entry.id }
                        )
                        .modifier(EntryDropTarget(
                            entryID: entry.id,
                            draggingEntryID: draggingEntryID,
                            indicator: $dropIndicator,
                            destination: { edge in reorderDestination(onto: entry.id, edge: edge) },
                            perform: { edge in moveDraggedEntry(onto: entry.id, edge: edge) }
                        ))
                    }
                }
            }
            .background(.background)
            .onTapGesture {
                selectedImageIDs.removeAll()
            }
            .onChange(of: revealEntryID) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
                revealEntryID = nil
            }
            }

            // Bottom toolbar for selected images
            if !selectedImageIDs.isEmpty {
                selectionToolbar
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.escape) {
            guard !selectedImageIDs.isEmpty else { return .ignored }
            selectedImageIDs.removeAll()
            return .handled
        }
        .onKeyPress(.leftArrow) { moveSelection(.left) }
        .onKeyPress(.rightArrow) { moveSelection(.right) }
        .onKeyPress(.upArrow) { moveSelection(.up) }
        .onKeyPress(.downArrow) { moveSelection(.down) }
        .onKeyPress(.space) { openViewerOnSelection() }
        // Keeps the Image Viewer's window current; it can't observe `document` itself.
        .onChange(of: ImageViewerContent(document: document, visibleRanks: rankVisibility), initial: true) { _, content in
            viewerModel.content = content
        }
        #if os(iOS)
        .fullScreenCover(item: $lightboxTarget) { target in
            LightboxView(
                model: viewerModel,
                bundleURL: bundleURL,
                initialEntryID: target.entryID,
                initialImageID: target.imageID,
                onSetRank: { setRank(imageID: $1, entryID: $0, to: $2) }
            )
        }
        #else
        .onChange(of: lightboxTarget) { _, target in
            if let target {
                lightboxManager.show(
                    LightboxView(
                        model: viewerModel,
                        bundleURL: bundleURL,
                        initialEntryID: target.entryID,
                        initialImageID: target.imageID,
                        onSetRank: { setRank(imageID: $1, entryID: $0, to: $2) },
                        onDismiss: { viewerClosed() }
                    ),
                    onClose: { viewerClosed() }
                )
            } else {
                lightboxManager.close()
            }
        }
        .onDisappear { lightboxManager.close() }
        #endif
    }

    // MARK: - Selection

    /// The images on screen, as rows per entry, for keyboard moves and shift-click ranges.
    private var imageGrid: ImageGrid {
        ImageGrid(entries: filteredEntries, visibleRanks: rankVisibility)
    }

    private func setAnchor(_ id: UUID?) {
        selectionAnchor = id
        shiftBase = selectedImageIDs
    }

    /// Click: select one (a second click on the only selected image clears it). ⌘-click: toggle.
    /// Shift-click: the images from the anchor to this one, added to the selection the anchor
    /// was set with, so repeated shift-clicks re-extend from the same anchor.
    private func select(_ imageID: UUID, modifiers: ImageClickModifiers) {
        if modifiers.shift, let anchor = selectionAnchor {
            let range = imageGrid.range(from: anchor, to: imageID)
            if !range.isEmpty {
                selectedImageIDs = shiftBase.union(range)
                return
            }
        }
        if modifiers.command {
            if selectedImageIDs.contains(imageID) {
                selectedImageIDs.remove(imageID)
            } else {
                selectedImageIDs.insert(imageID)
            }
            // The base excludes the anchor itself; the range re-adds it.
            selectionAnchor = imageID
            shiftBase = selectedImageIDs.subtracting([imageID])
        } else {
            selectedImageIDs = selectedImageIDs == [imageID] ? [] : [imageID]
            selectionAnchor = selectedImageIDs.isEmpty ? nil : imageID
            shiftBase = []
        }
    }

    /// Arrow keys move a single selection like the Image Viewer; with nothing selected they
    /// select the first image. Ignored with several images selected.
    private func moveSelection(_ direction: ImageGrid.Direction) -> KeyPress.Result {
        let grid = imageGrid
        let target: UUID?
        switch selectedImageIDs.count {
        case 0: target = grid.first
        case 1: target = selectedImageIDs.first.flatMap { grid.moved($0, direction) }
        default: return .ignored
        }
        guard let target else { return selectedImageIDs.isEmpty ? .ignored : .handled }
        selectSingle(target, in: grid)
        return .handled
    }

    private func selectSingle(_ id: UUID, in grid: ImageGrid) {
        selectedImageIDs = [id]
        selectionAnchor = id
        shiftBase = []
        revealEntryID = grid.entryID(of: id)
    }

    /// Closing the Image Viewer selects the image it was last showing.
    private func viewerClosed() {
        lightboxTarget = nil
        guard let last = viewerModel.lastViewed else { return }
        viewerModel.lastViewed = nil
        let grid = imageGrid
        if grid.position(of: last.imageID) != nil {
            selectSingle(last.imageID, in: grid)
        }
    }

    /// Space opens the Image Viewer on the selected image, or on the anchor of several.
    private func openViewerOnSelection() -> KeyPress.Result {
        let id: UUID?
        if selectedImageIDs.count == 1 {
            id = selectedImageIDs.first
        } else if let anchor = selectionAnchor, selectedImageIDs.contains(anchor) {
            id = anchor
        } else {
            id = nil
        }
        guard let id, let entryID = imageGrid.entryID(of: id) else { return .ignored }
        lightboxTarget = LightboxTarget(entryID: entryID, imageID: id)
        return .handled
    }

    private var selectionToolbar: some View {
        HStack(spacing: 16) {
            Text("\(selectedImageIDs.count) selected")
                .font(.subheadline.weight(.medium))

            Spacer()

            ForEach(ImageRank.allCases, id: \.self) { rank in
                Button {
                    applyRankToSelection(rank)
                } label: {
                    if let icon = rank.badgeIcon {
                        Label(rank.label, systemImage: icon)
                    } else {
                        Text(rank.label)
                    }
                }
                .help(rank.label)
            }

            if let info = selectedImageInfo, info.image.provenance != nil {
                Divider().frame(height: 20)
                Button {
                    recallSettings(imageID: info.image.id, entryID: info.entry.id)
                } label: {
                    Label("Recall", systemImage: "arrow.counterclockwise")
                }
                .help("Recall generation settings to this Entry")
                Button {
                    cloneImageToEntry(imageID: info.image.id, entryID: info.entry.id)
                } label: {
                    Label("Clone", systemImage: "doc.on.doc")
                }
                .help("Clone to new Entry")
                Button {
                    addImageToReferences(imageID: info.image.id, entryID: info.entry.id)
                } label: {
                    Label("Add", systemImage: "photo.on.rectangle")
                }
                .help("Add to references")
            }

            Divider().frame(height: 20)
            Button {
                exportImages(selectedImageIDs)
            } label: {
                Label(
                    selectedImageIDs.count == 1 ? "Export" : "Export \(selectedImageIDs.count) images",
                    systemImage: "square.and.arrow.up"
                )
            }
            .help("Export selected images")

            Spacer()

            Button("Deselect") {
                selectedImageIDs.removeAll()
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    private var headerBar: some View {
        HStack {
            let showing = filteredEntries.count
            let total = document.entries.count
            if showing < total {
                Text("Showing \(showing) of \(total) entries · \(document.totalImageCount) images")
            } else {
                Text("\(total) entr\(total == 1 ? "y" : "ies") · \(document.totalImageCount) images")
            }
            Spacer()
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    // MARK: - Actions

    private func generateForEntry(_ entry: EntryDocument) {
        let prompt = entry.generationPrompt
        guard !MacroExpander.expand(prompt, macros: document.macros).text
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            importError = "Set a prompt in the generation settings before generating."
            return
        }
        let seed: Int64? = entry.useCustomSeed ? entry.generationSeed : nil

        // Load reference image data for moodboard hints
        let refData: [Data] = entry.referenceImageIDs.compactMap { refID in
            guard let ref = document.referenceImages.first(where: { $0.id == refID }) else { return nil }
            let url = bundleURL.appending(path: "references/\(ref.filename)")
            return try? Data(contentsOf: url)
        }

        generation.generate(
            prompt: prompt,
            negativePrompt: entry.generationNegativePrompt,
            seed: seed,
            configJSON: entry.generationConfigJSON,
            projectConfigJSON: document.defaultGenerationConfigJSON,
            projectID: document.id,
            entryID: entry.id,
            referenceImageData: refData,
            referenceImageIDs: entry.referenceImageIDs,
            macros: document.macros
        )
    }

    private func loadTemplate(_ template: Template, replace: Bool) {
        if replace {
            for entry in document.entries {
                for image in entry.images {
                    let imageURL = bundleURL.appending(path: "images/\(image.filename)")
                    try? FileManager.default.removeItem(at: imageURL)
                }
            }
            document.entries.removeAll()
        }

        let startPosition = (document.entries.map(\.position).max() ?? 0) + 1
        for (index, tp) in template.prompts.sorted(by: { $0.order < $1.order }).enumerated() {
            let savedName = tp.entryName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let promptPrefix = String(tp.text.prefix(30)).trimmingCharacters(in: .whitespaces)
            let name: String
            if !savedName.isEmpty {
                name = savedName
            } else {
                name = promptPrefix.isEmpty ? "Entry \(startPosition + index)" : promptPrefix
            }
            var entry = EntryDocument(
                name: name,
                position: startPosition + index,
                defaultConfigJSON: document.defaultGenerationConfigJSON
            )
            entry.generationPrompt = tp.text
            document.entries.append(entry)
        }
        let added = MacroExpander.addStubs(for: template.prompts.map(\.text), to: &document.macros)
        if !added.isEmpty {
            let list = added.map { "<\($0)>" }.joined(separator: ", ")
            macroStubNotice = "The template references \(added.count) macro\(added.count == 1 ? "" : "s") this project didn't have: \(list). Fill them in on the Macros tab."
        }
        onChanged()
    }

    private func addEntry() {
        let position = document.entries.count + 1
        let entry = EntryDocument(
            name: "Entry \(position)",
            position: position,
            defaultConfigJSON: document.defaultGenerationConfigJSON
        )
        document.entries.append(entry)
        onChanged()
    }

    private func deleteEntry(id: UUID) {
        // Remove image files
        if let entry = document.entries.first(where: { $0.id == id }) {
            for image in entry.images {
                let imageURL = bundleURL.appending(path: "images/\(image.filename)")
                try? FileManager.default.removeItem(at: imageURL)
            }
        }
        document.entries.removeAll { $0.id == id }
        reindexPositions()
        onChanged()
    }

    private func toggleExcluded(id: UUID) {
        guard let idx = document.entries.firstIndex(where: { $0.id == id }) else { return }
        document.entries[idx].isExcluded.toggle()
        onChanged()
    }

    private func sweepEntry(id: UUID) {
        guard let idx = document.entries.firstIndex(where: { $0.id == id }) else { return }
        for i in document.entries[idx].images.indices {
            if document.entries[idx].images[i].rank == .candidate {
                document.entries[idx].images[i].rank = .discarded
            }
        }
        onChanged()
    }

    private func handleRankChange(imageID: UUID, entryID: UUID, newRank: ImageRank) {
        guard let entryIdx = document.entries.firstIndex(where: { $0.id == entryID }) else { return }
        guard let imgIdx = document.entries[entryIdx].images.firstIndex(where: { $0.id == imageID }) else { return }

        let currentRank = document.entries[entryIdx].images[imgIdx].rank

        // Warn when discarding the final
        if newRank == .discarded && currentRank == .final {
            discardFinalAlert = DiscardFinalAlert(imageID: imageID, entryID: entryID)
            return
        }

        setRank(imageID: imageID, entryID: entryID, to: newRank)
    }

    private func setRank(imageID: UUID, entryID: UUID, to newRank: ImageRank) {
        guard let entryIdx = document.entries.firstIndex(where: { $0.id == entryID }) else { return }
        guard let imgIdx = document.entries[entryIdx].images.firstIndex(where: { $0.id == imageID }) else { return }

        // Promoting to final demotes the previous final to shortlist
        if newRank == .final {
            for i in document.entries[entryIdx].images.indices {
                if document.entries[entryIdx].images[i].rank == .final {
                    document.entries[entryIdx].images[i].rank = .shortlist
                }
            }
        }

        document.entries[entryIdx].images[imgIdx].rank = newRank
        onChanged()
    }

    private func refreshDrift() {
        let categories = (try? repo.allCategories()) ?? []
        let enabledCats: [TagCategory] = ProjectCategories.resolve(categories, order: document.categoryOrder, enabled: document.categoryEnabled)
            .filter(\.isEnabled)
        let allTags: [UUID: Tag] = categories.compactMap { cat in
            (try? repo.tags(in: cat.id))?.map { (cat.id, $0) }
        }
        .flatMap { $0 }
        .reduce(into: [UUID: Tag]()) { $0[$1.1.id] = $1.1 }

        var changed = false
        for index in document.entries.indices {
            let entry = document.entries[index]
            guard entry.isLocked, entry.captionMode == .tagged else {
                if entry.driftDetected {
                    document.entries[index].driftDetected = false
                    changed = true
                }
                continue
            }
            let domainAssignments = entry.assignments.map {
                TagAssignment(tagID: $0.tagID, selectionOrder: $0.selectionOrder)
            }
            let rendered = CaptionRenderer.render(
                assignments: domainAssignments, tags: allTags, categories: enabledCats
            )
            let drifted = (rendered != entry.lockedCaptionText)
            if entry.driftDetected != drifted {
                document.entries[index].driftDetected = drifted
                changed = true
            }
        }
        if changed { onChanged() }
    }

    private func emptyTrash() {
        for entryIdx in document.entries.indices {
            let discarded = document.entries[entryIdx].images.filter { $0.rank == .discarded }
            for image in discarded {
                let imageURL = bundleURL.appending(path: "images/\(image.filename)")
                try? FileManager.default.removeItem(at: imageURL)
            }
            document.entries[entryIdx].images.removeAll { $0.rank == .discarded }
        }
        onChanged()
    }

    private var trashCounts: (images: Int, entries: Int) {
        var images = 0
        var entries = 0
        for entry in document.entries {
            let count = entry.images.filter { $0.rank == .discarded }.count
            if count > 0 {
                images += count
                entries += 1
            }
        }
        return (images, entries)
    }

    /// Takes security-scoped access to the chosen folder and hands it to the import sheet.
    /// Access covers the folder's children and is released when the sheet goes away.
    ///
    /// A `false` return means the URL simply is not security-scoped, not that it is
    /// unreadable, so the import proceeds either way and only the matching stop is skipped.
    private func beginFolderImport(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        folderImportRequest = FolderImportRequest(url: url, isScoped: scoped)
    }

    /// Appends the imported entries in one pass. Image files are already on disk by now,
    /// so there is no window in which autosave could capture a half-built project.
    private func applyFolderImport(_ summary: FolderImporter.Summary) {
        let start = (document.entries.map(\.position).max() ?? 0) + 1
        document.entries.append(contentsOf: FolderImporter.makeEntries(
            from: summary.items,
            startPosition: start,
            defaultConfigJSON: document.defaultGenerationConfigJSON
        ))
        reindexPositions()
        onChanged()
    }

    private func importImages(_ urls: [URL], to entryID: UUID) {
        guard let entryIdx = document.entries.firstIndex(where: { $0.id == entryID }) else { return }
        let imagesDir = bundleURL.appending(path: "images")
        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)

        for url in urls {
            guard url.startAccessingSecurityScopedResource() else { continue }
            defer { url.stopAccessingSecurityScopedResource() }

            let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension
            let filename = "\(UUID().uuidString).\(ext)"
            let dest = imagesDir.appending(path: filename)

            do {
                try FileManager.default.copyItem(at: url, to: dest)
                let imageDoc = ImageDocument(filename: filename)
                document.entries[entryIdx].images.append(imageDoc)
            } catch {
                importError = "Failed to import \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
        onChanged()
    }

    private func setRankForSelection(imageID: UUID, entryID: UUID, rank: ImageRank) {
        // If the image is in the selection, apply to all selected
        if selectedImageIDs.contains(imageID) {
            applyRankToSelection(rank)
        } else {
            handleRankChange(imageID: imageID, entryID: entryID, newRank: rank)
        }
    }

    private func applyRankToSelection(_ rank: ImageRank) {
        for entryIdx in document.entries.indices {
            for imgIdx in document.entries[entryIdx].images.indices {
                let img = document.entries[entryIdx].images[imgIdx]
                guard selectedImageIDs.contains(img.id) else { continue }

                if rank == .final {
                    // Demote existing final in this entry
                    for i in document.entries[entryIdx].images.indices {
                        if document.entries[entryIdx].images[i].rank == .final {
                            document.entries[entryIdx].images[i].rank = .shortlist
                        }
                    }
                }
                document.entries[entryIdx].images[imgIdx].rank = rank
            }
        }
        selectedImageIDs.removeAll()
        onChanged()
    }

    private func insertEntry(before id: UUID) {
        guard let idx = document.entries.firstIndex(where: { $0.id == id }) else { return }
        let entry = EntryDocument(name: "Entry \(document.entries.count + 1)", position: 0, defaultConfigJSON: document.defaultGenerationConfigJSON)
        document.entries.insert(entry, at: idx)
        reindexPositions()
        onChanged()
    }

    private func insertEntry(after id: UUID) {
        guard let idx = document.entries.firstIndex(where: { $0.id == id }) else { return }
        let entry = EntryDocument(name: "Entry \(document.entries.count + 1)", position: 0, defaultConfigJSON: document.defaultGenerationConfigJSON)
        document.entries.insert(entry, at: idx + 1)
        reindexPositions()
        onChanged()
    }

    private func moveEntries(from source: IndexSet, to destination: Int) {
        document.entries.move(fromOffsets: source, toOffset: destination)
        reindexPositions()
        onChanged()
    }

    private func cloneImageToEntry(imageID: UUID, entryID: UUID) {
        guard let entryIdx = document.entries.firstIndex(where: { $0.id == entryID }),
              let imgIdx = document.entries[entryIdx].images.firstIndex(where: { $0.id == imageID }),
              let provenance = document.entries[entryIdx].images[imgIdx].provenance
        else { return }

        // Name from prompt prefix or fallback
        let promptPrefix = String(provenance.prompt.prefix(30)).trimmingCharacters(in: .whitespaces)
        let name = promptPrefix.isEmpty ? "Entry \(document.entries.count + 1)" : promptPrefix

        var entry = EntryDocument(
            name: name,
            position: document.entries.count + 1,
            defaultConfigJSON: provenance.configJSON ?? document.defaultGenerationConfigJSON
        )
        entry.generationPrompt = provenance.editablePrompt
        entry.generationNegativePrompt = provenance.editableNegativePrompt
        entry.generationConfigJSON = provenance.configJSON ?? document.defaultGenerationConfigJSON
        entry.referenceImageIDs = provenance.referenceImageIDs ?? []
        entry.useCustomSeed = true
        entry.generationSeed = provenance.seed

        // Copy image file
        let sourceFilename = document.entries[entryIdx].images[imgIdx].filename
        let sourceURL = bundleURL.appending(path: "images/\(sourceFilename)")
        let ext = (sourceFilename as NSString).pathExtension.isEmpty ? "png" : (sourceFilename as NSString).pathExtension
        let newFilename = "\(UUID().uuidString).\(ext)"
        let destURL = bundleURL.appending(path: "images/\(newFilename)")

        do {
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            let imageDoc = ImageDocument(filename: newFilename, provenance: provenance)
            entry.images.append(imageDoc)
        } catch {
            importError = "Failed to clone image: \(error.localizedDescription)"
            return
        }

        document.entries.append(entry)
        onChanged()
    }

    private func addImageToReferences(imageID: UUID, entryID: UUID) {
        guard let entryIdx = document.entries.firstIndex(where: { $0.id == entryID }),
              let imgIdx = document.entries[entryIdx].images.firstIndex(where: { $0.id == imageID })
        else { return }

        let filename = document.entries[entryIdx].images[imgIdx].filename
        let sourceURL = bundleURL.appending(path: "images/\(filename)")
        guard let data = try? Data(contentsOf: sourceURL) else { return }

        // Deduplicate on content hash
        let hash = SHA256.hash(data: data).compactMap { String(format: "%02x", $0) }.joined()
        if document.referenceImages.contains(where: { $0.contentHash == hash }) {
            return // silently skip duplicate
        }

        let refsDir = bundleURL.appending(path: "references")
        try? FileManager.default.createDirectory(at: refsDir, withIntermediateDirectories: true)

        let ext = (filename as NSString).pathExtension.isEmpty ? "png" : (filename as NSString).pathExtension
        let newFilename = "\(UUID().uuidString).\(ext)"
        let destURL = refsDir.appending(path: newFilename)

        do {
            try data.write(to: destURL)
            let refDoc = ReferenceImageDocument(filename: newFilename, contentHash: hash)
            document.referenceImages.append(refDoc)
            onChanged()
        } catch {
            importError = "Failed to add to references: \(error.localizedDescription)"
        }
    }

    private func recallSettings(imageID: UUID, entryID: UUID) {
        guard let entryIdx = document.entries.firstIndex(where: { $0.id == entryID }),
              let imgIdx = document.entries[entryIdx].images.firstIndex(where: { $0.id == imageID }),
              let provenance = document.entries[entryIdx].images[imgIdx].provenance
        else { return }

        document.entries[entryIdx].generationPrompt = provenance.editablePrompt
        document.entries[entryIdx].generationNegativePrompt = provenance.editableNegativePrompt
        document.entries[entryIdx].generationSeed = provenance.seed
        document.entries[entryIdx].useCustomSeed = true
        if let configJSON = provenance.configJSON {
            document.entries[entryIdx].generationConfigJSON = configJSON
        }
        if let refIDs = provenance.referenceImageIDs {
            document.entries[entryIdx].referenceImageIDs = refIDs
        }
        onChanged()
    }

    private func exportImages(_ imageIDs: Set<UUID>, fromEntryID: UUID? = nil) {
        // Resolve file URLs for all requested images
        var fileURLs: [URL] = []
        for entry in document.entries {
            for image in entry.images where imageIDs.contains(image.id) {
                fileURLs.append(bundleURL.appending(path: "images/\(image.filename)"))
            }
        }
        guard !fileURLs.isEmpty else { return }

        #if os(macOS)
        let panel = NSOpenPanel()
        panel.title = "Choose export folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let folder = panel.url else { return }
            for fileURL in fileURLs {
                let dest = folder.appending(path: fileURL.lastPathComponent)
                try? FileManager.default.copyItem(at: fileURL, to: dest)
            }
        }
        #else
        // iOS: use share sheet via UIActivityViewController
        let controller = UIActivityViewController(activityItems: fileURLs, applicationActivities: nil)
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root = scene.keyWindow?.rootViewController {
            root.present(controller, animated: true)
        }
        #endif
    }

    /// Where the entry being dragged would move to if dropped at `edge` of `targetID`, or nil
    /// when nothing is being dragged or the drop would leave the order unchanged.
    private func reorderDestination(onto targetID: UUID, edge: EntryReorder.Edge) -> (from: Int, to: Int)? {
        guard let draggingEntryID,
              let from = document.entries.firstIndex(where: { $0.id == draggingEntryID }),
              let target = document.entries.firstIndex(where: { $0.id == targetID }),
              let to = EntryReorder.destination(moving: from, to: target, edge: edge)
        else { return nil }
        return (from, to)
    }

    private func moveDraggedEntry(onto targetID: UUID, edge: EntryReorder.Edge) {
        defer { draggingEntryID = nil; dropIndicator = nil }
        guard let move = reorderDestination(onto: targetID, edge: edge) else { return }
        document.entries.move(fromOffsets: IndexSet(integer: move.from), toOffset: move.to)
        reindexPositions()
        onChanged()
    }

    private func reindexPositions() {
        for i in document.entries.indices {
            document.entries[i].position = i + 1
        }
    }

}

// MARK: - Entry Row

private struct EntryRow: View {
    /// Dims the header of an entry excluded from the dataset; its image strip is left alone.
    static let excludedOpacity = 0.5

    struct PixelSize: Equatable {
        let width: Int
        let height: Int
    }

    /// The final image's pixel size, for the ratio and megapixels in the header.
    @State private var finalSize: PixelSize?
    let entry: EntryDocument
    /// Set when the "highlight missing" category is selected and this entry lacks it.
    let missingCategoryName: String?
    let bundleURL: URL
    let visibleRanks: Set<ImageRank>
    let thumbnailSize: CGFloat
    let captionPreview: String
    @Binding var selectedImageIDs: Set<UUID>
    @Environment(GenerationService.self) private var generation
    let onImport: () -> Void
    let onCaption: () -> Void
    let onEditGeneration: () -> Void
    let onGenerate: () -> Void
    let onSweep: () -> Void
    let onToggleExcluded: () -> Void
    let onInsertBefore: () -> Void
    let onInsertAfter: () -> Void
    let onSetRank: (UUID, ImageRank) -> Void
    let onDeleteEntry: () -> Void
    let onDoubleTapImage: (UUID) -> Void
    let onSelectImage: (UUID, ImageClickModifiers) -> Void
    let onCloneToEntry: (UUID) -> Void
    let onAddToReferences: (UUID) -> Void
    let onRecallSettings: (UUID) -> Void
    let onExport: (UUID) -> Void
    let onDragStarted: () -> Void

    private var visibleImages: [ImageDocument] {
        entry.images.filter { visibleRanks.contains($0.rank) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            entryHeader
                .frame(width: 512)
                .padding(8)
            Divider()
            imageStrip
                .padding(.vertical, 4)
        }
        .background(.background)
        .overlay {
            if missingCategoryName != nil {
                Color.orange.opacity(0.08)
                    .allowsHitTesting(false)
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.orange, lineWidth: 2)
                    .padding(1)
                    .allowsHitTesting(false)
            }
        }
    }

    private var entryHeader: some View {
        HStack(alignment: .top, spacing: 8) {
            dragHandle

            // Right: vertical icon buttons. Kept outside the draggable area: inside it, a
            // click-and-hold on a button starts dragging the entry instead of pressing it.
            entryButtons
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .font(.system(size: 16))
                .frame(width: 100, height:120)
            
        }
        .padding()
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(.thickMaterial, lineWidth: 2)
        )
        .contentShape(Rectangle())
        .contextMenu {
            Button("Generate", systemImage: "sparkles", action: onGenerate)
                .disabled(!generation.isConnected)
            Button("Sweep candidates", systemImage: "wind", action: onSweep)
            Divider()
            Button("Insert entry before", systemImage: "arrow.up", action: onInsertBefore)
            Button("Insert entry after", systemImage: "arrow.down", action: onInsertAfter)
            Divider()
            Button("Add images...", systemImage: "photo.badge.plus", action: onImport)
            Divider()
            if entry.isExcluded {
                Button("Include in dataset", systemImage: "checkmark.circle", action: onToggleExcluded)
            } else {
                Button("Exclude from dataset", systemImage: "nosign", action: onToggleExcluded)
            }
            Divider()
            Button("Delete entry", systemImage: "trash", role: .destructive, action: onDeleteEntry)
        }
    }

    /// Thumbnail, name and caption: the part of the header that drags to reorder.
    private var dragHandle: some View {
        HStack(alignment: .top, spacing: 8) {
            // Final image thumbnail
            finalThumbnail
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .opacity(entry.isExcluded ? Self.excludedOpacity : 1)
                .contentShape(RoundedRectangle(cornerRadius: 4))
                .onTapGesture(count: 2) {
                    // The viewer holds only images of visible ranks.
                    if let finalImage = entry.finalImage, visibleRanks.contains(.final) {
                        onDoubleTapImage(finalImage.id)
                    }
                }

            // Center: name, caption, count
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(String(format: "%03d", entry.position))
                        .font(.system(.headline, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(entry.name)
                        .font(.subheadline.weight(.heavy))
                        .lineLimit(1)
                        .opacity(entry.isExcluded ? Self.excludedOpacity : 1)
                }

                Text(captionPreview)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .opacity(entry.isExcluded ? Self.excludedOpacity : 1)

                HStack(spacing: 6) {
                    Label("\(entry.activeImageCount)", systemImage: "photo")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    if let finalSize {
                        Label(ImageSize.summary(width: finalSize.width, height: finalSize.height),
                              systemImage: "aspectratio")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .help("Final image: \(finalSize.width) × \(finalSize.height) pixels")
                    }
                    if entry.isExcluded {
                        Text("Excluded")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.2), in: Capsule())
                            .help("Kept in the project, but left out of finals-only exports, the audit and bulk captioning")
                    }
                    if entry.isLocked {
                        Label("Locked", systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if entry.driftDetected {
                        Label("Drifted", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if let missingCategoryName {
                        Text("No \(missingCategoryName)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.orange, in: Capsule())
                    }
                }
            }

            Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
        .task(id: entry.finalImage?.filename) { await loadFinalSize() }
        .onDrag {
            onDragStarted()
            return NSItemProvider(object: entry.id.uuidString as NSString)
        } preview: {
            dragGhost
        }
    }

    /// What follows the pointer while the entry is dragged: a compact copy of the header.
    private var dragGhost: some View {
        HStack(spacing: 10) {
            finalThumbnail
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(String(format: "%03d", entry.position))
                        .font(.system(.headline, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(entry.name)
                        .font(.subheadline.weight(.heavy))
                        .lineLimit(1)
                }
                Text(captionPreview)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(width: 360, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1))
    }

    private var entryButtons: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Button(action: onEditGeneration) {
                    Label("Generation settings", systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity, minHeight: 24)
                }
                .help("Generation settings")
                
                Button(action: onCaption) {
                    Label("Caption", systemImage: "text.bubble")
                        .frame(maxWidth: .infinity, minHeight: 24)
                }
                .help("Edit caption")
            }
            
            HStack(spacing: 4) {
                Button(action: onImport) {
                    Label("Add images", systemImage: "photo.badge.plus")
                        .frame(maxWidth: .infinity, minHeight: 24)
                }
                .help("Import images")
                
                
                Button(action: onSweep) {
                    Label("Sweep", systemImage: "wind")
                        .frame(maxWidth: .infinity, minHeight: 24)
                }
                .help("Sweep candidates")
            }
                

            Button(action: onGenerate) {
                Label("Generate", systemImage: "sparkles")
                    .foregroundStyle(.blue)
                    .frame(maxWidth: .infinity, minHeight: 24)
            }
            .disabled(!generation.isConnected)
            .help("Generate one image")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .font(.system(size: 20))
    }
   

    /// Reads the final's pixel size from its file header, off the main actor.
    private func loadFinalSize() async {
        guard let finalImage = entry.finalImage else {
            finalSize = nil
            return
        }
        let url = bundleURL.appending(path: "images/\(finalImage.filename)")
        let size = await Task.detached { ImageSize.pixelSize(of: url) }.value
        guard !Task.isCancelled else { return }
        finalSize = size.map { PixelSize(width: $0.width, height: $0.height) }
    }

    @ViewBuilder
    private var finalThumbnail: some View {
        if let finalImg = entry.finalImage {
            let imageURL = bundleURL.appending(path: "images/\(finalImg.filename)")
            ThumbnailView(url: imageURL, size: 44)
        } else {
            Rectangle()
                .fill(Color.gray.opacity(0.15))
                .overlay {
                    Image(systemName: "photo")
                        .font(.caption)
                        .foregroundStyle(.quaternary)
                }
        }
    }

    private var imageStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 4) {
                    ForEach(visibleImages) { image in
                        ImageThumbnail(
                            image: image,
                            bundleURL: bundleURL,
                            size: thumbnailSize,
                            isSelected: selectedImageIDs.contains(image.id),
                            onTap: { onSelectImage(image.id, $0) },
                            onDoubleTap: { onDoubleTapImage(image.id) },
                            onSetRank: { rank in onSetRank(image.id, rank) },
                            onCloneToEntry: { onCloneToEntry(image.id) },
                            onAddToReferences: { onAddToReferences(image.id) },
                            onRecallSettings: { onRecallSettings(image.id) },
                            onExport: { onExport(image.id) }
                        )
                        .id(image.id)
                    }
                }
                .padding(.horizontal, 4)
            }
            // Keeps a single selected image in view, e.g. after moving with the arrow keys.
            .onChange(of: selectedImageIDs) { _, selection in
                guard selection.count == 1, let id = selection.first,
                      visibleImages.contains(where: { $0.id == id }) else { return }
                proxy.scrollTo(id)
            }
        }
    }
}

// MARK: - Image Thumbnail

private struct ImageThumbnail: View {
    let image: ImageDocument
    let bundleURL: URL
    let size: CGFloat
    let isSelected: Bool
    let onTap: (ImageClickModifiers) -> Void
    let onDoubleTap: () -> Void
    let onSetRank: (ImageRank) -> Void
    let onCloneToEntry: () -> Void
    let onAddToReferences: () -> Void
    let onRecallSettings: () -> Void
    let onExport: () -> Void

    @State private var lastTapTime = Date.distantPast

    private var imageURL: URL {
        bundleURL.appending(path: "images/\(image.filename)")
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // preview image
            loadedImage
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.accentColor, lineWidth: isSelected ? 3 : 0)
                )
            
            // rank icon
            if let icon = image.rank.badgeIcon {
                Image(systemName: icon)
                    .font(.caption)
                    .padding(4)
                    .background(.ultraThinMaterial, in: Circle())
                    .foregroundStyle(image.rank == .final ? .yellow : .secondary)
                    .padding(4)
            }
        }
        #if os(macOS)
        .onTapGesture {
            let now = Date()
            if now.timeIntervalSince(lastTapTime) < 0.3 {
                onDoubleTap()
                lastTapTime = .distantPast
            } else {
                let flags = NSEvent.modifierFlags
                onTap(ImageClickModifiers(command: flags.contains(.command), shift: flags.contains(.shift)))
                lastTapTime = now
            }
        }
        .contextMenu {
            ForEach(ImageRank.allCases, id: \.self) { rank in
                if rank != image.rank {
                    Button {
                        onSetRank(rank)
                    } label: {
                        if let icon = rank.badgeIcon {
                            Label(rank.label, systemImage: icon)
                        } else {
                            Text(rank.label)
                        }
                    }
                }
            }
            if image.provenance != nil {
                Divider()
                Button("Recall settings", systemImage: "arrow.counterclockwise") { onRecallSettings() }
                Button("Clone to new entry", systemImage: "doc.on.doc") { onCloneToEntry() }
                Button("Add to references", systemImage: "photo.on.rectangle") { onAddToReferences() }
            }
            Divider()
            Button("Export image", systemImage: "square.and.arrow.up") { onExport() }
        }
        #else
        .onTapGesture {
            let now = Date()
            if now.timeIntervalSince(lastTapTime) < 0.3 {
                onDoubleTap()
                lastTapTime = .distantPast
            } else {
                onTap(ImageClickModifiers())
                lastTapTime = now
            }
        }
        .onLongPressGesture {
            onTap(ImageClickModifiers(command: true))
        }
        #endif
    }

    private var loadedImage: some View {
        ThumbnailView(url: imageURL, size: size)
    }
}

// MARK: - Generate Unfilled Button

struct GenerateUnfilledButton: View {
    @Binding var count: Int
    var unfilledCount: Int
    var disabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button {
                if count > 1 { count -= 1 }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .disabled(count <= 1 || disabled)
            .opacity(count > 1 && !disabled ? 1.0 : 0.4)

            Button(action: action) {
                HStack(spacing: 4) {
                    Label("Generate", systemImage: "sparkles")
                    Text("\(unfilledCount)")
                        .monospacedDigit()
                    if count > 1 {
                        Text("×\(count)")
                            .monospacedDigit()
                            .fontWeight(.bold)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(.white.opacity(0.25)))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.red))
                .foregroundColor(.white)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(disabled)

            Button {
                if count < 50 { count += 1 }
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .disabled(count >= 50 || disabled)
            .opacity(count < 50 && !disabled ? 1.0 : 0.4)
        }
        .foregroundColor(.red)
        .opacity(disabled ? 0.6 : 1.0)
    }
}

// MARK: - Save Template Sheet

private struct SaveTemplateSheet: View {
    let entries: [EntryDocument]
    let projectName: String
    let templateManager: TemplateManager
    @Environment(\.dismiss) private var dismiss
    @State private var templateName = ""

    var body: some View {
        VStack(spacing: 16) {
            Text("Save as template")
                .font(.headline)

            TextField("Template name", text: $templateName)
                .textFieldStyle(.roundedBorder)

            Text("This will save \(entries.count) entr\(entries.count == 1 ? "y" : "ies") as a reusable template.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    saveTemplate()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(templateName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding()
        .frame(width: 350)
        .onAppear { templateName = projectName }
    }

    private func saveTemplate() {
        let prompts = entries.enumerated().map { index, entry in
            TemplatePrompt(
                id: UUID(),
                order: index,
                text: entry.generationPrompt,
                sourceSlotIndex: nil,
                generateCount: 1,
                entryName: entry.name
            )
        }
        let template = Template(
            id: UUID(),
            name: templateName.trimmingCharacters(in: .whitespaces),
            createdAt: Date(),
            prompts: prompts
        )
        templateManager.add(template)
    }
}

// MARK: - Load Template Sheet

private struct LoadTemplateSheet: View {
    let templateManager: TemplateManager
    let onLoad: (Template, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTemplateID: UUID?

    private var selectedTemplate: Template? {
        guard let id = selectedTemplateID else { return nil }
        return templateManager.templates.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Load template")
                .font(.headline)
                .padding()

            Divider()

            List(templateManager.templates, selection: $selectedTemplateID) { template in
                VStack(alignment: .leading, spacing: 2) {
                    Text(template.name)
                        .font(.headline)
                    HStack {
                        Text("\(template.prompts.count) prompt(s)")
                        Text("—")
                        Text(template.createdAt, style: .date)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .tag(template.id)
            }
            .frame(minHeight: 200)

            Divider()

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Replace entries") {
                    if let template = selectedTemplate {
                        onLoad(template, true)
                        dismiss()
                    }
                }
                .disabled(selectedTemplateID == nil)

                Button("Append entries") {
                    if let template = selectedTemplate {
                        onLoad(template, false)
                        dismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedTemplateID == nil)
            }
            .padding()
        }
        .frame(minWidth: 420, idealWidth: 500, minHeight: 350, idealHeight: 400)
    }
}

// MARK: - Alert Type

extension UUID: @retroactive Identifiable {
    public var id: UUID { self }
}

private enum FileImportMode {
    case images(entryID: UUID)
    case folder
}

private struct DiscardFinalAlert: Identifiable {
    let id = UUID()
    let imageID: UUID
    let entryID: UUID
}

// MARK: - Entry drop target

/// The insertion line shown while an entry is dragged: at one edge of one entry's row.
struct EntryDropIndicator: Equatable {
    var entryID: UUID
    var edge: EntryReorder.Edge
}

/// Makes an entry row a drop target for reordering: the top half of the row drops before the
/// entry, the bottom half after it, and an accent line marks the spot. Drops that would leave
/// the order unchanged show no line and do nothing.
private struct EntryDropTarget: ViewModifier {
    let entryID: UUID
    let draggingEntryID: UUID?
    @Binding var indicator: EntryDropIndicator?
    let destination: (EntryReorder.Edge) -> (from: Int, to: Int)?
    let perform: (EntryReorder.Edge) -> Void

    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .onDrop(of: [.plainText], delegate: EntryDropDelegate(
                entryID: entryID, draggingEntryID: draggingEntryID, height: height,
                indicator: $indicator, destination: destination, perform: perform
            ))
            .overlay(alignment: indicator?.edge == .after ? .bottom : .top) {
                if let indicator, indicator.entryID == entryID {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(height: 3)
                        .padding(.horizontal, 4)
                        .allowsHitTesting(false)
                }
            }
    }
}

private struct EntryDropDelegate: DropDelegate {
    let entryID: UUID
    let draggingEntryID: UUID?
    let height: CGFloat
    @Binding var indicator: EntryDropIndicator?
    let destination: (EntryReorder.Edge) -> (from: Int, to: Int)?
    let perform: (EntryReorder.Edge) -> Void

    private func edge(_ info: DropInfo) -> EntryReorder.Edge {
        info.location.y < height / 2 ? .before : .after
    }

    func validateDrop(info: DropInfo) -> Bool {
        draggingEntryID != nil && info.hasItemsConforming(to: [.plainText])
    }

    func dropEntered(info: DropInfo) { _ = dropUpdated(info: info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let edge = edge(info)
        guard destination(edge) != nil else {
            // Still answer .move: a row that answers .cancel stops receiving updates until the
            // pointer leaves it, so the line would never appear in its other half.
            if indicator?.entryID == entryID { indicator = nil }
            return DropProposal(operation: .move)
        }
        let new = EntryDropIndicator(entryID: entryID, edge: edge)
        if indicator != new { indicator = new }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if indicator?.entryID == entryID { indicator = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        let edge = edge(info)
        indicator = nil
        guard let expected = draggingEntryID, destination(edge) != nil,
              let provider = info.itemProviders(for: [.plainText]).first
        else { return false }
        // Confirm the drag carries this entry, so a stray text drag can't move anything.
        _ = provider.loadObject(ofClass: String.self) { string, _ in
            guard string == expected.uuidString else { return }
            Task { @MainActor in perform(edge) }
        }
        return true
    }
}
