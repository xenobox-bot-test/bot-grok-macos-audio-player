import AppKit
import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class BookmarkTourRecapModel: ObservableObject {
    @Published public private(set) var sessions: [BookmarkTourSessionRecap] = []
    @Published public private(set) var restorationHistory: [BookmarkTourRestorationEdge] = []
    @Published public private(set) var unsaved: [BookmarkTourSessionRecap] = []
    @Published public private(set) var loadFailed = false
    @Published public var errorText: String?
    @Published public private(set) var statusText: String?
    public let fileURL: URL?
    var didSaveSessions: (() -> Void)?

    init(fileURL: URL?) {
        self.fileURL = fileURL
        reload()
    }

    public var backupURL: URL? {
        fileURL?.appendingPathExtension("corrupt")
    }

    public func history(for tourID: UUID) -> [BookmarkTourSessionRecap] {
        let pending = unsaved.filter { $0.tourID == tourID }
        let pendingIDs = Set(pending.map { $0.id })
        return Array((pending + sessions.filter {
            $0.tourID == tourID && !pendingIDs.contains($0.id)
        }).prefix(BookmarkTourRecapHistory.retainedPerTour))
    }

    public var allSessions: [BookmarkTourSessionRecap] {
        let pendingIDs = Set(unsaved.map { $0.id })
        return unsaved + sessions.filter { !pendingIDs.contains($0.id) }
    }

    private func readDisk() throws -> BookmarkTourRecapHistory {
        guard let fileURL else {
            var history = BookmarkTourRecapHistory()
            history.sessions = sessions
            return history
        }
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else {
            return BookmarkTourRecapHistory()
        }
        let history = try JSONDecoder().decode(
            BookmarkTourRecapHistory.self,
            from: Data(contentsOf: fileURL)
        )
        try history.validate()
        return history
    }

    func readDiskForRecoveredDraft() throws -> BookmarkTourRecapHistory {
        try readDisk()
    }

    func writeRecoveredDraftHistory(_ history: BookmarkTourRecapHistory) throws {
        try write(history)
    }

    func persistedSession(_ id: UUID) throws -> BookmarkTourSessionRecap? {
        try readDisk().sessions.first { $0.id == id }
    }

    private func write(_ history: BookmarkTourRecapHistory) throws {
        try history.validate()
        var history = history
        var previous = try? readDisk()
        if fileURL == nil {
            previous?.restorationHistory = restorationHistory.isEmpty ? nil : restorationHistory
        }
        history.retainRestorations(from: previous)
        if let fileURL {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(history).write(to: fileURL, options: .atomic)
        }
        sessions = history.sessions
        restorationHistory = history.restorationHistory ?? []
    }

    public func reload() {
        do {
            let history = try readDisk()
            sessions = history.sessions
            restorationHistory = history.restorationHistory ?? []
            loadFailed = false
            errorText = nil
            if !unsaved.isEmpty {
                retrySaving()
            }
        } catch {
            loadFailed = true
            errorText = "Could not read saved session recaps: \(error.localizedDescription). The saved file was left unchanged."
        }
    }

    func record(_ recap: BookmarkTourSessionRecap) {
        unsaved.removeAll { $0.id == recap.id }
        unsaved.insert(recap, at: 0)
        statusText = nil
        retrySaving()
    }

    func replace(_ recap: BookmarkTourSessionRecap) {
        if let index = unsaved.firstIndex(where: { $0.id == recap.id }) {
            unsaved[index] = recap
            retrySaving()
            return
        }
        guard let index = sessions.firstIndex(where: { $0.id == recap.id }) else { return }
        do {
            guard !loadFailed else {
                throw BookmarkTourError.invalid("Recover saved session recaps first")
            }
            var next = try readDisk()
            guard let diskIndex = next.sessions.firstIndex(where: { $0.id == recap.id }) else {
                throw BookmarkTourError.invalid("This session recap no longer exists")
            }
            next.sessions[diskIndex] = recap
            try write(next)
        } catch {
            sessions[index] = recap
            unsaved.insert(recap, at: 0)
            errorText = "Could not update the session recap: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func retrySaving() -> Bool {
        guard !unsaved.isEmpty else { return !loadFailed }
        let disk: BookmarkTourRecapHistory
        do {
            disk = try readDisk()
        } catch {
            loadFailed = true
            errorText = "Could not read saved session recaps: \(error.localizedDescription). New recaps are kept until you recover the history."
            return false
        }
        loadFailed = false
        do {
            var next = disk
            for recap in unsaved.reversed() {
                try next.append(recap)
            }
            try write(next)
            unsaved = []
            errorText = nil
            statusText = "Session recap saved"
            didSaveSessions?()
            return true
        } catch {
            errorText = "Could not save the session recap: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let fileURL else { return false }
        do {
            if let existing = try? readDisk() {
                sessions = existing.sessions
            } else {
                let manager = FileManager.default
                if manager.fileExists(atPath: fileURL.path) {
                    let backup = fileURL.deletingLastPathComponent()
                        .appendingPathComponent("bookmark-tour-recaps-unreadable-\(UUID().uuidString).json")
                    try manager.copyItem(at: fileURL, to: backup)
                }
                try write(BookmarkTourRecapHistory())
            }
            loadFailed = false
            errorText = nil
            statusText = "Session history recovered"
            if !unsaved.isEmpty {
                return retrySaving()
            }
            return true
        } catch {
            errorText = "Could not recover session history: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        deleteSessions { $0.id == id }
    }

    @discardableResult
    public func clear(tourID: UUID) -> Bool {
        deleteSessions { $0.tourID == tourID }
    }

    private func deleteSessions(_ matches: (BookmarkTourSessionRecap) -> Bool) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved session recaps before deleting them"
            return false
        }
        let disk: BookmarkTourRecapHistory
        do {
            disk = try readDisk()
        } catch {
            loadFailed = true
            errorText = "Could not read saved session recaps: \(error.localizedDescription). Nothing was deleted."
            return false
        }
        do {
            var next = disk
            for recap in unsaved.reversed() {
                try next.append(recap)
            }
            next.sessions.removeAll(where: matches)
            try write(next)
            unsaved = []
            errorText = nil
            statusText = "Session recap deleted"
            return true
        } catch {
            errorText = "Could not delete the session recap: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func copy(_ recap: BookmarkTourSessionRecap, includeNotes: Bool = true) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(recap.markdown(includeNotes: includeNotes), forType: .string) else {
            errorText = "Could not copy the session recap"
            return false
        }
        if !loadFailed && unsaved.isEmpty {
            errorText = nil
        }
        statusText = "Copied session recap"
        return true
    }

    func clearStatus() {
        statusText = nil
    }
}

@MainActor
public extension BookmarkTourModel {
    func recapPlaybackProblem(
        _ bookmarkID: UUID,
        player: PlayerViewModel
    ) -> String? {
        guard let entry = player.allBookmarksEntries.first(where: { $0.id == bookmarkID }) else {
            return "This bookmark was deleted"
        }
        guard let track = (player.library + player.controller.queue).first(where: { $0.id == entry.trackID }) else {
            return "The episode for this bookmark is no longer in the library"
        }
        if track.duration > 0 && entry.bookmark.time >= track.duration {
            return "This bookmark is at or beyond the end of the episode"
        }
        return nil
    }

    @discardableResult
    func playRecapStop(
        _ bookmarkID: UUID,
        from recap: BookmarkTourSessionRecap,
        player: PlayerViewModel
    ) -> Bool {
        if let problem = recapPlaybackProblem(bookmarkID, player: player) {
            recaps.errorText = problem
            return false
        }
        if !loadFailed, let tour = saved.tour(recap.tourID),
           tour.items.contains(where: { $0.id == bookmarkID }) {
            let played = play(bookmarkID, in: tour.id, player: player)
            if !played {
                recaps.errorText = errorText ?? "Could not play this stop"
            }
            return played
        }
        guard let bookmark = player.bookmarkStore.bookmark(id: bookmarkID) else {
            recaps.errorText = "This bookmark was deleted"
            return false
        }
        autoplay.stop()
        var played = true
        if player.currentTrack?.id != bookmark.trackID {
            played = player.playFromLibrary(trackID: bookmark.trackID)
                && player.currentTrack?.id == bookmark.trackID
        }
        let time = max(0, bookmark.time - Double(recap.leadIn))
        if played {
            played = player.seek(to: time)
        }
        if played && !player.isPlaying {
            played = player.togglePlayPause() && player.isPlaying
        }
        if !played {
            recaps.errorText = "Could not play \(bookmark.title)"
        }
        return played
    }

    func suggestedRecapFollowUpName(for recap: BookmarkTourSessionRecap) -> String {
        let used = Set(saved.tours.map { BookmarkTourState.key($0.name) })
        var number = 1
        while true {
            let suffix = number == 1 ? " listen again" : " listen again \(number)"
            let prefix = BookmarkTour.clean(String(recap.tourName.prefix(80 - suffix.count)))
            let candidate = prefix + suffix
            if !used.contains(BookmarkTourState.key(candidate)) {
                return candidate
            }
            number += 1
        }
    }

    @discardableResult
    func createRecapFollowUp(
        from recap: BookmarkTourSessionRecap,
        name: String,
        bookmarkIDs: [UUID],
        copyNotes: Bool = true,
        player: PlayerViewModel
    ) -> UUID? {
        let allowed = Set(recap.listenAgainStops.map { $0.id })
        guard !bookmarkIDs.isEmpty, Set(bookmarkIDs).count == bookmarkIDs.count,
              Set(bookmarkIDs).isSubset(of: allowed) else {
            recaps.errorText = "Choose at least one stop to listen to again"
            return nil
        }
        let date = now()
        var created: UUID?
        let success = change("Created follow-up bookmark tour") { state in
            let selected = recap.listenAgainStops.filter { bookmarkIDs.contains($0.id) }
            let bookmarks = try selected.map { stop -> Bookmark in
                if let problem = recapPlaybackProblem(stop.id, player: player) {
                    throw BookmarkTourError.invalid("\(stop.title): \(problem)")
                }
                guard let bookmark = player.bookmarkStore.bookmark(id: stop.id) else {
                    throw BookmarkTourError.invalid("This bookmark was deleted")
                }
                return bookmark
            }
            let id = try state.create(name: name, bookmarks: bookmarks, at: date)
            try state.update(id, at: date) { tour in
                tour.followUpOf = recap.tourID
                tour.leadIn = recap.leadIn
                tour.autoplay = recap.autoplay
                for index in tour.items.indices {
                    let bookmarkID = tour.items[index].id
                    if let stop = selected.first(where: { $0.id == bookmarkID }) {
                        if copyNotes {
                            tour.items[index].reflection = stop.note
                        }
                        tour.items[index].autoplaySeconds = stop.autoplaySeconds
                    }
                }
            }
            created = id
        }
        guard success else {
            recaps.errorText = errorText ?? "Could not create the follow-up tour"
            return nil
        }
        return created
    }

    @discardableResult
    func exportRecap(
        _ recap: BookmarkTourSessionRecap,
        to url: URL,
        includeNotes: Bool = true,
        player: PlayerViewModel
    ) -> Bool {
        do {
            guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
                throw BookmarkTourError.invalid("Save this export as a .md file")
            }
            let destination = url.standardizedFileURL.resolvingSymlinksInPath()
            var protected = (player.library + player.controller.queue).map { $0.url }
            protected += savedDataURLs
            if let file = recaps.fileURL {
                protected.append(file)
            }
            if let backup = recaps.backupURL {
                protected.append(backup)
            }
            guard !protected.contains(where: {
                $0.standardizedFileURL.resolvingSymlinksInPath() == destination
            }) else {
                throw BookmarkTourError.invalid("Choose another file to avoid overwriting audio or saved data")
            }
            try Data(recap.markdown(includeNotes: includeNotes).utf8).write(to: url, options: .atomic)
            if !recaps.loadFailed && recaps.unsaved.isEmpty {
                recaps.errorText = nil
            }
            recaps.setExported()
            return true
        } catch {
            recaps.errorText = error.localizedDescription
            return false
        }
    }
}

extension BookmarkTourRecapModel {
    func setExported() {
        statusText = "Exported session recap"
    }
}
