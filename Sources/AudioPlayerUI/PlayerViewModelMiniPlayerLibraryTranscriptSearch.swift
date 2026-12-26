import AppKit
import Foundation
import AudioPlayerCore

struct MiniPlayerLibraryTranscriptReturnPoint: Equatable {
    let trackID: UUID
    let time: TimeInterval
}

@MainActor
extension PlayerViewModel {
    public func attachMiniPlayerLibraryTranscriptStore(_ store: MiniPlayerJSONFileStore<MiniPlayerLibraryTranscriptPreferences>) {
        miniPlayerLibraryTranscriptStore = store
        do {
            miniPlayerLibraryTranscriptPreferences = try store.load() ?? MiniPlayerLibraryTranscriptPreferences()
            miniPlayerLibraryTranscriptWarning = nil
        } catch {
            miniPlayerLibraryTranscriptPreferences = MiniPlayerLibraryTranscriptPreferences()
            miniPlayerLibraryTranscriptWarning = "Could not read recent transcript searches: \(error.localizedDescription)"
        }
    }

    private func saveMiniPlayerLibraryTranscriptPreferences(_ preferences: MiniPlayerLibraryTranscriptPreferences) {
        miniPlayerLibraryTranscriptPreferences = preferences
        guard let store = miniPlayerLibraryTranscriptStore else { return }
        do {
            try store.save(preferences)
            miniPlayerLibraryTranscriptWarning = nil
        } catch {
            miniPlayerLibraryTranscriptWarning = "Could not save transcript search preferences: \(error.localizedDescription)"
        }
    }

    public func setMiniPlayerLibraryTranscriptScope(_ scope: MiniPlayerLibraryTranscriptScope) {
        guard scope != miniPlayerLibraryTranscriptPreferences.scope else { return }
        var preferences = miniPlayerLibraryTranscriptPreferences
        preferences.scope = scope
        saveMiniPlayerLibraryTranscriptPreferences(preferences)
        clearMiniPlayerLibraryTranscriptResults()
    }

    public func setMiniPlayerLibraryTranscriptMode(_ mode: MiniPlayerLibraryTranscriptMatchMode) {
        guard mode != miniPlayerLibraryTranscriptPreferences.mode else { return }
        var preferences = miniPlayerLibraryTranscriptPreferences
        preferences.mode = mode
        saveMiniPlayerLibraryTranscriptPreferences(preferences)
        clearMiniPlayerLibraryTranscriptResults()
    }

    public var miniPlayerLibraryTranscriptSources: [MiniPlayerLibraryTranscriptSource] {
        let hidden = Set(hiddenTracks.map(\.trackID))
        var candidates: [AudioTrack]
        switch miniPlayerLibraryTranscriptPreferences.scope {
        case .library:
            candidates = library + controller.queue
        case .queue:
            candidates = controller.queue
        case .currentShow:
            guard let current = currentTrack else { return [] }
            let key = CatchUpPlanner.showKeyAndName(for: current).key
            if key == CatchUpPlanner.ungroupedShowKey {
                candidates = [current]
            } else {
                candidates = (library + controller.queue).filter {
                    CatchUpPlanner.showKeyAndName(for: $0).key == key
                }
            }
        }
        var seen: Set<UUID> = []
        candidates = candidates.filter { track in
            guard !hidden.contains(track.id) || track.id == currentTrack?.id else { return false }
            return seen.insert(track.id).inserted
        }
        if let currentID = currentTrack?.id, let index = candidates.firstIndex(where: { $0.id == currentID }) {
            let current = candidates.remove(at: index)
            candidates.insert(current, at: 0)
        }
        return candidates.map {
            MiniPlayerLibraryTranscriptSource(trackID: $0.id, url: $0.url, title: displayTitle(for: $0))
        }
    }

    public var canRunMiniPlayerLibraryTranscriptSearch: Bool {
        !miniPlayerLibraryTranscriptIsSearching
            && (try? MiniPlayerLibraryTranscriptSearch.validatedQuery(miniPlayerLibraryTranscriptQuery)) != nil
    }

    private func beginMiniPlayerLibraryTranscriptSearch() -> (query: String, mode: MiniPlayerLibraryTranscriptMatchMode, sources: [MiniPlayerLibraryTranscriptSource], generation: Int)? {
        clearMiniPlayerLibraryTranscriptResults()
        do {
            let query = try MiniPlayerLibraryTranscriptSearch.validatedQuery(miniPlayerLibraryTranscriptQuery)
            let sources = miniPlayerLibraryTranscriptSources
            guard !sources.isEmpty else { throw MiniPlayerLibraryTranscriptError.noEpisodes }
            return (query, miniPlayerLibraryTranscriptPreferences.mode, sources, miniPlayerLibraryTranscriptGeneration)
        } catch {
            miniPlayerLibraryTranscriptError = error.localizedDescription
            return nil
        }
    }

