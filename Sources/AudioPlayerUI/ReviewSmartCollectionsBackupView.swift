import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct ReviewSmartCollectionsBackupView: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel
    let onClose: () -> Void

    @State private var confirmingReplacement = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Smart Collections Backup", systemImage: "externaldrive")
                    .font(.title3.bold())
                Spacer()
                Button("Undo Last Change") {
                    _ = library.undoSmartCollectionsImport()
                }
                .disabled(!library.canChange || replay.undoStack.isEmpty)
                .accessibilityIdentifier("reviewSmartCollectionBackupUndo")
                Button("Redo") {
                    _ = library.redoSmartCollectionsImport()
                }
                .disabled(!library.canChange || replay.redoStack.isEmpty)
                .accessibilityIdentifier("reviewSmartCollectionBackupRedo")
            }

            HStack(spacing: 10) {
                Button {
                    exportFile()
                } label: {
                    Label("Export Backup…", systemImage: "square.and.arrow.up")
                }
                .disabled(!library.canExportSmartCollections)
                .accessibilityIdentifier("reviewSmartCollectionExportButton")

                Button {
                    importFile()
                } label: {
                    Label("Choose Backup to Import…", systemImage: "square.and.arrow.down")
                }
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewSmartCollectionImportButton")

                Spacer()
                Text("\(library.smartCollections.count) saved")
                    .foregroundColor(.secondary)
            }

            Text("Backups contain saved searches, filters, tags, and sort orders. Clips, playlists, and audio are not changed.")
                .font(.caption)
                .foregroundColor(.secondary)

            Divider()

            if let preview = library.smartCollectionsImportPreview {
                previewContent(preview)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("Choose a backup to preview its collections before importing.")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
            }

            if let error = library.smartCollectionsBackupError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("reviewSmartCollectionBackupError")
            }
            if let status = library.smartCollectionsBackupStatus {
                Label(status, systemImage: "checkmark.circle")
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("reviewSmartCollectionBackupStatus")
            }

            Divider()
            HStack {
                if library.smartCollectionsImportPreview != nil {
                    Button("Cancel Import") {
                        library.cancelSmartCollectionsImport()
                    }
                    .accessibilityIdentifier("reviewSmartCollectionCancelImport")
                }
                Spacer()
                Button("Close") {
                    library.cancelSmartCollectionsImport()
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                if library.smartCollectionsImportPreview != nil {
                    Button(library.smartCollectionsImportMode == .replaceAll ? "Replace All Collections" : "Import Collections") {
                        if library.smartCollectionsImportMode == .replaceAll {
                            confirmingReplacement = true
                        } else {
                            _ = library.applySmartCollectionsImport()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!library.canApplySmartCollectionsImport(library.smartCollectionsImportMode))
                    .accessibilityIdentifier("reviewSmartCollectionApplyImport")
                }
            }
        }
        .padding(20)
        .frame(minWidth: 620, idealWidth: 680, minHeight: 460, idealHeight: 560)
        .alert("Replace all smart collections?", isPresented: $confirmingReplacement) {
            Button("Replace All", role: .destructive) {
                _ = library.applySmartCollectionsImport(mode: .replaceAll)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your current smart collections will be replaced by this backup. You can undo this change.")
        }
    }

    private func previewContent(_ preview: ReviewSmartCollectionImportPreview) -> some View {
        let mode = library.smartCollectionsImportMode
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(library.smartCollectionsImportName)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text("Exported \(preview.backup.exportedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            HStack(spacing: 8) {
                countCard("New", count: preview.added.count, id: "new")
                countCard("Conflicts", count: preview.conflicts.count, id: "conflicts")
                countCard("Unchanged", count: preview.unchanged.count, id: "unchanged")
                countCard("Missing Tags", count: preview.withMissingTags.count, id: "missingTags")
            }

            Picker("Import Mode", selection: $library.smartCollectionsImportMode) {
                ForEach(ReviewSmartCollectionImportMode.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .accessibilityIdentifier("reviewSmartCollectionImportMode")
            Text(mode.explanation)
                .font(.caption)
                .foregroundColor(.secondary)

            if library.smartCollectionsImportIsStale {
                HStack {
                    Label("Your library changed after this preview.", systemImage: "arrow.triangle.2.circlepath")
                        .foregroundColor(.orange)
                    Spacer()
                    Button("Refresh Preview") {
                        _ = library.refreshSmartCollectionsImport()
                    }
                }
                .font(.caption)
            }
            if preview.exceedsLimit(for: mode) {
                Label("This mode would exceed the limit of 100 smart collections.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundColor(.orange)
            } else if !preview.changesCollections(for: mode) {
                Text("This import mode does not change your smart collections.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if !library.canChange {
                Text("Save or cancel your current edits before importing.")
                    .font(.caption)
                    .foregroundColor(.orange)
            }
            if !preview.withMissingTags.isEmpty {
                Text("Map missing tags to tags in your library, remove those tag filters, or keep the original tags.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !library.smartCollectionImportTagIssues.isEmpty || !library.smartCollectionImportScopeIssues.isEmpty {
                        ReviewSmartCollectionsRemappingView(replay: replay, library: library, preview: preview)
                    }
                    if preview.entries.isEmpty {
                        Text("This backup contains no smart collections.")
                            .foregroundColor(.secondary)
                    }
                    ForEach(preview.entries) { entry in
                        entryRow(entry, mode: mode)
                        Divider()
                    }
                    if mode == .replaceAll && !preview.removedByReplacement.isEmpty {
                        Text("Collections to Remove (\(preview.removedByReplacement.count))")
                            .font(.subheadline.bold())
                            .foregroundColor(.red)
                        ForEach(preview.removedByReplacement) { collection in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(collection.name)
                                Text(library.smartCollectionSummary(collection))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 140, maxHeight: .infinity)
            .accessibilityIdentifier("reviewSmartCollectionImportPreview")
        }
    }

    private func countCard(_ title: String, count: Int, id: String) -> some View {
        VStack(spacing: 3) {
            Text(String(count))
                .font(.title3.bold())
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reviewSmartCollectionPreview-" + id)
    }

    private func entryRow(_ entry: ReviewSmartCollectionImportEntry, mode: ReviewSmartCollectionImportMode) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(entry.incoming.name).font(.subheadline.bold())
                Spacer()
                Text(actionTitle(entry, mode: mode))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if entry.kind == .conflict, let existing = entry.existing {
                Text("Current: " + existing.name + " — " + library.smartCollectionSummary(existing))
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("Backup: " + library.smartCollectionSummary(entry.incoming))
                    .font(.caption)
            } else {
                Text(library.smartCollectionSummary(entry.incoming))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if !entry.missingTags.isEmpty {
                warning("Missing tags: " + entry.missingTags.map { "#" + $0 }.joined(separator: ", "))
            }
            if entry.missingPlaylist {
                warning("The playlist used by this collection is not in your library")
            }
            if entry.missingEpisode {
                warning("The episode used by this collection is not in your library")
            }
            if let message = library.smartCollectionImportWarning(entry) {
                warning(message)
            }
            if let original = library.smartCollectionsImportPreview?.sourceBackup.collections.first(where: { $0.id == entry.id }),
               original.query != entry.incoming.query {
                Label("Repaired for this import", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundColor(.green)
            }
            Text(matchingClipsText(entry))
                .font(.caption)
                .foregroundColor(.secondary)
                .accessibilityIdentifier("reviewSmartCollectionPreviewMatches-" + entry.id.uuidString)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func matchingClipsText(_ entry: ReviewSmartCollectionImportEntry) -> String {
        let matches = replay.saved.smartCollectionImportMatchCount(entry.incoming, at: replay.now)
        return "\(matches) matching \(matches == 1 ? "clip" : "clips")"
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundColor(.orange)
    }

    private func actionTitle(_ entry: ReviewSmartCollectionImportEntry, mode: ReviewSmartCollectionImportMode) -> String {
        switch entry.kind {
        case .added:
            return "Add"
        case .unchanged:
            return "Unchanged"
        case .conflict:
            return mode == .keepExisting ? "Keep Existing" : "Overwrite"
        }
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = library.suggestedSmartCollectionsExportName
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            _ = library.exportSmartCollections(to: url)
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        if panel.runModal() == .OK, let url = panel.url {
            _ = library.loadSmartCollectionsImport(from: url)
        }
    }
}
