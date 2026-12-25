import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var allBookmarksEntries: [AllBookmarksEntry] {
        AllBookmarksLog.entries(
            bookmarks: bookmarkStore.bookmarks,
            tracks: library + controller.queue
        ) { [self] track in
            displayTitle(for: track)
        }
    }

    public var visibleAllBookmarksEntries: [AllBookmarksEntry] {
        let filtered = AllBookmarksLog.filtered(
            allBookmarksEntries,
            search: allBookmarksSearchText,
            showKey: activeAllBookmarksShowKey,
            onlyWithNotes: allBookmarksPreferences.showsOnlyWithNotes
        )
        return AllBookmarksLog.sorted(filtered, by: allBookmarksPreferences.sort)
    }

    public var activeAllBookmarksShowKey: String? {
        guard let key = allBookmarksShowKey else { return nil }
        return allBookmarksShowOptions.contains { $0.key == key } ? key : nil
    }

    public var allBookmarksShowOptions: [AllBookmarksShowOption] {
        AllBookmarksLog.showOptions(in: allBookmarksEntries)
    }

    public var allBookmarksSort: AllBookmarksSort {
        allBookmarksPreferences.sort
    }

    public var allBookmarksShowsOnlyWithNotes: Bool {
        allBookmarksPreferences.showsOnlyWithNotes
    }

    public var allBookmarksSummaryText: String {
        let all = allBookmarksEntries
        return AllBookmarksLog.summaryText(
            shownCount: visibleAllBookmarksEntries.count,
            totalCount: all.count,
            trackCount: AllBookmarksLog.trackCount(in: all)
        )
    }

    public var allBookmarksButtonTitle: String {
        let count = bookmarkStore.bookmarks.count
        return count == 0 ? "All Bookmarks" : "All Bookmarks (\(count))"
    }

    public var allBookmarksEmptyText: String {
        if bookmarkStore.bookmarks.isEmpty {
            return "No bookmarks yet. Add bookmarks while an episode plays to find them here"
        }
        if !allBookmarksSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No bookmarks match the search"
        }
        if allBookmarksPreferences.showsOnlyWithNotes {
            return "No bookmarks with notes match the filters"
        }
        if activeAllBookmarksShowKey != nil {
            return "No bookmarks for this show"
        }
        return "No bookmarks to show"
    }

    public var isAllBookmarksFilterActive: Bool {
        !allBookmarksSearchText.isEmpty || activeAllBookmarksShowKey != nil || allBookmarksPreferences.showsOnlyWithNotes
    }

    public var canCopyVisibleAllBookmarks: Bool {
        !visibleAllBookmarksEntries.isEmpty
    }

    public var canDeleteVisibleAllBookmarks: Bool {
        !visibleAllBookmarksEntries.isEmpty
    }

    public var deleteVisibleAllBookmarksTitle: String {
        let count = visibleAllBookmarksEntries.count
        if isAllBookmarksFilterActive {
            return count == 1 ? "Delete 1 Shown Bookmark" : "Delete \(count) Shown Bookmarks"
        }
        return "Delete All Bookmarks"
    }

    public func allBookmarksTrackText(_ entry: AllBookmarksEntry) -> String {
        guard entry.isTrackAvailable else { return "Missing track" }
        guard let show = entry.showName, show != entry.trackTitle else { return entry.displayTrackTitle }
        return "\(entry.displayTrackTitle), \(show)"
    }

    public func allBookmarksTimeText(_ entry: AllBookmarksEntry) -> String {
        AllBookmarksLog.clock(entry.bookmark.time)
    }

    public func allBookmarksShowOptionTitle(_ option: AllBookmarksShowOption) -> String {
        "\(option.name) (\(option.bookmarkCount))"
    }

    public var allBookmarksShowFilterTitle: String {
        guard let key = activeAllBookmarksShowKey,
              let option = allBookmarksShowOptions.first(where: { $0.key == key }) else {
            return "All Shows"
        }
        return option.name
    }

    public func presentAllBookmarks() {
        isAllBookmarksPresented = true
        allBookmarksErrorText = nil
        allBookmarksStatusText = nil
    }

    public func closeAllBookmarks() {
        isAllBookmarksPresented = false
        isAllBookmarksDeleteConfirmationPresented = false
    }

    @discardableResult
    public func setAllBookmarksSort(_ sort: AllBookmarksSort) -> Bool {
        guard sort != allBookmarksPreferences.sort else { return false }
        allBookmarksPreferences.sort = sort
        persistAllBookmarksPreferences()
        allBookmarksStatusText = "Sorted by \(sort.title)"
        touch()
        return true
    }

    public func setAllBookmarksShowsOnlyWithNotes(_ value: Bool) {
        guard value != allBookmarksPreferences.showsOnlyWithNotes else { return }
        allBookmarksPreferences.showsOnlyWithNotes = value
        persistAllBookmarksPreferences()
        touch()
    }

    @discardableResult
    public func selectAllBookmarksShow(_ key: String?) -> Bool {
        guard let key else {
            guard allBookmarksShowKey != nil else { return false }
            allBookmarksShowKey = nil
            allBookmarksErrorText = nil
            touch()
            return true
        }
        guard allBookmarksShowOptions.contains(where: { $0.key == key }) else {
            allBookmarksErrorText = AllBookmarksError.showMissing.message
            allBookmarksStatusText = nil
            touch()
            return false
        }
        allBookmarksShowKey = key
        allBookmarksErrorText = nil
        touch()
        return true
    }

    @discardableResult
    public func clearAllBookmarksFilters() -> Bool {
        guard isAllBookmarksFilterActive else { return false }
        allBookmarksSearchText = ""
        allBookmarksShowKey = nil
        if allBookmarksPreferences.showsOnlyWithNotes {
            allBookmarksPreferences.showsOnlyWithNotes = false
            persistAllBookmarksPreferences()
        }
        allBookmarksErrorText = nil
        allBookmarksStatusText = "Cleared bookmark filters"
        touch()
        return true
    }

    @discardableResult
    public func playAllBookmarksEntry(id: UUID) -> Bool {
        guard let bookmark = bookmarkStore.bookmark(id: id) else {
            allBookmarksErrorText = AllBookmarksError.bookmarkMissing.message
            allBookmarksStatusText = nil
            touch()
            return false
        }
        let track = library.first { $0.id == bookmark.trackID } ?? controller.queue.first { $0.id == bookmark.trackID }
        guard let track else {
            allBookmarksErrorText = AllBookmarksError.trackMissing.message
            allBookmarksStatusText = nil
            touch()
            return false
        }
        if currentTrack?.id != track.id {
            guard playFromLibrary(trackID: track.id), currentTrack?.id == track.id else {
                allBookmarksErrorText = "Could not play \(displayTitle(for: track))"
                allBookmarksStatusText = nil
                touch()
                return false
            }
        }
        guard seek(to: bookmark.time) else {
            allBookmarksErrorText = "Could not jump to \(AllBookmarksLog.clock(bookmark.time)) in \(displayTitle(for: track))"
            allBookmarksStatusText = nil
            touch()
            return false
        }
        allBookmarksErrorText = nil
        allBookmarksStatusText = "Playing \(displayTitle(for: track)) from \(AllBookmarksLog.clock(bookmark.time))"
        touch()
        return true
    }

    @discardableResult
    public func deleteAllBookmarksEntry(id: UUID) -> Bool {
        guard let bookmark = bookmarkStore.bookmark(id: id) else {
            allBookmarksErrorText = AllBookmarksError.bookmarkMissing.message
            allBookmarksStatusText = nil
            touch()
            return false
        }
        guard removeBookmark(id: id) else {
            allBookmarksErrorText = AllBookmarksError.bookmarkMissing.message
            touch()
            return false
        }
        allBookmarksErrorText = nil
        allBookmarksStatusText = "Deleted \(bookmark.title)"
        touch()
        return true
    }

    @discardableResult
    public func requestDeleteVisibleAllBookmarks() -> Bool {
        guard canDeleteVisibleAllBookmarks else {
            allBookmarksErrorText = AllBookmarksError.nothingToDelete.message
            allBookmarksStatusText = nil
            touch()
            return false
        }
        isAllBookmarksDeleteConfirmationPresented = true
        touch()
        return true
    }

    @discardableResult
    public func confirmDeleteVisibleAllBookmarks() -> Int {
        isAllBookmarksDeleteConfirmationPresented = false
        let ids = visibleAllBookmarksEntries.map(\.id)
        var deleted = 0
        for id in ids where removeBookmark(id: id) {
            deleted += 1
        }
        guard deleted > 0 else {
            allBookmarksErrorText = AllBookmarksError.nothingToDelete.message
            allBookmarksStatusText = nil
            touch()
            return 0
        }
        allBookmarksErrorText = nil
        allBookmarksStatusText = AllBookmarksLog.deletedStatusText(count: deleted)
        touch()
        return deleted
    }

    public var allBookmarksMarkdownText: String {
        let entries = visibleAllBookmarksEntries
        let grouped = AllBookmarksLog.sorted(entries, by: .trackThenTime)
        return AllBookmarksLog.markdown(for: grouped)
    }

    @discardableResult
    public func copyVisibleAllBookmarksAsMarkdown(to pasteboard: NSPasteboard = .general) -> Bool {
        let text = allBookmarksMarkdownText
        guard !text.isEmpty else {
            allBookmarksErrorText = AllBookmarksError.nothingToCopy.message
            allBookmarksStatusText = nil
            touch()
            return false
        }
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            allBookmarksErrorText = "Could not copy bookmarks"
            allBookmarksStatusText = nil
            touch()
            return false
        }
        allBookmarksErrorText = nil
        allBookmarksStatusText = AllBookmarksLog.copiedStatusText(count: visibleAllBookmarksEntries.count)
        touch()
        return true
    }

    private func persistAllBookmarksPreferences() {
        libraryStore?.saveAllBookmarksPreferences(allBookmarksPreferences)
    }
}