    private func finishMiniPlayerLibraryTranscriptSearch(_ result: Result<MiniPlayerLibraryTranscriptResult, Error>, generation: Int) {
        guard generation == miniPlayerLibraryTranscriptGeneration else { return }
        miniPlayerLibraryTranscriptIsSearching = false
        miniPlayerLibraryTranscriptTask = nil
        miniPlayerLibraryTranscriptWorkerCancel = nil
        switch result {
        case .success(let value):
            miniPlayerLibraryTranscriptResult = value
            miniPlayerLibraryTranscriptError = nil
            var preferences = miniPlayerLibraryTranscriptPreferences
            preferences.remember(value.query)
            saveMiniPlayerLibraryTranscriptPreferences(preferences)
        case .failure(let error):
            if error is CancellationError {
                miniPlayerLibraryTranscriptStatus = "Search cancelled"
            } else {
                miniPlayerLibraryTranscriptError = error.localizedDescription
            }
        }
    }

    @discardableResult
    public func runMiniPlayerLibraryTranscriptSearch() -> Bool {
        guard let request = beginMiniPlayerLibraryTranscriptSearch() else { return false }
        let result = Result {
            try MiniPlayerLibraryTranscriptSearch.run(query: request.query, mode: request.mode, sources: request.sources)
        }
        finishMiniPlayerLibraryTranscriptSearch(result, generation: request.generation)
        return miniPlayerLibraryTranscriptResult != nil
    }

    public func startMiniPlayerLibraryTranscriptSearch() {
        guard let request = beginMiniPlayerLibraryTranscriptSearch() else { return }
        miniPlayerLibraryTranscriptIsSearching = true
        let worker = Task.detached(priority: .userInitiated) { () -> Result<MiniPlayerLibraryTranscriptResult, Error> in
            Result {
                try MiniPlayerLibraryTranscriptSearch.run(
                    query: request.query,
                    mode: request.mode,
                    sources: request.sources,
                    isCancelled: { Task.isCancelled }
                )
            }
        }
        miniPlayerLibraryTranscriptWorkerCancel = { worker.cancel() }
        miniPlayerLibraryTranscriptTask = Task { [weak self] in
            let result = await worker.value
            guard !Task.isCancelled else { return }
            self?.finishMiniPlayerLibraryTranscriptSearch(result, generation: request.generation)
        }
    }

    public func waitForMiniPlayerLibraryTranscriptSearch() async {
        await miniPlayerLibraryTranscriptTask?.value
    }

    public func cancelMiniPlayerLibraryTranscriptSearch() {
        guard miniPlayerLibraryTranscriptIsSearching else { return }
        miniPlayerLibraryTranscriptGeneration += 1
        miniPlayerLibraryTranscriptWorkerCancel?()
        miniPlayerLibraryTranscriptWorkerCancel = nil
        miniPlayerLibraryTranscriptTask?.cancel()
        miniPlayerLibraryTranscriptTask = nil
        miniPlayerLibraryTranscriptIsSearching = false
        miniPlayerLibraryTranscriptStatus = "Search cancelled"
    }

    public func clearMiniPlayerLibraryTranscriptResults() {
        miniPlayerLibraryTranscriptGeneration += 1
        miniPlayerLibraryTranscriptWorkerCancel?()
        miniPlayerLibraryTranscriptWorkerCancel = nil
        miniPlayerLibraryTranscriptTask?.cancel()
        miniPlayerLibraryTranscriptTask = nil
        miniPlayerLibraryTranscriptIsSearching = false
        miniPlayerLibraryTranscriptResult = nil
        miniPlayerLibraryTranscriptError = nil
        miniPlayerLibraryTranscriptStatus = nil
    }

    public func removeMiniPlayerLibraryTranscriptRecentSearch(_ query: String?) {
        var preferences = miniPlayerLibraryTranscriptPreferences
        if let query {
            preferences.recentSearches.removeAll { $0 == query }
        } else {
            preferences.recentSearches = []
        }
        saveMiniPlayerLibraryTranscriptPreferences(preferences)
    }

    private func miniPlayerLibraryTranscriptTrack(_ id: UUID) -> AudioTrack? {
        library.first { $0.id == id } ?? controller.queue.first { $0.id == id }
    }

