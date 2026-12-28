import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class AudioProjectModel<Project: AudioProject>: ObservableObject {
    @Published public private(set) var state = AudioProjectState<Project>()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activeID: UUID?
    @Published private var undoHistory: [AudioProjectState<Project>] = []

    private var store: StudyFileStore<AudioProjectState<Project>>?
    private weak var player: PlayerViewModel?
    private let driver = AudioToolPlaybackDriver()
    private var lastSaved: TimeInterval = 0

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

    public func attach(_ store: StudyFileStore<AudioProjectState<Project>>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? AudioProjectState<Project>()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved \(Project.kindName) projects: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = AudioProjectState<Project>()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "Saved projects were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover saved projects: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    public func report(_ error: Error) {
        errorText = error.localizedDescription
    }

    public func setStatus(_ text: String) {
        statusText = text
    }

    @discardableResult
    private func commit(_ next: AudioProjectState<Project>, undo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved \(Project.kindName) projects before making changes"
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
            errorText = "Could not save \(Project.kindName) projects: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func add(_ project: Project) -> UUID? {
        capture()
        var next = state
        next.projects.append(project)
        next.selectedID = project.id
        guard commit(next) else { return nil }
        statusText = "Created \(project.name)"
        return project.id
    }

    public func project(_ id: UUID) -> Project? {
        state.projects.first { $0.id == id }
    }

    public func select(_ id: UUID) {
        guard state.selectedID != id, project(id) != nil else { return }
        capture()
        var next = state
        next.selectedID = id
        _ = commit(next, undo: false)
    }

    @discardableResult
    public func edit(_ id: UUID, undo: Bool = true, _ body: (inout Project) throws -> Void) -> Bool {
        capture()
        guard let index = state.projects.firstIndex(where: { $0.id == id }) else {
            errorText = "This project no longer exists"
            return false
        }
        do {
            var next = state
            try body(&next.projects[index])
            guard next.projects[index].id == id else {
                throw AudioToolError.invalid("The project identifier cannot be changed")
            }
            try next.validate()
            if activeID == id {
                stop()
                guard let current = state.projects.firstIndex(where: { $0.id == id }) else { return false }
                next = state
                try body(&next.projects[current])
                guard next.projects[current].id == id else {
                    throw AudioToolError.invalid("The project identifier cannot be changed")
                }
            }
            return commit(next, undo: undo)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func rename(_ id: UUID, to name: String) -> Bool {
        edit(id) { $0.name = try AudioToolText.name(name) }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard project(id) != nil else {
            errorText = "This project no longer exists"
            return false
        }
        if activeID == id { stop() }
        capture()
        var next = state
        next.projects.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.projects.first?.id }
        return commit(next)
    }

    public func undo() {
        guard canUndo, let previous = undoHistory.last else { return }
        stop()
        if commit(previous, undo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last change"
        }
    }

    public func unavailableReason(_ audio: AudioToolSegment) -> String? {
        guard let player else { return "The player is not connected" }
        do {
            let track = try audio.validate(in: player.library)
            if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
                return "The audio file is missing"
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @discardableResult
    public func play(_ id: UUID) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved \(Project.kindName) projects before playing"
            return false
        }
        guard let index = state.projects.firstIndex(where: { $0.id == id }) else {
            errorText = "This project no longer exists"
            return false
        }
        do {
            capture()
            var prepared = state.projects[index]
            do {
                try prepared.preparePlayback()
            } catch {
                if activeID != id, let blocked = state.projects[index].blockedPlaybackState() {
                    var next = state
                    next.projects[index] = blocked
                    if !commit(next, undo: false) { return false }
                }
                throw error
            }
            let cursor = try prepared.playbackCursor()
            _ = try driver.preflight(cursor.segment, at: cursor.position)
            stop()
            guard let current = state.projects.firstIndex(where: { $0.id == id }) else { return false }
            var next = state
            next.projects[current] = prepared
            guard commit(next, undo: false) else { return false }
            return begin(id)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    private func begin(_ id: UUID) -> Bool {
        do {
            guard let project = project(id) else {
                throw AudioToolError.invalid("This project no longer exists")
            }
            let cursor = try project.playbackCursor()
            try driver.start(cursor.segment, at: cursor.position)
            activeID = id
            lastSaved = cursor.position
            errorText = nil
            statusText = "Playing \(project.name)"
            return true
        } catch {
            activeID = nil
            errorText = error.localizedDescription
            statusText = "Playback stopped. Replace or repair the audio, or skip to continue"
            return false
        }
    }

    public func togglePause() {
        capture()
        do {
            try driver.togglePause()
            capture()
            if !saveProgress() {
                driver.end(pause: true)
                activeID = nil
                return
            }
            statusText = driver.isPlaying ? "Playing" : "Paused"
        } catch {
            errorText = error.localizedDescription
        }
    }

    @discardableResult
    public func seek(_ id: UUID, to time: TimeInterval) -> Bool {
        capture()
        guard let index = state.projects.firstIndex(where: { $0.id == id }) else {
            errorText = "This project no longer exists"
            return false
        }
        do {
            var next = state
            try next.projects[index].seekPlayback(to: time)
            let previous = state
            var action = AudioProjectSeekAction.keep
            if activeID == id, let segment = driver.segment {
                action = next.projects[index].playbackBoundaryChanged(from: segment)
                if action == .keep, let coverage = next.projects[index] as? ListeningCoverageProject,
                   abs(coverage.position - time) > 0.000001 {
                    action = .restart
                }
            }
            if activeID == id && action == .keep {
                if let expiring = next.projects[index] as? ExpiringAudioProject {
                    try driver.seek(to: expiring.position)
                } else {
                    try driver.seek(to: next.projects[index].resolvedSeekPosition(for: time))
                }
            }
            if activeID == id && action != .keep {
                let wasPlaying = driver.isPlaying
                guard commit(next, undo: false) else { return false }
                driver.end(pause: true)
                activeID = nil
                lastSaved = time
                if action == .stop {
                    statusText = "Playback paused at this position"
                    return true
                }
                do {
                    let cursor = try next.projects[index].playbackCursor()
                    try driver.start(cursor.segment, at: cursor.position, autoplay: wasPlaying)
                    activeID = id
                    return true
                } catch {
                    errorText = error.localizedDescription
                    return false
                }
            }
            if !commit(next, undo: false) {
                if activeID == id {
                    let message = errorText
                    driver.end(pause: true)
                    activeID = nil
                    state = previous
                    errorText = message
                }
                return false
            }
            lastSaved = time
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func stop() {
        guard isActive else { return }
        capture()
        driver.end(pause: true)
        _ = saveProgress()
        activeID = nil
        statusText = "Playback stopped. Your place was saved"
    }

    public func relinquish() {
        guard isActive else { return }
        capture()
        driver.end(pause: false)
        _ = saveProgress()
        activeID = nil
        statusText = "Playback ended because another player tool started"
    }

    public func check() {
        driver.check()
    }

    private func capture() {
        guard driver.isActive else { return }
        driver.capture()
        record(driver.position)
    }

    private func record(_ time: TimeInterval) {
        guard let activeID, let index = state.projects.firstIndex(where: { $0.id == activeID }) else { return }
        if driver.pendingDiscontinuity {
            driver.pendingDiscontinuity = false
            state.projects[index].recordPlaybackDiscontinuity(time)
        } else {
            state.projects[index].recordPlayback(time)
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
            errorText = "Could not save playback progress: \(error.localizedDescription)"
            return false
        }
    }

    private func handle(_ event: AudioToolPlaybackEvent) {
        guard let id = activeID else { return }
        switch event {
        case .tick:
            record(driver.position)
            if abs(driver.position - lastSaved) >= 5, !saveProgress() {
                driver.end(pause: true)
                activeID = nil
                statusText = "Playback stopped because progress could not be saved"
            }
        case .completed:
            record(driver.position)
            activeID = nil
            guard let index = state.projects.firstIndex(where: { $0.id == id }) else { return }
            do {
                var next = state
                let advance = try next.projects[index].advancePlayback()
                guard commit(next, undo: false) else {
                    _ = saveProgress()
                    return
                }
                switch advance {
                case .continuePlaying:
                    _ = begin(id)
                case .stop(let message):
                    statusText = message
                }
            } catch {
                errorText = error.localizedDescription
            }
        case .interrupted(let message, let failed):
            record(driver.position)
            let saved = saveProgress()
            activeID = nil
            statusText = message
            if failed && saved { errorText = message }
        }
    }

    @discardableResult
    public func export(_ id: UUID, to url: URL, data: (Project) throws -> Data) -> Bool {
        capture()
        do {
            guard !loadFailed else {
                throw AudioToolError.invalid("Recover saved projects before exporting")
            }
            guard let project = project(id) else {
                throw AudioToolError.invalid("This project no longer exists")
            }
            try writeAudioToolExport(data(project), to: url, player: player, storage: store?.fileURL)
            errorText = nil
            statusText = "Exported \(project.name)"
            return true
        } catch {
            errorText = "Could not export: \(error.localizedDescription)"
            return false
        }
    }
}

public typealias AudacityLabelsModel = AudioProjectModel<AudacityLabelProject>

extension AudioProjectModel {
    @discardableResult
    public func salvageUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let data = try Data(contentsOf: store.fileURL)
            let result = try ListenerProjectRecovery.salvage(data, as: Project.self)
            try store.save(result.state)
            state = result.state
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "Recovered \(result.state.projects.count) projects and set aside \(result.discarded). The original file was backed up"
            return true
        } catch {
            errorText = "Could not recover individual projects: \(error.localizedDescription)"
            return false
        }
    }
}

extension AudioProjectModel {
    @discardableResult
    public func updateDisplayPreference(_ body: (inout Project) throws -> Void) -> Bool {
        capture()
        guard let index = state.projects.firstIndex(where: { $0.id == state.selectedID }) else {
            errorText = "Select a project first"
            return false
        }
        do {
            var next = state
            try body(&next.projects[index])
            guard next.projects[index].id == state.projects[index].id else {
                throw AudioToolError.invalid("The project identifier cannot be changed")
            }
            return commit(next)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }
}
