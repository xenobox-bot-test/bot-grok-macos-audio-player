import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class BranchingAudioStoryModel: ObservableObject {
    @Published public private(set) var state = BranchingAudioStoryState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activeID: UUID?
    @Published public private(set) var activeSceneID: UUID?
    @Published public private(set) var isPreviewing = false
    @Published public private(set) var position: TimeInterval = 0
    @Published private var undoHistory: [BranchingAudioStoryState] = []

    private var store: StudyFileStore<BranchingAudioStoryState>?
    private weak var player: PlayerViewModel?
    private let driver = AudioToolPlaybackDriver()
    private var lastSaved: TimeInterval = 0

    public init() {
        driver.onEvent = { [weak self] event in
            self?.handle(event)
        }
    }

    public var isActive: Bool { activeID != nil }
    public var canUndo: Bool { !undoHistory.isEmpty && !loadFailed }
    public var isPlaying: Bool { driver.isPlaying }

    public func connect(player: PlayerViewModel) {
        if let current = self.player, current !== player { stop() }
        self.player = player
        driver.player = player
    }

    public func attach(_ store: StudyFileStore<BranchingAudioStoryState>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? BranchingAudioStoryState()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved audio stories: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = BranchingAudioStoryState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "Stories were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover audio stories: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    private func commit(_ next: BranchingAudioStoryState, undo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved audio stories before making changes"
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
            errorText = "Could not save audio stories: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func edit(_ id: UUID, undo: Bool = true, _ body: (inout BranchingStory) throws -> Void) -> Bool {
        capture()
        guard let index = state.stories.firstIndex(where: { $0.id == id }) else {
            errorText = "This story no longer exists"
            return false
        }
        do {
            var next = state
            try body(&next.stories[index])
            try next.stories[index].validate()
            return commit(next, undo: undo)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    private func structuralEdit(_ id: UUID, _ body: (inout BranchingStory) throws -> Void) -> Bool {
        guard let story = state.stories.first(where: { $0.id == id }) else {
            errorText = "This story no longer exists"
            return false
        }
        do {
            var candidate = story
            try body(&candidate)
            try candidate.validate()
        } catch {
            errorText = error.localizedDescription
            return false
        }
        if activeID == id { stop() }
        let result = edit(id, body)
        if result { statusText = "Story updated. Listening progress returned to the opening scene" }
        return result
    }

    @discardableResult
    public func create(name: String, openingTrackID: UUID) -> UUID? {
        do {
            guard let track = player?.library.first(where: { $0.id == openingTrackID }) else {
                throw AudioToolError.invalid("Choose audio from the library for the opening scene")
            }
            let audio = AudioToolSegment(track: track)
            _ = try audio.validate(in: player?.library ?? [])
            let title = try AudioToolText.name(name, label: "story name")
            let opening = BranchingStoryScene(title: "Opening", audio: audio)
            let story = BranchingStory(name: title, opening: opening)
            var next = state
            next.stories.append(story)
            next.selectedID = story.id
            guard commit(next) else { return nil }
            statusText = "Created \(title)"
            return story.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard state.selectedID != id, state.stories.contains(where: { $0.id == id }) else { return }
        capture()
        var next = state
        next.selectedID = id
        _ = commit(next, undo: false)
    }

    public func undo() {
        guard canUndo else { return }
        stop()
        guard let previous = undoHistory.last else { return }
        if commit(previous, undo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last story change"
        }
    }

    @discardableResult
    public func updateDetails(_ id: UUID, name: String, summary: String) -> Bool {
        edit(id) { story in
            story.name = try AudioToolText.name(name, label: "story name")
            story.summary = AudioToolText.clean(summary)
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard state.stories.contains(where: { $0.id == id }) else {
            errorText = "This story no longer exists"
            return false
        }
        if activeID == id { stop() }
        var next = state
        next.stories.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.stories.first?.id }
        return commit(next)
    }

    @discardableResult
    public func duplicate(_ id: UUID) -> UUID? {
        stopIfActive(id)
        guard let story = state.stories.first(where: { $0.id == id }) else {
            errorText = "This story no longer exists"
            return nil
        }
        do {
            let copy = try story.duplicated(name: String(story.name.prefix(193)) + " (copy)")
            var next = state
            next.stories.append(copy)
            next.selectedID = copy.id
            return commit(next) ? copy.id : nil
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    public func saveScene(_ scene: BranchingStoryScene, in id: UUID) -> Bool {
        structuralEdit(id) { story in
            _ = try scene.audio.validate(in: self.player?.library ?? [])
            try story.saveScene(scene)
        }
    }

    @discardableResult
    public func removeScene(_ sceneID: UUID, from id: UUID) -> Bool {
        structuralEdit(id) { try $0.removeScene(sceneID) }
    }

    @discardableResult
    public func setOpening(_ sceneID: UUID, in id: UUID) -> Bool {
        structuralEdit(id) { try $0.setOpening(sceneID) }
    }

    @discardableResult
    public func saveChoice(_ choice: BranchingStoryChoice, sceneID: UUID, in id: UUID) -> Bool {
        structuralEdit(id) { try $0.saveChoice(choice, in: sceneID) }
    }

    @discardableResult
    public func removeChoice(_ choiceID: UUID, sceneID: UUID, from id: UUID) -> Bool {
        structuralEdit(id) { try $0.removeChoice(choiceID, from: sceneID) }
    }

    @discardableResult
    public func replaceMissingAudio(_ trackID: UUID, with replacementID: UUID, in id: UUID) -> Bool {
        structuralEdit(id) { story in
            guard let library = self.player?.library,
                  let replacement = library.first(where: { $0.id == replacementID }) else {
                throw AudioToolError.invalid("Choose replacement audio from the library")
            }
            let indices = story.scenes.indices.filter { story.scenes[$0].audio.trackID == trackID }
            guard !indices.isEmpty else {
                throw AudioToolError.invalid("No scene uses this audio")
            }
            for index in indices {
                let old = story.scenes[index].audio
                let audio = AudioToolSegment(track: replacement, start: old.start, end: old.end)
                _ = try audio.validate(in: library)
                story.scenes[index].audio = audio
            }
            story.restart()
        }
    }

    @discardableResult
    public func resume(_ id: UUID) -> Bool {
        guard let story = state.stories.first(where: { $0.id == id }),
              let scene = story.currentScene, let visit = story.currentVisit else {
            errorText = "This story is not available"
            return false
        }
        if visit.completed {
            errorText = scene.isEnding
                ? "You reached an ending. Replay this scene or restart the story"
                : "This scene has finished. Choose where to go next or replay the scene"
            return false
        }
        return start(id, scene: scene, at: visit.position, preview: false)
    }

    @discardableResult
    public func replay(_ id: UUID) -> Bool {
        guard let story = state.stories.first(where: { $0.id == id }),
              let scene = story.currentScene else {
            errorText = "This story is not available"
            return false
        }
        return start(id, scene: scene, at: scene.audio.start, preview: false, resetCompletion: true)
    }

    @discardableResult
    public func preview(_ sceneID: UUID, in id: UUID) -> Bool {
        guard let scene = state.stories.first(where: { $0.id == id })?.scene(sceneID) else {
            errorText = "This scene is not available"
            return false
        }
        return start(id, scene: scene, at: scene.audio.start, preview: true)
    }

    @discardableResult
    public func choose(_ choiceID: UUID, in id: UUID, autoplay: Bool = true) -> Bool {
        if activeID == id && !isPreviewing { driver.check() }
        guard let story = state.stories.first(where: { $0.id == id }) else {
            errorText = "This story is not available"
            return false
        }
        do {
            var candidate = story
            try candidate.choose(choiceID)
            guard let destination = candidate.currentScene else {
                throw AudioToolError.invalid("The destination scene is missing")
            }
            if autoplay {
                _ = try driver.preflight(destination.audio, at: destination.audio.start)
            }
            stopIfActive(id)
            guard edit(id, { story in
                try story.choose(choiceID)
            }) else { return false }
            if autoplay {
                return start(id, scene: destination, at: destination.audio.start, preview: false)
            }
            statusText = "Moved to \(destination.title)"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func goBack(_ id: UUID) -> Bool {
        guard var candidate = state.stories.first(where: { $0.id == id }) else {
            errorText = "This story is not available"
            return false
        }
        do {
            try candidate.goBack()
        } catch {
            errorText = error.localizedDescription
            return false
        }
        stopIfActive(id)
        let result = edit(id, { $0 = candidate })
        if result { statusText = "Returned to the previous scene and restored its items" }
        return result
    }

    @discardableResult
    public func restart(_ id: UUID) -> Bool {
        guard state.stories.contains(where: { $0.id == id }) else {
            errorText = "This story no longer exists"
            return false
        }
        stopIfActive(id)
        let result = edit(id, { $0.restart() })
        if result { statusText = "Restarted the story. Discovered endings were kept" }
        return result
    }

    private func start(_ id: UUID, scene: BranchingStoryScene, at time: TimeInterval, preview: Bool, resetCompletion: Bool = false) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved audio stories before playing"
            return false
        }
        do {
            _ = try driver.preflight(scene.audio, at: time)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        do {
            stop()
            if resetCompletion {
                guard edit(id, undo: false, { story in
                    guard let index = story.path.indices.last else { return }
                    story.path[index].completed = false
                    story.path[index].position = scene.audio.start
                }) else { return false }
            }
            try driver.start(scene.audio, at: time)
            activeID = id
            activeSceneID = scene.id
            isPreviewing = preview
            position = time
            lastSaved = time
            errorText = nil
            statusText = preview ? "Previewing \(scene.title)" : "Playing \(scene.title)"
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
            capture()
            savePosition()
            let title = activeSceneTitle
            statusText = driver.isPlaying ? "Playing \(title)" : "Paused \(title)"
        } catch {
            errorText = error.localizedDescription
        }
    }

    @discardableResult
    public func seek(to time: TimeInterval) -> Bool {
        do {
            try driver.seek(to: time)
            position = time
            capture()
            savePosition()
            errorText = nil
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
        savePosition()
        clearActive()
        statusText = "Story playback stopped. Your place was saved"
    }

    public func relinquish() {
        guard isActive else { return }
        capture()
        driver.end(pause: false)
        savePosition()
        clearActive()
        statusText = "Story playback ended because another player tool started"
    }

    public func check() {
        driver.check()
    }

    func releaseIfPlayerChanged() {
        driver.releaseIfPlayerChanged()
    }

    private var activeSceneTitle: String {
        guard let activeID, let activeSceneID else { return "scene" }
        return state.stories.first(where: { $0.id == activeID })?.scene(activeSceneID)?.title ?? "scene"
    }

    private func stopIfActive(_ id: UUID) {
        if activeID == id { stop() }
    }

    private func capture() {
        guard let activeID, !isPreviewing, driver.isActive else { return }
        driver.capture()
        position = driver.position
        if let index = state.stories.firstIndex(where: { $0.id == activeID }) {
            state.stories[index].updatePosition(position)
        }
    }

    private func savePosition() {
        guard activeID != nil, !isPreviewing, !loadFailed else { return }
        do {
            try store?.save(state)
            lastSaved = position
        } catch {
            errorText = "Could not save story progress: \(error.localizedDescription)"
        }
    }

    private func clearActive() {
        activeID = nil
        activeSceneID = nil
        isPreviewing = false
    }

    private func handle(_ event: AudioToolPlaybackEvent) {
        guard let id = activeID else { return }
        position = driver.position
        switch event {
        case .tick:
            if !isPreviewing, let index = state.stories.firstIndex(where: { $0.id == id }) {
                state.stories[index].updatePosition(position)
                if abs(position - lastSaved) >= 5 { savePosition() }
            }
        case .completed:
            let preview = isPreviewing
            let title = activeSceneTitle
            clearActive()
            if preview {
                statusText = "Finished previewing \(title)"
                return
            }
            if edit(id, undo: false, { $0.completeCurrentScene() }),
               let story = state.stories.first(where: { $0.id == id }),
               let scene = story.currentScene {
                if scene.isEnding {
                    statusText = "Ending discovered: \(scene.title)"
                } else if scene.choices.isEmpty {
                    statusText = "This scene has no choices. Add a choice or mark it as an ending"
                } else {
                    statusText = "Choose where to go next"
                }
            }
        case .interrupted(let message, let failed):
            if !isPreviewing, let index = state.stories.firstIndex(where: { $0.id == id }) {
                state.stories[index].updatePosition(position)
                savePosition()
            }
            clearActive()
            statusText = message
            if failed { errorText = message }
        }
    }

    @discardableResult
    public func export(_ id: UUID, to url: URL, portable: Bool = false) -> Bool {
        capture()
        do {
            guard let story = state.stories.first(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This story no longer exists")
            }
            try story.validate()
            let data: Data
            if portable {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                data = try encoder.encode(story)
            } else {
                data = Data(story.report().utf8)
            }
            try writeAudioToolExport(data, to: url, player: player, storage: store?.fileURL)
            if !loadFailed { errorText = nil }
            statusText = portable ? "Exported the story file" : "Exported the story report"
            return true
        } catch {
            errorText = "Could not export the story: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func importStory(from url: URL) -> UUID? {
        do {
            let data = try readAudioToolImport(url)
            let decoded: BranchingStory
            do {
                decoded = try JSONDecoder().decode(BranchingStory.self, from: data)
            } catch {
                throw AudioToolError.invalid("This file is not a valid audio story")
            }
            var story = try decoded.duplicated(name: decoded.name)
            let library = player?.library ?? []
            for index in story.scenes.indices {
                let audio = story.scenes[index].audio
                if library.contains(where: { $0.id == audio.trackID }) { continue }
                let matches = library.filter {
                    String($0.title.prefix(200)).caseInsensitiveCompare(audio.sourceTitle) == .orderedSame &&
                        $0.duration + 0.001 >= audio.end
                }
                if matches.count == 1, let match = matches.first {
                    story.scenes[index].audio.trackID = match.id
                }
            }
            var next = state
            next.stories.append(story)
            next.selectedID = story.id
            guard commit(next) else { return nil }
            let missing = story.scenes.filter { scene in
                !library.contains(where: { $0.id == scene.audio.trackID })
            }.count
            statusText = missing == 0
                ? "Imported \(story.name)"
                : "Imported \(story.name). Choose replacement audio for \(missing) scenes"
            return story.id
        } catch {
            errorText = "Could not import the story: \(error.localizedDescription)"
            return nil
        }
    }
}