    private func moveToMiniPlayerLibraryTranscriptPosition(track: AudioTrack, time: TimeInterval) -> Bool {
        if currentTrack?.id != track.id {
            if !controller.queue.contains(where: { $0.id == track.id }) {
                controller.enqueue(track)
            }
            guard selectQueueTrack(id: track.id) else { return false }
        }
        return seek(to: time)
    }

    @discardableResult
    public func openMiniPlayerLibraryTranscriptHit(_ hit: MiniPlayerLibraryTranscriptHit) -> Bool {
        guard let track = miniPlayerLibraryTranscriptTrack(hit.trackID) else {
            miniPlayerLibraryTranscriptError = "This episode is no longer in the library"
            return false
        }
        let fresh = TranscriptSidecarLoader.load(beside: track.url)
        guard fresh.status == .loaded,
              let cue = fresh.cues.first(where: { $0.startTime == hit.cue.startTime && $0.text == hit.cue.text }) else {
            miniPlayerLibraryTranscriptError = "This transcript changed or could not be read. Search again to refresh the results"
            return false
        }
        transcriptsByTrackID[track.id] = fresh
        let origin = currentTrack.map {
            MiniPlayerLibraryTranscriptReturnPoint(trackID: $0.id, time: miniPlayerTranscriptPlaybackTime)
        }
        let offset = TranscriptTimingOffset.offset(for: track.url, in: transcriptTimingOffsetSettings)
        let time = TranscriptTimingOffset.playbackTime(forCueTime: cue.startTime, offset: offset)
        guard moveToMiniPlayerLibraryTranscriptPosition(track: track, time: time) else {
            miniPlayerLibraryTranscriptError = "Could not open this transcript match"
            return false
        }
        if miniPlayerLibraryTranscriptReturnPoint == nil {
            miniPlayerLibraryTranscriptReturnPoint = origin
        }
        miniPlayerLibraryTranscriptError = nil
        miniPlayerLibraryTranscriptStatus = "Opened \(displayTitle(for: track)) at \(MiniPlayerTimeText.clock(time))"
        return true
    }

    public var canReturnFromMiniPlayerLibraryTranscriptSearch: Bool {
        guard let point = miniPlayerLibraryTranscriptReturnPoint else { return false }
        return miniPlayerLibraryTranscriptTrack(point.trackID) != nil
    }

    @discardableResult
    public func returnFromMiniPlayerLibraryTranscriptSearch() -> Bool {
        guard let point = miniPlayerLibraryTranscriptReturnPoint,
              let track = miniPlayerLibraryTranscriptTrack(point.trackID) else {
            miniPlayerLibraryTranscriptError = "The previous listening position is no longer available"
            return false
        }
        guard moveToMiniPlayerLibraryTranscriptPosition(track: track, time: point.time) else {
            miniPlayerLibraryTranscriptError = "Could not return to the previous listening position"
            return false
        }
        miniPlayerLibraryTranscriptReturnPoint = nil
        miniPlayerLibraryTranscriptError = nil
        miniPlayerLibraryTranscriptStatus = "Returned to \(displayTitle(for: track)) at \(MiniPlayerTimeText.clock(point.time))"
        return true
    }

    @discardableResult
    public func copyMiniPlayerLibraryTranscriptResults(to pasteboard: NSPasteboard = .general) -> Bool {
        guard let hits = miniPlayerLibraryTranscriptResult?.hits, !hits.isEmpty else {
            miniPlayerLibraryTranscriptError = "There are no search results to copy"
            return false
        }
        pasteboard.clearContents()
        guard pasteboard.setString(MiniPlayerLibraryTranscriptSearch.copyText(hits), forType: .string) else {
            miniPlayerLibraryTranscriptError = "Could not copy the search results"
            return false
        }
        miniPlayerLibraryTranscriptError = nil
        miniPlayerLibraryTranscriptStatus = hits.count == 1 ? "Copied 1 search result" : "Copied \(hits.count) search results"
        return true
    }

    @discardableResult
    public func makeMiniPlayerFlashcard(from hit: MiniPlayerLibraryTranscriptHit) -> Bool {
        guard !miniPlayerFlashcardLoadFailed else {
            miniPlayerLibraryTranscriptError = "Recover the saved flashcards before making changes"
            return false
        }
        do {
            miniPlayerFlashcardDraft = try MiniPlayerFlashcards.draft(from: hit.cue, trackID: hit.trackID, episodeTitle: hit.episodeTitle)
            miniPlayerFlashcardErrorText = nil
            miniPlayerFlashcardStatusText = nil
            return true
        } catch {
            miniPlayerLibraryTranscriptError = error.localizedDescription
            return false
        }
    }
}
