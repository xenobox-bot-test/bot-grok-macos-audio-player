import Combine
import Foundation
import AudioPlayerCore

public struct SpeakerTurnDraft: Identifiable, Equatable {
    public var id: UUID
    public var trackID: UUID
    public var speaker: String
    public var startText: String
    public var endText: String
    public var text: String

    public init(_ turn: SpeakerTurn) {
        id = turn.id
        trackID = turn.trackID
        speaker = turn.speaker
        startText = SpeakerMapTime.format(turn.start)
        endText = SpeakerMapTime.format(turn.end)
        text = turn.text
    }
}

public struct SpeakerLiveMark: Equatable {
    public let trackID: UUID
    public let speaker: String
    public let start: TimeInterval
}

@MainActor
public final class SpeakerMapModel: ObservableObject {
    @Published public private(set) var saved = SpeakerMapState()
    @Published public var selectedTrackID: UUID?
    @Published public var draft: SpeakerTurnDraft?
    @Published public private(set) var importPreview: SpeakerImportPreview?
    @Published public private(set) var liveMark: SpeakerLiveMark?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [SpeakerMapState] = []
    @Published public private(set) var playbackQueue: [SpeakerTurn] = []
    @Published public private(set) var playbackIndex = 0
    @Published public var excludedSpeakers: Set<String> = []
    @Published public var search = ""

    private var store: StudyFileStore<SpeakerMapState>?
    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private var expectedSeekCount = 0
    public var automaticMonitoring = true

    public init() {}

