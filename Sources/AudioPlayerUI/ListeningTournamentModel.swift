import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ListeningTournamentModel: ObservableObject {
    @Published public private(set) var state = ListeningTournamentState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activeID: UUID?
    @Published public private(set) var activeMatchID: UUID?
    @Published public private(set) var activeSide: ListeningTournamentSide?
    @Published public private(set) var position: TimeInterval = 0
    @Published public private(set) var activeSegment: AudioToolSegment?
    @Published private var undoHistory: [ListeningTournamentState] = []

    private var store: StudyFileStore<ListeningTournamentState>?
    private weak var player: PlayerViewModel?
    private let driver = AudioToolPlaybackDriver()

    public init() {
        driver.onEvent = { [weak self] event in self?.handle(event) }
    }

    public var isActive: Bool { activeID != nil }
    public var isPlaying: Bool { driver.isPlaying }
    public var canUndo: Bool { !undoHistory.isEmpty && !loadFailed }

    public func connect(player: PlayerViewModel) {
        if let current = self.player, current !== player { stop() }
        self.player = player
        driver.player = player
    }

    public func attach(_ store: StudyFileStore<ListeningTournamentState>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? ListeningTournamentState()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved listening tournaments: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = ListeningTournamentState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "Tournaments were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover listening tournaments: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    private func commit(_ next: ListeningTournamentState, undo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved tournaments before making changes"
            return false
        }
        do {
            try next.validate()
            try store?.save(next)
            if undo && state != next {
                undoHistory.append(state)
                if undoHistory.count > 30 { undoHistory.removeFirst() }
            }
            state = next
            errorText = nil
            return true
        } catch {
            errorText = "Could not save listening tournaments: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func edit(_ id: UUID, undo: Bool = true, _ body: (inout ListeningTournament) throws -> Void) -> Bool {
        guard let index = state.tournaments.firstIndex(where: { $0.id == id }) else {
            errorText = "This tournament no longer exists"
            return false
        }
        do {
            var next = state
            try body(&next.tournaments[index])
            return commit(next, undo: undo)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func create(name: String, trackIDs: [UUID], blind: Bool = true, requireListening: Bool = true,
                       excerptLength: TimeInterval = 30, placement: ListeningExcerptPlacement = .beginning,
                       shuffle: Bool = false) -> UUID? {
        do {
            let library = player?.library ?? []
            var tracks: [AudioTrack] = []
            for id in trackIDs {
                guard let track = library.first(where: { $0.id == id }) else {
                    throw AudioToolError.invalid("A selected recording was removed from the library")
                }
                tracks.append(track)
            }
            if shuffle { tracks.shuffle() }
            let tournament = try ListeningTournament(
                name: name, tracks: tracks, blind: blind, requireListening: requireListening,
                excerptLength: excerptLength, placement: placement
            )
            try tournament.validate()
            var next = state
            next.tournaments.append(tournament)
            next.selectedID = tournament.id
            guard commit(next) else { return nil }
            statusText = "Created \(tournament.name)"
            return tournament.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard state.selectedID != id, state.tournaments.contains(where: { $0.id == id }) else { return }
        var next = state
        next.selectedID = id
        _ = commit(next, undo: false)
    }

    @discardableResult
    public func rename(_ id: UUID, to name: String) -> Bool {
        edit(id) { $0.name = try AudioToolText.name(name, label: "tournament name") }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard state.tournaments.contains(where: { $0.id == id }) else {
            errorText = "This tournament no longer exists"
            return false
        }
        stopIfActive(id)
        var next = state
        next.tournaments.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.tournaments.first?.id }
        return commit(next)
    }

    public func undo() {
        guard canUndo else { return }
        stop()
        guard let previous = undoHistory.last else { return }
        if commit(previous, undo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last tournament change"
        }
    }

    @discardableResult
    public func configure(_ id: UUID, excerptLength: TimeInterval, placement: ListeningExcerptPlacement,
                          requireListening: Bool) -> Bool {
        guard excerptLength.isFinite, excerptLength >= 1, excerptLength <= 600 else {
            errorText = "Choose an excerpt length between 1 and 600 seconds"
            return false
        }
        stopIfActive(id)
        return edit(id) {
            $0.excerptLength = excerptLength
            $0.placement = placement
            $0.requireListening = requireListening
        }
    }

    @discardableResult
    public func reveal(_ id: UUID) -> Bool {
        let result = edit(id) { $0.revealed = true }
        if result { statusText = "Recording names are now visible" }
        return result
    }

    @discardableResult
    public func hide(_ id: UUID) -> Bool {
        edit(id) {
            $0.blind = true
            $0.revealed = false
        }
    }

    @discardableResult
    public func reset(_ id: UUID, shuffle: Bool) -> Bool {
        guard state.tournaments.contains(where: { $0.id == id }) else {
            errorText = "This tournament no longer exists"
            return false
        }
        stopIfActive(id)
        let result = edit(id) { $0.reset(shuffle: shuffle) }
        if result { statusText = shuffle ? "Started a new shuffled bracket" : "Reset the tournament" }
        return result
    }

    @discardableResult
    public func replaceAudio(_ entryID: UUID, with trackID: UUID, in id: UUID) -> Bool {
        guard let track = player?.library.first(where: { $0.id == trackID }),
              let tournament = state.tournaments.first(where: { $0.id == id }) else {
            errorText = "Choose replacement audio from the library"
            return false
        }
        do {
            var candidate = tournament
            try candidate.replaceAudio(entryID: entryID, with: track)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        stopIfActive(id)
        return edit(id) { try $0.replaceAudio(entryID: entryID, with: track) }
    }

    public func isMissing(_ entry: ListeningTournamentEntry) -> Bool {
        guard let track = player?.library.first(where: { $0.id == entry.trackID }) else { return true }
        return track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path)
    }

    @discardableResult
    public func play(_ id: UUID, matchID: UUID, side: ListeningTournamentSide) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved tournaments before playing"
            return false
        }
        guard let tournament = state.tournaments.first(where: { $0.id == id }),
              let match = tournament.match(matchID),
              let entry = tournament.entry(match.entryID(side)) else {
            errorText = "This recording is not available in the match"
            return false
        }
        guard let track = player?.library.first(where: { $0.id == entry.trackID }) else {
            errorText = "\(tournament.displayName(entry.id)) was removed from the library. Choose replacement audio"
            return false
        }
        do {
            let segment = try tournament.excerpt(for: track)
            _ = try driver.preflight(segment, at: segment.start)
            stop()
            try driver.start(segment, at: segment.start)
            activeID = id
            activeMatchID = matchID
            activeSide = side
            activeSegment = segment
            position = segment.start
            guard edit(id, undo: false, { try $0.markListened(matchID: matchID, entryID: entry.id) }) else {
                stop()
                return false
            }
            statusText = "Playing \(side.title): \(tournament.displayName(entry.id))"
            return true
        } catch {
            if !driver.isActive { clearActive() }
            if tournament.hidesIdentities {
                errorText = "Could not play \(tournament.displayName(entry.id)). Check or replace its audio"
            } else {
                errorText = error.localizedDescription
            }
            return false
        }
    }

    @discardableResult
    public func vote(_ id: UUID, matchID: UUID, side: ListeningTournamentSide, note: String = "") -> Bool {
        guard let tournament = state.tournaments.first(where: { $0.id == id }),
              let winner = tournament.match(matchID)?.entryID(side) else {
            errorText = "Choose a recording in this match"
            return false
        }
        do {
            var candidate = tournament
            try candidate.vote(matchID: matchID, winner: winner, note: note)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        if activeID == id && activeMatchID == matchID { stop() }
        let result = edit(id) { try $0.vote(matchID: matchID, winner: winner, note: note) }
        if result, let updated = state.tournaments.first(where: { $0.id == id }) {
            if let champion = updated.champion {
                statusText = "Tournament finished. Winner: \(updated.displayName(champion.id))"
            } else {
                statusText = "\(updated.displayName(winner)) advanced to the next round"
            }
        }
        return result
    }

    public func togglePause() {
        do {
            try driver.togglePause()
            position = driver.position
            statusText = driver.isPlaying ? "Playing tournament excerpt" : "Paused tournament excerpt"
        } catch {
            errorText = error.localizedDescription
        }
    }

    @discardableResult
    public func seek(to time: TimeInterval) -> Bool {
        do {
            try driver.seek(to: time)
            position = time
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func stop() {
        guard isActive else { return }
        driver.end(pause: true)
        clearActive()
        statusText = "Tournament playback stopped"
    }

    public func relinquish() {
        guard isActive else { return }
        driver.end(pause: false)
        clearActive()
        statusText = "Tournament playback ended because another player tool started"
    }

    public func check() {
        driver.check()
    }

    private func stopIfActive(_ id: UUID) {
        if activeID == id { stop() }
    }

    private func clearActive() {
        activeID = nil
        activeMatchID = nil
        activeSide = nil
        activeSegment = nil
    }

    private func handle(_ event: AudioToolPlaybackEvent) {
        guard isActive else { return }
        position = driver.position
        switch event {
        case .tick:
            break
        case .completed:
            clearActive()
            statusText = "Finished the excerpt"
        case .interrupted(let message, let failed):
            clearActive()
            statusText = message
            if failed { errorText = message }
        }
    }

    @discardableResult
    public func exportReport(_ id: UUID, to url: URL) -> Bool {
        do {
            guard let tournament = state.tournaments.first(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This tournament no longer exists")
            }
            try tournament.validate()
            try writeAudioToolExport(Data(tournament.report().utf8), to: url, player: player, storage: store?.fileURL)
            if !loadFailed { errorText = nil }
            statusText = "Exported the tournament report"
            return true
        } catch {
            errorText = "Could not export the tournament report: \(error.localizedDescription)"
            return false
        }
    }
}
