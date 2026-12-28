import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class RecordingComparisonModel: ObservableObject {
    @Published public private(set) var state = RecordingComparisonState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activeID: UUID?
    @Published public private(set) var position: TimeInterval = 0
    @Published private var undoHistory: [RecordingComparisonState] = []

    private var store: StudyFileStore<RecordingComparisonState>?
    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private var activeTrackID: UUID?
    private var expectedLoad = 0
    private var expectedFinish = 0
    private var expectedStop = 0
    private var expectedSleep = 0
    private var lastSaved = 0.0
    private var finishToken = UUID()

    public init() {}

    deinit { monitor?.cancel() }

    public var isActive: Bool { activeID != nil }
    public var canUndo: Bool { !undoHistory.isEmpty && !loadFailed }
    public var active: RecordingComparison? {
        state.comparisons.first { $0.id == activeID }
    }

    public func connect(player: PlayerViewModel) {
        if let current = self.player, current !== player { stop() }
        self.player = player
    }

    public func attach(_ store: StudyFileStore<RecordingComparisonState>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? RecordingComparisonState()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved recording comparisons: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = RecordingComparisonState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "Comparisons were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover recording comparisons: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    private func commit(_ next: RecordingComparisonState, undo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved comparisons before making changes"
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
            errorText = "Could not save recording comparisons: \(error.localizedDescription)"
            return false
        }
    }

    public func track(_ comparison: RecordingComparison, side: RecordingSide) -> AudioTrack? {
        let id = comparison.trackID(for: side)
        return player?.library.first { $0.id == id }
    }

    private func tracks(_ comparison: RecordingComparison) throws -> (AudioTrack, AudioTrack) {
        guard let a = track(comparison, side: .a), let b = track(comparison, side: .b) else {
            throw RecordingComparisonError.invalid("A recording was removed from the library. Replace the missing recording to continue")
        }
        return (a, b)
    }

    @discardableResult
    private func edit(_ id: UUID, validateAudio: Bool = false, _ body: (inout RecordingComparison) throws -> Void) -> Bool {
        capture()
        guard let index = state.comparisons.firstIndex(where: { $0.id == id }) else {
            errorText = "This comparison no longer exists"
            return false
        }
        do {
            var next = state
            try body(&next.comparisons[index])
            try next.comparisons[index].validate()
            if validateAudio {
                let (a, b) = try tracks(next.comparisons[index])
                try next.comparisons[index].validateTimes(a: a, b: b)
            }
            return commit(next)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func create(name: String, trackA: UUID, trackB: UUID) -> UUID? {
        guard let a = player?.library.first(where: { $0.id == trackA }),
              let b = player?.library.first(where: { $0.id == trackB }) else {
            errorText = "Choose two recordings from the library"
            return nil
        }
        do {
            let comparison = RecordingComparison(name: name.trimmingCharacters(in: .whitespacesAndNewlines), a: a, b: b)
            try comparison.validateTimes(a: a, b: b)
            var next = state
            next.comparisons.append(comparison)
            next.selectedID = comparison.id
            guard commit(next) else { return nil }
            statusText = "Saved \(comparison.name)"
            return comparison.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard state.selectedID != id, state.comparisons.contains(where: { $0.id == id }) else { return }
        var next = state
        next.selectedID = id
        _ = commit(next, undo: false)
    }

    public func undo() {
        guard canUndo, let previous = undoHistory.last else { return }
        stop()
        if commit(previous, undo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last comparison change"
        }
    }

    @discardableResult
    public func rename(_ id: UUID, to name: String) -> Bool {
        edit(id) { $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard state.comparisons.contains(where: { $0.id == id }) else {
            errorText = "This comparison no longer exists"
            return false
        }
        if activeID == id { stop() }
        var next = state
        next.comparisons.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.comparisons.first?.id }
        return commit(next)
    }

    @discardableResult
    public func replaceRecording(_ id: UUID, side: RecordingSide, with trackID: UUID) -> Bool {
        guard let comparison = state.comparisons.first(where: { $0.id == id }),
              let replacement = player?.library.first(where: { $0.id == trackID }) else {
            errorText = "Choose a recording from the library"
            return false
        }
        guard comparison.trackID(for: side.opposite) != trackID else {
            errorText = "Choose two different recordings"
            return false
        }
        guard replacement.duration > 0 else {
            errorText = "The replacement recording has no known duration"
            return false
        }
        if activeID == id { stop() }
        let result = edit(id) { value in
            if side == .a {
                value.trackA = replacement.id
                value.titleA = replacement.title
                value.differences = []
            } else {
                value.trackB = replacement.id
                value.titleB = replacement.title
            }
            value.anchors = []
            value.preferred = nil
            value.side = .a
            value.position = 0
        }
        if result {
            statusText = side == .a
                ? "Replaced recording A and cleared its alignment and notes. You can undo this change"
                : "Replaced recording B and cleared the alignment. You can undo this change"
        }
        return result
    }

    @discardableResult
    public func setPreference(_ preference: RecordingSide?, for id: UUID) -> Bool {
        edit(id) { $0.preferred = preference }
    }

    @discardableResult
    public func saveAnchor(_ anchor: RecordingAlignmentAnchor, in id: UUID) -> Bool {
        edit(id, validateAudio: true) { comparison in
            var cleaned = anchor
            cleaned.label = anchor.label.trimmingCharacters(in: .whitespacesAndNewlines)
            comparison.anchors.removeAll { $0.id == anchor.id }
            comparison.anchors.append(cleaned)
            comparison.anchors.sort { $0.timeA < $1.timeA }
        }
    }

    @discardableResult
    public func removeAnchor(_ anchorID: UUID, from id: UUID) -> Bool {
        edit(id) { comparison in
            guard comparison.anchors.contains(where: { $0.id == anchorID }) else {
                throw RecordingComparisonError.invalid("This alignment point no longer exists")
            }
            comparison.anchors.removeAll { $0.id == anchorID }
        }
    }

    @discardableResult
    public func alignFromChapters(_ id: UUID) -> Bool {
        guard let player, let comparison = state.comparisons.first(where: { $0.id == id }) else {
            errorText = "Choose a comparison first"
            return false
        }
        do {
            let (a, b) = try tracks(comparison)
            let anchors = RecordingComparison.suggestedAnchors(
                a: player.batchTranscriptChapters(for: a.id),
                b: player.batchTranscriptChapters(for: b.id),
                trackA: a,
                trackB: b
            )
            guard !anchors.isEmpty else {
                throw RecordingComparisonError.invalid("No matching chapter titles were found. Add alignment points manually")
            }
            let saved = edit(id, validateAudio: true) { $0.anchors = anchors }
            if saved { statusText = "Aligned the recordings using \(anchors.count) matching chapters" }
            return saved
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func currentReferenceTime(for id: UUID) throws -> TimeInterval {
        guard let comparison = state.comparisons.first(where: { $0.id == id }) else {
            throw RecordingComparisonError.invalid("This comparison no longer exists")
        }
        if activeID == id {
            capture()
            return comparison.side == .a ? position : try comparison.mapped(position, from: .b)
        }
        return comparison.side == .a ? comparison.position : try comparison.mapped(comparison.position, from: .b)
    }

    @discardableResult
    public func saveDifference(_ difference: RecordingDifference, in id: UUID) -> Bool {
        edit(id, validateAudio: true) { comparison in
            var cleaned = difference
            cleaned.note = difference.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if let index = comparison.differences.firstIndex(where: { $0.id == difference.id }) {
                comparison.differences[index] = cleaned
            } else {
                comparison.differences.append(cleaned)
            }
            comparison.differences.sort { $0.timeA < $1.timeA }
        }
    }

    @discardableResult
    public func setResolved(_ resolved: Bool, differenceID: UUID, in id: UUID) -> Bool {
        edit(id) { comparison in
            guard let index = comparison.differences.firstIndex(where: { $0.id == differenceID }) else {
                throw RecordingComparisonError.invalid("This difference note no longer exists")
            }
            comparison.differences[index].resolved = resolved
        }
    }

    @discardableResult
    public func removeDifference(_ differenceID: UUID, from id: UUID) -> Bool {
        edit(id) { comparison in
            guard comparison.differences.contains(where: { $0.id == differenceID }) else {
                throw RecordingComparisonError.invalid("This difference note no longer exists")
            }
            comparison.differences.removeAll { $0.id == differenceID }
        }
    }

    @discardableResult
    public func resume(_ id: UUID) -> Bool {
        guard let comparison = state.comparisons.first(where: { $0.id == id }) else {
            errorText = "This comparison no longer exists"
            return false
        }
        return play(id, side: comparison.side, at: comparison.position)
    }

    @discardableResult
    public func switchSide(_ id: UUID, to side: RecordingSide) -> Bool {
        guard let comparison = state.comparisons.first(where: { $0.id == id }) else {
            errorText = "This comparison no longer exists"
            return false
        }
        do {
            var time = comparison.position
            if activeID == id {
                capture()
                time = position
            }
            let target = comparison.side == side ? time : try comparison.mapped(time, from: comparison.side)
            let playing = activeID == id ? (player?.isPlaying ?? false) : true
            return play(id, side: side, at: target, autoplay: playing)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func playDifference(_ differenceID: UUID, in id: UUID, side: RecordingSide) -> Bool {
        guard let comparison = state.comparisons.first(where: { $0.id == id }),
              let difference = comparison.differences.first(where: { $0.id == differenceID }) else {
            errorText = "This difference note no longer exists"
            return false
        }
        do {
            let time = side == .a ? difference.timeA : try comparison.mapped(difference.timeA, from: .a)
            return play(id, side: side, at: time)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func play(_ id: UUID, side: RecordingSide, at time: TimeInterval, autoplay: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved comparisons before playing"
            return false
        }
        guard let player, let comparison = state.comparisons.first(where: { $0.id == id }) else {
            errorText = "This comparison is not available"
            return false
        }
        guard let track = track(comparison, side: side) else {
            errorText = "Recording \(side.title) was removed from the library"
            return false
        }
        guard time.isFinite, time >= 0, time < track.duration else {
            errorText = "This position is outside recording \(side.title)"
            return false
        }
        if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
            errorText = "The audio file for \(track.title) is missing"
            return false
        }

        if isActive { stop() }
        let tools = player.chapterPlaylists
        if tools.isActive { tools.stop() }
        if tools.loopPractice.isActive { tools.loopPractice.stop() }
        tools.cueAlbums.relinquish()
        tools.plsPlaylists.relinquish()
        tools.branchingStories.relinquish()
        tools.soundboards.relinquish()
        tools.listeningTournaments.relinquish()
        tools.listeningClubs.relinquish()
        tools.audioIntervals.relinquish()
        tools.podcastErrata.relinquish()
        tools.contentWarnings.relinquish()
        tools.bilingualSubtitles.relinquish()
        tools.listeningMoodMaps.relinquish()
        tools.listeningCoverage.relinquish()
        tools.guidedBreathing.relinquish()
        tools.episodePreviewSampler.relinquish()
        tools.dramaGuides.relinquish()
        tools.podcastDecisions.relinquish()
        tools.podcastExperiments.relinquish()
        tools.expiringAudio.relinquish()
        tools.audioPresentations.relinquish()
        tools.podcastLectureOutlines.relinquish()
        tools.episodeSittingPlans.relinquish()
        tools.podcastOpinionSurveys.relinquish()
        tools.audioPrivacyReviews.relinquish()
        tools.audioMeetingMinutes.relinquish()
        tools.podcastTutorials.relinquish()
        tools.audioQualityReports.relinquish()
        tools.podcastDubbingProjects.relinquish()
        tools.fieldRecordingJournals.relinquish()
        tools.audioAuctions.relinquish()
        tools.audioFamilyTrees.relinquish()
        tools.podcastInterviewPreps.relinquish()
        tools.podcastListenerMailbags.relinquish()
        tools.podcastAdBreaks.relinquish()
        tools.podcastAudioJigsaws.relinquish()
        tools.podcastWordSearches.relinquish()
        tools.podcastRecordingSchedules.relinquish()
        tools.podcastCrowdfundings.relinquish()
        tools.podcastTeleprompters.relinquish()
        tools.podcastRankedVotings.relinquish()
        tools.podcastVersionAlignments.relinquish()
        tools.podcastVideoShots.relinquish()
        tools.podcastListeningBingos.relinquish()
        tools.podcastStudioEquipment.relinquish()
        tools.podcastAudioDescriptions.relinquish()
        tools.podcastProductionBudgets.relinquish()
        tools.podcastCutPlans.relinquish()
        tools.podcastSponsorships.relinquish()
        tools.podcastLiveShows.relinquish()
        tools.audioMuseumExhibitions.relinquish()
        tools.audioEscapeRooms.relinquish()
        tools.sportsMatchLogs.relinquish()
        tools.foleyCueSheets.relinquish()
        tools.podcastRightsClearances.relinquish()
        tools.audioMysteryCases.relinquish()
        tools.oralHistoryArchives.relinquish()
        tools.listeningScavengerHunts.relinquish()
        tools.podcastDataNotebooks.relinquish()
        tools.productWishlists.relinquish()
        tools.rhythmMaps.relinquish()
        tools.audacityLabels.relinquish()
        tools.audioCourses.relinquish()
        tools.audiobooks.relinquish()
        tools.pendingAlerts.quickChoices.stopPreview(resume: false)

        let controller = player.controller
        controller.clearChapterRepeat()
        controller.clearSegmentLoop()
        if let queued = controller.queue.first(where: { $0.id == track.id }), queued.url != track.url {
            _ = controller.removeFromQueue(id: track.id)
        }
        if !controller.queue.contains(where: { $0.id == track.id }) {
            _ = controller.enqueue(track)
        }
        player.relinquishRegisteredAudioTools(except: self)
        guard controller.load(trackID: track.id) else {
            errorText = "Could not open \(track.title)"
            player.refresh()
            return false
        }
        if controller.duration.isFinite, controller.duration > 0, time >= controller.duration {
            errorText = "The audio file for \(track.title) is shorter than expected"
            player.refresh()
            return false
        }
        guard controller.play(), controller.seek(to: time) else {
            _ = controller.pause()
            errorText = "Could not play \(track.title)"
            player.refresh()
            return false
        }
        if !autoplay { _ = controller.pause() }

        activeID = id
        activeTrackID = track.id
        position = time
        lastSaved = time
        recordCounters()
        let token = UUID()
        finishToken = token
        controller.chapterPlaylistFinishHandler = { [weak self] in
            guard let self, self.finishToken == token else { return }
            self.check()
        }
        player.recordingComparisonMonitoringEnabled = true
        player.registerAudioTool(self)
        player.refresh()
        errorText = nil
        statusText = "\(autoplay ? "Playing" : "Paused") recording \(side.title)"
        savePosition(side: side)
        startMonitoring()
        return true
    }

    public func togglePause() {
        check()
        guard let player, let comparison = active else { return }
        if player.isPlaying {
            capture()
            _ = player.controller.pause()
            savePosition(side: comparison.side)
            statusText = "Paused recording \(comparison.side.title)"
        } else {
            guard player.controller.play(), player.controller.seek(to: position) else {
                end(pause: true)
                errorText = "Could not resume the comparison"
                return
            }
            recordCounters()
            statusText = "Playing recording \(comparison.side.title)"
        }
        player.refresh()
    }

    @discardableResult
    public func seek(to time: TimeInterval) -> Bool {
        guard let player, let comparison = active else {
            errorText = "Play a comparison before seeking"
            return false
        }
        guard time.isFinite, time >= 0, player.controller.duration.isFinite,
              time < player.controller.duration else {
            errorText = "Choose a position inside the current recording"
            return false
        }
        guard player.controller.seek(to: time) else {
            errorText = "Could not move to that position"
            return false
        }
        position = time
        savePosition(side: comparison.side)
        player.refresh()
        return true
    }

    public func stop() {
        guard let comparison = active else { return }
        capture()
        savePosition(side: comparison.side)
        let savedError = errorText
        end(pause: true)
        errorText = savedError
        statusText = "Comparison stopped. Your place was saved"
    }

    public func relinquish() {
        guard let comparison = active else { return }
        capture()
        savePosition(side: comparison.side)
        end(pause: false)
        statusText = "Comparison ended because another player tool started"
    }

    func releaseIfPlayerChanged() {
        guard isActive, let player else { return }
        if player.currentTrack?.id != activeTrackID || player.controller.chapterAudioLoadCount != expectedLoad {
            end(pause: false)
            statusText = "Comparison ended because other audio was opened"
        }
    }

    private func capture() {
        guard isActive, let player, player.currentTrack?.id == activeTrackID,
              player.controller.chapterAudioLoadCount == expectedLoad,
              player.controller.finishedPlaybackCount == expectedFinish else { return }
        let time = player.currentTime
        if RecordingComparison.validTime(time) { position = time }
    }

    private func savePosition(side: RecordingSide) {
        guard let index = state.comparisons.firstIndex(where: { $0.id == activeID }) else { return }
        var next = state
        next.comparisons[index].side = side
        next.comparisons[index].position = position
        if next != state { _ = commit(next, undo: false) }
        lastSaved = position
    }

    private func recordCounters() {
        guard let controller = player?.controller else { return }
        expectedLoad = controller.chapterAudioLoadCount
        expectedFinish = controller.finishedPlaybackCount
        expectedStop = controller.playbackStopCount
        expectedSleep = controller.sleepPauseCount + controller.sleepStoppedFinishCount
    }

    private func end(pause: Bool) {
        monitor?.cancel()
        monitor = nil
        finishToken = UUID()
        if let player {
            let tools = player.chapterPlaylists
            let otherOwner = tools.isActive || tools.loopPractice.isActive || tools.cueAlbums.isActive || tools.plsPlaylists.isActive
            if !otherOwner {
                player.controller.chapterPlaylistFinishHandler = nil
                if pause && player.currentTrack?.id == activeTrackID &&
                    player.controller.chapterAudioLoadCount == expectedLoad && player.isPlaying {
                    _ = player.controller.pause()
                }
            }
        }
        activeID = nil
        activeTrackID = nil
        player?.refresh()
    }

    private func startMonitoring() {
        monitor?.cancel()
        monitor = nil
        guard let player, player.chapterPlaylists.automaticMonitoring else { return }
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 200_000_000)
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
        guard let comparison = active, let player else { return }
        let controller = player.controller
        let tools = player.chapterPlaylists
        if tools.isActive || tools.loopPractice.isActive || tools.cueAlbums.isActive || tools.plsPlaylists.isActive {
            end(pause: false)
            statusText = "Comparison ended because another player tool started"
            return
        }
        guard player.currentTrack?.id == activeTrackID, controller.chapterAudioLoadCount == expectedLoad else {
            end(pause: false)
            statusText = "Comparison ended because other audio was opened"
            return
        }
        if controller.sleepPauseCount + controller.sleepStoppedFinishCount != expectedSleep {
            capture()
            savePosition(side: comparison.side)
            player.consumeChapterPlaylistFinishedTracks()
            end(pause: true)
            statusText = "Comparison stopped by the sleep timer"
            return
        }
        if case .failed = controller.state {
            savePosition(side: comparison.side)
            end(pause: false)
            errorText = "The recording could not be played. Check its audio file"
            return
        }
        if controller.finishedPlaybackCount != expectedFinish {
            player.consumeChapterPlaylistFinishedTracks()
            position = 0
            savePosition(side: comparison.side)
            end(pause: false)
            statusText = "Finished recording \(comparison.side.title)"
            return
        }
        if controller.playbackStopCount != expectedStop || controller.state == .stopped || controller.state == .idle {
            savePosition(side: comparison.side)
            end(pause: false)
            statusText = "Comparison stopped"
            return
        }
        let time = player.currentTime
        guard RecordingComparison.validTime(time) else {
            end(pause: true)
            errorText = "The current playback time is unavailable"
            return
        }
        position = time
        if abs(position - lastSaved) >= 5 {
            savePosition(side: comparison.side)
        }
    }

    @discardableResult
    public func exportReport(_ id: UUID, to url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            guard let comparison = state.comparisons.first(where: { $0.id == id }) else {
                throw RecordingComparisonError.invalid("This comparison no longer exists")
            }
            guard url.isFileURL else {
                throw RecordingComparisonError.invalid("Choose a local destination")
            }
            let destination = url.standardizedFileURL.resolvingSymlinksInPath()
            if (player?.library ?? []).contains(where: { $0.url.standardizedFileURL.resolvingSymlinksInPath() == destination }) ||
                store?.fileURL.standardizedFileURL.resolvingSymlinksInPath() == destination {
                throw RecordingComparisonError.invalid("Choose a different file so that audio and saved data are not overwritten")
            }
            try comparison.validate()
            try Data(comparison.report().utf8).write(to: url, options: .atomic)
            if !loadFailed { errorText = nil }
            statusText = "Exported the comparison report"
            return true
        } catch {
            errorText = "Could not export the comparison report: \(error.localizedDescription)"
            return false
        }
    }
}
