import SwiftUI
import TaggingCore

struct ExportDialogView: View {
    @Binding var document: ProjectDocument
    let bundleURL: URL
    let onChanged: () -> Void

    @Environment(TagRepository.self) private var repo
    @Environment(\.dismiss) private var dismiss

    @State private var baseName: String
    @State private var scope: ExportScope = .finalsOnly
    @State private var includeCaptions: Bool
    @State private var result: ExportResult?
    @State private var showingDirectoryPicker = false
    @State private var errorMessage: String?

    init(document: Binding<ProjectDocument>, bundleURL: URL, onChanged: @escaping () -> Void) {
        self._document = document
        self.bundleURL = bundleURL
        self.onChanged = onChanged
        let defaultName = document.wrappedValue.lastExportBaseName
            ?? ExportManager.sanitizeBaseName(document.wrappedValue.name)
        self._baseName = State(initialValue: defaultName)
        self._includeCaptions = State(initialValue: document.wrappedValue.exportCaptions)
    }

    private var sanitizedName: String {
        ExportManager.sanitizeBaseName(baseName)
    }

    /// What the chosen scope will export, and why the other entries are left out.
    private var exportSummary: String {
        let skipsExcluded = ExportManager.skipsExcluded(scope)
        let excluded = skipsExcluded ? document.entries.filter(\.isExcluded).count : 0
        let considered = document.entries.filter { !($0.isExcluded && skipsExcluded) }
        let noFinal = considered.filter { $0.finalImage == nil }.count
        let exported = considered.count - noFinal
        var text = "\(exported) of \(document.entries.count) entries will be exported."
        var parts: [String] = []
        if noFinal > 0 { parts.append("\(noFinal) \(noFinal == 1 ? "has" : "have") no final image") }
        if excluded > 0 { parts.append("\(excluded) excluded from the dataset") }
        if !parts.isEmpty { text += " Skipping " + parts.joined(separator: ", ") + "." }
        return text
    }

    var body: some View {
        NavigationStack {
            if let result {
                reportView(result)
            } else {
                exportForm
            }
        }
        .frame(minWidth: 420, minHeight: 300)
    }

    // MARK: - Export Form

    private var exportForm: some View {
        Form {
            Section("Export settings") {
                TextField("Base name", text: $baseName)
                Picker("Scope", selection: $scope) {
                    ForEach(ExportScope.allCases, id: \.self) { s in
                        Text(s.label).tag(s)
                    }
                }
                Toggle("Export captions", isOn: $includeCaptions)
            }
            Section("Preview") {
                if !sanitizedName.isEmpty {
                    Text("\(sanitizedName)_001.png")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if includeCaptions {
                        Text("\(sanitizedName)_001.txt")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Enter a base name")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Text(exportSummary)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Export")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Export...") { pickDirectory() }
                    .disabled(sanitizedName.isEmpty)
            }
        }
        .alert("Export error", isPresented: .init(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Report

    private func reportView(_ result: ExportResult) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.largeTitle)
                .foregroundStyle(.green)
            Text("Export complete")
                .font(.headline)
            Text("\(result.exportedEntries) entr\(result.exportedEntries == 1 ? "y" : "ies") exported, \(result.exportedImages) images, \(result.exportedCaptions) captions.")
            if !includeCaptions {
                Text("Captions were not exported.")
                    .foregroundStyle(.secondary)
            }
            if result.excludedEntries > 0 {
                Text("\(result.excludedEntries) entr\(result.excludedEntries == 1 ? "y" : "ies") excluded from the dataset.")
                    .foregroundStyle(.secondary)
            }
            if result.skippedEntries > 0 {
                Text("\(result.skippedEntries) entr\(result.skippedEntries == 1 ? "y" : "ies") skipped (no final image).")
                    .foregroundStyle(.secondary)
            }
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Export")
    }

    // MARK: - Actions

    private func pickDirectory() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export here"
        panel.message = "Choose a directory for the export"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        performExport(to: url)
        #endif
    }

    private func performExport(to directory: URL) {
        do {
            // Clear existing export if present
            try ExportManager.clearExistingExport(at: directory, baseName: baseName)

            // Resolve against the project: its order and enabled state, not the app defaults.
            let categories = ProjectCategories.resolve(
                try repo.allCategories(),
                order: document.categoryOrder,
                enabled: document.categoryEnabled
            )
            let tags = try repo.allTags()
            let tagDict = Dictionary(uniqueKeysWithValues: tags.map { ($0.id, $0) })

            let exportResult = try ExportManager.export(
                document: document,
                bundleURL: bundleURL,
                to: directory,
                baseName: baseName,
                scope: scope,
                includeCaptions: includeCaptions,
                categories: categories,
                allTags: tagDict
            )

            // Remember base name
            document.lastExportBaseName = baseName
            document.exportCaptions = includeCaptions
            onChanged()

            result = exportResult
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
