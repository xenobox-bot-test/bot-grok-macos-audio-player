import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class SpeakerToolStorage<Value: StudyPersistedState>: ObservableObject {
    @Published public private(set) var saved = Value()
    @Published public var errorText: String?
    @Published public var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [Value] = []
    public private(set) var store: StudyFileStore<Value>?

    public init() {}

    public func attach(_ store: StudyFileStore<Value>) {
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? Value()
            loadFailed = false
            errorText = nil
            undoStack = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved data: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: Value
            var reset = false
            do {
                value = try store.load() ?? Value()
            } catch is DecodingError {
                value = Value()
                reset = true
            } catch is SpeakerMapError {
                value = Value()
                reset = true
            }
            if reset { try store.save(value) }
            saved = value
            loadFailed = false
            undoStack = []
            errorText = nil
            statusText = reset ? "Started again and backed up the unreadable data" : "Saved data recovered"
            return true
        } catch {
            errorText = "Could not recover saved data: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func change(_ message: String?, recordUndo: Bool = true, _ body: (inout Value) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved data before making changes"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            if next != saved {
                try store?.save(next)
                if recordUndo {
                    undoStack.append(saved)
                    if undoStack.count > 30 { undoStack.removeFirst() }
                }
                saved = next
            }
            errorText = nil
            if let message { statusText = message }
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func undo(preserving: ((inout Value, Value) -> Void)? = nil) -> Bool {
        guard !loadFailed, var previous = undoStack.last else { return false }
        preserving?(&previous, saved)
        do {
            try previous.validate()
            try store?.save(previous)
            undoStack.removeLast()
            saved = previous
            errorText = nil
            statusText = "Undid the last change"
            return true
        } catch {
            errorText = "Could not undo: \(error.localizedDescription)"
            return false
        }
    }

    func updateUndoHistory(_ body: (inout Value) -> Void) {
        guard !undoStack.isEmpty else { return }
        var history = undoStack
        for index in history.indices {
            body(&history[index])
        }
        undoStack = history
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func export(_ content: String, to url: URL, tracks: [AudioTrack], speakerMap: SpeakerMapModel) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved data before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
            errorText = "Save this export as a .md file"
            return false
        }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorText = "There is nothing to export"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = tracks.map { $0.url }
        if let store { protected += [store.fileURL, store.backupURL] }
        protected += speakerMap.protectedFileURLs
        guard !protected.contains(where: { $0.standardizedFileURL.resolvingSymlinksInPath() == destination }) else {
            errorText = "Choose another file to avoid overwriting audio or saved data"
            return false
        }
        do {
            try Data(content.utf8).write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported Markdown"
            return true
        } catch {
            errorText = "Could not export: \(error.localizedDescription)"
            return false
        }
    }
}

@MainActor
public final class SpeakerSequencePlayer: ObservableObject {
    @Published public private(set) var queue: [SpeakerTurn] = []
    @Published public private(set) var index = 0
    @Published public private(set) var warnings: [String] = []
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var waiting = false

    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private var expectedSeekCount = 0
    private var loadedAny = false
    public var automaticMonitoring = true
    public var onChange: (() -> Void)?
    public var onSegmentEnd: ((SpeakerTurn) -> Bool)?
    public var onTick: (() -> Void)?
    public var onFinished: (() -> Void)?
    public var onInterrupted: (() -> Void)?
    public var onStopped: (() -> Void)?

    public init() {}

    deinit {
        monitor?.cancel()
    }

    public var active: SpeakerTurn? {
        queue.indices.contains(index) ? queue[index] : nil
    }

    public var isPlaying: Bool {
        guard let active, let player, player.currentTrack?.id == active.trackID else { return false }
        return player.isPlaying
    }

    public var position: TimeInterval? {
        guard let active else { return nil }
        guard let player, player.currentTrack?.id == active.trackID,
              player.currentTime.isFinite else { return active.start }
        return min(active.end, max(active.start, player.currentTime))
    }

    public static func unavailableReason(_ turn: SpeakerTurn, tracks: [AudioTrack]) -> String? {
        guard let track = tracks.first(where: { $0.id == turn.trackID }) else {
            return "Episode is no longer in the library"
        }
        if track.duration > 0, turn.end > track.duration {
            return "This turn is beyond the end of the episode"
        }
        return nil
    }

