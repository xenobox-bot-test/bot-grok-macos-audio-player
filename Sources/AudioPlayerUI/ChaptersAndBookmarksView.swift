import SwiftUI
import AudioPlayerCore

public struct ChaptersAndBookmarksView: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var editingBookmark: Bookmark?
    @State private var draftBookmarkTitle = ""
    @State private var isConfirmingClearBookmarks = false
    @State private var clearBookmarksConfirmationTrackID: UUID?

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        List {
            Section {
                if let emptyText = model.chaptersSectionEmptyText {
                    Text(emptyText)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("chaptersEmptyText")
                }
                ForEach(model.visibleCurrentTrackChapters) { chapter in
                    Button {
                        model.jump(toChapter: chapter)
                    } label: {
                        HStack {
                            Image(systemName: chapter.id == model.activeChapter?.id ? "smallcircle.filled.circle" : "circle")
                                .foregroundStyle(chapter.id == model.activeChapter?.id ? Color.accentColor : Color.secondary)
                            Text(chapter.title)
                                .lineLimit(1)
                            Spacer()
                            Text(TimeFormatting.clock(chapter.startTime))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                HStack(spacing: 8) {
                    Text("Chapters")
                    Spacer()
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
                        HStack {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(Color.accentColor)
                            Text(bookmark.title)
                                .lineLimit(1)
                            Spacer()
                            Text(TimeFormatting.clock(bookmark.time))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Rename") {
                            draftBookmarkTitle = bookmark.title
                            editingBookmark = bookmark
                        }
                        Button("Delete", role: .destructive) { model.removeBookmark(id: bookmark.id) }
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Text("Bookmarks")
                    Spacer()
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
                        model.addBookmarkAtCurrentTime()
                    } label: {
                        Image(systemName: "bookmark.badge.plus")
                    }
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
            }
            if isConfirmingClearBookmarks, !model.canPresentClearCurrentTrackBookmarksConfirmation {
                dismissClearBookmarksConfirmation()
            }
        }
        .onChange(of: model.currentTrack?.id) { trackID in
            if isConfirmingClearBookmarks, trackID != clearBookmarksConfirmationTrackID {
                dismissClearBookmarksConfirmation()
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
                onFinished: { editingBookmark = nil }
            )
        }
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
    private let onFinished: () -> Void

    public init(
        model: PlayerViewModel,
        bookmark: Bookmark,
        titleText: Binding<String>,
        onFinished: @escaping () -> Void
    ) {
        self.model = model
        self.bookmark = bookmark
        self._titleText = titleText
        self.onFinished = onFinished
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Rename bookmark")
                .font(.headline)
            TextField("Bookmark title", text: $titleText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
                .accessibilityIdentifier("renameBookmarkTitleField")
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
        _ = model.renameBookmark(id: bookmark.id, title: titleText)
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
