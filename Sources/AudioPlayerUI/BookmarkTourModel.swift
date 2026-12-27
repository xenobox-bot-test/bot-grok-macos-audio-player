import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class BookmarkTourModel: ObservableObject {
    @Published public private(set) var saved = BookmarkTourState()
    @Published public private(set) var loadFailed = false
    @Published public var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var recoveredSession: BookmarkTourRecoveredSession?
    @Published public private(set) var checkpointError: String?
    @Published public private(set) var recoveredNoteError: String?
    @Published public private(set) var canClearCheckpoint = false
    private var store: MiniPlayerJSONFileStore<BookmarkTourState>?
    public var now: () -> Date = { Date() }
    var autoplayStorage: BookmarkTourAutoplayModel?
    private var recapsStorage: BookmarkTourRecapModel?

    public var recaps: BookmarkTourRecapModel {
        if let recapsStorage { return recapsStorage }
        let url = store.map { store in
            store.fileURL.deletingLastPathComponent().appendingPathComponent(
                store.fileURL.deletingPathExtension().lastPathComponent + "-session-recaps.json"
            )
        }
        let value = BookmarkTourRecapModel(fileURL: url)
        value.didSaveSessions = { [weak self] in
            self?.cleanUpPersistedCheckpoint()
        }
        recapsStorage = value
        return value
    }

    var savedDataURLs: [URL] {
        guard let store else { return [] }
        let checkpoint = store.fileURL.deletingLastPathComponent().appendingPathComponent(
            store.fileURL.deletingPathExtension().lastPathComponent + "-autoplay-checkpoint.json"
        )
        return [store.fileURL, store.backupURL, checkpoint]
    }

    var hasActiveCheckpointSession: Bool {
        autoplayStorage?.hasCheckpointSession ?? false
    }

    func setRecoveredSession(_ value: BookmarkTourRecoveredSession?) {
        if recoveredSession?.id != value?.id {
            setRecoveredNoteError(nil)
        }
        if recoveredSession != value {
            recoveredSession = value
        }
    }

    func setRecoveredNoteError(_ value: String?) {
        if recoveredNoteError != value {
            recoveredNoteError = value
        }
    }

    func setCheckpointError(_ value: String?, canClear: Bool = false) {
        if checkpointError != value {
            checkpointError = value
        }
        let clear = value != nil && canClear
        if canClearCheckpoint != clear {
            canClearCheckpoint = clear
        }
    }

    public var autoplay: BookmarkTourAutoplayModel {
        if let autoplayStorage { return autoplayStorage }
        let value = BookmarkTourAutoplayModel(tours: self)
        autoplayStorage = value
        return value
    }

    public init() {}

    public func attach(_ store: MiniPlayerJSONFileStore<BookmarkTourState>) {
        if let current = self.store, current.fileURL != store.fileURL {
            if autoplayStorage?.isActive == true {
                autoplayStorage?.stop()
            }
            setRecoveredSession(nil)
            setCheckpointError(nil)
        }
        self.store = store
        recapsStorage = nil
        reload()
    }

    public func reload() {
        guard let store else { return }
        do {
            let value = try store.load() ?? BookmarkTourState()
            try value.validate()
            saved = value
            loadFailed = false
            errorText = nil
        } catch {
            loadFailed = true
            errorText = "Could not read saved bookmark tours: \(error.localizedDescription)"
        }
        autoplayStorage?.toursDidChange()
        recoverCheckpoint()
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            if let existing = try? store.load(), (try? existing.validate()) != nil {
                saved = existing
            } else {
                let manager = FileManager.default
                if manager.fileExists(atPath: store.fileURL.path) {
                    let backup = store.fileURL.deletingLastPathComponent()
                        .appendingPathComponent("bookmark-tours-unreadable-\(UUID().uuidString).json")
                    try manager.copyItem(at: store.fileURL, to: backup)
                }
                let empty = BookmarkTourState()
                try empty.validate()
                try JSONEncoder().encode(empty).write(to: store.fileURL, options: .atomic)
                saved = empty
            }
            loadFailed = false
            errorText = nil
            statusText = "Bookmark tours recovered"
            autoplayStorage?.toursDidChange()
            return true
        } catch {
            errorText = "Could not recover bookmark tours: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func change(_ status: String?, _ body: (inout BookmarkTourState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved bookmark tours before making changes"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            if next != saved {
                try store?.save(next)
                saved = next
                autoplayStorage?.observeSessionChanges()
                autoplayStorage?.toursDidChange()
                autoplayStorage?.saveCheckpointAfterChange()
            }
            errorText = nil
            statusText = status
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func update(_ id: UUID, status: String? = nil, _ body: (inout BookmarkTour) throws -> Void) -> Bool {
        let date = now()
        return change(status) { state in
            try state.update(id, at: date, body)
        }
    }

    @discardableResult
    public func create(name: String, bookmarkIDs: [UUID], player: PlayerViewModel) -> UUID? {
        var created: UUID?
        let date = now()
        let success = change("Created bookmark tour") { state in
            let bookmarks = try bookmarkIDs.map { id -> Bookmark in
                guard let bookmark = player.bookmarkStore.bookmark(id: id) else {
                    throw BookmarkTourError.invalid("A selected bookmark was deleted. Choose the bookmarks again")
                }
                return bookmark
            }
            created = try state.create(name: name, bookmarks: bookmarks, at: date)
        }
        return success ? created : nil
    }

    @discardableResult
    public func add(bookmarkIDs: [UUID], to id: UUID, player: PlayerViewModel) -> Bool {
        update(id, status: "Added bookmarks to tour") { tour in
            let bookmarks = try bookmarkIDs.map { bookmarkID -> Bookmark in
                guard let bookmark = player.bookmarkStore.bookmark(id: bookmarkID) else {
                    throw BookmarkTourError.invalid("A selected bookmark was deleted. Choose the bookmarks again")
                }
                return bookmark
            }
            try tour.add(bookmarks)
        }
    }

    public func stops(for tour: BookmarkTour, player: PlayerViewModel) -> [BookmarkTourStop] {
        BookmarkTourState.stops(
            for: tour,
            entries: player.allBookmarksEntries,
            tracks: player.library + player.controller.queue
        )
    }

    @discardableResult
    public func removeUnavailable(from id: UUID, player: PlayerViewModel) -> Bool {
        guard let tour = saved.tour(id) else {
            errorText = "This bookmark tour no longer exists"
            return false
        }
        let ids = Set(stops(for: tour, player: player).filter { !$0.isAvailable }.map { $0.id })
        return update(id, status: "Removed unavailable stops") { tour in
            try tour.remove(ids)
        }
    }

    @discardableResult
    public func play(_ bookmarkID: UUID, in id: UUID, player: PlayerViewModel) -> Bool {
        play(bookmarkID, in: id, player: player, position: nil)
    }

    func play(_ bookmarkID: UUID, in id: UUID, player: PlayerViewModel, position: TimeInterval?) -> Bool {
        autoplayStorage?.manualPlaybackWillStart()
        guard !loadFailed else {
            errorText = "Recover saved bookmark tours before playing a tour"
            return false
        }
        guard let tour = saved.tour(id),
              let stop = stops(for: tour, player: player).first(where: { $0.id == bookmarkID }) else {
            errorText = "This stop is no longer in the bookmark tour"
            return false
        }
        guard stop.isAvailable, let entry = stop.entry else {
            errorText = stop.problem ?? "This bookmark is unavailable"
            return false
        }
        let previous = tour.currentBookmarkID
        guard update(id, { $0.currentBookmarkID = bookmarkID }) else { return false }

        let trackID = entry.trackID
        var played = true
        if player.currentTrack?.id != trackID {
            played = player.playFromLibrary(trackID: trackID) && player.currentTrack?.id == trackID
        }
        let time = position ?? max(0, entry.bookmark.time - Double(tour.leadIn))
        if played {
            played = player.seek(to: time)
        }
        if played && !player.isPlaying {
            played = player.togglePlayPause() && player.isPlaying
        }
        guard played else {
            let message = "Could not play \(entry.displayTrackTitle) from \(AllBookmarksLog.clock(time))"
            _ = update(id, { tour in
                if let previous, tour.items.contains(where: { $0.bookmarkID == previous }) {
                    tour.currentBookmarkID = previous
                }
            })
            errorText = message
            return false
        }
        statusText = "Playing \(stop.title)"
        return true
    }

    @discardableResult
    public func resume(_ id: UUID, player: PlayerViewModel) -> Bool {
        guard let tour = saved.tour(id) else {
            errorText = "This bookmark tour no longer exists"
            return false
        }
        let all = stops(for: tour, player: player)
        let start = tour.currentBookmarkID.flatMap { current in all.firstIndex { $0.id == current } } ?? 0
        let ordered = Array(all.dropFirst(start)) + Array(all.prefix(start))
        guard let next = ordered.first(where: { $0.isAvailable && $0.item.status == .pending }) else {
            errorText = "This tour has no available stops left to review. Restart the tour or add bookmarks"
            return false
        }
        return play(next.id, in: id, player: player)
    }

    @discardableResult
    public func export(
        _ id: UUID,
        to url: URL,
        search: String,
        includeNotes: Bool,
        player: PlayerViewModel
    ) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved bookmark tours before exporting"
            return false
        }
        do {
            guard let tour = saved.tour(id) else {
                throw BookmarkTourError.invalid("This bookmark tour no longer exists")
            }
            guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
                throw BookmarkTourError.invalid("Save this export as a .md file")
            }
            let destination = url.standardizedFileURL.resolvingSymlinksInPath()
            var protected = (player.library + player.controller.queue).map { $0.url }
            if let store { protected += [store.fileURL, store.backupURL] }
            guard !protected.contains(where: { $0.standardizedFileURL.resolvingSymlinksInPath() == destination }) else {
                throw BookmarkTourError.invalid("Choose another file to avoid overwriting audio or saved data")
            }
            let shown = BookmarkTourState.visible(
                stops(for: tour, player: player),
                filter: tour.filter,
                search: search
            )
            let content = try BookmarkTourState.markdown(tour: tour, stops: shown, includeNotes: includeNotes)
            try Data(content.utf8).write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported bookmark tour"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }
}
