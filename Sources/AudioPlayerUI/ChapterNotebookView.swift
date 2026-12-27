import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct ChapterNotebookLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.notebook.connect(player: player)
            presented = true
        } label: {
            Label("Chapter Notebook", systemImage: "note.text")
        }
        .help("Write, search, and export notes and timestamped highlights")
        .accessibilityIdentifier("openChapterNotebook")
        .sheet(isPresented: $presented) {
            ChapterNotebookView(
                player: player,
                model: player.chapterPlaylists.notebook,
                close: { presented = false }
            )
        }
    }
}

struct ChapterNotebookView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ChapterNotebookModel
    let close: () -> Void
    @State private var confirmingDiscard = false
    @State private var confirmingRecovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Chapter Notebook").font(.title2.weight(.semibold))
                Spacer()
                Menu("New Note") {
                    Button("At Current Listening Time") { model.beginDraft() }
                        .disabled(player.library.isEmpty && player.currentTrack == nil)
                    Button("For Entire Current Episode") { model.beginDraft(wholeEpisode: true) }
                        .disabled(player.library.isEmpty && player.currentTrack == nil)
                    if let current = player.currentTrack {
                        let chapters = model.availableChapters(for: current.id)
                        if !chapters.isEmpty {
                            Divider()
                            ForEach(chapters) { candidate in
                                Button("Chapter: \(candidate.chapter.title)") {
                                    model.beginChapterDraft(candidate)
                                }
                            }
                        }
                    }
                    Divider()
                    Menu("Another Episode") {
                        ForEach(model.libraryTracks) { track in
                            Button(player.displayTitle(for: track)) {
                                model.beginDraft(trackID: track.id, wholeEpisode: true)
                            }
                        }
                    }
                }
                .fixedSize()
                .disabled(model.loadFailed)
                Button("Done", action: close)
                    .keyboardShortcut(.cancelAction)
            }

            filters

            HSplitView {
                noteList
                    .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                editor
                    .frame(minWidth: 300, idealWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
            }

            if let error = model.errorText {
                HStack {
                    Text(error).foregroundStyle(.red)
                    Spacer()
                    if model.loadFailed {
                        Button("Back Up and Reset Notebook…") { confirmingRecovery = true }
                    } else {
                        if model.draftUnsaved {
                            Button("Retry Saving Draft") { model.retrySavingDraft() }
                        }
                        Button("Dismiss") { model.clearError() }
                    }
                }
                .font(.caption)
            }

            HStack(spacing: 10) {
                Text("\(model.filteredNotes.count) of \(model.state.notes.count) notes")
                    .foregroundStyle(.secondary)
                if let status = model.statusText {
                    Text(status).foregroundStyle(.secondary).lineLimit(1)
                }
                if model.deletedNote != nil {
                    Button("Undo Delete") { model.undoDelete() }
                }
                Spacer()
                Picker("Export Format", selection: Binding(
                    get: { model.state.exportFormat },
                    set: { model.setExportFormat($0) }
                )) {
                    ForEach(ChapterNotebookExportFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .frame(width: 220)
                Button("Copy Shown Notes") {
                    guard let text = model.exportText() else { return }
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    model.reportCopied(pasteboard.setString(text, forType: .string))
                }
                .disabled(model.filteredNotes.isEmpty)
                Button("Export Shown Notes…") { exportNotes() }
                    .disabled(model.filteredNotes.isEmpty)
                    .accessibilityIdentifier("exportChapterNotebook")
            }
            .font(.callout)
        }
        .padding(16)
        .frame(minWidth: 820, idealWidth: 940, minHeight: 540, idealHeight: 640)
        .onAppear { model.connect(player: player) }
        .confirmationDialog("Discard this draft?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard Draft", role: .destructive) { model.discardDraft() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Reset the unreadable notebook?", isPresented: $confirmingRecovery, titleVisibility: .visible) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableNotebook() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The unreadable file will be kept as a backup.")
        }
    }

    private func filterBinding<T>(_ keyPath: WritableKeyPath<ChapterNotebookFilter, T>) -> Binding<T> {
        Binding(
            get: { model.state.filter[keyPath: keyPath] },
            set: { value in model.updateFilter { $0[keyPath: keyPath] = value } }
        )
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search notes, episodes, chapters, or #tag", text: filterBinding(\.query))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("chapterNotebookSearch")
                Picker("Episode", selection: filterBinding(\.trackID)) {
                    Text("All Episodes").tag(UUID?.none)
                    ForEach(model.episodes) { episode in
                        Text(episode.title).tag(Optional(episode.id))
                    }
                }
                .frame(maxWidth: 260)
                if model.state.filter.trackID != nil {
                    Picker("Chapter", selection: filterBinding(\.chapterID)) {
                        Text("All Chapters").tag(UUID?.none)
                        ForEach(model.filterChapters) { chapter in
                            Text(chapter.title).tag(Optional(chapter.id))
                        }
                    }
                    .frame(maxWidth: 220)
                }
            }
            HStack {
                Picker("Type", selection: filterBinding(\.kind)) {
                    Text("All Types").tag(ChapterNotebookKind?.none)
                    ForEach(ChapterNotebookKind.allCases) { kind in
                        Text(kind.title).tag(Optional(kind))
                    }
                }
                .frame(maxWidth: 170)
                Picker("Tag", selection: filterBinding(\.tag)) {
                    Text("All Tags").tag(String?.none)
                    ForEach(model.allTags, id: \.self) { tag in
                        Text(tag).tag(Optional(tag))
                    }
                }
                .frame(maxWidth: 170)
                Toggle("Pinned", isOn: filterBinding(\.pinnedOnly)).toggleStyle(.checkbox)
                Toggle("Open Questions", isOn: filterBinding(\.openQuestionsOnly)).toggleStyle(.checkbox)
                Spacer()
                Picker("Sort", selection: filterBinding(\.sort)) {
                    ForEach(ChapterNotebookSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .frame(maxWidth: 210)
                Button("Clear Filters") { model.clearFilter() }
                    .disabled(!model.state.filter.isActive)
            }
        }
        .disabled(model.loadFailed)
    }

    private var noteList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if model.filteredNotes.isEmpty {
                    Text(model.state.notes.isEmpty
                         ? "No notes yet. Create a note to remember a moment, a chapter, or a whole episode."
                         : "No notes match these filters.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 20)
                }
                ForEach(model.filteredNotes) { note in
                    noteCard(note)
                }
            }
            .padding(.trailing, 8)
        }
    }

    private func noteCard(_ note: ChapterNotebookNote) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if note.pinned {
                    Image(systemName: "pin.fill").foregroundStyle(Color.accentColor)
                }
                Text(note.kind.title).font(.caption.weight(.semibold))
                Text(note.timeLabel).font(.caption).monospacedDigit()
                if note.kind == .question {
                    Text(note.resolved ? "Resolved" : "Open")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text(note.episodeTitle + (note.chapterTitle.map { " — " + $0 } ?? ""))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(note.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !note.tags.isEmpty {
                Text(note.tags.map { "#" + $0 }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
            }
            HStack {
                Button {
                    model.play(note.id)
                } label: {
                    Label("Play", systemImage: "play.fill")
                }
                .disabled(!model.isAvailable(note))
                Button("Edit") { model.edit(note.id) }
                Button(note.pinned ? "Unpin" : "Pin") { model.togglePinned(note.id) }
                if note.kind == .question {
                    Button(note.resolved ? "Reopen" : "Resolve") { model.toggleResolved(note.id) }
                }
                Spacer()
                Menu {
                    ForEach(model.libraryTracks.filter { $0.id != note.trackID }) { track in
                        Button(player.displayTitle(for: track)) {
                            model.relink(note.id, to: track.id)
                        }
                    }
                } label: {
                    Text("Move")
                }
                .fixedSize()
                Button {
                    model.delete(note.id)
                } label: {
                    Image(systemName: "trash")
                }
                .help("Delete note")
                .accessibilityLabel("Delete note")
            }
            .controlSize(.small)
            if !model.isAvailable(note) {
                Text("This episode is unavailable. The note is kept; use Move to attach it to another episode.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func draftBinding<T>(_ keyPath: WritableKeyPath<ChapterNotebookDraft, T>, fallback: T) -> Binding<T> {
        Binding(
            get: { model.draft?[keyPath: keyPath] ?? fallback },
            set: { value in model.changeDraft { $0[keyPath: keyPath] = value } }
        )
    }

    @ViewBuilder
    private var editor: some View {
        if let draft = model.draft {
            VStack(alignment: .leading, spacing: 10) {
                Text(draft.editingID == nil ? "New Note" : "Edit Note")
                    .font(.headline)
                Picker("Episode", selection: Binding(
                    get: { draft.trackID },
                    set: { model.chooseDraftEpisode($0) }
                )) {
                    if !model.libraryTracks.contains(where: { $0.id == draft.trackID }) {
                        Text(draft.episodeTitle + " (unavailable)").tag(draft.trackID)
                    }
                    ForEach(model.libraryTracks) { track in
                        Text(player.displayTitle(for: track)).tag(track.id)
                    }
                }
                Picker("Type", selection: draftBinding(\.kind, fallback: .note)) {
                    ForEach(ChapterNotebookKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                Toggle("Entire Episode", isOn: draftBinding(\.wholeEpisode, fallback: false))
                    .toggleStyle(.checkbox)
                if !draft.wholeEpisode {
                    HStack {
                        TextField("Start", text: draftBinding(\.startText, fallback: ""))
                            .textFieldStyle(.roundedBorder)
                        Button("Use Current Time") { model.captureCurrentTime() }
                            .disabled(player.currentTrack?.id != draft.trackID)
                    }
                    HStack {
                        TextField("End (optional)", text: draftBinding(\.endText, fallback: ""))
                            .textFieldStyle(.roundedBorder)
                        Button("End at Current Time") { model.captureCurrentTime(asEnd: true) }
                            .disabled(player.currentTrack?.id != draft.trackID)
                    }
                }
                TextEditor(text: draftBinding(\.text, fallback: ""))
                    .font(.body)
                    .frame(minHeight: 160)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                    .accessibilityLabel("Note text")
                    .accessibilityIdentifier("chapterNotebookText")
                TextField("Tags, separated by commas", text: draftBinding(\.tagsText, fallback: ""))
                    .textFieldStyle(.roundedBorder)
                Text(model.draftUnsaved
                     ? "Draft not saved. Keep this window open and retry saving."
                     : "Draft saved automatically. \(draft.text.count) / \(ChapterNotebook.maximumTextLength) characters")
                    .font(.caption)
                    .foregroundStyle(model.draftUnsaved ? Color.red : Color.secondary)
                HStack {
                    Button("Discard Draft…") { confirmingDiscard = true }
                    Spacer()
                    Button("Save Note") { model.saveDraft() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: [.command])
                        .accessibilityIdentifier("saveChapterNotebookNote")
                }
            }
            .padding(.leading, 10)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "square.and.pencil")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Create a note or choose Edit to change an existing one.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("New Note at Current Time") { model.beginDraft() }
                    .disabled(model.loadFailed || (player.library.isEmpty && player.currentTrack == nil))
            }
            .padding(20)
        }
    }

    private func exportNotes() {
        let panel = NSSavePanel()
        let format = model.state.exportFormat
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "Chapter Notebook." + format.fileExtension
        if let type = UTType(filenameExtension: format.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        if panel.runModal() == .OK, let url = panel.url {
            model.export(to: url)
        }
    }
}
