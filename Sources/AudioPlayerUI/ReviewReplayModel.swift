import Combine
import Foundation
import AudioPlayerCore

public enum ReviewReplaySource: Hashable {
    case month(ReviewMonth)
    case week(ReviewWeek)
}

@MainActor
public final class ReviewReplayModel: ObservableObject {
    @Published public private(set) var saved = ReviewReplayState()
    @Published public var draft: ReviewReplayClip?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [ReviewReplayState] = []
    @Published public private(set) var redoStack: [ReviewReplayState] = []
    @Published public private(set) var isPlaying = false
    @Published public private(set) var repetition = 1
    @Published public private(set) var playbackWarnings: [String] = []
    @Published public private(set) var recallPlaybackKey: ReviewRecallKey?
    @Published public var annotationDraft: ReviewAnnotationDraft?
    @Published public private(set) var seenMemoryHints: Set<ReviewRecallKey> = []
    @Published public private(set) var hintOverrides: [ReviewRecallKey: Bool] = [:]

    public private(set) lazy var reminders: ReviewReminderModel = {
        let value = ReviewReminderModel()
        value.replay = self
        return value
    }()

    var isPlayingForReviewReminder: Bool {
        isPlaying || (player?.isPlaying ?? false)
    }

    func connectReminderPlayer(_ player: PlayerViewModel) {
        if self.player !== player {
            self.player = player
        }
    }

    private var store: StudyFileStore<ReviewReplayState>?
    private weak var player: PlayerViewModel?
    private var engine: AudioEngine?
    private var timer: Timer?
    private var automaticTimer = true
    private var loadedClipID: UUID?
    private var loadedPlaylistID: UUID?
    private var lastSavedPosition: TimeInterval = 0

    public init() {}

    public var playlist: ReviewReplayPlaylist? { saved.selected }
    public var currentClip: ReviewReplayClip? { playlist?.currentClip }
    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var canEdit: Bool { !loadFailed && draft == nil }
    public var now: Date { player?.currentDate() ?? Date() }
    public var currentMonth: ReviewMonth { ReviewMonth(now) }
    public var currentWeek: ReviewWeek { ReviewWeek(now) }

    public func mainPlayerPosition(for trackID: UUID) -> TimeInterval? {
        guard let player, player.currentTrack?.id == trackID else { return nil }
        return player.currentTime
    }

    public var defaultSpeed: Double {
        Double(player?.rate.value ?? 1)
    }

    public var effectiveSpeed: Double {
        guard let playlist, let clip = playlist.currentClip else {
            return playlist?.speed ?? defaultSpeed
        }
        return playlist.effectiveSpeed(for: clip, defaultSpeed: defaultSpeed)
    }

    public var remainingTime: TimeInterval {
        playlist?.remainingListeningTime(defaultSpeed: defaultSpeed) ?? 0
    }

