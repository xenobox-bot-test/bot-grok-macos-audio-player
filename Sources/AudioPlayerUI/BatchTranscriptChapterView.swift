import SwiftUI
import AudioPlayerCore

struct BatchTranscriptChapterButton: View {
    @ObservedObject var model: PlayerViewModel
    var showsTitle = true
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            if showsTitle {
                Label("Create Chapters for Multiple Episodes", systemImage: "list.bullet.rectangle")
            } else {
                Image(systemName: "list.bullet.rectangle")
            }
        }
        .buttonStyle(.borderless)
        .disabled(model.batchTranscriptChapterTracks.isEmpty)
        .help("Create chapters from the transcripts of multiple episodes")
        .accessibilityLabel("Create Chapters for Multiple Episodes")
        .accessibilityIdentifier(showsTitle ? "batchTranscriptChaptersPanelButton" : "batchTranscriptChaptersButton")
        .sheet(isPresented: $isPresented) {
            BatchTranscriptChapterView(player: model)
        }
    }
}

struct BatchTranscriptChapterView: View {
    @ObservedObject var player: PlayerViewModel
    @StateObject private var editor = BatchTranscriptChapterEditor()
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDiscard = false
    @State private var discardCloses = false
    @State private var confirmRegeneration = false
    @State private var pendingDetail: TranscriptChapterDetail?
    @State private var showTitleTools = false
    @State private var findText = ""
    @State private var replacementText = ""
    @State private var newChapterTime = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Create Chapters for Multiple Episodes")
                        .font(.title2.bold())
                    Text(editor.isReviewing
                         ? "Review each episode before saving its chapters"
                         : "Choose the episodes whose transcripts you want to turn into chapters")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if editor.isReviewing {
                    Button("Choose Episodes") {
                        if editor.hasUnsavedReview {
                            discardCloses = false
                            confirmDiscard = true
                        } else {
                            editor.returnToSelection(player: player)
                        }
                    }
                }
                Button(editor.hasUnsavedReview ? "Cancel" : "Done") {
                    if editor.hasUnsavedReview {
                        discardCloses = true
                        confirmDiscard = true
                    } else {
                        editor.cancelLoading()
                        dismiss()
                    }
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("closeBatchTranscriptChapters")
            }

            if editor.isReviewing {
                review
            } else {
                selection
            }

            if !player.batchTranscriptChapterSaves.isEmpty {
                savedChanges
            }

