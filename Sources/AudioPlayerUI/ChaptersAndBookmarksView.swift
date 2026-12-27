import SwiftUI
import AudioPlayerCore

public struct ChaptersAndBookmarksView: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var editingBookmark: Bookmark?
    @State private var draftBookmarkTitle = ""
    @State private var isConfirmingClearBookmarks = false
    @State private var draftBookmarkNote = ""
    @State private var clearBookmarksConfirmationTrackID: UUID?
    @State private var isAddingBookmark = false
    @State private var newBookmarkTitle = ""
    @State private var newBookmarkNote = ""
    @State private var newBookmarkTrackID: UUID?
    @State private var newBookmarkTime: TimeInterval = 0
    @State private var isAddingChapter = false
    @State private var newChapterTitle = ""
    @State private var newChapterTrackID: UUID?
    @State private var newChapterTime: TimeInterval = 0
    @State private var renamingChapter: Chapter?
    @State private var draftChapterTitle = ""

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        List {
            Section {
                if let status = model.chapterEditStatus {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("chapterEditStatusText")
                }
                if let status = model.chapterSkipStatus {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("chapterSkipStatusText")
                }
                if let emptyText = model.chaptersSectionEmptyText {
                    Text(emptyText)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("chaptersEmptyText")
                }
                if model.hasTranscriptForCurrentTrack {
                    HStack {
                        TranscriptChapterGeneratorButton(model: model, showsTitle: true)
                        Spacer()
                        if model.canUndoTranscriptChapterSave {
                            Button("Undo Generated Chapters") {
                                model.undoTranscriptChapterSave()
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("undoGeneratedTranscriptChapters")
                        }
                    }
                    .font(.caption)
                }
                if !model.batchTranscriptChapterTracks.isEmpty {
                    HStack {
                        BatchTranscriptChapterButton(model: model)
                        Spacer()
                        if let saved = model.batchTranscriptChapterSaves.last(where: { record in
                            record.changes.contains { model.canUndoBatchTranscriptChapterSave($0) }
                        }) {
                            Button("Undo Batch Chapters") {
                                model.undoBatchTranscriptChapterSave(id: saved.id)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("undoBatchTranscriptChapters")
                        }
                    }
                    .font(.caption)
                }
                if !model.batchTranscriptChapterTracks.isEmpty {
                    HStack {
                        ChapterPlaylistButton(player: model)
                        Spacer()
                    }
                    .font(.caption)
                }
                ForEach(model.visibleCurrentTrackChapters) { chapter in
                  HStack(spacing: 6) {
                    Button {
                        model.jump(toChapter: chapter)
                    } label: {
                        HStack {
                            Image(systemName: chapter.id == model.activeChapter?.id ? "smallcircle.filled.circle" : "circle")
                                .foregroundStyle(chapter.id == model.activeChapter?.id ? Color.accentColor : Color.secondary)
                            Text(chapter.title)
                                .lineLimit(1)
                                .strikethrough(model.isChapterSkipped(chapter))
                                .foregroundStyle(model.isChapterSkipped(chapter) ? Color.secondary : Color.primary)
                            if model.isChapterSkipped(chapter) {
                                Text("Skipped")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .accessibilityIdentifier("skippedChapterBadge")
                            }
                            if model.isChapterBeingRepeated(chapter) {
                                Label("Repeating", systemImage: "repeat.1")
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityIdentifier("repeatingChapterBadge")
                            }
                            Spacer()
                            if chapter.id == model.activeChapter?.id, let left = model.activeChapterRemainingRowText {
                                Text(left)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityIdentifier("activeChapterRemainingText")
                            }
                            Text(TimeFormatting.clock(chapter.startTime))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    Button {
                        model.toggleChapterSkip(chapter)
                    } label: {
                        Image(systemName: model.isChapterSkipped(chapter) ? "forward.end.fill" : "forward.end")
                            .foregroundStyle(model.isChapterSkipped(chapter) ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(model.chapterSkipButtonHelp(chapter))
                    .accessibilityIdentifier("chapterSkipToggle")
                  }
                    .contextMenu {
                        ChapterPlaylistAddMenu(player: model, playlists: model.chapterPlaylists, chapter: chapter)
                        Button(model.chapterSkipMenuTitle(chapter)) {
                            model.toggleChapterSkip(chapter)
                        }
                        Button(model.chapterRepeatMenuTitle(chapter)) {
                            model.toggleChapterRepeat(for: chapter)
                        }
                        .disabled(!model.canRepeatChapter(chapter))
                        if model.isUserChapter(chapter) {
                            Button("Rename Chapter") {
                                draftChapterTitle = chapter.title
                                renamingChapter = chapter
                            }
                            Button("Delete Chapter", role: .destructive) {
                                model.removeUserChapter(id: chapter.id)
                            }
                        }
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Text("Chapters")
                    if let skippedText = model.skippedChapterCountText {
                        Text(skippedText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("skippedChapterCountText")
                    }
                    Spacer()
                    Button {
                        newChapterTitle = ""
                        newChapterTrackID = model.currentTrack?.id
                        newChapterTime = model.controller.currentTime
                        isAddingChapter = model.canAddChapterAtCurrentTime
                    } label: {
                        Image(systemName: "text.badge.plus")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.canAddChapterAtCurrentTime)
                    .help(model.addChapterButtonHelp)
                    .accessibilityIdentifier("addChapterButton")
                    Button {
                        model.jumpToPreviousChapter()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.canJumpToPreviousChapter)
                    .help("Previous chapter")
                    .accessibilityIdentifier("previousChapterButton")
                    Button {
                        model.jumpToNextChapter()
                    } label: {
                        Image(systemName: "chevron.forward")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.canJumpToNextChapter)
                    .help("Next chapter")
                    .accessibilityIdentifier("nextChapterButton")
                }
            }
            Section {
                if let copyStatus = model.currentTrackBookmarkCopyStatusText {
                    Text(copyStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("bookmarkCopyStatusText")
                }
                if let emptyText = model.bookmarksSectionEmptyText {
                    Text(emptyText)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("bookmarksEmptyText")
                }
                ForEach(model.visibleCurrentTrackBookmarks) { bookmark in
                    Button {
                        model.jump(toBookmark: bookmark)
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bookmark.title)
                                    .lineLimit(1)
                                if let note = bookmark.note {
                                    Text(note)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                        .accessibilityIdentifier("bookmarkNoteText")
                                }
                            }
                            Spacer()
                            Text(TimeFormatting.clock(bookmark.time))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Edit") {
                            draftBookmarkTitle = bookmark.title
                            draftBookmarkNote = model.bookmarkNote(id: bookmark.id)
                            editingBookmark = bookmark
                        }
                        Button("Delete", role: .destructive) { model.removeBookmark(id: bookmark.id) }
                        if model.canShowBookmarkInTranscript(bookmark) {
                            Divider()
                            Button("Show in Transcript") { model.showBookmarkInTranscript(bookmark) }
                        }
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Text("Bookmarks")
                    if let positionText = model.bookmarkNavigationPositionText {
                        Text(positionText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityIdentifier("bookmarkNavigationPositionText")
                    }
                    Spacer()
                    Button {
                        model.jumpToPreviousBookmark()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.canJumpToPreviousBookmark)
                    .help(model.previousBookmarkButtonHelp)
                    .accessibilityLabel("Previous bookmark")
                    .accessibilityIdentifier("previousBookmarkButton")
                    Button {
                        model.jumpToNextBookmark()
                    } label: {
                        Image(systemName: "chevron.forward")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.canJumpToNextBookmark)
                    .help(model.nextBookmarkButtonHelp)
                    .accessibilityLabel("Next bookmark")
                    .accessibilityIdentifier("nextBookmarkButton")
                    Button {
                        model.copyCurrentTrackBookmarks()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.canCopyCurrentTrackBookmarks)
                    .help("Copy bookmarks")
                    .accessibilityIdentifier("copyBookmarksButton")
                    Button {
                        clearBookmarksConfirmationTrackID = model.currentTrack?.id
                        isConfirmingClearBookmarks = model.canPresentClearCurrentTrackBookmarksConfirmation
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.canCopyCurrentTrackBookmarks)
                    .help("Clear bookmarks")
                    .accessibilityIdentifier("clearBookmarksButton")
                    Button {
                        newBookmarkTitle = ""
                        newBookmarkNote = ""
                        newBookmarkTrackID = model.currentTrack?.id
                        newBookmarkTime = model.controller.currentTime
                        isAddingBookmark = model.currentTrack != nil
                    } label: {
                        Image(systemName: "bookmark.badge.plus")
                    }
                    .help("Add bookmark")
                    .accessibilityIdentifier("addBookmarkButton")
                    .buttonStyle(.borderless)
                    .disabled(model.currentTrack == nil)
                }
            }
        }
        .navigationTitle("Chapters and Bookmarks")
        .safeAreaInset(edge: .top) {
            ChapterBookmarkSearchBar(model: model)
        }
        .onChange(of: model.currentTrackBookmarks) { bookmarks in
            if let editing = editingBookmark, !bookmarks.contains(where: { $0.id == editing.id }) {
                editingBookmark = nil
                draftBookmarkTitle = ""
                draftBookmarkNote = ""
            }
            if isConfirmingClearBookmarks, !model.canPresentClearCurrentTrackBookmarksConfirmation {
                dismissClearBookmarksConfirmation()
            }
        }
        .onChange(of: model.currentTrack?.id) { trackID in
            if isConfirmingClearBookmarks, trackID != clearBookmarksConfirmationTrackID {
                dismissClearBookmarksConfirmation()
            }
            if isAddingBookmark, trackID != newBookmarkTrackID {
                dismissAddBookmarkForm()
            }
            if isAddingChapter, trackID != newChapterTrackID {
                dismissAddChapterForm()
            }
            if let renaming = renamingChapter, renaming.trackID != trackID {
                renamingChapter = nil
            }
        }
        .confirmationDialog(
            "Clear all bookmarks for this track?",
            isPresented: $isConfirmingClearBookmarks,
            titleVisibility: .visible
        ) {
            Button("Clear Bookmarks", role: .destructive) {
                model.clearBookmarksConfirmed(forTrackID: clearBookmarksConfirmationTrackID)
                clearBookmarksConfirmationTrackID = nil
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $editingBookmark) { bookmark in
            RenameBookmarkForm(
                model: model,
                bookmark: bookmark,
                titleText: $draftBookmarkTitle,
                noteText: $draftBookmarkNote,
                onFinished: { editingBookmark = nil }
            )
        }
        .sheet(isPresented: $isAddingChapter) {
            ChapterTitleForm(
                heading: "Add chapter at \(TimeFormatting.clock(newChapterTime))",
                titleText: $newChapterTitle,
                confirmTitle: "Add",
                onConfirm: {
                    model.addChapterAtCurrentTime(title: newChapterTitle, at: newChapterTime)
                },
                onFinished: dismissAddChapterForm
            )
        }
        .sheet(item: $renamingChapter) { chapter in
            ChapterTitleForm(
                heading: "Rename chapter",
                titleText: $draftChapterTitle,
                confirmTitle: "Save",
                onConfirm: {
                    model.renameUserChapter(id: chapter.id, title: draftChapterTitle)
                },
                onFinished: { renamingChapter = nil }
            )
        }
        .sheet(isPresented: $isAddingBookmark) {
            AddBookmarkForm(
                model: model,
                trackID: newBookmarkTrackID,
                time: newBookmarkTime,
                titleText: $newBookmarkTitle,
                noteText: $newBookmarkNote,
                onFinished: dismissAddBookmarkForm
            )
        }
    }

    private func dismissAddChapterForm() {
        isAddingChapter = false
        newChapterTrackID = nil
        newChapterTitle = ""
    }

    private func dismissAddBookmarkForm() {
        isAddingBookmark = false
        newBookmarkTrackID = nil
        newBookmarkTitle = ""
        newBookmarkNote = ""
    }

    private func dismissClearBookmarksConfirmation() {
        isConfirmingClearBookmarks = false
        clearBookmarksConfirmationTrackID = nil
    }
}

public struct RenameBookmarkForm: View {
    @ObservedObject private var model: PlayerViewModel
    private let bookmark: Bookmark
    @Binding private var titleText: String
    @Binding private var noteText: String
    private let onFinished: () -> Void

    public init(
        model: PlayerViewModel,
        bookmark: Bookmark,
        titleText: Binding<String>,
        noteText: Binding<String>,
        onFinished: @escaping () -> Void
    ) {
        self.model = model
        self.bookmark = bookmark
        self._titleText = titleText
        self._noteText = noteText
        self.onFinished = onFinished
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Edit bookmark")
                .font(.headline)
            TextField("Bookmark title", text: $titleText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
                .accessibilityIdentifier("renameBookmarkTitleField")
            TextField("Note (optional)", text: $noteText, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...5)
                .accessibilityIdentifier("editBookmarkNoteField")
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onFinished)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 280)
    }

    private func save() {
        _ = model.updateBookmark(id: bookmark.id, title: titleText, note: noteText)
        onFinished()
    }
}

public struct AddBookmarkForm: View {
    @ObservedObject private var model: PlayerViewModel
    private let trackID: UUID?
    private let time: TimeInterval
    @Binding private var titleText: String
    @Binding private var noteText: String
    private let onFinished: () -> Void

    public init(
        model: PlayerViewModel,
        trackID: UUID?,
        time: TimeInterval,
        titleText: Binding<String>,
        noteText: Binding<String>,
        onFinished: @escaping () -> Void
    ) {
        self.model = model
        self.trackID = trackID
        self.time = time
        self._titleText = titleText
        self._noteText = noteText
        self.onFinished = onFinished
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add bookmark at \(TimeFormatting.clock(time))")
                .font(.headline)
            TextField("Bookmark title (optional)", text: $titleText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
                .accessibilityIdentifier("addBookmarkTitleField")
            TextField("Note (optional)", text: $noteText, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...5)
                .accessibilityIdentifier("addBookmarkNoteField")
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onFinished)
                Button("Add", action: save)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("confirmAddBookmarkButton")
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private func save() {
        if let trackID {
            _ = model.addBookmark(forTrackID: trackID, at: time, title: titleText, note: noteText)
        }
        onFinished()
    }
}

public struct ChapterBookmarkSearchBar: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search chapters and bookmarks", text: $model.chapterBookmarkSearchText)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("chapterBookmarkSearchField")
                if model.canClearChapterBookmarkSearch {
                    Button {
                        model.clearChapterBookmarkSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Clear search")
                    .accessibilityIdentifier("clearChapterBookmarkSearchButton")
                }
            }
            if let summary = model.chapterBookmarkSearchSummaryText {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(model.hasNoChapterBookmarkSearchMatches ? Color.orange : Color.secondary)
                    .accessibilityIdentifier("chapterBookmarkSearchSummaryText")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

public struct ChapterTitleForm: View {
    private let heading: String
    @Binding private var titleText: String
    private let confirmTitle: String
    private let onConfirm: () -> Void
    private let onFinished: () -> Void

    public init(
        heading: String,
        titleText: Binding<String>,
        confirmTitle: String,
        onConfirm: @escaping () -> Void,
        onFinished: @escaping () -> Void
    ) {
        self.heading = heading
        self._titleText = titleText
        self.confirmTitle = confirmTitle
        self.onConfirm = onConfirm
        self.onFinished = onFinished
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(heading)
                .font(.headline)
            TextField("Chapter title (optional)", text: $titleText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(confirm)
                .accessibilityIdentifier("chapterTitleField")
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onFinished)
                Button(confirmTitle, action: confirm)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 280)
    }

    private func confirm() {
        onConfirm()
        onFinished()
    }
}