    public var protectedStorageURLs: Set<URL> {
        var result = Set<URL>()
        result.formUnion(reminders.protectedStorageURLs)
        for value in [store, previousBackup].compactMap({ $0 }) {
            result.insert(value.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            result.insert(value.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        return result
    }

    private var previousBackup: StudyFileStore<ReviewReplayState>? {
        guard let store else { return nil }
        return StudyFileStore(fileURL: store.fileURL.appendingPathExtension("previous"))
    }

    public func configureEngine(_ engine: AudioEngine, automaticTimer: Bool = true) {
        pause()
        unload()
        self.engine = engine
        self.automaticTimer = automaticTimer
    }

    public func attach(_ store: StudyFileStore<ReviewReplayState>) {
        pause()
        unload()
        self.store = store
        reload()
        reminders.attach(StudyFileStore<ReviewReminderState>(fileURL: store.fileURL.appendingPathExtension("reminders")))
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        objectWillChange.send()
    }

    public func reload() {
        guard let store else { return }
        pause()
        unload()
        do {
            if let value = try store.load() {
                saved = value
            } else if let backup = try? previousBackup?.load() {
                saved = backup
                statusText = "Restored review playlists from the previous backup"
            } else {
                saved = ReviewReplayState()
            }
            loadFailed = false
            errorText = nil
            draft = nil
            annotationDraft = nil
            seenMemoryHints = []
            hintOverrides = [:]
            undoStack = []
            redoStack = []
            repetition = 1
        } catch {
            loadFailed = true
            errorText = "Could not read the saved review playlists: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            var value = ReviewReplayState()
            var message = "Review playlists recovered"
            do {
                value = try store.load() ?? ReviewReplayState()
            } catch {
                guard error is DecodingError || error is ReviewReplayError || error is PodcastGlossaryError else {
                    throw error
                }
                let corrupt = try Data(contentsOf: store.fileURL)
                let archive = store.fileURL.appendingPathExtension("corrupt-\(UUID().uuidString)")
                try corrupt.write(to: archive, options: .atomic)
                if let backup = previousBackup, let restored = try? backup.load() {
                    value = restored
                    message = "Restored the previous review playlists and kept the unreadable data in a backup file"
                } else {
                    message = "Started new review playlists and kept the unreadable data in a backup file"
                }
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            draft = nil
            annotationDraft = nil
            seenMemoryHints = []
            hintOverrides = [:]
            undoStack = []
            redoStack = []
            repetition = 1
            statusText = message
            return true
        } catch {
            errorText = "Could not recover review playlists: \(error.localizedDescription)"
            return false
        }
    }

    private func persist(_ value: ReviewReplayState) throws {
        try value.validate()
        if let store {
            if FileManager.default.fileExists(atPath: store.fileURL.path) {
                try previousBackup?.save(saved)
            }
            try store.save(value)
        }
    }

    private func capturePosition() {
        guard isPlaying, let engine,
              let p = saved.selectedIndex,
              saved.playlists[p].id == loadedPlaylistID,
              let c = saved.playlists[p].currentIndex,
              saved.playlists[p].clips[c].id == loadedClipID else { return }
        let clip = saved.playlists[p].clips[c]
        let time = engine.currentTime
        guard time.isFinite else { return }
        if let av = engine as? AVFoundationAudioEngine, av.didFinishPlaying {
            saved.playlists[p].clips[c].position = clip.end
            return
        }
        saved.playlists[p].clips[c].position = min(clip.end, max(clip.start, time))
    }

    private func saveProgress() -> Bool {
        guard !loadFailed else { return false }
        do {
            try persist(saved)
            lastSavedPosition = currentClip?.position ?? 0
            return true
        } catch {
            haltEngine()
            errorText = "Could not save review playback progress: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func change(
        _ message: String,
        savingDraft: Bool = false,
        interrupt: Bool = true,
        _ body: (inout ReviewReplayState) throws -> Void
    ) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved review playlists before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel your current clip edits first"
            return false
        }
        do {
            capturePosition()
            var next = saved
            try body(&next)
            next.reconcileSmartCollectionTags(previous: saved)
            try next.validate()
            if next != saved {
                try persist(next)
                undoStack.append(saved)
                if undoStack.count > 30 { undoStack.removeFirst() }
                redoStack = []
                if interrupt {
                    haltEngine()
                    unload()
                    repetition = 1
                }
                saved = next
            }
            errorText = nil
            statusText = message
            applySpeed()
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func changePlaylist(
        _ message: String,
        savingDraft: Bool = false,
        interrupt: Bool = true,
        _ body: (inout ReviewReplayPlaylist) throws -> Void
    ) -> Bool {
        change(message, savingDraft: savingDraft, interrupt: interrupt) { state in
            guard let index = state.selectedIndex else {
                throw ReviewReplayError.invalid("Create or select a review playlist first")
            }
            try body(&state.playlists[index])
        }
    }

    public func sourceName(_ source: ReviewReplaySource) -> String {
        switch source {
        case .month(let month): return month.title
        case .week(let week): return "Week of \(week.start.text)"
        }
    }

    public func preview(_ source: ReviewReplaySource, options: ReviewReplayOptions? = nil) throws -> ReviewReplayBuild {
        guard let player else {
            throw ReviewReplayError.invalid("Open the player to build a review playlist")
        }
        let settings = options ?? saved.options
        switch source {
        case .month(let month):
            guard month.isValid, month <= currentMonth else {
                throw ReviewReplayError.invalid("Choose the current month or an earlier month")
            }
            guard !player.monthlyActionReview.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved monthly reviews first")
            }
            let monthly = player.monthlyActionReview.saved
            if monthly.review(for: month).snapshot == nil {
                try requireReviewSources(player)
            }
            let snapshot = monthly.snapshot(
                for: month,
                actions: player.podcastActions.saved.items,
                weekly: player.weeklyActionReview.saved
            )
            return try ReviewReplayBuilder.build(
                moments: ReviewReplayBuilder.moments(month: month, snapshot: snapshot),
                tracks: tracks,
                options: settings
            )
        case .week(let week):
            guard week.isValid, week <= currentWeek else {
                throw ReviewReplayError.invalid("Choose the current week or an earlier week")
            }
            let weekly = player.weeklyActionReview.saved
            guard !player.weeklyActionReview.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved weekly reviews first")
            }
            if weekly.review(for: week).snapshot == nil && player.podcastActions.loadFailed {
                throw ReviewReplayError.invalid("Recover the saved action items first")
            }
            return try ReviewReplayBuilder.build(
                moments: ReviewReplayBuilder.moments(
                    week: week,
                    state: weekly,
                    actions: player.podcastActions.saved.items
                ),
                tracks: tracks,
                options: settings
            )
        }
    }

    private func requireReviewSources(_ player: PlayerViewModel) throws {
        if player.podcastActions.loadFailed {
            throw ReviewReplayError.invalid("Recover the saved action items first")
        }
        if player.weeklyActionReview.loadFailed {
            throw ReviewReplayError.invalid("Recover the saved weekly reviews first")
        }
    }

    @discardableResult
    public func build(from source: ReviewReplaySource, options: ReviewReplayOptions? = nil, appending: Bool = false) -> Bool {
        let settings = options ?? saved.options
        var summary = ""
        let success = change("Built review playlist") { state in
            let result = try preview(source, options: settings)
            guard !result.clips.isEmpty else {
                throw ReviewReplayError.invalid("No available clips match these settings. Lower the minimum impact, include action items, or increase the listening limit.")
            }
            var added = result.clips.count
            if appending {
                guard let index = state.selectedIndex else {
                    throw ReviewReplayError.invalid("Create or select a review playlist first")
                }
                added = state.playlists[index].append(result.clips)
            } else {
                let playlist = ReviewReplayPlaylist(
                    title: "Review Replay, \(sourceName(source))",
                    clips: result.clips,
                    createdAt: now
                )
                state.playlists.insert(playlist, at: 0)
                state.selectedID = playlist.id
            }
            state.options = settings
            var parts = ["Added \(added) \(added == 1 ? "clip" : "clips")"]
            if result.merged > 0 { parts.append("merged \(result.merged) overlapping moments") }
            if result.unavailable > 0 { parts.append("\(result.unavailable) unavailable") }
            if result.excludedByLimit > 0 { parts.append("\(result.excludedByLimit) beyond the listening limit") }
            let duplicates = result.clips.count - added
            if duplicates > 0 { parts.append("\(duplicates) already in the playlist") }
            summary = parts.joined(separator: ", ")
        }
        if success { statusText = summary }
        return success
    }

    @discardableResult
    public func addEpisode(_ episode: MonthlyEpisode, month: ReviewMonth, player: PlayerViewModel) -> Bool {
        self.player = player
        return change("Added episode to review playlist") { state in
            guard let track = tracks.first(where: { $0.id == episode.source.trackID }) else {
                throw ReviewReplayError.invalid("This episode is no longer in the library")
            }
            let best = episode.reflections.map(\.reflection).max { $0.impact < $1.impact }
            let moment = ReviewReplayMoment(
                title: best.map { ReviewReplayBuilder.title(from: $0.reflection, fallback: track.title) } ?? track.title,
                source: best?.source ?? episode.source,
                notes: best?.reflection ?? "",
                origin: "Monthly Review, \(month.title)",
                impact: best?.impact
            )
            let clip = try ReviewReplayBuilder.clip(from: moment, track: track, options: state.options)
            if state.selectedIndex == nil {
                let value = ReviewReplayPlaylist(title: "Review Replay, \(month.title)", createdAt: now)
                state.playlists.insert(value, at: 0)
                state.selectedID = value.id
            }
            guard let index = state.selectedIndex else { return }
            guard state.playlists[index].append([clip]) > 0 else {
                throw ReviewReplayError.invalid("This episode moment is already in the review playlist")
            }
        }
    }

    @discardableResult
    public func saveOptions(_ options: ReviewReplayOptions) -> Bool {
        change("Saved clip settings", interrupt: false) { state in
            try options.validate()
            state.options = options
        }
    }

    @discardableResult
    public func createPlaylist(title: String) -> Bool {
        change("Created review playlist") { state in
            let value = ReviewReplayPlaylist(title: PodcastGlossaryText.clean(title), createdAt: now)
            state.playlists.insert(value, at: 0)
            state.selectedID = value.id
        }
    }

    @discardableResult
    public func select(_ id: UUID) -> Bool {
        guard canEdit else {
            if !loadFailed { errorText = "Save or cancel your current clip edits first" }
            return false
        }
        guard saved.playlists.contains(where: { $0.id == id }) else { return false }
        guard saved.selectedID != id else { return true }
        pause()
        var next = saved
        next.selectedID = id
        do {
            try persist(next)
            unload()
            saved = next
            redoStack = []
            repetition = 1
            errorText = nil
            playbackWarnings = []
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func rename(_ title: String) -> Bool {
        changePlaylist("Renamed review playlist", interrupt: false) {
            $0.title = PodcastGlossaryText.clean(title)
        }
    }

    @discardableResult
    public func duplicatePlaylist() -> Bool {
        change("Duplicated review playlist") { state in
            guard let original = state.selected else {
                throw ReviewReplayError.invalid("Create or select a review playlist first")
            }
            var copy = original
            let clips = original.clips.map { clip -> ReviewReplayClip in
                var value = ReviewReplayClip(
                    title: clip.title,
                    source: clip.source,
                    notes: clip.notes,
                    origin: clip.origin,
                    impact: clip.impact,
                    start: clip.start,
                    end: clip.end
                )
                value.speed = clip.speed
                value.tags = clip.tags
                return value
            }
            copy = ReviewReplayPlaylist(
                title: String(original.title.prefix(193)) + " (Copy)",
                clips: clips,
                createdAt: now
            )
            copy.speed = original.speed
            copy.repetitions = original.repetitions
            copy.repeatsPlaylist = original.repeatsPlaylist
            copy.skipUnavailable = original.skipUnavailable
            state.playlists.insert(copy, at: 0)
            state.selectedID = copy.id
        }
    }

    func reportDeletionError(_ message: String) {
        errorText = message
    }

    func changeForDeletion(
        _ message: String,
        target: ReviewDeletionTarget,
        _ body: (inout ReviewReplayState) throws -> Void
    ) -> Bool {
        guard annotationDraft == nil else {
            errorText = "Save or cancel the notes and memory cue you are editing first"
            return false
        }
        switch target {
        case .tag:
            return changeNotesLibrary(message, body)
        case .playlist:
            return change(message, body)
        }
    }

    @discardableResult
    public func deletePlaylist() -> Bool {
        change("Deleted review playlist") { state in
            guard let index = state.selectedIndex else {
                throw ReviewReplayError.invalid("Create or select a review playlist first")
            }
            state.playlists.remove(at: index)
            state.selectedID = state.playlists.isEmpty ? nil : state.playlists[min(index, state.playlists.count - 1)].id
        }
    }

    @discardableResult
    public func captureCurrentPlayback(options: ReviewReplayOptions? = nil) -> Bool {
        let settings = options ?? saved.options
        return change("Added the current moment") { state in
            guard let player else {
                throw ReviewReplayError.invalid("Open the player to capture a moment")
            }
            let moment: ReviewReplayMoment
            if isPlaying, let clip = currentClip {
                let source = PodcastGlossarySource(
                    trackID: clip.source.trackID,
                    episodeTitle: clip.source.episodeTitle,
                    show: clip.source.show,
                    timestamp: clip.position
                )
                moment = ReviewReplayMoment(
                    title: clip.source.episodeTitle,
                    source: source,
                    notes: "",
                    origin: "Current Playback",
                    impact: nil
                )
            } else {
                guard let track = player.currentTrack else {
                    throw ReviewReplayError.invalid("Select an episode in the player to capture a moment")
                }
                let source = try PodcastGlossarySource(track: track, timestamp: player.currentTime)
                moment = ReviewReplayMoment(
                    title: track.title,
                    source: source,
                    notes: "",
                    origin: "Current Playback",
                    impact: nil
                )
            }
            guard let track = tracks.first(where: { $0.id == moment.source.trackID }) else {
                throw ReviewReplayError.invalid("This episode is no longer in the library")
            }
            let clip = try ReviewReplayBuilder.clip(from: moment, track: track, options: settings)
            if state.selectedIndex == nil {
                let value = ReviewReplayPlaylist(title: "My Review Replay", createdAt: now)
                state.playlists.insert(value, at: 0)
                state.selectedID = value.id
            }
            guard let index = state.selectedIndex else { return }
            guard state.playlists[index].append([clip]) > 0 else {
                throw ReviewReplayError.invalid("This moment is already in the playlist")
            }
            state.options = settings
        }
    }

    @discardableResult
    public func addClip(trackID: UUID, title: String, start: String, end: String, notes: String = "") -> Bool {
        changePlaylist("Added clip") { playlist in
            guard let track = tracks.first(where: { $0.id == trackID }) else {
                throw ReviewReplayError.invalid("Choose an episode that is still in the library")
            }
            let beginning = try PodcastGlossaryText.parseTimestamp(start)
            let finish = try PodcastGlossaryText.parseTimestamp(end)
            try validateBounds(track: track, start: beginning, end: finish)
            let source = try PodcastGlossarySource(track: track, timestamp: beginning)
            let clip = ReviewReplayClip(
                title: PodcastGlossaryText.clean(title),
                source: source,
                notes: PodcastGlossaryText.clean(notes),
                origin: "Library",
                start: beginning,
                end: finish
            )
            try clip.validate()
            guard playlist.append([clip]) > 0 else {
                throw ReviewReplayError.invalid("This clip is already in the playlist")
            }
        }
    }

    private func validateBounds(track: AudioTrack, start: TimeInterval, end: TimeInterval) throws {
        guard start.isFinite, end.isFinite, start >= 0, end > start, end <= 1_000_000 else {
            throw ReviewReplayError.invalid("The clip end must be after its start")
        }
        if track.duration > 0 && end > track.duration {
            throw ReviewReplayError.invalid("The clip end is beyond the end of this episode")
        }
    }

    @discardableResult
    public func beginEditing(_ id: UUID) -> Bool {
        guard canEdit, let clip = playlist?.clips.first(where: { $0.id == id }) else { return false }
        pause()
        draft = playlist?.clips.first(where: { $0.id == id }) ?? clip
        errorText = nil
        return true
    }

    @discardableResult
    public func saveDraft(start: String, end: String) -> Bool {
        guard let draft else { return false }
        let success = change("Saved clip changes", savingDraft: true) { state in
            guard let p = state.selectedIndex else {
                throw ReviewReplayError.invalid("Create or select a review playlist first")
            }
            guard let index = state.playlists[p].clips.firstIndex(where: { $0.id == draft.id }) else {
                throw ReviewReplayError.invalid("This clip is no longer in the playlist")
            }
            var value = draft
            value.title = PodcastGlossaryText.clean(value.title)
            value.notes = PodcastGlossaryText.clean(value.notes)
            value.start = try PodcastGlossaryText.parseTimestamp(start)
            value.end = try PodcastGlossaryText.parseTimestamp(end)
            let original = state.playlists[p].clips[index]
            if value.start != original.start || value.end != original.end {
                if let track = tracks.first(where: { $0.id == value.source.trackID }) {
                    try validateBounds(track: track, start: value.start, end: value.end)
                }
                value.resetProgress()
            } else {
                value.position = original.position
                value.status = original.status
            }
            try value.validate()
            state.playlists[p].clips[index] = value
            state.moveMemoryCue(from: ReviewRecallKey(original), to: ReviewRecallKey(value))
        }
        if success { self.draft = nil }
        return success
    }

    public func cancelDraft() {
        draft = nil
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func removeClip(_ id: UUID) -> Bool {
        changePlaylist("Removed clip") { playlist in
            guard let index = playlist.clips.firstIndex(where: { $0.id == id }) else {
                throw ReviewReplayError.invalid("This clip is no longer in the playlist")
            }
            try playlist.remove(at: index)
        }
    }

    @discardableResult
    public func moveClips(from offsets: IndexSet, to destination: Int) -> Bool {
        changePlaylist("Reordered review clips", interrupt: false) {
            try $0.move(from: offsets, to: destination)
        }
    }

    @discardableResult
    public func moveClip(_ id: UUID, by offset: Int) -> Bool {
        guard let clips = playlist?.clips, let index = clips.firstIndex(where: { $0.id == id }) else {
            return false
        }
        let target = index + offset
        guard clips.indices.contains(target), target != index else { return false }
        return moveClips(from: IndexSet(integer: index), to: target > index ? target + 1 : target)
    }

    @discardableResult
    public func dropClip(_ id: UUID, before target: UUID) -> Bool {
        guard id != target, let clips = playlist?.clips,
              let from = clips.firstIndex(where: { $0.id == id }),
              let to = clips.firstIndex(where: { $0.id == target }) else { return false }
        return moveClips(from: IndexSet(integer: from), to: from < to ? to + 1 : to)
    }

    @discardableResult
    public func sort(_ order: ReviewReplayOrder) -> Bool {
        changePlaylist("Sorted review clips", interrupt: false) { $0.sort(by: order) }
    }

    @discardableResult
    public func setSpeed(_ speed: Double?) -> Bool {
        changePlaylist("Changed review playback speed", interrupt: false) { $0.speed = speed }
    }

    @discardableResult
    public func setPlaybackOptions(repetitions: Int, repeatsPlaylist: Bool, skipUnavailable: Bool) -> Bool {
        changePlaylist("Changed review playback settings", interrupt: false) {
            $0.repetitions = repetitions
            $0.repeatsPlaylist = repeatsPlaylist
            $0.skipUnavailable = skipUnavailable
        }
    }

    @discardableResult
    public func resetProgress() -> Bool {
        changePlaylist("Reset review progress") { $0.resetProgress() }
    }

    @discardableResult
    public func undo() -> Bool {
        guard canEdit, let previous = undoStack.last else { return false }
        pause()
        do {
            try persist(previous)
            unload()
            redoStack.append(saved)
            if redoStack.count > 30 { redoStack.removeFirst() }
            saved = previous
            undoStack.removeLast()
            repetition = 1
            errorText = nil
            statusText = "Undid the last review playlist change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func redo() -> Bool {
        guard canEdit, let next = redoStack.last else { return false }
        pause()
        do {
            try persist(next)
            unload()
            undoStack.append(saved)
            if undoStack.count > 30 { undoStack.removeFirst() }
            saved = next
            redoStack.removeLast()
            repetition = 1
            errorText = nil
            statusText = "Redid the last review playlist change"
            return true
        } catch {
            errorText = "Could not redo the change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ clip: ReviewReplayClip) -> Bool {
        guard let track = tracks.first(where: { $0.id == clip.source.trackID }) else { return false }
        return track.duration == 0 || clip.start < track.duration
    }

    private func applySpeed() {
        guard isPlaying, let engine else { return }
        engine.rate = Float(effectiveSpeed)
    }

    private func haltEngine() {
        engine?.pause()
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    private func unload() {
        haltEngine()
        engine?.stop()
        loadedClipID = nil
        loadedPlaylistID = nil
        recallPlaybackKey = nil
    }

    private func startTimer() {
        guard automaticTimer, timer == nil else { return }
        let value = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(value, forMode: .common)
        timer = value
    }

    public func pause() {
        guard isPlaying else { return }
        capturePosition()
        haltEngine()
        _ = saveProgress()
    }

    public func close() {
        pause()
    }

    @discardableResult
    public func togglePlayback() -> Bool {
        if isPlaying {
            pause()
            return true
        }
        return play()
    }

    @discardableResult
    public func toggleRecallPlayback(_ key: ReviewRecallKey) -> Bool {
        guard canEdit else {
            if !loadFailed { errorText = "Save or cancel your current clip edits first" }
            return false
        }
        if recallPlaybackKey == key, isPlaying {
            pause()
            return true
        }
        guard let item = saved.recallItems(defaultSpeed: defaultSpeed).first(where: { $0.id == key }) else {
            errorText = "This clip is no longer in your review playlists"
            return false
        }
        let resume = recallPlaybackKey == key &&
            currentClip.map { ReviewRecallKey($0) == key && $0.status == .inProgress } == true
        if saved.selectedID != item.playlistID {
            guard select(item.playlistID) else { return false }
        }
        guard let p = saved.selectedIndex,
              let c = saved.playlists[p].clips.firstIndex(where: { ReviewRecallKey($0) == key }) else {
            return false
        }
        if isPlaying { pause() }
        let clip = saved.playlists[p].clips[c]
        recallPlaybackKey = key
        playbackWarnings = []
        errorText = nil
        repetition = 1
        return start(at: c, position: resume ? clip.position : clip.start)
    }

    public func endRecallPlayback() {
        guard recallPlaybackKey != nil else { return }
        pause()
        unload()
        recallPlaybackKey = nil
    }

    public func recallItems() -> [ReviewRecallItem] {
        saved.recallItems(defaultSpeed: defaultSpeed)
    }

    @discardableResult
    public func rateRecall(_ key: ReviewRecallKey, rating: ReviewRecallRating) -> Bool {
        guard !annotationBlocksRating() else { return false }
        let date = now
        let hinted = seenMemoryHints.contains(key)
        var updated: ReviewRecallSchedule?
        let success = change("Saved recall rating") { state in
            let event = try state.recordInsightRating(key, rating: rating, at: date)
            if hinted { state.recordHintedReview(event) }
            updated = state.recallRecords?.first(where: { $0.key == key })?.schedule
        }
        if success {
            recallPlaybackKey = nil
            finishMemoryHintReview(key)
            if let due = updated?.dueAt, updated?.suspended != true {
                statusText = "Saved recall rating. Next review: " + due.formatted(date: .abbreviated, time: .shortened)
            }
        }
        return success
    }

    @discardableResult
    public func snoozeRecall(_ key: ReviewRecallKey, days: Int = 1) -> Bool {
        let date = now
        return changeRecall(key, message: "Snoozed recall review") {
            try $0.snoozed(days: days, at: date)
        }
    }

    @discardableResult
    public func setRecallSuspended(_ key: ReviewRecallKey, suspended: Bool) -> Bool {
        changeRecall(key, message: suspended ? "Suspended recall review" : "Resumed recall review") {
            $0.withSuspended(suspended)
        }
    }

    @discardableResult
    public func reviewRecallNow(_ key: ReviewRecallKey) -> Bool {
        let date = now
        return changeRecall(key, message: "Moved clip to due reviews") {
            try $0.dueNow(at: date)
        }
    }

    private func changeRecall(
        _ key: ReviewRecallKey,
        message: String,
        _ transform: (ReviewRecallSchedule) throws -> ReviewRecallSchedule
    ) -> Bool {
        var updated: ReviewRecallSchedule?
        let success = change(message) { state in
            state.preserveLegacyInsights()
            try state.updateRecall(key) { schedule in
                let value = try transform(schedule)
                updated = value
                return value
            }
        }
        if success {
            recallPlaybackKey = nil
            if let due = updated?.dueAt, updated?.suspended != true {
                statusText = message + ". Next review: " + due.formatted(date: .abbreviated, time: .shortened)
            }
        }
        return success
    }

    @discardableResult
    public func play(clipID: UUID? = nil, fromBeginning: Bool = false) -> Bool {
        guard canEdit else {
            if !loadFailed { errorText = "Save or cancel your current clip edits first" }
            return false
        }
        recallPlaybackKey = nil
        guard let p = saved.selectedIndex, !saved.playlists[p].clips.isEmpty else {
            errorText = "Add clips to a review playlist before playing"
            return false
        }
        if isPlaying { pause() }
        guard !loadFailed else { return false }

        var index = saved.playlists[p].currentIndex ?? 0
        if let clipID {
            guard let requested = saved.playlists[p].clips.firstIndex(where: { $0.id == clipID }) else {
                errorText = "This clip is no longer in the playlist"
                return false
            }
            index = requested
        } else if fromBeginning || saved.playlists[p].isFinished {
            saved.playlists[p].resetProgress()
            index = 0
        } else {
            let clips = saved.playlists[p].clips
            let unfinished: (ReviewReplayClip) -> Bool = { $0.status == .pending || $0.status == .inProgress }
            if !unfinished(clips[index]) {
                if let following = clips.indices.first(where: { $0 > index && unfinished(clips[$0]) }) {
                    index = following
                } else if let earlier = clips.indices.first(where: { unfinished(clips[$0]) }) {
                    index = earlier
                }
            }
        }
        let clip = saved.playlists[p].clips[index]
        let restart = fromBeginning || clipID != nil || clip.status == .completed || clip.status == .skipped || clip.position >= clip.end
        playbackWarnings = []
        errorText = nil
        repetition = 1
        return start(at: index, position: restart ? clip.start : clip.position)
    }

    private func start(at requested: Int, position: TimeInterval) -> Bool {
        guard let p = saved.selectedIndex else { return false }
        haltEngine()
        if engine == nil { engine = AVFoundationAudioEngine() }
        guard let engine else { return false }
        var index = requested
        var beginning = position

        while saved.playlists[p].clips.indices.contains(index) {
            let clip = saved.playlists[p].clips[index]
            saved.playlists[p].currentClipID = clip.id
            do {
                guard let track = tracks.first(where: { $0.id == clip.source.trackID }) else {
                    throw ReviewReplayError.invalid("The episode is no longer in the library")
                }
                try engine.load(url: track.url)
                guard engine.duration > clip.start else {
                    throw ReviewReplayError.invalid("The clip starts beyond the end of the audio file")
                }
                if let player, player.isPlaying {
                    _ = player.togglePlayPause()
                }
                if let player {
                    engine.volume = player.volume
                }
                engine.currentTime = min(max(beginning, clip.start), min(clip.end, engine.duration))
                engine.rate = Float(saved.playlists[p].effectiveSpeed(for: clip, defaultSpeed: defaultSpeed))
                guard engine.play() else {
                    throw ReviewReplayError.invalid("The audio could not start playing")
                }
                saved.playlists[p].clips[index].position = engine.currentTime
                saved.playlists[p].clips[index].status = .inProgress
                loadedClipID = clip.id
                loadedPlaylistID = saved.playlists[p].id
                isPlaying = true
                statusText = "Playing \(clip.title)"
                guard saveProgress() else {
                    unload()
                    return false
                }
                startTimer()
                return true
            } catch {
                engine.stop()
                loadedClipID = nil
                loadedPlaylistID = nil
                let message = "\(clip.source.episodeTitle): \(error.localizedDescription)"
                playbackWarnings.append(message)
                if saved.playlists[p].skipUnavailable && recallPlaybackKey == nil {
                    saved.playlists[p].clips[index].status = .skipped
                    index += 1
                    repetition = 1
                    if index < saved.playlists[p].clips.count {
                        beginning = saved.playlists[p].clips[index].start
                    }
                } else {
                    errorText = message
                    _ = saveProgress()
                    return false
                }
            }
        }
        finishPlaylist()
        return false
    }

    private func finishPlaylist() {
        haltEngine()
        loadedClipID = nil
        loadedPlaylistID = nil
        repetition = 1
        statusText = "Finished review playlist"
        _ = saveProgress()
    }

    private func advance(completed: Bool) {
        guard let p = saved.selectedIndex, let c = saved.playlists[p].currentIndex else {
            haltEngine()
            return
        }
        let wasPlaying = isPlaying
        if recallPlaybackKey != nil {
            if completed {
                saved.playlists[p].clips[c].position = saved.playlists[p].clips[c].end
                saved.playlists[p].clips[c].status = .completed
                saved.playlists[p].clips[c].playCount += 1
            }
            recallPlaybackKey = nil
            unload()
            repetition = 1
            statusText = "Recall what you heard, reveal your notes, and rate this clip"
            _ = saveProgress()
            return
        }
        if completed {
            if repetition < saved.playlists[p].repetitions {
                repetition += 1
                let clip = saved.playlists[p].clips[c]
                if let engine {
                    engine.currentTime = clip.start
                    engine.rate = Float(saved.playlists[p].effectiveSpeed(for: clip, defaultSpeed: defaultSpeed))
                    if engine.play() {
                        saved.playlists[p].clips[c].position = clip.start
                        saved.playlists[p].clips[c].status = .inProgress
                        _ = saveProgress()
                        return
                    }
                }
                _ = start(at: c, position: clip.start)
                return
            }
            saved.playlists[p].clips[c].position = saved.playlists[p].clips[c].end
            saved.playlists[p].clips[c].status = .completed
            saved.playlists[p].clips[c].playCount += 1
        } else if saved.playlists[p].clips[c].status != .completed {
            saved.playlists[p].clips[c].status = .skipped
        }
        repetition = 1
        let nextIndex = c + 1
        if nextIndex < saved.playlists[p].clips.count {
            let next = saved.playlists[p].clips[nextIndex]
            if wasPlaying {
                _ = start(at: nextIndex, position: next.start)
            } else {
                unload()
                saved.playlists[p].currentClipID = next.id
                saved.playlists[p].clips[nextIndex].resetProgress()
                _ = saveProgress()
            }
            return
        }
        if wasPlaying && saved.playlists[p].repeatsPlaylist &&
            saved.playlists[p].clips.contains(where: { $0.status == .completed }) {
            saved.playlists[p].resetProgress()
            let first = saved.playlists[p].clips[0]
            _ = start(at: 0, position: first.start)
            return
        }
        finishPlaylist()
    }

    public func tick() {
        guard isPlaying, let engine,
              let p = saved.selectedIndex,
              let c = saved.playlists[p].currentIndex else { return }
        if player?.isPlaying == true {
            pause()
            statusText = "Paused the review playlist because the main player started"
            return
        }
        let clip = saved.playlists[p].clips[c]
        let end = engine.duration > 0 ? min(clip.end, engine.duration) : clip.end
        let finished: Bool
        if let av = engine as? AVFoundationAudioEngine {
            finished = av.didFinishPlaying
        } else {
            finished = false
        }
        let time = engine.currentTime
        if finished || (time.isFinite && time >= end) {
            advance(completed: true)
            return
        }
        if !engine.isPlaying {
            if engine.duration > 0 && clip.end >= engine.duration && time == 0 {
                advance(completed: true)
            } else {
                capturePosition()
                haltEngine()
                errorText = "Review playback stopped unexpectedly. Press Play to resume."
                _ = saveProgress()
            }
            return
        }
        if time.isFinite {
            saved.playlists[p].clips[c].position = min(clip.end, max(clip.start, time))
        }
        if let player { engine.volume = player.volume }
        let desired = Float(effectiveSpeed)
        if engine.rate != desired { engine.rate = desired }
        if abs(saved.playlists[p].clips[c].position - lastSavedPosition) >= 5 {
            _ = saveProgress()
        }
    }

    @discardableResult
    public func next() -> Bool {
        guard canEdit, let playlist, playlist.currentIndex != nil else { return false }
        capturePosition()
        advance(completed: false)
        return true
    }

    @discardableResult
    public func previous() -> Bool {
        guard canEdit, let p = saved.selectedIndex, let c = saved.playlists[p].currentIndex else { return false }
        capturePosition()
        let clip = saved.playlists[p].clips[c]
        let target = clip.position - clip.start > 3 || c == 0 ? c : c - 1
        return play(clipID: saved.playlists[p].clips[target].id)
    }

    @discardableResult
    public func seek(to position: TimeInterval) -> Bool {
        guard canEdit, position.isFinite,
              let p = saved.selectedIndex, let c = saved.playlists[p].currentIndex else { return false }
        let clip = saved.playlists[p].clips[c]
        let value = min(clip.end, max(clip.start, position))
        if isPlaying, let engine {
            engine.currentTime = value
            saved.playlists[p].clips[c].position = value
            if value >= clip.end {
                advance(completed: true)
                return true
            }
        } else {
            saved.playlists[p].clips[c].position = value
            if value >= clip.end {
                saved.playlists[p].clips[c].position = clip.start
                saved.playlists[p].clips[c].status = .pending
                errorText = "Choose a position before the end of the clip"
                return false
            }
            saved.playlists[p].clips[c].status = .inProgress
        }
        return saveProgress()
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        guard canEdit, let playlist else {
            errorText = loadFailed ? "Recover the saved review playlists before exporting" : "Select a playlist and save any clip edits before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
            errorText = "Save this export as a .md file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = Set(tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() })
        protected.formUnion(player?.podcastActions.protectedStorageURLs ?? [])
        protected.formUnion(player?.weeklyActionReview.protectedStorageURLs ?? [])
        protected.formUnion(player?.monthlyActionReview.protectedStorageURLs ?? [])
        protected.formUnion(protectedStorageURLs)
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved review data"
            return false
        }
        do {
            capturePosition()
            let content = (self.playlist ?? playlist).markdown()
            try Data(content.utf8).write(to: url, options: .atomic)
            statusText = "Exported review playlist"
            errorText = nil
            return true
        } catch {
            errorText = "Could not export review playlist: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
    func insightItems(playlistID: UUID?) -> [ReviewRecallItem] {
        saved.insightItems(playlistID: playlistID, defaultSpeed: defaultSpeed)
    }

    public func insightReport(
        playlistID: UUID? = nil,
        weeksAgo: Int = 0,
        calendar: Calendar = .current
    ) -> ReviewInsightReport {
        saved.insightReport(
            at: now,
            playlistID: playlistID,
            weeksAgo: weeksAgo,
            defaultSpeed: defaultSpeed,
            calendar: calendar
        )
    }

    public func focusedDrillPlan(playlistID: UUID? = nil) -> ReviewDrillPlan {
        saved.drillPlan(at: now, playlistID: playlistID, defaultSpeed: defaultSpeed) {
            isAvailable($0)
        }
    }

    @discardableResult
    public func updateInsightPreferences(_ preferences: ReviewInsightPreferences) -> Bool {
        change("Saved review insight settings", interrupt: false) { state in
            try preferences.validate()
            state.preserveLegacyInsights()
            state.insights?.preferences = preferences
        }
    }

    @discardableResult
    public func startFocusedDrill(playlistID: UUID? = nil, only: ReviewRecallKey? = nil) -> Bool {
        let date = now
        let speed = defaultSpeed
        let success = change("Started focused drill") { state in
            try state.startFocusedDrill(
                at: date,
                playlistID: playlistID,
                only: only,
                defaultSpeed: speed,
                available: { isAvailable($0) }
            )
        }
        if success { recallPlaybackKey = nil }
        return success
    }

    @discardableResult
    public func toggleFocusedDrillPlayback(_ key: ReviewRecallKey) -> Bool {
        guard canEdit else {
            if !loadFailed { errorText = "Save or cancel your current clip edits first" }
            return false
        }
        guard saved.currentDrillItem(defaultSpeed: defaultSpeed)?.id == key else {
            errorText = "This clip is not the current clip in your focused drill"
            return false
        }
        if let playlistID = saved.insights?.drill?.playlistID,
           let playlist = saved.playlists.first(where: { $0.id == playlistID }),
           playlist.clips.contains(where: { ReviewRecallKey($0) == key }),
           saved.selectedID != playlistID {
            guard select(playlistID) else { return false }
        }
        return toggleRecallPlayback(key)
    }

    @discardableResult
    public func rateFocusedDrill(_ key: ReviewRecallKey, rating: ReviewRecallRating) -> Bool {
        guard !annotationBlocksRating() else { return false }
        let date = now
        let hinted = seenMemoryHints.contains(key)
        let success = change("Saved focused drill rating") { state in
            try state.rateFocusedDrill(key, rating: rating, at: date)
            if hinted, let event = state.insights?.events.last {
                state.recordHintedReview(event)
            }
        }
        if success {
            recallPlaybackKey = nil
            finishMemoryHintReview(key)
        }
        return success
    }

    @discardableResult
    public func skipFocusedDrill(_ key: ReviewRecallKey, remove: Bool = false, suspend: Bool = false) -> Bool {
        let message = suspend ? "Suspended difficult clip" : (remove ? "Removed clip from focused drill" : "Moved clip to the end of the focused drill")
        let success = change(message) { state in
            try state.skipFocusedDrill(key, remove: remove, suspend: suspend)
        }
        if success { recallPlaybackKey = nil }
        return success
    }

    @discardableResult
    public func undoFocusedDrill() -> Bool {
        guard !annotationBlocksRating() else { return false }
        let success = change("Undid the last focused drill rating") { state in
            try state.undoFocusedDrill()
        }
        if success { recallPlaybackKey = nil }
        return success
    }

    @discardableResult
    public func endFocusedDrill() -> Bool {
        guard saved.insights?.drill != nil else { return false }
        let success = change("Ended focused drill") { state in
            state.insights?.drill = nil
        }
        if success { recallPlaybackKey = nil }
        return success
    }

    @discardableResult
    public func resumeDifficultClip(_ key: ReviewRecallKey) -> Bool {
        setRecallSuspended(key, suspended: false)
    }

    @discardableResult
    public func beginAnnotation(_ item: ReviewRecallItem) -> Bool {
        guard canEdit else {
            if !loadFailed { errorText = "Save or cancel your current clip edits first" }
            return false
        }
        if let existing = annotationDraft {
            if existing.key == item.id { return true }
            errorText = "Save or cancel the notes and memory cue you are already editing"
            return false
        }
        do {
            annotationDraft = try saved.annotationDraft(for: item)
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func cancelAnnotation() {
        annotationDraft = nil
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func saveAnnotation() -> Bool {
        guard let annotationDraft else { return false }
        let date = now
        let success = change("Saved clip notes and memory cue", interrupt: false) { state in
            try state.saveAnnotation(annotationDraft, at: date)
        }
        if success {
            self.annotationDraft = nil
            if annotationDraft.cue != annotationDraft.originalCue {
                hintOverrides[annotationDraft.key] = nil
            }
        }
        return success
    }

    @discardableResult
    public func removeMemoryCue(_ item: ReviewRecallItem) -> Bool {
        guard annotationDraft == nil else {
            errorText = "Save or cancel the notes and memory cue you are editing first"
            return false
        }
        let date = now
        let success = change("Removed memory cue", interrupt: false) { state in
            var value = try state.annotationDraft(for: item)
            value.cue = ""
            try state.saveAnnotation(value, at: date)
        }
        if success { hintOverrides[item.id] = nil }
        return success
    }

    @discardableResult
    public func undoAnnotation(_ key: ReviewRecallKey) -> Bool {
        guard annotationDraft == nil else {
            errorText = "Save or cancel the notes and memory cue you are editing first"
            return false
        }
        return change("Undid note or memory cue change", interrupt: false) { state in
            try state.undoAnnotation(key)
        }
    }

    @discardableResult
    public func redoAnnotation(_ key: ReviewRecallKey) -> Bool {
        guard annotationDraft == nil else {
            errorText = "Save or cancel the notes and memory cue you are editing first"
            return false
        }
        return change("Redid note or memory cue change", interrupt: false) { state in
            try state.redoAnnotation(key)
        }
    }

    @discardableResult
    public func updateHintPreferences(_ preferences: ReviewHintPreferences) -> Bool {
        let success = change("Saved memory cue settings", interrupt: false) { state in
            try preferences.validate()
            var data = state.memoryCues ?? ReviewMemoryCueState()
            data.preferences = preferences
            state.memoryCues = data
        }
        if success { hintOverrides = [:] }
        return success
    }

    public func hintPresentation(for key: ReviewRecallKey) -> ReviewHintPresentation {
        saved.hintPresentation(for: key, override: hintOverrides[key])
    }

    public func setMemoryHintVisible(_ key: ReviewRecallKey, visible: Bool, revealed: Bool = false) {
        guard canEdit, saved.memoryCue(for: key) != nil else { return }
        hintOverrides[key] = visible
        if visible && !revealed {
            seenMemoryHints.insert(key)
        }
    }

    public func recordAutomaticHintExposure(_ key: ReviewRecallKey, revealed: Bool) {
        guard !revealed else { return }
        let presentation = hintPresentation(for: key)
        if presentation.visible && !seenMemoryHints.contains(key) {
            seenMemoryHints.insert(key)
        }
    }

    public func cueCoverage(playlistID: UUID? = nil, weeksAgo: Int = 0, calendar: Calendar = .current) -> ReviewCueCoverage {
        saved.cueCoverage(at: now, playlistID: playlistID, weeksAgo: weeksAgo, calendar: calendar)
    }

    private func finishMemoryHintReview(_ key: ReviewRecallKey) {
        seenMemoryHints.remove(key)
        hintOverrides[key] = nil
    }

    private func annotationBlocksRating() -> Bool {
        guard annotationDraft != nil else { return false }
        errorText = "Save or cancel the notes and memory cue you are editing before rating"
        return true
    }

    func updateNotesMetadata(_ body: (inout ReviewReplayState) throws -> Void) {
        try? saveNotesMetadata(body)
    }

    func saveNotesMetadata(_ body: (inout ReviewReplayState) throws -> Void) throws {
        guard !loadFailed else {
            throw ReviewReplayError.invalid("Recover the saved review playlists before saving changes")
        }
        guard annotationDraft == nil, draft == nil else {
            throw ReviewReplayError.invalid("Save or cancel your current edits before saving changes")
        }
        var next = saved
        try body(&next)
        guard next != saved else { return }
        try persist(next)
        saved = next
    }

    @discardableResult
    func changeNotesLibrary(_ message: String, _ body: (inout ReviewReplayState) throws -> Void) -> Bool {
        guard annotationDraft == nil else {
            errorText = "Save or cancel the notes and memory cue you are editing first"
            return false
        }
        let before = saved.memoryCues?.cues ?? []
        let success = change(message, interrupt: false, body)
        if success {
            let after = saved.memoryCues?.cues ?? []
            let keys = Set(before.map(\.key)).union(after.map(\.key))
            for key in keys {
                let old = before.first(where: { $0.key == key })?.text
                let new = after.first(where: { $0.key == key })?.text
                if old != new { hintOverrides[key] = nil }
            }
        }
        return success
    }

    func changeNotesLibraryStructure(_ message: String, _ body: (inout ReviewReplayState) throws -> Void) -> Bool {
        guard annotationDraft == nil else {
            errorText = "Save or cancel the notes and memory cue you are editing first"
            return false
        }
        let before = saved.memoryCues?.cues ?? []
        let success = change(message, interrupt: true, body)
        if success {
            let after = saved.memoryCues?.cues ?? []
            let keys = Set(before.map(\.key)).union(after.map(\.key))
            for key in keys {
                let old = before.first(where: { $0.key == key })?.text
                let new = after.first(where: { $0.key == key })?.text
                if old != new { hintOverrides[key] = nil }
            }
        }
        return success
    }

    func playNotesLibraryPlaylist(_ id: UUID) -> Bool {
        guard canEdit, annotationDraft == nil else {
            if !loadFailed { errorText = "Save or cancel your current edits before playing" }
            return false
        }
        guard select(id) else { return false }
        return play(fromBeginning: true)
    }

    func notesLibraryExportIsProtected(_ url: URL) -> Bool {
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        return notesLibraryProtectedExportURLs().contains(destination)
    }

    func notesLibraryProtectedExportURLs() -> Set<URL> {
        var protected = Set(tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() })
        protected.formUnion(player?.podcastActions.protectedStorageURLs ?? [])
        protected.formUnion(player?.weeklyActionReview.protectedStorageURLs ?? [])
        protected.formUnion(player?.monthlyActionReview.protectedStorageURLs ?? [])
        protected.formUnion(protectedStorageURLs)
        return protected
    }

    @discardableResult
    func toggleNotesLibraryPlayback(_ entry: ReviewNotesLibraryEntry) -> Bool {
        guard canEdit else {
            if !loadFailed { errorText = "Save or cancel your current clip edits first" }
            return false
        }
        guard let playlist = saved.playlists.first(where: { $0.id == entry.location.playlistID }),
              let clip = playlist.clips.first(where: { $0.id == entry.location.clipID }),
              ReviewRecallKey(clip) == entry.key else {
            errorText = "This clip is no longer in its review playlist"
            return false
        }
        if isPlaying, recallPlaybackKey == entry.key,
           saved.selectedID == playlist.id, currentClip?.id == clip.id {
            pause()
            return true
        }
        guard isAvailable(clip) else {
            errorText = "The episode for this clip is not available in your library"
            return false
        }
        if saved.selectedID != playlist.id {
            guard select(playlist.id) else { return false }
        }
        guard let p = saved.selectedIndex,
              let c = saved.playlists[p].clips.firstIndex(where: { $0.id == clip.id }) else { return false }
        if isPlaying { pause() }
        let current = saved.playlists[p].clips[c]
        let resume = recallPlaybackKey == entry.key && loadedClipID == clip.id &&
            current.status == .inProgress && current.position < current.end
        recallPlaybackKey = entry.key
        playbackWarnings = []
        errorText = nil
        repetition = 1
        return start(at: c, position: resume ? current.position : current.start)
    }

}
