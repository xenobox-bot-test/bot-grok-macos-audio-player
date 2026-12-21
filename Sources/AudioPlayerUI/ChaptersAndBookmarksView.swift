import SwiftUI
import AudioPlayerCore

public struct ChaptersAndBookmarksView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        List {
            Section("Chapters") {
                if model.currentTrackChapters.isEmpty {
                    Text("No chapters")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.currentTrackChapters) { chapter in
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
            }
            Section {
                if model.currentTrackBookmarks.isEmpty {
                    Text("No bookmarks")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.currentTrackBookmarks) { bookmark in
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
                        Button("Delete", role: .destructive) { model.removeBookmark(id: bookmark.id) }
                    }
                }
            } header: {
                HStack {
                    Text("Bookmarks")
                    Spacer()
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
    }
}
