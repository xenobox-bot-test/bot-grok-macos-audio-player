import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class SoundboardModel: ObservableObject {
    @Published public private(set) var state = SoundboardState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activeBoardID: UUID?
    @Published public private(set) var activePadID: UUID?
    @Published public private(set) var activeQueueEntryID: UUID?
    @Published public private(set) var repetition = 0
    @Published public private(set) var position: TimeInterval = 0
    @Published private var undoHistory: [SoundboardState] = []

    public var now: () -> Date = { Date() }
    private var store: StudyFileStore<SoundboardState>?
    private weak var player: PlayerViewModel?
    private let driver = AudioToolPlaybackDriver()

    public init() {
        driver.onEvent = { [weak self] event in self?.handle(event) }
    }

    public var isActive: Bool { activeBoardID != nil }
    public var isPlaying: Bool { driver.isPlaying }
    public var canUndo: Bool { !undoHistory.isEmpty && !loadFailed }

    public func connect(player: PlayerViewModel) {
        if let current = self.player, current !== player { stop() }
        self.player = player
        driver.player = player
    }

    public func attach(_ store: StudyFileStore<SoundboardState>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? SoundboardState()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved soundboards: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = SoundboardState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "Soundboards were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover soundboards: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    private func commit(_ next: SoundboardState, undo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved soundboards before making changes"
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
            errorText = "Could not save soundboards: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func edit(_ id: UUID, undo: Bool = true, _ body: (inout Soundboard) throws -> Void) -> Bool {
        guard let index = state.boards.firstIndex(where: { $0.id == id }) else {
            errorText = "This soundboard no longer exists"
            return false
        }
        do {
            var next = state
            try body(&next.boards[index])
            return commit(next, undo: undo)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func create(name: String) -> UUID? {
        do {
            let board = Soundboard(name: try AudioToolText.name(name, label: "soundboard name"))
            var next = state
            next.boards.append(board)
            next.selectedID = board.id
            guard commit(next) else { return nil }
            statusText = "Created \(board.name)"
            return board.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard state.selectedID != id, state.boards.contains(where: { $0.id == id }) else { return }
        var next = state
        next.selectedID = id
        _ = commit(next, undo: false)
    }

    @discardableResult
    public func rename(_ id: UUID, to name: String) -> Bool {
        edit(id) { $0.name = try AudioToolText.name(name, label: "soundboard name") }
    }

    @discardableResult
    public func configure(_ id: UUID, retrigger: SoundboardRetrigger, skipUnavailable: Bool) -> Bool {
        edit(id) {
            $0.retrigger = retrigger
            $0.skipUnavailable = skipUnavailable
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard state.boards.contains(where: { $0.id == id }) else {
            errorText = "This soundboard no longer exists"
            return false
        }
        if activeBoardID == id { stop() }
        var next = state
        next.boards.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.boards.first?.id }
        return commit(next)
    }

    @discardableResult
    public func duplicate(_ id: UUID) -> UUID? {
        guard let board = state.boards.first(where: { $0.id == id }) else {
            errorText = "This soundboard no longer exists"
            return nil
        }
        do {
            let copy = try board.duplicated()
            var next = state
            next.boards.append(copy)
            next.selectedID = copy.id
            return commit(next) ? copy.id : nil
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func undo() {
        guard canUndo else { return }
        stop()
        guard let previous = undoHistory.last else { return }
        if commit(previous, undo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last soundboard change"
        }
    }

    @discardableResult
    public func savePad(_ pad: SoundboardPad, in boardID: UUID) -> Bool {
        guard let board = state.boards.first(where: { $0.id == boardID }) else {
            errorText = "This soundboard no longer exists"
            return false
        }
        do {
            _ = try pad.audio.validate(in: player?.library ?? [])
            var candidate = board
            try candidate.savePad(pad)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        if activeBoardID == boardID && activePadID == pad.id { stop() }
        return edit(boardID) { try $0.savePad(pad) }
    }

    @discardableResult
    public func removePad(_ padID: UUID, from boardID: UUID) -> Bool {
        guard state.boards.first(where: { $0.id == boardID })?.pad(padID) != nil else {
            errorText = "This pad no longer exists"
            return false
        }
        if activeBoardID == boardID && activePadID == padID { stop() }
        return edit(boardID) { try $0.removePad(padID) }
    }

    @discardableResult
    public func movePad(_ padID: UUID, by offset: Int, in boardID: UUID) -> Bool {
        edit(boardID) { try $0.movePad(padID, by: offset) }
    }

    @discardableResult
    public func copyPad(_ padID: UUID, from sourceID: UUID, to destinationID: UUID) -> UUID? {
        guard let source = state.boards.first(where: { $0.id == sourceID }),
              var pad = source.pad(padID),
              let destination = state.boards.first(where: { $0.id == destinationID }) else {
            errorText = "Choose an existing pad and destination soundboard"
            return nil
        }
        pad.id = UUID()
        if sourceID == destinationID {
            pad.name = String(pad.name.prefix(93)) + " (copy)"
        }
        if let shortcut = pad.shortcut, destination.pads.contains(where: { $0.shortcut == shortcut }) {
            pad.shortcut = destination.nextShortcut()
        }
        pad.triggerCount = 0
        pad.lastTriggered = nil
        let copy = pad
        return edit(destinationID) { try $0.savePad(copy) } ? copy.id : nil
    }

    @discardableResult
    public func resetUsage(_ boardID: UUID) -> Bool {
        edit(boardID) { board in
            for index in board.pads.indices {
                board.pads[index].triggerCount = 0
                board.pads[index].lastTriggered = nil
            }
        }
    }

    @discardableResult
    public func enqueue(_ padID: UUID, in boardID: UUID) -> Bool {
        edit(boardID) { try $0.enqueue(padID) }
    }

    @discardableResult
    public func removeQueueEntry(_ entryID: UUID, from boardID: UUID) -> Bool {
        guard state.boards.first(where: { $0.id == boardID })?.queue.contains(where: { $0.id == entryID }) == true else {
            errorText = "This queue entry no longer exists"
            return false
        }
        if activeBoardID == boardID && activeQueueEntryID == entryID { stop() }
        return edit(boardID) { $0.queue.removeAll { $0.id == entryID } }
    }

    @discardableResult
    public func moveQueueEntry(_ entryID: UUID, by offset: Int, in boardID: UUID) -> Bool {
        if activeBoardID == boardID && activeQueueEntryID != nil {
            errorText = "Stop the queue before reordering it"
            return false
        }
        return edit(boardID) { try $0.moveQueueEntry(entryID, by: offset) }
    }

    @discardableResult
    public func clearQueue(_ boardID: UUID) -> Bool {
        if activeBoardID == boardID && activeQueueEntryID != nil { stop() }
        return edit(boardID) { $0.queue.removeAll() }
    }

    public func unavailableReason(_ pad: SoundboardPad) -> String? {
        guard let track = player?.library.first(where: { $0.id == pad.audio.trackID }) else {
            return "Audio was removed from the library"
        }
        if track.duration <= 0 || pad.audio.end > track.duration + 0.001 {
            return "The segment is outside the audio duration"
        }
        if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
            return "Audio file is missing"
        }
        return nil
    }

    @discardableResult
    public func trigger(_ padID: UUID, in boardID: UUID) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved soundboards before playing"
            return false
        }
        guard let board = state.boards.first(where: { $0.id == boardID }), let pad = board.pad(padID) else {
            errorText = "This pad no longer exists"
            return false
        }
        if activeBoardID == boardID && activePadID == padID && board.retrigger == .stop {
            stop()
            return true
        }
        do {
            _ = try driver.preflight(pad.audio, at: pad.audio.start)
            try checkCooldown(pad)
            stop()
            return begin(pad, boardID: boardID, queueEntryID: nil)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func triggerShortcut(_ shortcut: Int, in boardID: UUID) -> Bool {
        guard let pad = state.boards.first(where: { $0.id == boardID })?.pads.first(where: { $0.shortcut == shortcut }) else {
            errorText = "No pad uses shortcut \(shortcut)"
            return false
        }
        return trigger(pad.id, in: boardID)
    }

    @discardableResult
    public func playQueue(_ boardID: UUID) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved soundboards before playing"
            return false
        }
        guard let board = state.boards.first(where: { $0.id == boardID }), !board.queue.isEmpty else {
            errorText = "Add pads to the queue before playing it"
            return false
        }
        if activeBoardID == boardID && activeQueueEntryID != nil { return true }
        stop()
        return playNext(boardID)
    }

    public func skipQueuedPad() {
        guard let boardID = activeBoardID, let entryID = activeQueueEntryID else { return }
        driver.end(pause: true)
        clearActive()
        guard edit(boardID, undo: false, { $0.queue.removeAll { $0.id == entryID } }) else { return }
        _ = playNext(boardID)
    }

    private func checkCooldown(_ pad: SoundboardPad) throws {
        let remaining = pad.remainingCooldown(at: now())
        if remaining > 0 {
            throw AudioToolError.invalid("\(pad.name) is available again in \(String(format: "%.1f", remaining)) seconds")
        }
    }

    private func playNext(_ boardID: UUID) -> Bool {
        var skipped = 0
        while let board = state.boards.first(where: { $0.id == boardID }), let entry = board.queue.first {
            guard let pad = board.pad(entry.padID) else {
                errorText = "A queued pad no longer exists"
                return false
            }
            do {
                _ = try driver.preflight(pad.audio, at: pad.audio.start)
            } catch {
                if board.skipUnavailable {
                    guard edit(boardID, undo: false, { $0.queue.removeAll { $0.id == entry.id } }) else { return false }
                    skipped += 1
                    continue
                }
                errorText = "Queue stopped at \(pad.name): \(error.localizedDescription)"
                return false
            }
            do {
                try checkCooldown(pad)
            } catch {
                errorText = "Queue stopped: \(error.localizedDescription)"
                return false
            }
            let started = begin(pad, boardID: boardID, queueEntryID: entry.id)
            if started && skipped > 0 {
                statusText = "Skipped \(skipped) unavailable queue entries. Playing \(pad.name)"
            }
            return started
        }
        statusText = skipped > 0
            ? "Soundboard queue finished. Skipped \(skipped) unavailable entries"
            : "Soundboard queue finished"
        return true
    }

    private func begin(_ pad: SoundboardPad, boardID: UUID, queueEntryID: UUID?) -> Bool {
        do {
            try driver.start(pad.audio, at: pad.audio.start)
            activeBoardID = boardID
            activePadID = pad.id
            activeQueueEntryID = queueEntryID
            repetition = 1
            position = pad.audio.start
            let date = now()
            guard edit(boardID, undo: false, { try $0.recordTrigger(pad.id, at: date) }) else {
                driver.end(pause: true)
                clearActive()
                return false
            }
            statusText = "Playing \(pad.name)"
            return true
        } catch {
            clearActive()
            errorText = error.localizedDescription
            return false
        }
    }

    public func togglePause() {
        do {
            try driver.togglePause()
            position = driver.position
            let name = activeBoardID.flatMap { id in state.boards.first(where: { $0.id == id }) }
                .flatMap { board in activePadID.flatMap { board.pad($0) } }?.name ?? "pad"
            statusText = driver.isPlaying ? "Playing \(name)" : "Paused \(name)"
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
        statusText = "Soundboard stopped"
    }

    public func relinquish() {
        guard isActive else { return }
        driver.end(pause: false)
        clearActive()
        statusText = "Soundboard stopped because another player tool started"
    }

    public func check() {
        driver.check()
    }

    private func clearActive() {
        activeBoardID = nil
        activePadID = nil
        activeQueueEntryID = nil
        repetition = 0
    }

    private func handle(_ event: AudioToolPlaybackEvent) {
        guard let boardID = activeBoardID, let padID = activePadID else { return }
        position = driver.position
        switch event {
        case .tick:
            break
        case .completed:
            let board = state.boards.first(where: { $0.id == boardID })
            let pad = board?.pad(padID)
            let queueEntry = activeQueueEntryID
            let repeatPad: Bool
            if let pad {
                repeatPad = queueEntry == nil
                    ? (pad.loopsForever || repetition < pad.repetitions)
                    : repetition < pad.repetitions
            } else {
                repeatPad = false
            }
            if repeatPad {
                guard let pad else { return }
                do {
                    try driver.start(pad.audio, at: pad.audio.start)
                    repetition += 1
                    position = pad.audio.start
                } catch {
                    clearActive()
                    errorText = error.localizedDescription
                }
                return
            }
            clearActive()
            if let queueEntry {
                guard edit(boardID, undo: false, { $0.queue.removeAll { $0.id == queueEntry } }) else { return }
                _ = playNext(boardID)
            } else {
                statusText = "Finished \(pad?.name ?? "pad")"
            }
        case .interrupted(let message, let failed):
            clearActive()
            statusText = message
            if failed { errorText = message }
        }
    }

    @discardableResult
    public func export(_ boardID: UUID, to url: URL) -> Bool {
        do {
            guard let board = state.boards.first(where: { $0.id == boardID }) else {
                throw AudioToolError.invalid("This soundboard no longer exists")
            }
            try board.validate()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try writeAudioToolExport(try encoder.encode(board), to: url, player: player, storage: store?.fileURL)
            if !loadFailed { errorText = nil }
            statusText = "Exported \(board.name)"
            return true
        } catch {
            errorText = "Could not export the soundboard: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func importBoard(from url: URL) -> UUID? {
        do {
            let data = try readAudioToolImport(url)
            let decoded: Soundboard
            do {
                decoded = try JSONDecoder().decode(Soundboard.self, from: data)
            } catch {
                throw AudioToolError.invalid("This file is not a valid soundboard")
            }
            var board = try decoded.duplicated()
            board.name = decoded.name
            let library = player?.library ?? []
            for index in board.pads.indices {
                let audio = board.pads[index].audio
                if library.contains(where: { $0.id == audio.trackID }) { continue }
                let matches = library.filter {
                    String($0.title.prefix(200)).caseInsensitiveCompare(audio.sourceTitle) == .orderedSame &&
                        $0.duration + 0.001 >= audio.end
                }
                if matches.count == 1, let match = matches.first {
                    board.pads[index].audio.trackID = match.id
                }
            }
            var next = state
            next.boards.append(board)
            next.selectedID = board.id
            guard commit(next) else { return nil }
            let missing = board.pads.filter { unavailableReason($0) != nil }.count
            statusText = missing == 0
                ? "Imported \(board.name)"
                : "Imported \(board.name). Edit \(missing) pads to repair unavailable audio"
            return board.id
        } catch {
            errorText = "Could not import the soundboard: \(error.localizedDescription)"
            return nil
        }
    }
}
