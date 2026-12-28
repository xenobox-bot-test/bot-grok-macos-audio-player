import Combine
import Foundation
import AudioPlayerCore

public enum LoopPracticePhase: Equatable {
    case idle
    case playing
    case gap
    case paused
}

@MainActor
public final class LoopPracticeModel: ObservableObject {
    @Published public private(set) var state = LoopPracticeState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var phase: LoopPracticePhase = .idle
    @Published public private(set) var activeID: UUID?
    @Published public private(set) var repetition = 0
    @Published public private(set) var gapRemaining: TimeInterval = 0
    @Published public private(set) var deleted: LoopPracticeSegment?
    @Published public private(set) var revision = 0

    private var store: StudyFileStore<LoopPracticeState>?
    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private let now: () -> Date
    private var active: LoopPracticeSegment?
    private var originalRate: Float = 1
    private var pausedDuringGap = false
    private var lastTick = Date()
    private var expectedSeeks = 0
    private var expectedStops = 0
    private var expectedFinishes = 0
    private var expectedSleep = 0
    private var expectedLoad = 0
    private var needsReload = false
    private var deletedIndex = 0
    private var finishToken = UUID()
    private var measuredDurations: [UUID: (URL, TimeInterval)] = [:]

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    deinit {
        monitor?.cancel()
    }

    public var isActive: Bool { activeID != nil }

    public var currentRate: Float? {
        active?.rate(for: repetition)
    }

    public var activeTrackID: UUID? { active?.trackID }

    public func attach(_ store: StudyFileStore<LoopPracticeState>) {
        if isActive { stop() }
        self.store = store
        deleted = nil
        reload()
    }

    public func reload() {
        guard let store else { return }
        if isActive { stop() }
        do {
            state = try store.load() ?? LoopPracticeState()
            loadFailed = false
            errorText = nil
        } catch {
            loadFailed = true
            errorText = "Could not read saved practice segments: \(error.localizedDescription)"
        }
    }

    public func connect(player: PlayerViewModel) {
        self.player = player
    }

    public var tracks: [AudioTrack] {
        guard let player else { return [] }
        let hidden = Set(player.hiddenTracks.map { $0.trackID })
        return player.batchTranscriptChapterTracks.filter { !hidden.contains($0.id) }
    }

    public func duration(for trackID: UUID) -> TimeInterval {
        guard let player, let track = player.batchTranscriptChapterTrack(trackID) else { return 0 }
        if let measured = measuredDurations[trackID], measured.0 == track.url {
            return measured.1
        }
        if track.duration > 0 { return track.duration }
        if player.currentTrack?.id == trackID { return player.controller.duration }
        return 0
    }

    public func chapters(for trackID: UUID?) -> [ChapterPlaylistCandidate] {
        guard let player, let trackID else { return [] }
        return player.chapterPlaylists.candidates(for: trackID, player: player)
    }