    @discardableResult
    public func start(_ turns: [SpeakerTurn], player: PlayerViewModel, offset: TimeInterval? = nil, skipUnavailable: Bool = true) -> Bool {
        stop()
        self.player = player
        warnings = []
        errorText = nil
        statusText = nil
        guard !turns.isEmpty else {
            errorText = "There are no speaker turns to play"
            return false
        }
        queue = turns
        index = 0
        loadedAny = false
        let started = load(from: 0, offset: offset, skipUnavailable: skipUnavailable)
        if started, automaticMonitoring {
            monitor = Task { [weak self] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: 80_000_000)
                    } catch {
                        return
                    }
                    guard let self, !Task.isCancelled else { return }
                    self.check()
                    if self.queue.isEmpty { return }
                }
            }
        }
        return started
    }

    private func load(from startIndex: Int, offset: TimeInterval? = nil, skipUnavailable: Bool) -> Bool {
        guard let player else {
            clear()
            return false
        }
        var candidate = startIndex
        while queue.indices.contains(candidate) {
            let turn = queue[candidate]
            var failure = Self.unavailableReason(turn, tracks: player.portableToolTracks)
            if failure == nil {
                if player.playFromLibrary(trackID: turn.trackID) {
                    var time = turn.start
                    if candidate == startIndex, let offset, offset.isFinite, offset >= turn.start, offset < turn.end {
                        time = offset
                    }
                    if player.seek(to: time) {
                        index = candidate
                        loadedAny = true
                        waiting = false
                        expectedSeekCount = player.controller.userSeekCount
                        statusText = "Playing \(turn.speaker)"
                        onChange?()
                        return true
                    }
                    pausePlayer(turn.trackID)
                    failure = "Could not move to this speaker turn"
                } else {
                    failure = "Could not play this episode. Check that its audio file is available"
                }
            }
            let message = "\(turn.speaker) at \(SpeakerMapTime.format(turn.start)): \(failure ?? "Unavailable")"
            if !skipUnavailable {
                clear()
                errorText = message
                onInterrupted?()
                return false
            }
            warnings.append(message)
            candidate += 1
        }
        clear()
        if !loadedAny {
            errorText = "None of the selected speaker turns could be played"
            onInterrupted?()
        } else {
            statusText = "Finished playing the selected speaker turns"
            onFinished?()
        }
        return false
    }

    public func check() {
        guard let turn = active, let player else { return }
        guard player.currentTrack?.id == turn.trackID else {
            interrupt("Playback ended because the episode changed")
            return
        }
        if case .failed = player.controller.state {
            let failure = "\(turn.speaker): The audio could not be played"
            warnings.append(failure)
            pausePlayer(turn.trackID)
            advance(skipUnavailable: true)
            return
        }
        guard player.controller.userSeekCount == expectedSeekCount else {
            interrupt("Playback ended because you moved to another position")
            return
        }
        if waiting {
            onTick?()
            return
        }
        let time = player.currentTime
        guard time.isFinite else {
            stop()
            errorText = "The current playback time is unavailable"
            return
        }
        if time >= turn.end {
            if let onSegmentEnd, onSegmentEnd(turn) { return }
            advance(skipUnavailable: true)
        } else if time < turn.start - 0.5 {
            interrupt("Playback ended because you moved to another position")
        } else {
            onTick?()
        }
    }

    public func hold() {
        guard let turn = active else { return }
        pausePlayer(turn.trackID)
        waiting = true
    }

    @discardableResult
    public func replay() -> Bool {
        guard let turn = active, let player, player.currentTrack?.id == turn.trackID else { return false }
        guard player.seek(to: turn.start) else {
            stop()
            errorText = "Could not restart this speaker turn"
            return false
        }
        expectedSeekCount = player.controller.userSeekCount
        waiting = false
        if !player.isPlaying {
            _ = player.controller.play()
            player.refresh()
        }
        guard player.isPlaying else {
            clear()
            errorText = "Could not resume this episode"
            onInterrupted?()
            return false
        }
        if abs(player.currentTime - turn.start) > 0.01 {
            _ = player.seek(to: turn.start)
            expectedSeekCount = player.controller.userSeekCount
        }
        return true
    }

    public func next() {
        guard active != nil else { return }
        advance(skipUnavailable: true)
    }

    public func previous() {
        guard active != nil else { return }
        let target = max(0, index - 1)
        pauseCurrent()
        _ = load(from: target, skipUnavailable: true)
    }

    private func advance(skipUnavailable: Bool) {
        guard let turn = active else { return }
        pausePlayer(turn.trackID)
        _ = load(from: index + 1, skipUnavailable: skipUnavailable)
    }

    public func togglePause() {
        guard let turn = active, let player else { return }
        guard player.currentTrack?.id == turn.trackID else {
            interrupt("Playback ended because the episode changed")
            return
        }
        if waiting { return }
        if player.isPlaying {
            pausePlayer(turn.trackID)
            onChange?()
        } else {
            let before = player.currentTime
            _ = player.controller.play()
            if player.currentTime != before, before.isFinite {
                _ = player.seek(to: before)
                expectedSeekCount = player.controller.userSeekCount
            }
            player.refresh()
            if !player.isPlaying {
                errorText = "Could not resume this episode"
            }
        }
    }

    public func stop() {
        guard let turn = active else {
            clear()
            return
        }
        pausePlayer(turn.trackID)
        onChange?()
        clear()
        statusText = "Stopped speaker playback"
        onStopped?()
    }

    private func interrupt(_ message: String) {
        clear()
        statusText = message
        onInterrupted?()
    }

    private func pauseCurrent() {
        if let turn = active { pausePlayer(turn.trackID) }
    }

    private func pausePlayer(_ trackID: UUID) {
        guard let player, player.currentTrack?.id == trackID, player.isPlaying else { return }
        _ = player.controller.pause()
        player.refresh()
    }

    private func clear() {
        monitor?.cancel()
        monitor = nil
        queue = []
        index = 0
        waiting = false
    }
}
