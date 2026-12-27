import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct ReviewNotesLibraryView: View {
    @ObservedObject var replay: ReviewReplayModel
    @StateObject private var library: ReviewNotesLibraryModel
    let onClose: () -> Void

    @State private var exportFormat: ReviewNotesFormat = .markdown
    @State private var showsCreate = false
    @State private var playlistTitle = ""
    @State private var showingCoverage = false
    @State private var showingDuplicates = false
    @State private var showingStudyPlanner = false
    @State private var showingTemplates = false
    @State private var showingAudit = false
    @State private var showingDigest = false
    @State private var showingAutoTag = false
    @State private var showingRelinking = false
    @State private var showingClipArchive = false
    @State private var showingSegments = false

    init(replay: ReviewReplayModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.onClose = onClose
        _library = StateObject(wrappedValue: ReviewNotesLibraryModel(replay: replay))
    }

    var body: some View {
        let results = library.results
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Review Notes Library", systemImage: "note.text").font(.title3.bold())
                    Text("Find and transfer your clip notes and memory cues across all review playlists.")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    showingCoverage = true
                } label: {
                    Label("Coverage", systemImage: "chart.bar.doc.horizontal")
                }
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewNotesCoverageButton")
                Button {
                    showingDuplicates = true
                } label: {
                    Label("Duplicates", systemImage: "square.on.square.intersection.dashed")
                }
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewNotesDuplicatesButton")
                Button {
                    showingStudyPlanner = true
                } label: {
                    Label("Plan Session", systemImage: "timer")
                }
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewNotesStudyPlannerButton")
                Button {
                    showingTemplates = true
                } label: {
                    Label("Templates", systemImage: "doc.text.below.ecg")
                }
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewNotesTemplatesButton")
                Button {
                    showingAudit = true
                } label: {
                    Label("Audit", systemImage: "checkmark.shield")
                }
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewNotesAuditButton")
                Button {
                    showingDigest = true
                } label: {
                    Label("Digest", systemImage: "doc.richtext")
                }
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewNotesDigestButton")
                Button {
                    showingAutoTag = true
                } label: {
                    Label("Auto-Tag", systemImage: "wand.and.stars")
                }
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewNotesAutoTagButton")
                Menu("More Tools") {
                    Button {
                        showingRelinking = true
                    } label: {
                        Label("Relink Episodes", systemImage: "link")
                    }
                    Button {
                        showingClipArchive = true
                    } label: {
                        Label("Clip Archive", systemImage: "archivebox")
                    }
                    Button {
                        showingSegments = true
                    } label: {
                        Label("Edit and Split Clips", systemImage: "scissors")
                    }
                }
                .fixedSize()
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewNotesMoreToolsMenu")
                Button("Back to Playlist") {
                    replay.endRecallPlayback()
                    onClose()
                }
                .disabled(replay.annotationDraft != nil)
            }
            ReviewSmartCollectionsView(replay: replay, library: library)
            filters
            ReviewNotesTagFilterBar(replay: replay, library: library)
            actions(results)
            ReviewNotesBatchTagBar(replay: replay, library: library)
            if let error = library.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { library.dismissError() }
                }
                .font(.callout)
            }
            if let status = library.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
                    .accessibilityIdentifier("reviewNotesLibraryStatus")
            }
            if showsCreate {
                createPlaylistBar
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if let draft = replay.annotationDraft {
                        editingPanel(draft)
                    }
                    if let preview = library.importPreview {
                        importPanel(preview)
                    }
                    if results.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").font(.title2).foregroundColor(.secondary)
                            Text(library.showingNewOnlyForSmartCollection
                                 ? "No new clips in this smart collection since the last check."
                                 : (replay.saved.playlists.allSatisfy { $0.clips.isEmpty }
                                    ? "Add clips to a review playlist to collect notes here."
                                    : "No clips match your search and filters."))
                                .foregroundColor(.secondary)
                            if library.showingNewOnlyForSmartCollection {
                                Button("Show All Matching Clips") {
                                    _ = library.toggleShowNewOnlyForActiveCollection()
                                }
                            } else if library.query.isFiltered {
                                Button("Clear Search and Filters") { library.resetFilters() }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(30)
                    } else {
                        ForEach(results) { entry in
                            row(entry)
                        }
                    }
                }
                .padding(.trailing, 4)
            }
        }
        .onChange(of: library.query) { _ in
            let visible = Set(library.results.map(\.id))
            library.selection.formIntersection(visible)
        }
        .sheet(isPresented: $showingCoverage) {
            ReviewNotesCoverageView(replay: replay, library: library) {
                showingCoverage = false
            }
        }
        .sheet(isPresented: $showingDuplicates) {
            ReviewDuplicateClipsView(replay: replay, library: library) {
                showingDuplicates = false
            }
        }
        .sheet(isPresented: $showingStudyPlanner) {
            ReviewStudySessionPlannerView(replay: replay, library: library) {
                showingStudyPlanner = false
            }
        }
        .sheet(isPresented: $showingTemplates) {
            ReviewNoteTemplatesView(replay: replay, library: library) {
                showingTemplates = false
            }
        }
        .sheet(isPresented: $showingAudit) {
            ReviewNotesAuditView(replay: replay, library: library) {
                showingAudit = false
            }
        }
        .sheet(isPresented: $showingDigest) {
            ReviewStudyDigestView(replay: replay, library: library) {
                showingDigest = false
            }
        }
        .sheet(isPresented: $showingAutoTag) {
            ReviewAutoTagRulesView(replay: replay, library: library) {
                showingAutoTag = false
            }
        }
        .sheet(isPresented: $showingSegments) {
            ReviewClipSegmentsView(replay: replay, library: library) {
                showingSegments = false
            }
        }
        .sheet(isPresented: $showingClipArchive) {
            ReviewClipArchiveView(replay: replay, library: library) {
                showingClipArchive = false
            }
        }
        .sheet(isPresented: $showingRelinking) {
            ReviewRelinkingView(replay: replay, library: library) {
                showingRelinking = false
            }
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("Search notes, tags, memory cues, clips, episodes, or playlists", text: $library.query.text)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("reviewNotesSearchField")
                if library.query.isFiltered {
                    Button("Clear Filters") { library.resetFilters() }
                }
            }
            HStack {
                Picker("Playlist", selection: $library.query.playlistID) {
                    Text("All Playlists").tag(UUID?.none)
                    if let id = library.query.playlistID, !replay.saved.playlists.contains(where: { $0.id == id }) {
                        Text("Deleted Playlist").tag(Optional(id))
                    }
                    ForEach(replay.saved.playlists) { playlist in
                        Text(playlist.title).tag(Optional(playlist.id))
                    }
                }
                Picker("Episode", selection: $library.query.trackID) {
                    Text("All Episodes").tag(UUID?.none)
                    if let id = library.query.trackID, !replay.saved.notesLibraryEpisodes().contains(where: { $0.id == id }) {
                        Text("Unavailable Episode").tag(Optional(id))
                    }
                    ForEach(replay.saved.notesLibraryEpisodes()) { episode in
                        Text(episode.title).tag(Optional(episode.id))
                    }
                }
            }
            HStack {
                Picker("Content", selection: $library.query.content) {
                    ForEach(ReviewNotesContentFilter.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                Picker("Review", selection: $library.query.status) {
                    ForEach(ReviewNotesStatusFilter.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                Picker("Sort", selection: $library.query.sort) {
                    ForEach(ReviewNotesSort.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
            }
            Text("Use quotation marks to search for an exact phrase.")
                .font(.caption2).foregroundColor(.secondary)
        }
        .controlSize(.small)
    }

    private func actions(_ results: [ReviewNotesLibraryEntry]) -> some View {
        let selected = results.filter { library.selection.contains($0.id) }.count
        let count = selected > 0 ? selected : results.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(results.count) \(results.count == 1 ? "result" : "results")")
                    .font(.headline)
                if selected > 0 {
                    Text("\(selected) selected").font(.caption).foregroundColor(.secondary)
                    Button("Clear Selection") { library.clearSelection() }
                } else {
                    Button("Select All") { library.selectAllResults() }
                        .disabled(results.isEmpty)
                }
                Menu("Selection") {
                    Button("Select All Results") { library.selectAllResults() }
                    Button("Select Tagged Results") { library.selectTaggedResults() }
                    Button("Invert Selection") { library.invertSelection() }
                    Divider()
                    Button("Clear Selection") { library.clearSelection() }
                        .disabled(library.selection.isEmpty)
                }
                .fixedSize()
                .disabled(results.isEmpty)
                Spacer()
                Button {
                    playlistTitle = ""
                    showsCreate.toggle()
                } label: {
                    Label("New Playlist from \(selected > 0 ? "Selection" : "Results")", systemImage: "text.badge.plus")
                }
                .disabled(count == 0 || !library.canChange)
                .accessibilityIdentifier("reviewNotesCreatePlaylistButton")
            }
            HStack {
                Picker("Export Format", selection: $exportFormat) {
                    ForEach(ReviewNotesFormat.allCases) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 180)
                Button {
                    export()
                } label: {
                    Label("Export \(count) \(count == 1 ? "Clip" : "Clips")…", systemImage: "square.and.arrow.up")
                }
                .disabled(count == 0 || !library.canChange)
                .accessibilityIdentifier("reviewNotesExportButton")
                Button {
                    importFile()
                } label: {
                    Label("Import Notes…", systemImage: "square.and.arrow.down")
                }
                .disabled(!library.canChange || library.importPreview != nil)
                .accessibilityIdentifier("reviewNotesImportButton")
                Spacer()
            }
        }
        .controlSize(.small)
    }

    private var createPlaylistBar: some View {
        HStack {
            TextField("New review playlist name", text: $playlistTitle)
                .textFieldStyle(.roundedBorder)
                .onSubmit { createPlaylist() }
            Button("Cancel") { showsCreate = false }
            Button("Create Playlist") { createPlaylist() }
                .buttonStyle(.borderedProminent)
                .disabled(playlistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          playlistTitle.trimmingCharacters(in: .whitespacesAndNewlines).count > 200 ||
                          !library.canChange)
        }
    }

    private func createPlaylist() {
        if library.createPlaylist(title: playlistTitle) != nil {
            showsCreate = false
            playlistTitle = ""
        }
    }

    @ViewBuilder
    private func editingPanel(_ draft: ReviewAnnotationDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let entry = replay.saved.notesLibraryEntries().first(where: {
                $0.location == draft.location && $0.key == draft.key
            }) {
                Text("Editing " + entry.clip.title).font(.headline)
                ReviewAnnotationPanel(replay: replay, item: entry.recallItem, display: .editorOnly)
            } else {
                HStack {
                    Text("The clip you were editing is no longer available.")
                    Spacer()
                    Button("Discard Edit") { replay.cancelAnnotation() }
                }
            }
        }
    }

    private func row(_ entry: ReviewNotesLibraryEntry) -> some View {
        let playing = replay.isPlaying && replay.recallPlaybackKey == entry.key &&
            replay.saved.selectedID == entry.location.playlistID &&
            replay.currentClip?.id == entry.clip.id
        return HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: Binding(
                get: { library.selection.contains(entry.id) },
                set: { selected in
                    if selected != library.selection.contains(entry.id) {
                        library.toggleSelection(entry.id)
                    }
                }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .accessibilityLabel("Select " + entry.clip.title)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.clip.title).font(.headline)
                    Spacer()
                    Text(entry.recallItem.status(at: replay.now))
                        .font(.caption).foregroundColor(.secondary)
                }
                Text(sourceDescription(entry))
                    .font(.caption).foregroundColor(.secondary)
                if !entry.cue.isEmpty {
                    Label(entry.cue, systemImage: "lightbulb.fill")
                        .foregroundColor(.accentColor)
                        .textSelection(.enabled)
                }
                if entry.clip.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("No clip notes").font(.callout).foregroundColor(.secondary)
                } else {
                    Text(entry.clip.notes)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ReviewNotesClipTagsView(replay: replay, library: library, entry: entry)
                HStack {
                    Button {
                        _ = library.togglePlayback(entry)
                    } label: {
                        Label(playing ? "Pause" : "Play Clip", systemImage: playing ? "pause.fill" : "play.fill")
                    }
                    .disabled(!replay.canEdit || (!playing && !replay.isAvailable(entry.clip)))
                    .accessibilityIdentifier("reviewNotesPlayButton")
                    Button {
                        _ = library.edit(entry)
                    } label: {
                        Label("Edit Notes and Cue", systemImage: "square.and.pencil")
                    }
                    .disabled(!library.canChange)
                    .accessibilityIdentifier("reviewNotesEditButton")
                    Spacer()
                    if !replay.isAvailable(entry.clip) {
                        Text("Audio unavailable").font(.caption).foregroundColor(.secondary)
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(library.selection.contains(entry.id) ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06))
        .cornerRadius(8)
        .contextMenu {
            Button("Select Range to Here") { library.selectRange(to: entry.id) }
            Button(library.selection.contains(entry.id) ? "Deselect Clip" : "Select Clip") {
                library.toggleSelection(entry.id)
            }
        }
    }

    private func sourceDescription(_ entry: ReviewNotesLibraryEntry) -> String {
        var parts: [String] = []
        if !entry.clip.source.show.isEmpty { parts.append(entry.clip.source.show) }
        parts.append(entry.clip.source.episodeTitle)
        parts.append(ReviewReplayTime.format(entry.clip.start) + " - " + ReviewReplayTime.format(entry.clip.end))
        parts.append(entry.playlistTitle)
        return parts.joined(separator: " | ")
    }

    private func importPanel(_ preview: ReviewNotesImportPreview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Import Preview: " + library.importName, systemImage: "square.and.arrow.down")
                    .font(.headline)
                Spacer()
                Button("Cancel Import") { library.cancelImport() }
            }
            Picker("Existing Notes", selection: $library.importPolicy) {
                ForEach(ReviewNotesImportPolicy.allCases) { policy in
                    Text(policy.rawValue).tag(policy)
                }
            }
            Text("Empty fields in the imported file leave your current notes and cues unchanged. Memory cues are shared by copies of the same clip.")
                .font(.caption).foregroundColor(.secondary)
            Text("\(preview.changes.count) to change, \(preview.unchanged) unchanged, \(preview.unmatched.count) not found, \(preview.ambiguous.count) skipped as ambiguous")
                .font(.callout)
            ForEach(preview.changes) { change in
                VStack(alignment: .leading, spacing: 4) {
                    Text(change.title + " | " + change.playlistTitle).font(.subheadline.bold())
                    if change.matchedByEpisode {
                        Text("Matched by episode name and clip time")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if change.beforeNotes != change.afterNotes {
                        comparison("Notes", before: change.beforeNotes, after: change.afterNotes)
                    }
                    if change.beforeCue != change.afterCue {
                        comparison("Memory Cue", before: change.beforeCue, after: change.afterCue)
                    }
                    if change.beforeTags != change.afterTags {
                        comparison(
                            "Tags",
                            before: change.beforeTags.joined(separator: ", "),
                            after: change.afterTags.joined(separator: ", ")
                        )
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.06))
                .cornerRadius(6)
            }
            if !preview.unmatched.isEmpty {
                DisclosureGroup("Clips Not Found (\(preview.unmatched.count))") {
                    Text(preview.unmatched.joined(separator: "\n"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !preview.ambiguous.isEmpty {
                DisclosureGroup("Skipped Ambiguous Clips (\(preview.ambiguous.count))") {
                    Text(preview.ambiguous.joined(separator: "\n"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack {
                Button("Refresh Preview") { _ = library.refreshImportPreview() }
                Spacer()
                Button("Apply Import") { _ = library.applyImport() }
                    .buttonStyle(.borderedProminent)
                    .disabled(preview.changes.isEmpty || !library.canChange)
                    .accessibilityIdentifier("reviewNotesApplyImportButton")
            }
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor.opacity(0.5)))
    }

    private func comparison(_ title: String, before: String, after: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.bold())
            Text("Current: " + (before.isEmpty ? "None" : before))
                .font(.caption).foregroundColor(.secondary)
            Text("After import: " + (after.isEmpty ? "None" : after))
                .font(.caption)
        }
        .textSelection(.enabled)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: exportFormat.fileExtension) ?? .plainText]
        panel.nameFieldStringValue = "Review Notes." + exportFormat.fileExtension
        if panel.runModal() == .OK, let url = panel.url {
            _ = library.export(to: url, format: exportFormat)
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            .json,
            UTType(filenameExtension: "md") ?? .plainText,
            UTType(filenameExtension: "markdown") ?? .plainText
        ]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        if panel.runModal() == .OK, let url = panel.url {
            _ = library.loadImport(from: url)
        }
    }
}
