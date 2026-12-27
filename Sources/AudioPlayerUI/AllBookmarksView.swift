import SwiftUI
import AudioPlayerCore

struct AllBookmarksView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void
    @State private var showsBookmarkTours = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("All Bookmarks")
                    .font(.title2)
                Spacer()
                Text(model.allBookmarksSummaryText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("allBookmarksSummary")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            HStack {
                TextField("Search bookmarks, notes, tracks and shows", text: $model.allBookmarksSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("allBookmarksSearchField")
                Menu(model.allBookmarksShowFilterTitle) {
                    Button("All Shows") { model.selectAllBookmarksShow(nil) }
                    ForEach(model.allBookmarksShowOptions) { option in
                        Button(model.allBookmarksShowOptionTitle(option)) { model.selectAllBookmarksShow(option.key) }
                    }
                }
                .fixedSize()
                .disabled(model.allBookmarksShowOptions.isEmpty)
                .accessibilityIdentifier("allBookmarksShowMenu")
                Picker("Sort", selection: Binding(get: { model.allBookmarksSort }, set: { model.setAllBookmarksSort($0) })) {
                    ForEach(AllBookmarksSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("allBookmarksSortPicker")
                Toggle("Only With Notes", isOn: Binding(
                    get: { model.allBookmarksShowsOnlyWithNotes },
                    set: { model.setAllBookmarksShowsOnlyWithNotes($0) }
                ))
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("allBookmarksNotesOnlyToggle")
            }
            .padding(.horizontal)
            HStack {
                Button("Clear Filters") { model.clearAllBookmarksFilters() }
                    .disabled(!model.isAllBookmarksFilterActive)
                    .accessibilityIdentifier("allBookmarksClearFiltersButton")
                Button("Bookmark Tours…") { showsBookmarkTours = true }
                    .accessibilityIdentifier("allBookmarksToursButton")
                Button("Copy as Markdown") { model.copyVisibleAllBookmarksAsMarkdown() }
                    .disabled(!model.canCopyVisibleAllBookmarks)
                    .accessibilityIdentifier("allBookmarksCopyMarkdownButton")
                Button(model.deleteVisibleAllBookmarksTitle, role: .destructive) { model.requestDeleteVisibleAllBookmarks() }
                    .disabled(!model.canDeleteVisibleAllBookmarks)
                    .accessibilityIdentifier("allBookmarksDeleteShownButton")
                Spacer()
            }
            .padding(.horizontal)
            .padding(.top, 8)
            if let error = model.allBookmarksErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("allBookmarksErrorText")
            } else if let status = model.allBookmarksStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("allBookmarksStatusText")
            }
            List {
                if model.visibleAllBookmarksEntries.isEmpty {
                    Text(model.allBookmarksEmptyText)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("allBookmarksEmptyText")
                } else {
                    ForEach(model.visibleAllBookmarksEntries) { entry in
                        HStack(spacing: 10) {
                            Text(model.allBookmarksTimeText(entry))
                                .font(.system(.body, design: .monospaced))
                                .frame(width: 64, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.bookmark.title)
                                    .lineLimit(1)
                                Text(model.allBookmarksTrackText(entry))
                                    .font(.caption)
                                    .foregroundStyle(entry.isTrackAvailable ? Color.secondary : Color.red)
                                    .lineLimit(1)
                                if let note = entry.bookmark.note, !note.isEmpty {
                                    Text(note)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer()
                            Button("Play") { model.playAllBookmarksEntry(id: entry.id) }
                                .disabled(!entry.isTrackAvailable)
                            Button("Delete", role: .destructive) { model.deleteAllBookmarksEntry(id: entry.id) }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .frame(minWidth: 680, minHeight: 460)
        .sheet(isPresented: $showsBookmarkTours) {
            BookmarkToursView(player: model, tours: model.bookmarkTours) {
                showsBookmarkTours = false
            }
        }
        .confirmationDialog(
            model.deleteVisibleAllBookmarksTitle + "?",
            isPresented: $model.isAllBookmarksDeleteConfirmationPresented
        ) {
            Button(model.deleteVisibleAllBookmarksTitle, role: .destructive) { model.confirmDeleteVisibleAllBookmarks() }
            Button("Cancel", role: .cancel) {}
        }
    }
}
