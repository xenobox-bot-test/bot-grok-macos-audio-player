import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class SpeakerSearchModel: ObservableObject {
    public let storage = SpeakerToolStorage<SpeakerSearchState>()
    public let playback = SpeakerSequencePlayer()
    @Published public var query = SpeakerSearchQuery()

    private weak var player: PlayerViewModel?
    private var subscriptions = Set<AnyCancellable>()
    private var lastCheckpointWrite = Date.distantPast

    public init() {
        storage.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        playback.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        playback.onChange = { [weak self] in self?.saveCheckpoint() }
        playback.onTick = { [weak self] in
            guard let self else { return }
            if Date().timeIntervalSince(self.lastCheckpointWrite) >= 5 {
                self.saveCheckpoint()
            }
        }
        playback.onFinished = { [weak self] in
            guard let self, !self.storage.loadFailed else { return }
            self.storage.change(nil, recordUndo: false) { $0.checkpoint = nil }
        }
    }

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var map: SpeakerMapState { player?.speakerMap.saved ?? SpeakerMapState() }
    public var sourceFailed: Bool { player?.speakerMap.loadFailed ?? false }
    public var summaries: [SpeakerSearchSummary] { storage.saved.summaries(map: map) }

    public var searchError: String? {
        do {
            try query.validate()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    public var results: [SpeakerSearchResult] {
        guard !sourceFailed else { return [] }
        return (try? storage.saved.search(query: query, map: map, tracks: tracks)) ?? []
    }

    public func attach(_ store: StudyFileStore<SpeakerSearchState>) {
        playback.stop()
        storage.attach(store)
        query = storage.saved.lastQuery
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        player.speakerMap.stopPlayback()
        objectWillChange.send()
    }

    public func close() {
        playback.stop()
        saveQuery()
    }

    @discardableResult
    public func saveQuery() -> Bool {
        guard !storage.loadFailed else { return false }
        let value = query
        return storage.change(nil, recordUndo: false) { $0.lastQuery = value }
    }

    public func toggleSpeaker(_ name: String) {
        let key = SpeakerToolText.key(storage.saved.canonical(name))
        let existing = query.speakers.contains { SpeakerToolText.key(storage.saved.canonical($0)) == key }
        if existing {
            query.speakers.removeAll { SpeakerToolText.key(storage.saved.canonical($0)) == key }
        } else {
            query.speakers.append(name)
        }
    }

    public func isSelected(_ name: String) -> Bool {
        let key = SpeakerToolText.key(storage.saved.canonical(name))
        return query.speakers.contains { SpeakerToolText.key(storage.saved.canonical($0)) == key }
    }

    @discardableResult
    public func saveAlias(id: UUID? = nil, name: String, aliasesText: String) -> Bool {
        let aliases = aliasesText.components(separatedBy: .newlines)
            .map(SpeakerToolText.clean)
            .filter { !$0.isEmpty }
        let group = SpeakerAliasGroup(id: id ?? UUID(), name: name, aliases: aliases)
        return storage.change("Saved speaker names") { try $0.putAlias(group) }
    }

    @discardableResult
    public func deleteAlias(_ id: UUID) -> Bool {
        storage.change("Removed speaker name group") { state in
            guard state.aliases.contains(where: { $0.id == id }) else {
                throw SpeakerMapError.invalid("This speaker group no longer exists")
            }
            state.aliases.removeAll { $0.id == id }
        }
    }

    @discardableResult
    public func saveSearch(name: String, replacing: Bool = false) -> Bool {
        let value = query
        return storage.change("Saved search") { state in
            try state.saveSearch(name: name, query: value, replacing: replacing)
            state.lastQuery = value
        }
    }

    public func applySearch(_ id: UUID) {
        guard let search = storage.saved.searches.first(where: { $0.id == id }) else {
            storage.errorText = "This saved search no longer exists"
            return
        }
        query = search.query
        storage.dismissError()
        if let episode = query.episodeID, !tracks.contains(where: { $0.id == episode }) {
            storage.errorText = "The episode used by this saved search is no longer in the library. Choose another episode or all episodes"
        }
    }

    @discardableResult
    public func renameSearch(_ id: UUID, to name: String) -> Bool {
        storage.change("Renamed saved search") { state in
            guard let index = state.searches.firstIndex(where: { $0.id == id }) else {
                throw SpeakerMapError.invalid("This saved search no longer exists")
            }
            state.searches[index].name = SpeakerToolText.clean(name)
        }
    }

    @discardableResult
    public func deleteSearch(_ id: UUID) -> Bool {
        storage.change("Deleted saved search") { state in
            guard state.searches.contains(where: { $0.id == id }) else {
                throw SpeakerMapError.invalid("This saved search no longer exists")
            }
            state.searches.removeAll { $0.id == id }
        }
    }

    @discardableResult
    public func play(from resultID: UUID? = nil, onlyOne: Bool = false) -> Bool {
        guard let player else { return false }
        guard !sourceFailed else {
            storage.errorText = "Recover the speaker map before playing"
            return false
        }
        if let error = searchError {
            storage.errorText = error
            return false
        }
        var selected = results
        if let resultID {
            guard let index = selected.firstIndex(where: { $0.id == resultID }) else {
                storage.errorText = "This search result is no longer available"
                return false
            }
            selected = onlyOne ? [selected[index]] : Array(selected[index...])
        }
        let turns = storage.saved.playbackTurns(results: selected, map: map, includeContext: query.includeContext)
        guard !turns.isEmpty else {
            storage.errorText = "No speaker turns match this search"
            return false
        }
        player.speakerMap.stopPlayback()
        storage.dismissError()
        return playback.start(turns, player: player)
    }

    private func saveCheckpoint() {
        guard let position = playback.position, !playback.queue.isEmpty, !storage.loadFailed else { return }
        let checkpoint = SpeakerSearchCheckpoint(queue: playback.queue, index: playback.index, position: position)
        lastCheckpointWrite = Date()
        storage.change(nil, recordUndo: false) { $0.checkpoint = checkpoint }
    }

    @discardableResult
    public func resume() -> Bool {
        guard let player else { return false }
        guard !sourceFailed, !storage.loadFailed else {
            storage.errorText = "Recover saved data before resuming"
            return false
        }
        playback.stop()
        guard let checkpoint = storage.saved.checkpoint,
              checkpoint.queue.indices.contains(checkpoint.index) else {
            storage.errorText = "There is no saved listening position"
            return false
        }
        var current: [UUID: SpeakerTurn] = [:]
        for turn in map.turns { current[turn.id] = turn }
        let remaining = Array(checkpoint.queue[checkpoint.index...])
        let valid = remaining.filter { current[$0.id] == $0 }
        guard let first = valid.first else {
            storage.errorText = "The remaining speaker turns were changed or deleted. Start a new search"
            return false
        }
        let offset = first.id == checkpoint.queue[checkpoint.index].id && checkpoint.position < first.end - 0.1
            ? checkpoint.position : nil
        player.speakerMap.stopPlayback()
        let started = playback.start(valid, player: player, offset: offset)
        let removed = remaining.count - valid.count
        if removed > 0 {
            storage.statusText = "Skipped \(removed) speaker turns that were changed or deleted"
        }
        return started
    }

    @discardableResult
    public func discardCheckpoint() -> Bool {
        playback.stop()
        return storage.change("Cleared saved listening position", recordUndo: false) { $0.checkpoint = nil }
    }

    @discardableResult
    public func undo() -> Bool {
        storage.undo { previous, current in
            previous.checkpoint = current.checkpoint
            previous.lastQuery = current.lastQuery
        }
    }

    @discardableResult
    public func recover() -> Bool {
        playback.stop()
        let success = storage.recover()
        if success { query = storage.saved.lastQuery }
        return success
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        guard let player, !sourceFailed else {
            storage.errorText = "Recover the speaker map before exporting"
            return false
        }
        if let error = searchError {
            storage.errorText = error
            return false
        }
        let content = SpeakerToolText.markdown(results.map { $0.turn }, title: "Speaker Search", tracks: tracks)
        return storage.export(content, to: url, tracks: tracks, speakerMap: player.speakerMap)
    }
}
