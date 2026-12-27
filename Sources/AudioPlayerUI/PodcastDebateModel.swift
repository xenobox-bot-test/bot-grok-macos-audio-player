import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class PodcastDebateModel: ObservableObject {
    @Published public private(set) var saved = PodcastDebateState()
    @Published public private(set) var selectedID: UUID?
    @Published public var draft: PodcastDebateArgument?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastDebateState] = []
    private var store: StudyFileStore<PodcastDebateState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var currentTrack: AudioTrack? { player?.currentTrack }
    private var now: Date { player?.currentDate() ?? Date() }

    public var selected: PodcastDebate? {
        saved.debates.first { $0.id == selectedID }
    }

    public var canEdit: Bool {
        !loadFailed && draft == nil
    }

    public func attach(_ store: StudyFileStore<PodcastDebateState>) {
        self.store = store
        reload()
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        objectWillChange.send()
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? PodcastDebateState()
            loadFailed = false
            errorText = nil
            draft = nil
            undoStack = []
            repairSelection()
        } catch {
            loadFailed = true
            errorText = "Could not read the saved debates: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastDebateState
            do {
                value = try store.load() ?? PodcastDebateState()
            } catch is DecodingError {
                value = PodcastDebateState()
            } catch is PodcastDebateError {
                value = PodcastDebateState()
            } catch is PodcastGlossaryError {
                value = PodcastDebateState()
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            draft = nil
            undoStack = []
            repairSelection()
            statusText = "Debates recovered"
            return true
        } catch {
            errorText = "Could not recover the debates: \(error.localizedDescription)"
            return false
        }
    }

    private func repairSelection() {
        if !saved.debates.contains(where: { $0.id == selectedID }) {
            selectedID = saved.debates.first?.id
        }
    }

    @discardableResult
    private func change(_ message: String, savingDraft: Bool = false, _ body: (inout PodcastDebateState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved debates before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel the argument you are editing first"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            if next != saved {
                try store?.save(next)
                undoStack.append(saved)
                if undoStack.count > 30 { undoStack.removeFirst() }
                saved = next
            }
            repairSelection()
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    private func update(_ message: String, savingDraft: Bool = false, _ body: (inout PodcastDebate) throws -> Void) -> Bool {
        guard let id = selectedID else {
            errorText = "Create or select a debate first"
            return false
        }
        return change(message, savingDraft: savingDraft) { state in
            let index = try state.index(of: id)
            try body(&state.debates[index])
        }
    }

    @discardableResult
    public func create(title: String) -> Bool {
        var created: UUID?
        let date = now
        let success = change("Created debate") { state in
            created = try state.create(title: title, now: date)
        }
        if success { selectedID = created }
        return success
    }

    public func select(_ id: UUID) {
        guard canEdit, saved.debates.contains(where: { $0.id == id }) else { return }
        selectedID = id
        errorText = nil
        statusText = nil
    }

    @discardableResult
    public func editDetails(title: String, context: String) -> Bool {
        update("Updated debate") { debate in
            debate.title = PodcastGlossaryText.clean(title)
            debate.context = PodcastGlossaryText.clean(context)
        }
    }

    @discardableResult
    public func deleteSelected() -> Bool {
        guard let id = selectedID else { return false }
        return change("Deleted debate") { state in
            let index = try state.index(of: id)
            state.debates.remove(at: index)
        }
    }

    @discardableResult
    public func beginArgument(side: PodcastDebateSide, trackID: UUID?, rebuts: UUID? = nil) -> Bool {
        guard canEdit, selected != nil else {
            errorText = "Create or select a debate before adding an argument"
            return false
        }
        do {
            guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
                throw PodcastDebateError.invalid("Choose an episode that is still in the library")
            }
            var time: TimeInterval = 0
            if let player, player.currentTrack?.id == trackID {
                time = player.currentTime
            }
            let source = try PodcastGlossarySource(track: track, timestamp: time)
            draft = PodcastDebateArgument(side: side, source: source, rebuts: rebuts)
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func beginRebuttal(to id: UUID) -> Bool {
        guard let target = selected?.arguments.first(where: { $0.id == id }) else {
            errorText = "This argument no longer exists"
            return false
        }
        let side: PodcastDebateSide
        switch target.side {
        case .pro: side = .con
        case .con: side = .pro
        case .neutral:
            errorText = "Only arguments for or against can be rebutted"
            return false
        }
        let current = currentTrack.flatMap { track in tracks.first { $0.id == track.id } }
        let original = tracks.first { $0.id == target.source.trackID }
        return beginArgument(side: side, trackID: (current ?? original ?? tracks.first)?.id, rebuts: id)
    }

    @discardableResult
    public func beginFromTranscript(trackID: UUID, cue: TranscriptCue, side: PodcastDebateSide) -> Bool {
        guard canEdit, selected != nil else {
            errorText = "Create or select a debate before adding an argument"
            return false
        }
        do {
            guard let track = tracks.first(where: { $0.id == trackID }) else {
                throw PodcastDebateError.invalid("Choose an episode that is still in the library")
            }
            let source = try PodcastGlossarySource(track: track, timestamp: cue.startTime)
            let text = PodcastGlossaryText.clean(cue.text)
            draft = PodcastDebateArgument(
                side: side,
                claim: String(text.prefix(1_000)),
                evidence: String(text.prefix(3_000)),
                source: source
            )
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func transcriptCues(for trackID: UUID?) -> [TranscriptCue] {
        guard let player, let trackID, let track = tracks.first(where: { $0.id == trackID }) else { return [] }
        let cues: [TranscriptCue]
        if let cached = player.transcriptsByTrackID[trackID] {
            cues = cached.cues
        } else {
            cues = TranscriptSidecarLoader.load(beside: track.url).cues
        }
        return cues.filter {
            $0.startTime.isFinite && $0.startTime >= 0 && $0.startTime <= 1_000_000 &&
            (track.duration == 0 || $0.startTime <= track.duration) &&
            !PodcastGlossaryText.clean($0.text).isEmpty
        }.sorted { $0.startTime < $1.startTime }
    }

    @discardableResult
    public func editArgument(_ id: UUID) -> Bool {
        guard canEdit, let argument = selected?.arguments.first(where: { $0.id == id }) else { return false }
        draft = argument
        errorText = nil
        return true
    }

    public func cancelDraft() {
        draft = nil
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func setDraftSource(trackID: UUID?, timeText: String) -> Bool {
        guard var argument = draft else { return false }
        do {
            let time = try PodcastGlossaryText.parseTimestamp(timeText)
            if let trackID, let track = tracks.first(where: { $0.id == trackID }) {
                if argument.source.trackID == trackID {
                    guard track.duration == 0 || time <= track.duration else {
                        throw PodcastDebateError.invalid("The timestamp is beyond the end of this episode")
                    }
                    argument.source.timestamp = time
                } else {
                    argument.source = try PodcastGlossarySource(track: track, timestamp: time)
                }
            } else if trackID == argument.source.trackID {
                argument.source.timestamp = time
            } else {
                throw PodcastDebateError.invalid("Choose an episode that is still in the library")
            }
            draft = argument
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func useCurrentMoment() -> Bool {
        guard var argument = draft else { return false }
        do {
            guard let player, let track = player.currentTrack else {
                throw PodcastDebateError.invalid("Play an episode to capture the current moment")
            }
            argument.source = try PodcastGlossarySource(track: track, timestamp: player.currentTime)
            draft = argument
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard let argument = draft else { return false }
        let success = update("Saved argument", savingDraft: true) { debate in
            try debate.put(argument)
        }
        if success { draft = nil }
        return success
    }

    @discardableResult
    public func rate(_ id: UUID, strength: Int) -> Bool {
        update("Changed argument strength") { debate in
            guard let index = debate.arguments.firstIndex(where: { $0.id == id }) else {
                throw PodcastDebateError.invalid("This argument no longer exists")
            }
            guard (1...5).contains(strength) else {
                throw PodcastDebateError.invalid("Rate the argument strength from 1 to 5")
            }
            debate.arguments[index].strength = strength
        }
    }

    @discardableResult
    public func toggleIncluded(_ id: UUID) -> Bool {
        update("Changed whether the argument counts") { debate in
            guard let index = debate.arguments.firstIndex(where: { $0.id == id }) else {
                throw PodcastDebateError.invalid("This argument no longer exists")
            }
            debate.arguments[index].included.toggle()
        }
    }

    @discardableResult
    public func deleteArgument(_ id: UUID) -> Bool {
        update("Deleted argument") { try $0.removeArgument(id) }
    }

    @discardableResult
    public func addQuestion(_ text: String) -> Bool {
        update("Added question") { debate in
            let value = PodcastGlossaryText.clean(text)
            guard !debate.questions.contains(where: { PodcastGlossaryText.key($0.text) == PodcastGlossaryText.key(value) }) else {
                throw PodcastDebateError.invalid("This question is already saved")
            }
            debate.questions.append(PodcastDebateQuestion(text: value))
        }
    }

    @discardableResult
    public func answerQuestion(_ id: UUID, answer: String) -> Bool {
        update("Updated question") { debate in
            guard let index = debate.questions.firstIndex(where: { $0.id == id }) else {
                throw PodcastDebateError.invalid("This question no longer exists")
            }
            debate.questions[index].answer = PodcastGlossaryText.clean(answer)
        }
    }

    @discardableResult
    public func deleteQuestion(_ id: UUID) -> Bool {
        update("Deleted question") { debate in
            debate.questions.removeAll { $0.id == id }
        }
    }

    @discardableResult
    public func saveConclusion(verdict: PodcastDebateVerdict, reasoning: String, confidence: Int) -> Bool {
        let date = now
        return update("Saved conclusion") { debate in
            try debate.saveConclusion(verdict: verdict, reasoning: reasoning, confidence: confidence, now: date)
        }
    }

    @discardableResult
    public func undo() -> Bool {
        guard canEdit, let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            saved = previous
            undoStack.removeLast()
            repairSelection()
            errorText = nil
            statusText = "Undid the last debate change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ source: PodcastGlossarySource) -> Bool {
        guard let track = tracks.first(where: { $0.id == source.trackID }) else { return false }
        return track.duration == 0 || source.timestamp <= track.duration
    }

    @discardableResult
    public func play(_ source: PodcastGlossarySource) -> Bool {
        guard let player, isAvailable(source) else {
            errorText = "This episode moment is no longer available in the library"
            return false
        }
        guard player.playFromLibrary(trackID: source.trackID), player.seek(to: source.timestamp) else {
            errorText = "Could not play this episode"
            return false
        }
        if !loadFailed { errorText = nil }
        return true
    }

    public func togglePlayback() {
        guard let player else { return }
        _ = player.togglePlayPause()
        objectWillChange.send()
    }

    @discardableResult
    public func exportSelected(to url: URL) -> Bool {
        guard let debate = selected else {
            errorText = "Select a debate to export"
            return false
        }
        let ext = url.pathExtension.lowercased()
        guard url.isFileURL, ext == "md" || ext == "csv" else {
            errorText = "Save this export as a .md or .csv file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = Set(tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() })
        if let store {
            protected.insert(store.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            protected.insert(store.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved debate data"
            return false
        }
        do {
            let content = ext == "csv" ? debate.csv() : debate.markdown()
            try Data(content.utf8).write(to: url, options: .atomic)
            statusText = "Exported debate"
            if !loadFailed { errorText = nil }
            return true
        } catch {
            errorText = "Could not export debate: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