    public func problem(for segment: LoopPracticeSegment) -> String? {
        guard let player, let track = player.batchTranscriptChapterTrack(segment.trackID) else {
            return "Episode is no longer in the library or queue"
        }
        if player.hiddenTracks.contains(where: { $0.trackID == track.id }) {
            return "This episode is hidden or archived"
        }
        if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
            return "The audio file is missing"
        }
        return segment.problem(duration: duration(for: track.id))
    }

    public func makeDraft(trackID: UUID, chapter: ChapterPlaylistCandidate? = nil) -> LoopPracticeSegment? {
        guard let player, let track = player.batchTranscriptChapterTrack(trackID) else {
            errorText = "Choose an episode first"
            return nil
        }
        let length = duration(for: trackID)
        guard length.isFinite, length >= 0.5 else {
            errorText = "The length of this episode is unknown or too short"
            return nil
        }
        var start: TimeInterval = 0
        var end = min(length, 15)
        var title = "Practice Segment"
        if let chapter, chapter.chapter.trackID == trackID, let chapterEnd = chapter.endTime {
            start = min(chapter.chapter.startTime, length - 0.5)
            end = min(chapterEnd, length)
            title = chapter.chapter.title
        } else if player.currentTrack?.id == trackID, player.currentTime.isFinite {
            start = min(max(0, player.currentTime), length - 0.5)
            end = min(length, start + 15)
        }
        if end - start < 0.5 {
            start = max(0, end - 0.5)
        }
        return LoopPracticeSegment(trackID: trackID, episodeTitle: player.displayTitle(for: track), title: String(title.prefix(200)), start: start, end: end)
    }

    @discardableResult
    public func save(_ draft: LoopPracticeSegment) -> UUID? {
        do {
            var segment = draft
            segment.title = segment.title.trimmingCharacters(in: .whitespacesAndNewlines)
            try segment.validate()
            guard let player, player.batchTranscriptChapterTrack(segment.trackID) != nil else {
                throw ChapterPlaylistError.invalid("Episode is no longer in the library or queue")
            }
            if let problem = segment.problem(duration: duration(for: segment.trackID)) {
                throw ChapterPlaylistError.invalid(problem)
            }
            var next = state
            if let index = next.segments.firstIndex(where: { $0.id == segment.id }) {
                let old = next.segments[index]
                guard old.trackID == segment.trackID else {
                    throw ChapterPlaylistError.invalid("A saved segment cannot be moved to another episode")
                }
                segment.completedRepetitions = old.completedRepetitions
                segment.completedSessions = old.completedSessions
                segment.lastPracticed = old.lastPracticed
                if old.start != segment.start || old.end != segment.end {
                    segment.completed = false
                }
                next.segments[index] = segment
            } else {
                next.segments.append(segment)
            }
            next.selectedID = segment.id
            guard commit(next) else { return nil }
            if activeID == segment.id {
                stop()
            }
            statusText = "Saved \(segment.title)"
            return segment.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    public func createFromChapters(trackID: UUID, maximumLength: TimeInterval) -> Int {
        guard maximumLength.isFinite, maximumLength >= 0.5, maximumLength <= 600 else {
            errorText = "Choose a segment length between 0.5 and 600 seconds"
            return 0
        }
        guard let player, let track = player.batchTranscriptChapterTrack(trackID) else {
            errorText = "Choose an episode first"
            return 0
        }
        let length = duration(for: trackID)
        guard length.isFinite, length >= 0.5 else {
            errorText = "The length of this episode is unknown or too short"
            return 0
        }
        var ranges: [(String, TimeInterval, TimeInterval)] = chapters(for: trackID).compactMap { candidate in
            guard let end = candidate.endTime else { return nil }
            return (candidate.chapter.title, candidate.chapter.startTime, min(end, length))
        }
        if ranges.isEmpty {
            ranges = [(player.displayTitle(for: track), 0, length)]
        }
        var next = state
        var added: [LoopPracticeSegment] = []
        for (title, start, end) in ranges {
            var cursor = start
            var part = 1
            while end - cursor >= 0.5 {
                var boundary = min(end, cursor + maximumLength)
                if end - boundary > 0 && end - boundary < 0.5 {
                    boundary = end
                }
                let duplicate = next.segments.contains {
                    $0.trackID == trackID && abs($0.start - cursor) < 0.01 && abs($0.end - boundary) < 0.01
                }
                if !duplicate {
                    let name = start == cursor && boundary == end ? title : "\(title) \(part)"
                    let segment = LoopPracticeSegment(trackID: trackID, episodeTitle: player.displayTitle(for: track), title: String(name.prefix(200)), start: cursor, end: boundary)
                    next.segments.append(segment)
                    added.append(segment)
                }
                if next.segments.count > 2_000 {
                    errorText = "This would create more than 2,000 practice segments. Choose a longer segment length"
                    return 0
                }
                cursor = boundary
                part += 1
            }
        }
        guard !added.isEmpty else {
            statusText = "No new practice segments were added"
            return 0
        }
        next.selectedID = added.first?.id
        guard commit(next) else { return 0 }
        statusText = "Added \(added.count) practice segments"
        return added.count
    }

    public func select(_ id: UUID) {
        guard state.segments.contains(where: { $0.id == id }) else { return }
        var next = state
        next.selectedID = id
        _ = commit(next)
    }

    @discardableResult
    public func setCompleted(_ id: UUID, completed: Bool) -> Bool {
        guard let index = state.segments.firstIndex(where: { $0.id == id }) else { return false }
        var next = state
        next.segments[index].completed = completed
        return commit(next)
    }

    @discardableResult
    public func setNote(_ id: UUID, note: String) -> Bool {
        guard let index = state.segments.firstIndex(where: { $0.id == id }) else { return false }
        var next = state
        next.segments[index].note = note
        return commit(next)
    }

    public func setAdvanceAutomatically(_ enabled: Bool) {
        var next = state
        next.advanceAutomatically = enabled
        _ = commit(next)
    }

    public func move(_ id: UUID, by offset: Int) {
        guard let index = state.segments.firstIndex(where: { $0.id == id }),
              state.segments.indices.contains(index + offset) else { return }
        var next = state
        next.segments.swapAt(index, index + offset)
        _ = commit(next)
    }

    @discardableResult
    public func duplicate(_ id: UUID) -> UUID? {
        guard let index = state.segments.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = state.segments[index]
        copy.id = UUID()
        copy.title = String(copy.title.prefix(193)) + " Copy"
        copy.completed = false
        copy.completedRepetitions = 0
        copy.completedSessions = 0
        copy.lastPracticed = nil
        var next = state
        next.segments.insert(copy, at: index + 1)
        next.selectedID = copy.id
        return commit(next) ? copy.id : nil
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard let index = state.segments.firstIndex(where: { $0.id == id }) else { return false }
        var next = state
        let removed = next.segments.remove(at: index)
        if next.selectedID == id {
            next.selectedID = next.segments.isEmpty ? nil : next.segments[min(index, next.segments.count - 1)].id
        }
        guard commit(next) else { return false }
        if activeID == id { stop() }
        deleted = removed
        deletedIndex = index
        statusText = "Deleted \(removed.title)"
        return true
    }

    @discardableResult
    public func undoDelete() -> Bool {
        guard let deleted else { return false }
        var next = state
        next.segments.insert(deleted, at: min(deletedIndex, next.segments.count))
        next.selectedID = deleted.id
        guard commit(next) else { return false }
        self.deleted = nil
        statusText = "Restored \(deleted.title)"
        return true
    }

    @discardableResult
    public func repair(_ id: UUID) -> Bool {
        guard let index = state.segments.firstIndex(where: { $0.id == id }) else { return false }
        do {
            var next = state
            next.segments[index] = try state.segments[index].repaired(duration: duration(for: state.segments[index].trackID))
            guard commit(next) else { return false }
            if activeID == id { stop() }
            statusText = "Adjusted the segment to fit the episode"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func exportSegments(to url: URL, trackID: UUID? = nil) -> Bool {
        do {
            guard !loadFailed else {
                throw ChapterPlaylistError.invalid("Recover saved practice segments before exporting")
            }
            try protectAudioFiles(url)
            var exported = LoopPracticeState()
            exported.segments = state.segments.filter { trackID == nil || $0.trackID == trackID }
            guard !exported.segments.isEmpty else {
                throw ChapterPlaylistError.invalid("There are no practice segments to export")
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(exported).write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported \(exported.segments.count) practice segments"
            return true
        } catch {
            errorText = "Could not export practice segments: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func importSegments(from url: URL, into trackID: UUID) -> Int {
        do {
            guard let player, let track = player.batchTranscriptChapterTrack(trackID) else {
                throw ChapterPlaylistError.invalid("Choose the episode that should receive these segments")
            }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 5_000_000 else {
                throw ChapterPlaylistError.invalid("The practice file is larger than 5 MB")
            }
            let imported = try JSONDecoder().decode(LoopPracticeState.self, from: Data(contentsOf: url))
            try imported.validate()
            guard !imported.segments.isEmpty else {
                throw ChapterPlaylistError.invalid("The file does not contain practice segments")
            }
            var next = state
            var added: [LoopPracticeSegment] = []
            let length = duration(for: trackID)
            for var segment in imported.segments {
                if let problem = segment.problem(duration: length) {
                    throw ChapterPlaylistError.invalid("\(segment.title): \(problem)")
                }
                segment.id = UUID()
                segment.trackID = trackID
                segment.episodeTitle = player.displayTitle(for: track)
                segment.completed = false
                segment.completedRepetitions = 0
                segment.completedSessions = 0
                segment.lastPracticed = nil
                let duplicate = next.segments.contains {
                    $0.trackID == trackID && $0.title == segment.title &&
                    abs($0.start - segment.start) < 0.01 && abs($0.end - segment.end) < 0.01
                }
                if !duplicate {
                    next.segments.append(segment)
                    added.append(segment)
                }
            }
            if let first = added.first {
                next.selectedID = first.id
                guard commit(next) else { return 0 }
            }
            if !loadFailed { errorText = nil }
            statusText = "Imported \(added.count) practice segments and skipped \(imported.segments.count - added.count) duplicates"
            return added.count
        } catch {
            errorText = "Could not import practice segments: \(error.localizedDescription)"
            return 0
        }
    }

    private func protectAudioFiles(_ url: URL) throws {
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        if let store {
            let saved = store.fileURL.standardizedFileURL.resolvingSymlinksInPath()
            if target == saved || target == store.backupURL.standardizedFileURL.resolvingSymlinksInPath() {
                throw ChapterPlaylistError.invalid("Choose a different file from the saved practice data")
            }
        }
        if let player, player.batchTranscriptChapterTracks.contains(where: {
            $0.url.standardizedFileURL.resolvingSymlinksInPath() == target
        }) {
            throw ChapterPlaylistError.invalid("Choose a different file so the audio is not overwritten")
        }
    }
}

extension LoopPracticeModel {
    @discardableResult
    public func start(_ id: UUID) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved practice segments before playing"
            return false
        }
        guard let player, let segment = state.segments.first(where: { $0.id == id }),
              let track = player.batchTranscriptChapterTrack(segment.trackID) else {
            errorText = "This practice segment is not available"
            return false
        }
        if let problem = problem(for: segment) {
            errorText = problem
            return false
        }
        player.chapterPlaylists.pendingAlerts.quickChoices.stopPreview(resume: false)
        if isActive { stop() }
        if player.chapterPlaylists.isActive { player.chapterPlaylists.stop() }
        player.chapterPlaylists.cueAlbums.relinquish()
        player.chapterPlaylists.plsPlaylists.relinquish()
        player.chapterPlaylists.recordingComparisons.relinquish()
        player.chapterPlaylists.listeningTournaments.relinquish()
        player.chapterPlaylists.listeningClubs.relinquish()
        player.chapterPlaylists.audioIntervals.relinquish()
        player.chapterPlaylists.podcastErrata.relinquish()
        player.chapterPlaylists.contentWarnings.relinquish()
        player.chapterPlaylists.bilingualSubtitles.relinquish()
        player.chapterPlaylists.listeningMoodMaps.relinquish()
        player.chapterPlaylists.listeningCoverage.relinquish()
        player.chapterPlaylists.guidedBreathing.relinquish()
        player.chapterPlaylists.episodePreviewSampler.relinquish()
        player.chapterPlaylists.dramaGuides.relinquish()
        player.chapterPlaylists.podcastDecisions.relinquish()
        player.chapterPlaylists.podcastExperiments.relinquish()
        player.chapterPlaylists.expiringAudio.relinquish()
        player.chapterPlaylists.audioPresentations.relinquish()
        player.chapterPlaylists.podcastLectureOutlines.relinquish()
        player.chapterPlaylists.episodeSittingPlans.relinquish()
        player.chapterPlaylists.podcastOpinionSurveys.relinquish()
        player.chapterPlaylists.audioPrivacyReviews.relinquish()
        player.chapterPlaylists.audioMeetingMinutes.relinquish()
        player.chapterPlaylists.podcastTutorials.relinquish()
        player.chapterPlaylists.audioQualityReports.relinquish()
        player.chapterPlaylists.podcastDubbingProjects.relinquish()
        player.chapterPlaylists.fieldRecordingJournals.relinquish()
        player.chapterPlaylists.audioAuctions.relinquish()
        player.chapterPlaylists.audioFamilyTrees.relinquish()
        player.chapterPlaylists.podcastInterviewPreps.relinquish()
        player.chapterPlaylists.podcastListenerMailbags.relinquish()
        player.chapterPlaylists.podcastAdBreaks.relinquish()
        player.chapterPlaylists.podcastAudioJigsaws.relinquish()
        player.chapterPlaylists.podcastWordSearches.relinquish()
        player.chapterPlaylists.podcastRecordingSchedules.relinquish()
        player.chapterPlaylists.podcastCrowdfundings.relinquish()
        player.chapterPlaylists.podcastTeleprompters.relinquish()
        player.chapterPlaylists.podcastRankedVotings.relinquish()
        player.chapterPlaylists.podcastVersionAlignments.relinquish()
        player.chapterPlaylists.podcastVideoShots.relinquish()
        player.chapterPlaylists.podcastListeningBingos.relinquish()
        player.chapterPlaylists.podcastStudioEquipment.relinquish()
        player.chapterPlaylists.podcastAudioDescriptions.relinquish()
        player.chapterPlaylists.podcastProductionBudgets.relinquish()
        player.chapterPlaylists.podcastCutPlans.relinquish()
        player.chapterPlaylists.podcastSponsorships.relinquish()
        player.chapterPlaylists.podcastLiveShows.relinquish()
        player.chapterPlaylists.audioMuseumExhibitions.relinquish()
        player.chapterPlaylists.audioEscapeRooms.relinquish()
        player.chapterPlaylists.sportsMatchLogs.relinquish()
        player.chapterPlaylists.foleyCueSheets.relinquish()
        player.chapterPlaylists.podcastRightsClearances.relinquish()
        player.chapterPlaylists.audioMysteryCases.relinquish()
        player.chapterPlaylists.oralHistoryArchives.relinquish()
        player.chapterPlaylists.listeningScavengerHunts.relinquish()
        player.chapterPlaylists.podcastDataNotebooks.relinquish()
        player.chapterPlaylists.productWishlists.relinquish()
        player.chapterPlaylists.rhythmMaps.relinquish()
        player.chapterPlaylists.audacityLabels.relinquish()
        player.chapterPlaylists.audioCourses.relinquish()
        player.chapterPlaylists.audiobooks.relinquish()
        player.chapterPlaylists.soundboards.relinquish()
        player.chapterPlaylists.branchingStories.relinquish()
        player.relinquishRegisteredAudioTools()
        let controller = player.controller
        originalRate = controller.rate.value
        controller.clearChapterRepeat()
        controller.clearSegmentLoop()
        if !controller.queue.contains(where: { $0.id == track.id }) {
            _ = controller.enqueue(track)
        }
        active = segment
        activeID = segment.id
        repetition = 0
        gapRemaining = 0
        pausedDuringGap = false
        needsReload = false
        errorText = nil

        guard controller.load(trackID: track.id) else {
            fail("Could not open this episode. Check that its audio file is available")
            return false
        }
        let actual = controller.duration
        if actual.isFinite, actual > 0 {
            measuredDurations[track.id] = (track.url, actual)
        }
        if actual > 0, let problem = segment.problem(duration: actual) {
            fail(problem)
            return false
        }
        installFinishHandler()
        guard beginRepetition() else { return false }
        if state.selectedID != id {
            var next = state
            next.selectedID = id
            if !commit(next) {
                let message = errorText
                stop()
                errorText = message
                return false
            }
        }
        startMonitoring()
        return true
    }

    private func installFinishHandler() {
        guard let player else { return }
        let token = UUID()
        finishToken = token
        player.controller.chapterPlaylistFinishHandler = { [weak self] in
            guard let self, self.finishToken == token else { return }
            self.check()
        }
    }

    private func beginRepetition() -> Bool {
        guard let player, let segment = active else { return false }
        let controller = player.controller
        if needsReload {
            guard controller.load(trackID: segment.trackID) else {
                fail("Could not reopen this episode")
                return false
            }
            needsReload = false
        }
        guard controller.play() else {
            fail("Could not play this practice segment")
            return false
        }
        guard controller.seek(to: segment.start) else {
            fail("Could not move to the start of this practice segment")
            return false
        }
        player.chapterPlaylists.audioProfiles.synchronize()
        phase = .playing
        gapRemaining = 0
        pausedDuringGap = false
        recordCounters()
        lastTick = now()
        statusText = "Playing \(segment.title), repetition \(repetition + 1) of \(segment.repetitions)"
        player.refresh()
        controller.setRate(segment.rate(for: repetition))
        revision += 1
        return true
    }

    private func recordCounters() {
        guard let controller = player?.controller else { return }
        expectedSeeks = controller.userSeekCount
        expectedStops = controller.playbackStopCount
        expectedFinishes = controller.finishedPlaybackCount
        expectedSleep = controller.sleepPauseCount + controller.sleepStoppedFinishCount
        expectedLoad = controller.chapterAudioLoadCount
    }

    private func startMonitoring() {
        monitor?.cancel()
        monitor = nil
        guard let player, player.chapterPlaylists.automaticMonitoring else { return }
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 50_000_000)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.check()
                if !self.isActive { return }
            }
        }
    }

    public func check() {
        guard let player, let segment = active else { return }
        let controller = player.controller
        let date = now()
        let elapsed = max(0, date.timeIntervalSince(lastTick))
        lastTick = date
        revision += 1

        let sleep = controller.sleepPauseCount + controller.sleepStoppedFinishCount
        if sleep != expectedSleep {
            end(pause: true, restoreRate: true)
            statusText = "Practice stopped by the sleep timer"
            return
        }
        if player.chapterPlaylists.isActive {
            end(pause: false, restoreRate: false)
            statusText = "Practice ended because a chapter playlist started"
            return
        }
        guard player.currentTrack?.id == segment.trackID else {
            end(pause: false, restoreRate: false)
            statusText = "Practice ended because another episode was opened"
            return
        }
        if case .failed = controller.state {
            fail("The audio could not be played")
            return
        }
        if controller.finishedPlaybackCount != expectedFinishes {
            player.consumeChapterPlaylistFinishedTracks()
            needsReload = true
            recordCounters()
            completeRepetition()
            return
        }
        if controller.chapterAudioLoadCount != expectedLoad {
            end(pause: false, restoreRate: false)
            statusText = "Practice ended because the episode was reopened"
            return
        }
        if controller.playbackStopCount != expectedStops || controller.state == .stopped || controller.state == .idle {
            end(pause: false, restoreRate: true)
            statusText = "Practice stopped"
            return
        }
        if controller.userSeekCount != expectedSeeks {
            expectedSeeks = controller.userSeekCount
            let time = player.currentTime
            if !time.isFinite || time < segment.start - 0.05 || time > segment.end {
                end(pause: true, restoreRate: true)
                statusText = "Practice ended because you moved outside the segment"
                return
            }
            if phase == .gap || (phase == .paused && pausedDuringGap) {
                end(pause: true, restoreRate: true)
                statusText = "Practice ended because you moved during the pause"
                return
            }
        }

        switch phase {
        case .idle:
            return
        case .paused:
            if controller.isPlaying {
                if pausedDuringGap {
                    _ = controller.pause()
                    phase = .gap
                } else {
                    phase = .playing
                }
            }
        case .gap:
            if controller.isPlaying {
                _ = controller.pause()
            }
            gapRemaining = max(0, gapRemaining - elapsed)
            if gapRemaining <= 0 {
                _ = beginRepetition()
            }
        case .playing:
            let time = player.currentTime
            guard time.isFinite else {
                fail("The current playback time is unavailable")
                return
            }
            if time >= segment.end {
                completeRepetition()
                return
            }
            if !controller.isPlaying {
                phase = .paused
                pausedDuringGap = false
                statusText = "Paused \(segment.title)"
                return
            }
            if time < segment.start - 0.5 {
                end(pause: true, restoreRate: true)
                statusText = "Practice ended because you moved outside the segment"
                return
            }
            let desired = segment.rate(for: repetition)
            if abs(controller.rate.value - desired) > 0.001 {
                controller.setRate(desired)
            }
        }
    }

    private func completeRepetition() {
        guard let player, let segment = active,
              let index = state.segments.firstIndex(where: { $0.id == segment.id }) else {
            end(pause: true, restoreRate: true)
            return
        }
        if player.controller.isPlaying {
            _ = player.controller.pause()
        }
        var next = state
        if next.segments[index].completedRepetitions < Int.max {
            next.segments[index].completedRepetitions += 1
        }
        next.segments[index].lastPracticed = now()
        let finished = repetition + 1 >= segment.repetitions
        if finished {
            if next.segments[index].completedSessions < Int.max {
                next.segments[index].completedSessions += 1
            }
            next.segments[index].completed = true
        }
        guard commit(next) else {
            let message = errorText
            end(pause: true, restoreRate: true)
            errorText = message
            return
        }
        player.refresh()
        if finished {
            end(pause: true, restoreRate: true)
            statusText = "Finished practicing \(segment.title)"
            if state.advanceAutomatically {
                let following = state.segments.dropFirst(index + 1).first {
                    $0.trackID == segment.trackID && !$0.completed
                }
                if let following {
                    _ = start(following.id)
                }
            }
            return
        }
        repetition += 1
        if segment.gap > 0 {
            phase = .gap
            gapRemaining = segment.gap
            lastTick = now()
            statusText = "Repeat \(segment.title) aloud before the next repetition"
        } else {
            _ = beginRepetition()
        }
    }

    public func togglePause() {
        guard let player, let segment = active else { return }
        switch phase {
        case .playing:
            _ = player.controller.pause()
            phase = .paused
            pausedDuringGap = false
            statusText = "Paused \(segment.title)"
        case .gap:
            phase = .paused
            pausedDuringGap = true
            statusText = "Paused \(segment.title)"
        case .paused:
            if pausedDuringGap {
                pausedDuringGap = false
                phase = .gap
                statusText = "Repeat \(segment.title) aloud before the next repetition"
            } else {
                let position = player.currentTime
                guard player.controller.play() else {
                    fail("Could not resume this practice segment")
                    return
                }
                let target = position.isFinite && position >= segment.start && position < segment.end ? position : segment.start
                guard player.controller.seek(to: target) else {
                    fail("Could not return to the practice position")
                    return
                }
                player.controller.setRate(segment.rate(for: repetition))
                phase = .playing
                recordCounters()
                statusText = "Playing \(segment.title), repetition \(repetition + 1) of \(segment.repetitions)"
            }
        case .idle:
            return
        }
        lastTick = now()
        player.refresh()
    }

    public func restartRepetition() {
        guard isActive else { return }
        _ = beginRepetition()
    }

    public func skipGap() {
        guard phase == .gap || (phase == .paused && pausedDuringGap) else { return }
        _ = beginRepetition()
    }

    public func stop() {
        guard isActive else { return }
        end(pause: true, restoreRate: true)
        statusText = "Practice stopped"
    }

    private func fail(_ message: String) {
        end(pause: true, restoreRate: true)
        errorText = message
        statusText = nil
    }

    private func end(pause: Bool, restoreRate: Bool) {
        monitor?.cancel()
        monitor = nil
        if let player, let segment = active {
            let controller = player.controller
            if !player.chapterPlaylists.isActive {
                controller.chapterPlaylistFinishHandler = nil
            }
            if player.currentTrack?.id == segment.trackID {
                if pause && controller.isPlaying {
                    _ = controller.pause()
                }
                if restoreRate {
                    controller.setRate(originalRate)
                }
            }
            player.refresh()
        }
        finishToken = UUID()
        active = nil
        activeID = nil
        phase = .idle
        gapRemaining = 0
        pausedDuringGap = false
        needsReload = false
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = LoopPracticeState()
            try store.save(empty)
            state = empty
            deleted = nil
            loadFailed = false
            errorText = nil
            statusText = "Practice segments were reset and the unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover practice segments: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    private func commit(_ next: LoopPracticeState) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved practice segments before making changes"
            return false
        }
        do {
            try next.validate()
            if next != state {
                try store?.save(next)
                state = next
            }
            errorText = nil
            return true
        } catch {
            errorText = "Could not save practice segments: \(error.localizedDescription)"
            return false
        }
    }
}
