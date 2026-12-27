import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ListeningClubModel: ObservableObject {
    @Published public private(set) var state = ListeningClubState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activeID: UUID?
    @Published public private(set) var activeEpisodeID: UUID?
    @Published public private(set) var activeMemberID: UUID?
    @Published private var undoHistory: [ListeningClubState] = []

    private var store: StudyFileStore<ListeningClubState>?
    private weak var player: PlayerViewModel?
    private let driver = AudioToolPlaybackDriver()
    private var lastSaved: TimeInterval = 0
    private var recordedExternalSeeks = 0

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

    public func attach(_ store: StudyFileStore<ListeningClubState>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? ListeningClubState()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved listening clubs: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = ListeningClubState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "Listening clubs were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover listening clubs: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    public func report(_ error: Error) {
        errorText = error.localizedDescription
    }

    @discardableResult
    private func commit(_ next: ListeningClubState, undo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved listening clubs before making changes"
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
            errorText = "Could not save listening clubs: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func edit(_ id: UUID, stopping: Bool = false, undo: Bool = true,
                     _ body: (inout ListeningClub) throws -> Void) -> Bool {
        applyEdit(id, stopping: stopping, undo: undo, capturing: true, body)
    }

    private func applyEdit(_ id: UUID, stopping: Bool, undo: Bool, capturing: Bool,
                           _ body: (inout ListeningClub) throws -> Void) -> Bool {
        if capturing { capture() }
        guard let i = state.clubs.firstIndex(where: { $0.id == id }) else {
            errorText = "This listening club no longer exists"
            return false
        }
        do {
            var next = state
            try body(&next.clubs[i])
            try next.validate()
            if stopping && activeID == id {
                stop()
                next = state
                try body(&next.clubs[i])
            }
            return commit(next, undo: undo)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func create(name: String, firstMember: String) -> UUID? {
        do {
            let club = try ListeningClub(name: name, firstMember: firstMember)
            capture()
            var next = state
            next.clubs.append(club)
            next.selectedID = club.id
            guard commit(next) else { return nil }
            statusText = "Created \(club.name)"
            return club.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard state.selectedID != id, state.clubs.contains(where: { $0.id == id }) else { return }
        capture()
        var next = state
        next.selectedID = id
        _ = commit(next, undo: false)
    }

    @discardableResult
    public func switchMember(_ memberID: UUID, in id: UUID) -> Bool {
        edit(id, stopping: true, undo: false) { club in
            guard club.members.contains(where: { $0.id == memberID }) else {
                throw AudioToolError.invalid("This member no longer exists")
            }
            club.activeMemberID = memberID
        }
    }

    @discardableResult
    public func nominate(_ trackID: UUID, in id: UUID) -> Bool {
        edit(id) { club in
            guard let track = self.player?.library.first(where: { $0.id == trackID }) else {
                throw AudioToolError.invalid("Choose a recording from the library")
            }
            try club.nominate(track)
        }
    }

    @discardableResult
    public func replaceAudio(_ episodeID: UUID, with trackID: UUID, in id: UUID) -> Bool {
        edit(id, stopping: true) { club in
            guard let track = self.player?.library.first(where: { $0.id == trackID }) else {
                throw AudioToolError.invalid("Choose replacement audio from the library")
            }
            try club.replaceAudio(episodeID, with: track)
        }
    }

    public func unavailableReason(_ episode: ListeningClubEpisode) -> String? {
        guard let player else { return "The player is not connected" }
        do {
            let track = try episode.audio.validate(in: player.library)
            if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
                return "The audio file is missing"
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard state.clubs.contains(where: { $0.id == id }) else {
            errorText = "This listening club no longer exists"
            return false
        }
        if activeID == id { stop() }
        capture()
        var next = state
        next.clubs.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.clubs.first?.id }
        return commit(next)
    }

    public func undo() {
        guard canUndo, let previous = undoHistory.last else { return }
        stop()
        if commit(previous, undo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last listening club change"
        }
    }

    @discardableResult
    public func play(_ episodeID: UUID, in id: UUID, at requested: TimeInterval? = nil) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved listening clubs before playing"
            return false
        }
        capture()
        guard let club = state.clubs.first(where: { $0.id == id }),
              let episode = club.episode(episodeID), let member = club.activeMemberID else {
            errorText = "Choose a club member and an episode"
            return false
        }
        do {
            let saved = club.listeningProgress(member: member, episode: episodeID)
            var time = requested ?? saved?.position ?? episode.audio.start
            if requested == nil && time >= episode.audio.end {
                time = episode.audio.start
            }
            _ = try driver.preflight(episode.audio, at: time)
            stop()
            try driver.start(episode.audio, at: time)
            activeID = id
            activeEpisodeID = episodeID
            activeMemberID = member
            lastSaved = time
            recordedExternalSeeks = driver.externalSeekCount
            guard edit(id, undo: false, { club in
                club.selectedEpisodeID = episodeID
                try club.updateProgress(member: member, episode: episodeID, time: time, advanceFurthest: false)
            }) else {
                driver.end(pause: true)
                clearActive()
                return false
            }
            statusText = "Playing \(episode.audio.sourceTitle) for \(club.memberName(member))"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func seek(_ episodeID: UUID, in id: UUID, to time: TimeInterval) -> Bool {
        guard let club = state.clubs.first(where: { $0.id == id }),
              let episode = club.episode(episodeID), let member = club.activeMemberID else {
            errorText = "Choose a club member and an episode"
            return false
        }
        guard time.isFinite, time >= episode.audio.start, time < episode.audio.end else {
            errorText = "Choose a position inside the episode"
            return false
        }
        capture()
        do {
            if activeID == id && activeEpisodeID == episodeID {
                try driver.seek(to: time)
            }
            return applyEdit(id, stopping: false, undo: false, capturing: false) {
                try $0.updateProgress(member: member, episode: episodeID, time: time, advanceFurthest: false)
            }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func togglePause() {
        capture()
        do {
            try driver.togglePause()
            capture()
            saveProgress()
            statusText = driver.isPlaying ? "Playing club episode" : "Paused club episode"
        } catch {
            errorText = error.localizedDescription
        }
    }

    public func stop() {
        guard isActive else { return }
        capture()
        driver.end(pause: true)
        saveProgress()
        clearActive()
        statusText = "Club playback stopped"
    }

    public func relinquish() {
        guard isActive else { return }
        capture()
        driver.end(pause: false)
        saveProgress()
        clearActive()
        statusText = "Club playback ended because another player tool started"
    }

    public func check() {
        driver.check()
    }

    private func clearActive() {
        activeID = nil
        activeEpisodeID = nil
        activeMemberID = nil
    }

    private func capture() {
        guard driver.isActive else { return }
        driver.capture()
        record(driver.position)
    }

    private func record(_ time: TimeInterval, completed: Bool = false) {
        guard let activeID, let activeEpisodeID, let activeMemberID,
              let i = state.clubs.firstIndex(where: { $0.id == activeID }) else { return }
        do {
            let previous = state.clubs[i].listeningProgress(member: activeMemberID, episode: activeEpisodeID)
            let externalSeek = driver.externalSeekCount != recordedExternalSeeks
            recordedExternalSeeks = driver.externalSeekCount
            let continuous = previous.map {
                $0.position <= $0.furthest + 2 && (!externalSeek || time <= $0.furthest + 2)
            } ?? true
            try state.clubs[i].updateProgress(member: activeMemberID, episode: activeEpisodeID,
                                              time: time, completed: completed,
                                              advanceFurthest: continuous)
        } catch {
            errorText = error.localizedDescription
        }
    }

    @discardableResult
    private func saveProgress() -> Bool {
        guard !loadFailed else { return false }
        do {
            try state.validate()
            try store?.save(state)
            lastSaved = driver.position
            return true
        } catch {
            errorText = "Could not save listening club progress: \(error.localizedDescription)"
            return false
        }
    }

    private func handle(_ event: AudioToolPlaybackEvent) {
        guard isActive else { return }
        switch event {
        case .tick:
            record(driver.position)
            if abs(driver.position - lastSaved) >= 5, !saveProgress() {
                driver.end(pause: true)
                clearActive()
                statusText = "Club playback paused because progress could not be saved"
            }
        case .completed:
            let club = state.clubs.first(where: { $0.id == activeID })
            let progress = activeEpisodeID.flatMap { club?.listeningProgress(member: activeMemberID, episode: $0) }
            let externalSeek = driver.externalSeekCount != recordedExternalSeeks
            let reachedEnd = progress.map {
                $0.position <= $0.furthest + 2 &&
                    (!externalSeek || driver.position <= $0.furthest + 2)
            } ?? false
            record(driver.position, completed: reachedEnd)
            saveProgress()
            clearActive()
            statusText = reachedEnd ? "Finished the club episode" :
                "Reached the end. Listen to earlier sections before marking the episode as finished"
        case .interrupted(let message, let failed):
            record(driver.position)
            saveProgress()
            clearActive()
            statusText = message
            if failed { errorText = message }
        }
    }

    @discardableResult
    public func export(_ id: UUID, to url: URL, portable: Bool) -> Bool {
        capture()
        do {
            guard let club = state.clubs.first(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This listening club no longer exists")
            }
            try club.validate()
            let data: Data
            if portable {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                data = try encoder.encode(club)
            } else {
                data = Data(club.report().utf8)
            }
            try writeAudioToolExport(data, to: url, player: player, storage: store?.fileURL)
            if !loadFailed { errorText = nil }
            statusText = "Exported \(club.name)"
            return true
        } catch {
            errorText = "Could not export the listening club: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func importClub(from url: URL) -> UUID? {
        do {
            let data = try readAudioToolImport(url)
            var club: ListeningClub
            do {
                club = try JSONDecoder().decode(ListeningClub.self, from: data)
            } catch {
                throw AudioToolError.invalid("This file is not a valid listening club")
            }
            try club.validate()
            club.id = UUID()
            let library = player?.library ?? []
            for i in club.episodes.indices {
                let audio = club.episodes[i].audio
                if library.contains(where: { $0.id == audio.trackID }) { continue }
                let matches = library.filter {
                    String($0.title.prefix(200)).caseInsensitiveCompare(audio.sourceTitle) == .orderedSame &&
                        $0.duration + 0.001 >= audio.end
                }
                if matches.count == 1, let match = matches.first {
                    club.episodes[i].audio.trackID = match.id
                }
            }
            capture()
            var next = state
            next.clubs.append(club)
            next.selectedID = club.id
            guard commit(next) else { return nil }
            let missing = club.episodes.filter { unavailableReason($0) != nil }.count
            statusText = missing == 0 ? "Imported \(club.name)" :
                "Imported \(club.name). \(missing) episodes need replacement audio"
            return club.id
        } catch {
            errorText = "Could not import the listening club: \(error.localizedDescription)"
            return nil
        }
    }
}