            if let error = editor.error {
                Text(error)
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            if let message = editor.message {
                Text(message)
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }

            Divider()
            footer
        }
        .padding(20)
        .frame(minWidth: 800, idealWidth: 900, minHeight: 560, idealHeight: 680)
        .onAppear { editor.start(player: player) }
        .onDisappear { editor.cancelLoading() }
        .alert("Discard unsaved chapter previews?", isPresented: $confirmDiscard) {
            Button("Discard", role: .destructive) {
                if discardCloses {
                    editor.cancelLoading()
                    dismiss()
                } else {
                    editor.returnToSelection(player: player)
                }
            }
            Button("Keep Reviewing", role: .cancel) {}
        } message: {
            Text("Chapters you already saved will remain saved")
        }
        .alert("Generate this episode's chapters again?", isPresented: $confirmRegeneration) {
            Button("Generate Again", role: .destructive) {
                if let id = editor.focusedID {
                    editor.regenerate(id: id, player: player, detail: pendingDetail)
                }
                pendingDetail = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDetail = nil
            }
        } message: {
            Text("This replaces the current preview for this episode")
        }
        .accessibilityIdentifier("batchTranscriptChapterGenerator")
    }

    private var selection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search episodes or shows", text: $editor.search)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("batchTranscriptChapterSearch")
                Button("Refresh") {
                    editor.scan(player: player, refreshMissing: true)
                }
                .help("Look for newly added transcript files")
            }
            HStack(spacing: 16) {
                Toggle("Only episodes without chapters", isOn: $editor.onlyEpisodesWithoutChapters)
                    .toggleStyle(.checkbox)
                Toggle("Show unavailable episodes", isOn: $editor.showUnavailable)
                    .toggleStyle(.checkbox)
                Spacer()
                if editor.candidates.contains(where: { !$0.isAvailable }) {
                    Text("\(editor.candidates.filter { !$0.isAvailable }.count) unavailable")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
            }

            HStack {
                Button("Select Shown") { editor.selectVisible() }
                Button("Select Shown without Chapters") {
                    editor.selectVisible(onlyWithoutChapters: true)
                }
                Button("Add Episodes in Queue") { editor.selectQueued(player: player) }
                Spacer()
                Button("Clear Selection") { editor.clearSelection() }
                    .disabled(editor.selectedIDs.isEmpty)
            }
            .controlSize(.small)

            if editor.visibleCandidates.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Text("No matching episodes")
                        .font(.headline)
                    Text("Episodes need a transcript. Place an SRT or VTT file beside an audio file and refresh")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(editor.visibleCandidates) { candidate in
                            candidateRow(candidate)
                            Divider()
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                Picker("Detail", selection: $editor.detail) {
                    ForEach(TranscriptChapterDetail.allCases) { detail in
                        Text(detail.title).tag(detail)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 340)

                Picker("Existing chapters", selection: $editor.mode) {
                    ForEach(TranscriptChapterSaveMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            }
        }
        .disabled(editor.isLoading)
    }

    private func candidateRow(_ candidate: BatchTranscriptChapterCandidate) -> some View {
        Toggle(isOn: Binding(
            get: { editor.selectedIDs.contains(candidate.id) },
            set: { editor.setSelected($0, id: candidate.id) }
        )) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.title)
                        .lineLimit(1)
                    if !candidate.show.isEmpty {
                        Text(candidate.show)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if let reason = candidate.unavailableReason {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(candidate.lineCount) transcript lines")
                        Text(candidate.existingChapterCount == 0
                             ? "No chapters yet"
                             : "\(candidate.existingChapterCount) existing chapters")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .toggleStyle(.checkbox)
        .disabled(!candidate.isAvailable)
        .padding(.vertical, 4)
    }

    private var review: some View {
        HStack(alignment: .top, spacing: 12) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(editor.entries) { entry in
                        episodeRow(entry)
                    }
                }
            }
            .frame(width: 250)

            Divider()

            if let entry = editor.focusedEntry {
                episodeReview(entry)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Text("Choose an episode to review")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func episodeRow(_ entry: BatchTranscriptChapterEntry) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Toggle("Include episode", isOn: Binding(
                get: { editor.entries.first(where: { $0.id == entry.id })?.isIncluded ?? false },
                set: { editor.setIncluded($0, id: entry.id) }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)
            .disabled(entry.isSaved || entry.generationProblem != nil)
            .accessibilityLabel("Include \(entry.title)")

            Button {
                editor.focusedID = entry.id
                newChapterTime = ""
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    episodeStatus(entry)
                        .font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(editor.focusedID == entry.id ? Color.accentColor.opacity(0.16) : Color.clear)
        )
    }

    @ViewBuilder
    private func episodeStatus(_ entry: BatchTranscriptChapterEntry) -> some View {
        if entry.isSaved {
            Label("Saved", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else if !entry.isIncluded {
            Text(entry.generationProblem ?? (entry.draft.selectedCount == 0
                 ? "Excluded, no chapters selected"
                 : "Excluded from saving"))
                .foregroundStyle(.secondary)
        } else if editor.problem(for: entry.id, player: player) != nil {
            Label("Needs attention", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        } else {
            Text("\(entry.draft.selectedCount) new chapters")
                .foregroundStyle(.secondary)
        }
    }

    private func episodeReview(_ entry: BatchTranscriptChapterEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(entry.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if entry.isSaved, let saveID = entry.saveID {
                    Button("Undo Save for This Episode") {
                        editor.undoSave(saveID: saveID, trackID: entry.id, player: player)
                    }
                    .disabled(!canUndo(entry))
                } else {
                    Button("Save This Episode") {
                        editor.save(player: player, only: entry.id)
                    }
                    .disabled(!entry.isIncluded || editor.problem(for: entry.id, player: player) != nil)
                }
            }

            HStack(spacing: 10) {
                Picker("Detail", selection: Binding(
                    get: { editor.entries.first(where: { $0.id == entry.id })?.draft.detail ?? .balanced },
                    set: { detail in
                        guard detail != entry.draft.detail else { return }
                        pendingDetail = detail
                        confirmRegeneration = true
                    }
                )) {
                    ForEach(TranscriptChapterDetail.allCases) { detail in
                        Text(detail.title).tag(detail)
                    }
                }
                .frame(width: 190)

                Picker("Existing chapters", selection: Binding(
                    get: { editor.entries.first(where: { $0.id == entry.id })?.mode ?? .keepExisting },
                    set: { editor.setMode($0, ids: [entry.id]) }
                )) {
                    ForEach(TranscriptChapterSaveMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Button("Generate Again") {
                    pendingDetail = nil
                    confirmRegeneration = true
                }
            }
            .controlSize(.small)
            .disabled(entry.isSaved)

            if !entry.isSaved, let problem = editor.problem(for: entry.id, player: player) {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            if !entry.existing.isEmpty && !entry.isSaved {
                DisclosureGroup(entry.mode == .replaceUserChapters
                                ? "Replaces \(entry.existingUser.count) of your chapters, keeps \(entry.retainedChapters.count)"
                                : "Keeps \(entry.retainedChapters.count) existing chapters") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(entry.retainedChapters) { chapter in
                                Text("\(TimeFormatting.clock(chapter.startTime))  \(chapter.title)")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxHeight: 80)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(entry.draft.chapters.enumerated()), id: \.element.id) { index, chapter in
                        chapterRow(entry, chapter: chapter, index: index)
                    }
                }
            }
            .disabled(entry.isSaved)

            HStack {
                TextField("New chapter start, such as 2:30", text: $newChapterTime)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                Button("Add Chapter") {
                    if let time = BookmarkTourBookmarkRecreation.parseTime(newChapterTime) {
                        editor.add(id: entry.id, at: time)
                        if editor.error == nil { newChapterTime = "" }
                    } else {
                        editor.add(id: entry.id, at: -1)
                    }
                }
                .disabled(newChapterTime.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
                Button("Select All Chapters") {
                    editor.edit(id: entry.id) { draft in
                        let ids = draft.chapters.map { $0.id }
                        for id in ids { draft.setIncluded(true, id: id) }
                    }
                }
                Button("Select No Chapters") {
                    editor.edit(id: entry.id) { draft in
                        let ids = draft.chapters.map { $0.id }
                        for id in ids { draft.setIncluded(false, id: id) }
                    }
                }
            }
            .controlSize(.small)
            .disabled(entry.isSaved || entry.generationProblem != nil)
        }
    }

    private func currentChapter(_ entryID: UUID, _ chapterID: UUID) -> GeneratedTranscriptChapter? {
        editor.entries.first(where: { $0.id == entryID })?.draft.chapters.first(where: { $0.id == chapterID })
    }

    private func chapterRow(
        _ entry: BatchTranscriptChapterEntry,
        chapter: GeneratedTranscriptChapter,
        index: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Toggle("Include chapter", isOn: Binding(
                    get: { currentChapter(entry.id, chapter.id)?.isIncluded ?? false },
                    set: { included in
                        editor.edit(id: entry.id) { $0.setIncluded(included, id: chapter.id) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .accessibilityLabel("Include \(chapter.title)")

                TextField("Start", text: Binding(
                    get: { currentChapter(entry.id, chapter.id)?.timeText ?? "" },
                    set: { text in
                        editor.edit(id: entry.id) { draft in
                            if let position = draft.chapters.firstIndex(where: { $0.id == chapter.id }) {
                                draft.chapters[position].timeText = text
                            }
                        }
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
                .frame(width: 85)
                .accessibilityLabel("Chapter start time")

                TextField("Chapter title", text: Binding(
                    get: { currentChapter(entry.id, chapter.id)?.title ?? "" },
                    set: { text in
                        editor.edit(id: entry.id) { draft in
                            if let position = draft.chapters.firstIndex(where: { $0.id == chapter.id }) {
                                draft.chapters[position].title = text
                            }
                        }
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Chapter title")

                Button {
                    editor.preview(id: entry.id, chapterID: chapter.id, player: player)
                } label: {
                    Image(systemName: "play.circle")
                }
                .buttonStyle(.borderless)
                .help("Listen from this chapter")
                .accessibilityLabel("Listen from \(chapter.title)")
                .disabled(chapter.startTime == nil || player.isFailedTrack(entry.id))

                Menu {
                    Button("Split in Half") {
                        editor.split(id: entry.id, chapterID: chapter.id)
                    }
                    .disabled(entry.draft.splitTime(for: chapter.id) == nil)
                    Button("Merge with Next Chapter") {
                        editor.mergeWithNext(id: entry.id, chapterID: chapter.id)
                    }
                    .disabled(index + 1 >= entry.draft.chapters.count)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Edit chapter")
            }
            if !chapter.excerpt.isEmpty {
                Text(chapter.excerpt)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if let conflict = entry.draft.conflict(for: chapter, retained: entry.retainedChapters) {
                Text("Existing chapter at this time: \(conflict.title)")
                    .font(.caption)
                    .foregroundStyle(chapter.isIncluded ? Color.red : Color.secondary)
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(chapter.isIncluded ? 0.10 : 0.04)))
    }

    private func canUndo(_ entry: BatchTranscriptChapterEntry) -> Bool {
        guard let saveID = entry.saveID,
              let record = player.batchTranscriptChapterSaves.first(where: { $0.id == saveID }),
              let change = record.changes.first(where: { $0.trackID == entry.id }) else { return false }
        return player.canUndoBatchTranscriptChapterSave(change)
    }

    private var savedChanges: some View {
        DisclosureGroup("Saved batches that can be undone (\(player.batchTranscriptChapterSaves.count))") {
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(player.batchTranscriptChapterSaves.reversed())) { record in
                        HStack {
                            Text(record.changes.map { record.titles[$0.trackID] ?? "Removed episode" }.joined(separator: ", "))
                                .lineLimit(1)
                            Spacer()
                            Button("Undo Batch Save") {
                                editor.undoSave(saveID: record.id, player: player)
                            }
                            .disabled(!record.changes.contains { player.canUndoBatchTranscriptChapterSave($0) })
                        }
                    }
                }
            }
            .frame(maxHeight: 80)
        }
        .font(.caption)
        .controlSize(.small)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if editor.isReviewing {
                if showTitleTools {
                    HStack {
                        TextField("Find in chapter titles", text: $findText)
                            .textFieldStyle(.roundedBorder)
                        TextField("Replace with", text: $replacementText)
                            .textFieldStyle(.roundedBorder)
                        Button("Replace in Included Episodes") {
                            editor.replaceInTitles(find: findText, replacement: replacementText)
                        }
                        .disabled(findText.isEmpty || editor.pendingEntries.isEmpty)
                        Button("Number Chapters") {
                            editor.numberChapterTitles()
                        }
                        .disabled(editor.pendingEntries.isEmpty)
                    }
                    .controlSize(.small)
                }
                HStack {
                    Button("Undo Edit") { editor.undoEdit() }
                        .disabled(!editor.canUndoEdit)
                    Button(showTitleTools ? "Hide Title Tools" : "Edit Titles Across Episodes") {
                        showTitleTools.toggle()
                    }
                    Menu("Existing Chapters") {
                        ForEach(TranscriptChapterSaveMode.allCases) { mode in
                            Button(mode.title) {
                                editor.setMode(mode, ids: editor.pendingEntries.map { $0.id })
                            }
                        }
                    }
                    .fixedSize()
                    .disabled(editor.pendingEntries.isEmpty)
                    Spacer()
                    Button("Copy Chapter Lists") { editor.copyChapters(player: player) }
                        .disabled(!editor.entries.contains { $0.isSaved || $0.isIncluded })
                    Button(saveTitle) { editor.save(player: player) }
                        .disabled(editor.pendingEntries.isEmpty)
                        .accessibilityIdentifier("saveBatchTranscriptChapters")
                }
                Text("\(editor.pendingEntries.count) episodes included for saving, \(editor.pendingEntries.reduce(0) { $0 + $1.draft.selectedCount }) chapters")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    Text(editor.selectedIDs.count == 1
                         ? "1 episode selected"
                         : "\(editor.selectedIDs.count) episodes selected")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if editor.isLoading {
                        ProgressView()
                            .controlSize(.small)
                        Text("Reading episode chapters")
                            .foregroundStyle(.secondary)
                        Button("Stop") { editor.cancelLoading() }
                    }
                    Button("Generate Preview") {
                        Task { @MainActor in
                            await editor.generateAfterLoadingEmbeddedChapters(player: player)
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(editor.selectedIDs.isEmpty || editor.isLoading)
                    .accessibilityIdentifier("generateBatchTranscriptChapters")
                }
            }
        }
    }

    private var saveTitle: String {
        let count = editor.pendingEntries.count
        return count == 1 ? "Save 1 Episode" : "Save \(count) Episodes"
    }
}