    deinit {
        monitor?.cancel()
    }

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var selectedTrack: AudioTrack? { tracks.first { $0.id == selectedTrackID } }
    public var turns: [SpeakerTurn] {
        guard let selectedTrackID else { return [] }
        return saved.turns(for: selectedTrackID)
    }
    public var speakers: [SpeakerTalkTime] {
        guard let selectedTrackID else { return [] }
        return saved.talkTimes(for: selectedTrackID)
    }
    public var includedTurns: [SpeakerTurn] {
        turns.filter { !excludedSpeakers.contains($0.speakerKey) }
    }
    public var visibleTurns: [SpeakerTurn] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return includedTurns.filter {
            query.isEmpty || $0.speaker.localizedCaseInsensitiveContains(query) || $0.text.localizedCaseInsensitiveContains(query)
        }
    }
    public var canEdit: Bool { !loadFailed && draft == nil && liveMark == nil }
    public var activeTurn: SpeakerTurn? {
        playbackQueue.indices.contains(playbackIndex) ? playbackQueue[playbackIndex] : nil
    }
    public var missingTrackIDs: [UUID] {
        let available = Set(tracks.map { $0.id })
        var seen = Set<UUID>()
        return saved.turns.compactMap { turn in
            guard !available.contains(turn.trackID), seen.insert(turn.trackID).inserted else { return nil }
            return turn.trackID
        }
    }

    var protectedFileURLs: [URL] {
        guard let store else { return [] }
        return [store.fileURL, store.backupURL]
    }

    public func attach(_ store: StudyFileStore<SpeakerMapState>) {
        self.store = store
        reload()
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        if selectedTrack == nil {
            selectedTrackID = player.currentTrack?.id ?? tracks.first?.id
        } else if let current = player.currentTrack, draft == nil, liveMark == nil {
            selectedTrackID = current.id
        }
        excludedSpeakers = []
        importPreview = nil
        search = ""
        objectWillChange.send()
    }

    public func close() {
        stopPlayback()
        draft = nil
        liveMark = nil
        importPreview = nil
    }

    @discardableResult
    public func selectTrack(_ id: UUID?) -> Bool {
        guard draft == nil, liveMark == nil else {
            errorText = "Save or cancel the current speaker turn before changing episodes"
            return false
        }
        guard id == nil || tracks.contains(where: { $0.id == id }) else {
            errorText = "This episode is no longer in the library"
            return false
        }
        stopPlayback()
        selectedTrackID = id
        excludedSpeakers = []
        importPreview = nil
        search = ""
        dismissError()
        statusText = nil
        return true
    }

    public func reload() {
        guard let store else { return }
        stopPlayback()
        do {
            saved = try store.load() ?? SpeakerMapState()
            loadFailed = false
            errorText = nil
            draft = nil
            liveMark = nil
            importPreview = nil
            undoStack = []
            excludedSpeakers = []
        } catch {
            loadFailed = true
            errorText = "Could not read the saved speaker map: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: SpeakerMapState
            var reset = false
            do {
                value = try store.load() ?? SpeakerMapState()
            } catch is DecodingError {
                value = SpeakerMapState()
                reset = true
            } catch is SpeakerMapError {
                value = SpeakerMapState()
                reset = true
            }
            if reset { try store.save(value) }
            saved = value
            loadFailed = false
            errorText = nil
            draft = nil
            liveMark = nil
            importPreview = nil
            undoStack = []
            excludedSpeakers = []
            statusText = reset ? "Started a new speaker map and backed up the unreadable data" : "Speaker map recovered"
            return true
        } catch {
            errorText = "Could not recover the speaker map: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func change(_ message: String, savingDraft: Bool = false, finishingLiveMark: Bool = false, _ body: (inout SpeakerMapState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved speaker map before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel the speaker turn you are editing first"
            return false
        }
        guard liveMark == nil || finishingLiveMark else {
            errorText = "Finish or cancel marking the current speaker first"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            if next != saved {
                try store?.save(next)
                stopPlayback()
                undoStack.append(saved)
                if undoStack.count > 30 { undoStack.removeFirst() }
                saved = next
                importPreview = nil
            }
            let keys = Set(turns.map { $0.speakerKey })
            excludedSpeakers.formIntersection(keys)
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func beginNew() -> Bool {
        guard canEdit, let track = selectedTrack else { return false }
        var start = 0.0
        if let player, player.currentTrack?.id == track.id, player.currentTime.isFinite {
            start = max(0, player.currentTime)
        } else {
            start = turns.last?.end ?? 0
        }
        if track.duration > 0, start >= track.duration {
            start = max(0, track.duration - 10)
        }
        var end = start + 10
        if track.duration > 0 { end = min(end, track.duration) }
        if let next = turns.first(where: { $0.start > start && $0.start < end }), next.start - start >= 0.1 {
            end = next.start
        }
        draft = SpeakerTurnDraft(SpeakerTurn(trackID: track.id, speaker: turns.last?.speaker ?? "", start: start, end: end))
        dismissError()
        return true
    }

    @discardableResult
    public func edit(_ id: UUID) -> Bool {
        guard canEdit, let turn = turns.first(where: { $0.id == id }) else { return false }
        draft = SpeakerTurnDraft(turn)
        dismissError()
        return true
    }

    public func cancelDraft() {
        draft = nil
        dismissError()
    }

    public func useCurrentTime(forEnd: Bool) {
        guard var value = draft, let player, player.currentTrack?.id == value.trackID else {
            errorText = "Play this episode before capturing its current time"
            return
        }
        if forEnd {
            value.endText = SpeakerMapTime.format(player.currentTime)
        } else {
            value.startText = SpeakerMapTime.format(player.currentTime)
        }
        draft = value
        dismissError()
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard let value = draft else { return false }
        let success = change("Saved speaker turn", savingDraft: true) { state in
            guard let track = self.tracks.first(where: { $0.id == value.trackID }) else {
                throw SpeakerMapError.invalid("This episode is no longer in the library")
            }
            let turn = SpeakerTurn(
                id: value.id,
                trackID: value.trackID,
                speaker: value.speaker,
                start: try SpeakerMapTime.parse(value.startText),
                end: try SpeakerMapTime.parse(value.endText),
                text: value.text
            )
            try state.put(turn, track: track)
        }
        if success { draft = nil }
        return success
    }

    @discardableResult
    public func beginLiveMark(speaker: String) -> Bool {
        guard canEdit else { return false }
        guard let player, let track = selectedTrack, player.currentTrack?.id == track.id else {
            errorText = "Play this episode before marking a speaker while listening"
            return false
        }
        let name = speaker.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !name.isEmpty, name.count <= 80 else {
            errorText = "Enter a speaker name of 1 to 80 characters"
            return false
        }
        guard player.currentTime.isFinite, player.currentTime >= 0 else {
            errorText = "The current playback time is unavailable"
            return false
        }
        stopPlayback()
        liveMark = SpeakerLiveMark(trackID: track.id, speaker: name, start: player.currentTime)
        dismissError()
        statusText = "Marking \(name). Finish when this speaker stops talking"
        return true
    }

    @discardableResult
    public func finishLiveMark() -> Bool {
        guard let mark = liveMark else { return false }
        guard let player, let track = tracks.first(where: { $0.id == mark.trackID }),
              player.currentTrack?.id == mark.trackID else {
            errorText = "The episode changed. Cancel this mark and add the turn manually"
            return false
        }
        let turn = SpeakerTurn(trackID: track.id, speaker: mark.speaker, start: mark.start, end: player.currentTime)
        let success = change("Saved the marked speaker turn", finishingLiveMark: true) { state in
            try state.put(turn, track: track)
        }
        if success { liveMark = nil }
        return success
    }

    public func cancelLiveMark() {
        liveMark = nil
        dismissError()
        statusText = nil
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        change("Deleted speaker turn") { try $0.remove(id) }
    }

    @discardableResult
    public func rename(_ speaker: String, to newName: String) -> Bool {
        guard let id = selectedTrackID else { return false }
        return change("Updated speaker name") { try $0.rename(speaker: speaker, to: newName, trackID: id) }
    }

    @discardableResult
    public func split(_ id: UUID, at time: TimeInterval, secondSpeaker: String) -> Bool {
        change("Split speaker turn") { try $0.split(id, at: time, secondSpeaker: secondSpeaker) }
    }

    @discardableResult
    public func split(_ id: UUID, timeText: String, secondSpeaker: String) -> Bool {
        change("Split speaker turn") {
            let time = try SpeakerMapTime.parse(timeText)
            try $0.split(id, at: time, secondSpeaker: secondSpeaker)
        }
    }

    @discardableResult
    public func removeMissing(_ id: UUID) -> Bool {
        guard missingTrackIDs.contains(id) else { return false }
        return change("Removed speaker turns for the missing episode") { state in
            state.turns.removeAll { $0.trackID == id }
        }
    }

    @discardableResult
    public func clearSelectedEpisode() -> Bool {
        guard let id = selectedTrackID else { return false }
        return change("Cleared speaker turns for this episode") { state in
            state.turns.removeAll { $0.trackID == id }
        }
    }

    @discardableResult
    public func undo() -> Bool {
        guard canEdit, let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            stopPlayback()
            saved = previous
            undoStack.removeLast()
            importPreview = nil
            excludedSpeakers.formIntersection(Set(turns.map { $0.speakerKey }))
            errorText = nil
            statusText = "Undid the last speaker map change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func prepareImport(file: URL? = nil, continueUnlabeled: Bool = false) -> Bool {
        guard canEdit, let player, let track = selectedTrack else { return false }
        importPreview = nil
        do {
            let document: TranscriptDocument
            if let file {
                guard file.isFileURL, let format = TranscriptFormat.format(forFileExtension: file.pathExtension) else {
                    throw SpeakerMapError.invalid("Choose an SRT or WebVTT transcript")
                }
                let scoped = file.startAccessingSecurityScopedResource()
                defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 10_000_000 else {
                    throw SpeakerMapError.invalid("Choose a transcript smaller than 10 MB")
                }
                let data = try Data(contentsOf: file)
                guard let text = TranscriptTextDecoder.decode(data) else {
                    throw SpeakerMapError.invalid("Could not read this transcript")
                }
                let cues = TranscriptParser.parse(text, format: format)
                document = TranscriptDocument(sourceFileName: file.lastPathComponent, cues: cues, status: cues.isEmpty ? .empty : .loaded)
            } else {
                document = player.transcriptsByTrackID[track.id] ?? TranscriptSidecarLoader.load(beside: track.url)
            }
            switch document.status {
            case .missing:
                throw SpeakerMapError.invalid("No transcript was found beside this episode. Choose an SRT or WebVTT file")
            case .unreadable:
                throw SpeakerMapError.invalid("Could not read the transcript for this episode")
            case .empty:
                throw SpeakerMapError.invalid("This transcript contains no timed lines")
            case .loaded:
                break
            }
            let offset = TranscriptTimingOffset.offset(for: track.url, in: player.transcriptTimingOffsetSettings)
            let preview = try saved.preview(cues: document.cues, track: track, offset: offset, continueUnlabeled: continueUnlabeled)
            importPreview = preview
            errorText = nil
            statusText = preview.turns.isEmpty
                ? "No new speaker turns found. Transcript lines need labels such as Alice: Hello"
                : "Review the speaker turns before importing"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func cancelImport() {
        importPreview = nil
        statusText = nil
    }

    @discardableResult
    public func applyImport() -> Bool {
        guard let preview = importPreview, let track = selectedTrack else { return false }
        let success = change("Imported \(preview.turns.count) speaker turns") { state in
            try state.apply(preview, track: track)
        }
        if success { importPreview = nil }
        return success
    }

    public func toggleSpeaker(_ key: String) {
        if excludedSpeakers.contains(key) {
            excludedSpeakers.remove(key)
        } else {
            excludedSpeakers.insert(key)
        }
        stopPlayback()
    }

    public func showAllSpeakers() {
        excludedSpeakers = []
        stopPlayback()
    }

    @discardableResult
    public func playTurn(_ id: UUID) -> Bool {
        guard let turn = turns.first(where: { $0.id == id }) else {
            errorText = "This speaker turn no longer exists"
            return false
        }
        return startPlayback([turn])
    }

    @discardableResult
    public func playIncluded(fromCurrentTime: Bool = false) -> Bool {
        var queue = includedTurns
        guard !queue.isEmpty else {
            errorText = "Include at least one speaker to play"
            return false
        }
        if fromCurrentTime, let player, player.currentTrack?.id == selectedTrackID {
            let time = player.currentTime
            queue = queue.filter { $0.end > time + 0.05 }
            guard !queue.isEmpty else {
                errorText = "There are no remaining turns for the included speakers"
                return false
            }
            if queue[0].start < time {
                queue[0].start = time
            }
        }
        return startPlayback(queue)
    }

    private func startPlayback(_ queue: [SpeakerTurn]) -> Bool {
        stopPlayback()
        guard let first = queue.first, let player,
              let track = tracks.first(where: { $0.id == first.trackID }) else {
            errorText = "This episode is no longer in the library"
            return false
        }
        if track.duration > 0, queue.contains(where: { $0.end > track.duration }) {
            errorText = "A saved speaker turn is beyond the end of this episode. Edit or delete that turn"
            return false
        }
        guard player.playFromLibrary(trackID: track.id) else {
            errorText = "Could not play this episode. Check that its audio file is available"
            return false
        }
        guard player.seek(to: first.start) else {
            pausePlayer(trackID: track.id)
            errorText = "Could not move to this speaker turn"
            return false
        }
        playbackQueue = queue
        playbackIndex = 0
        expectedSeekCount = player.controller.userSeekCount
        dismissError()
        statusText = "Playing \(first.speaker)"
        if automaticMonitoring {
            monitor = Task { [weak self] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: 80_000_000)
                    } catch {
                        return
                    }
                    guard let self, !Task.isCancelled else { return }
                    self.checkPlayback()
                    if self.playbackQueue.isEmpty { return }
                }
            }
        }
        return true
    }

    public func checkPlayback() {
        guard let turn = activeTurn else { return }
        guard let player, player.currentTrack?.id == turn.trackID else {
            clearPlayback()
            statusText = "Speaker playback ended because the episode changed"
            return
        }
        let time = player.currentTime
        guard time.isFinite else {
            stopPlayback()
            errorText = "The current playback time is unavailable"
            return
        }
        if player.controller.userSeekCount != expectedSeekCount {
            clearPlayback()
            statusText = "Speaker playback ended because you moved to another position"
            return
        }
        if time >= turn.end {
            advance()
        } else if time < turn.start - 0.5 {
            clearPlayback()
            statusText = "Speaker playback ended because you moved to another position"
        }
    }

    private func advance() {
        guard let player, let current = activeTurn else { return }
        let nextIndex = playbackIndex + 1
        guard playbackQueue.indices.contains(nextIndex) else {
            let trackID = current.trackID
            clearPlayback()
            pausePlayer(trackID: trackID)
            statusText = "Finished playing the selected speaker turns"
            return
        }
        let next = playbackQueue[nextIndex]
        guard player.seek(to: next.start) else {
            stopPlayback()
            errorText = "Could not move to the next speaker turn"
            return
        }
        playbackIndex = nextIndex
        expectedSeekCount = player.controller.userSeekCount
        if !player.isPlaying {
            _ = player.togglePlayPause()
        }
        guard player.isPlaying else {
            stopPlayback()
            errorText = "Could not continue playing this episode"
            return
        }
        statusText = "Playing \(next.speaker)"
    }

    public func nextTurn() {
        guard activeTurn != nil else { return }
        advance()
    }

    public func togglePlaybackPause() {
        guard let player, let turn = activeTurn else { return }
        guard player.currentTrack?.id == turn.trackID else {
            clearPlayback()
            return
        }
        if player.isPlaying {
            pausePlayer(trackID: turn.trackID)
        } else {
            _ = player.togglePlayPause()
            if !player.isPlaying {
                errorText = "Could not resume this episode"
            }
        }
    }

    public func stopPlayback() {
        guard let turn = activeTurn else {
            clearPlayback()
            return
        }
        clearPlayback()
        pausePlayer(trackID: turn.trackID)
        statusText = "Stopped speaker playback"
    }

    private func pausePlayer(trackID: UUID) {
        guard let player, player.currentTrack?.id == trackID, player.isPlaying else { return }
        _ = player.controller.pause()
        player.refresh()
    }

    private func clearPlayback() {
        monitor?.cancel()
        monitor = nil
        playbackQueue = []
        playbackIndex = 0
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        guard !loadFailed, let track = selectedTrack else {
            errorText = "Choose an available episode and recover the speaker map before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
            errorText = "Save this export as a .md file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = Set(tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() })
        if let store {
            protected.insert(store.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            protected.insert(store.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved speaker data"
            return false
        }
        do {
            try Data(saved.markdown(for: track).utf8).write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported speaker map"
            return true
        } catch {
            errorText = "Could not export speaker map: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
