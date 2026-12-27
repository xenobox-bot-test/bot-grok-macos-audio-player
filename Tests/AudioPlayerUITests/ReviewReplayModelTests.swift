import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ReviewReplayTestEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1
    var loadedURLs: [URL] = []
    var unavailable: Set<URL> = []
    var durations: [URL: TimeInterval] = [:]

    func load(url: URL) throws {
        if unavailable.contains(url) {
            throw AudioEngineError.fileNotFound
        }
        isLoaded = true
        isPlaying = false
        duration = durations[url] ?? 1_200
        currentTime = 0
        loadedURLs.append(url)
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class ReviewReplayModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: ReviewReplayTestEngine!
    private var clock: Date!

    private var replay: ReviewReplayModel { player.reviewReplay }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-replay-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", album: "Ideas", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", album: "Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        clock = PodcastActionDay(year: 2027, month: 1, day: 6).date()
        player.currentDate = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        XCTAssertTrue(player.selectQueueTrack(id: first.id))
        player.podcastActions.attach(StudyFileStore<PodcastActionState>(fileURL: directory.appendingPathComponent("actions.json")))
        player.weeklyActionReview.attach(StudyFileStore<WeeklyReviewState>(fileURL: directory.appendingPathComponent("weekly.json")))
        player.monthlyActionReview.attach(StudyFileStore<MonthlyReviewState>(fileURL: directory.appendingPathComponent("monthly.json")))
        engine = ReviewReplayTestEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)
    }

    override func tearDown() async throws {
        replay.pause()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    private func reflection(
        _ track: AudioTrack,
        time: TimeInterval,
        impact: Int,
        text: String,
        nextStep: String = ""
    ) throws -> WeeklyEpisodeReflection {
        var value = WeeklyEpisodeReflection(
            source: try PodcastGlossarySource(track: track, timestamp: time),
            updatedAt: clock
        )
        value.impact = impact
        value.reflection = text
        value.nextStep = nextStep
        return value
    }

    private func saveWeek(_ reflections: [WeeklyEpisodeReflection], date: Date? = nil) throws {
        var week = WeeklyActionReview(week: ReviewWeek(date ?? clock))
        week.reflections = reflections
        var state = player.weeklyActionReview.saved
        try state.put(week)
        try StudyFileStore<WeeklyReviewState>(fileURL: directory.appendingPathComponent("weekly.json")).save(state)
        player.weeklyActionReview.reload()
    }

    private func seedReviews() throws {
        try saveWeek([
            try reflection(first, time: 120, impact: 4, text: "Practice every morning", nextStep: "Try tomorrow"),
            try reflection(second, time: 300, impact: 5, text: "Write down questions")
        ])
    }

    private func makePlaylist() throws -> [ReviewReplayClip] {
        XCTAssertTrue(replay.createPlaylist(title: "Morning Review"), replay.errorText ?? "")
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "One", start: "0:10", end: "0:30"), replay.errorText ?? "")
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Two", start: "1:00", end: "1:30"), replay.errorText ?? "")
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Three", start: "2:00", end: "2:20"), replay.errorText ?? "")
        return try XCTUnwrap(replay.playlist).clips
    }

    private func finishCurrentClip() throws {
        let clip = try XCTUnwrap(replay.currentClip)
        engine.currentTime = clip.end
        replay.tick()
    }

    func testMonthlyBuildSelectsHighImpactMomentsAndUsesConfiguredBounds() throws {
        try seedReviews()
        try saveWeek(
            [try reflection(first, time: 600, impact: 2, text: "Less useful")],
            date: PodcastActionDay(year: 2027, month: 1, day: 1).date()
        )
        var options = ReviewReplayOptions()
        options.before = 20
        options.after = 40
        XCTAssertTrue(replay.build(from: .month(ReviewMonth(clock)), options: options), replay.errorText ?? "")
        let clips = try XCTUnwrap(replay.playlist).clips
        XCTAssertEqual(clips.map(\.title), ["Write down questions", "Practice every morning"])
        XCTAssertEqual(clips.map(\.start), [280, 100])
        XCTAssertEqual(clips.map(\.end), [340, 160])
        XCTAssertTrue(clips[1].notes.contains("Next step: Try tomorrow"))
        XCTAssertEqual(replay.saved.options, options)
        XCTAssertEqual(try store().load(), replay.saved)
    }

    func testWeeklyBuildIncludesOnlySelectedWeekAndOptionalActions() throws {
        try seedReviews()
        try saveWeek(
            [try reflection(first, time: 700, impact: 5, text: "Earlier week")],
            date: PodcastActionDay(year: 2026, month: 12, day: 23).date()
        )
        let action = PodcastActionItem(
            title: "Practice recall",
            source: try PodcastGlossarySource(track: first, timestamp: 500),
            createdAt: clock
        )
        var actions = player.podcastActions.saved
        actions.items.append(action)
        try StudyFileStore<PodcastActionState>(fileURL: directory.appendingPathComponent("actions.json")).save(actions)
        player.podcastActions.reload()

        let week = ReviewWeek(clock)
        XCTAssertEqual(try replay.preview(.week(week)).clips.count, 2)
        var options = ReviewReplayOptions()
        options.includeActions = true
        options.order = .episode
        XCTAssertTrue(replay.build(from: .week(week), options: options))
        XCTAssertEqual(replay.playlist?.clips.map(\.title), ["Practice every morning", "Practice recall", "Write down questions"])
        XCTAssertFalse(replay.playlist?.clips.contains(where: { $0.title == "Earlier week" }) ?? true)
    }

    func testFinalizedMonthlyReviewUsesPreservedSnapshot() throws {
        try seedReviews()
        let month = ReviewMonth(clock)
        let snapshot = player.monthlyActionReview.saved.liveSnapshot(
            for: month,
            actions: player.podcastActions.saved.items,
            weekly: player.weeklyActionReview.saved
        )
        var review = MonthlyActionReview(month: month)
        review.finalizedAt = clock
        review.snapshot = snapshot
        var state = MonthlyReviewState()
        try state.put(review)
        let monthlyStore = StudyFileStore<MonthlyReviewState>(fileURL: directory.appendingPathComponent("monthly.json"))
        try monthlyStore.save(state)
        player.monthlyActionReview.reload()
        try saveWeek([])

        XCTAssertTrue(replay.build(from: .month(month)), replay.errorText ?? "")
        XCTAssertEqual(replay.playlist?.clips.count, 2)
    }

    func testOverlappingMomentsMergeAndListeningLimitExcludesWholeClips() throws {
        try saveWeek([try reflection(first, time: 100, impact: 4, text: "First thought")])
        try saveWeek(
            [try reflection(first, time: 130, impact: 5, text: "Second thought"),
             try reflection(second, time: 400, impact: 4, text: "Another episode")],
            date: PodcastActionDay(year: 2027, month: 1, day: 1).date()
        )
        var options = ReviewReplayOptions()
        let merged = try replay.preview(.month(ReviewMonth(clock)), options: options)
        XCTAssertEqual(merged.clips.count, 2)
        XCTAssertEqual(merged.merged, 1)
        XCTAssertEqual(merged.clips[0].start, 90)
        XCTAssertEqual(merged.clips[0].end, 180)
        XCTAssertEqual(merged.clips[0].impact, 5)
        XCTAssertTrue(merged.clips[0].notes.contains("First thought"))
        XCTAssertTrue(merged.clips[0].notes.contains("Second thought"))

        options.mergeOverlapping = false
        XCTAssertEqual(try replay.preview(.month(ReviewMonth(clock)), options: options).clips.count, 3)

        options.mergeOverlapping = true
        options.maximumMinutes = 2
        let limited = try replay.preview(.month(ReviewMonth(clock)), options: options)
        XCTAssertEqual(limited.clips.count, 1)
        XCTAssertEqual(limited.excludedByLimit, 1)
    }

    func testGeneratedBoundsStayWithinEpisodeAndSkipUnavailableAudio() throws {
        let beginning = ReviewReplayMoment(
            title: "Beginning",
            source: try PodcastGlossarySource(track: first, timestamp: 3),
            notes: "",
            origin: "Test",
            impact: 5
        )
        let ending = ReviewReplayMoment(
            title: "Ending",
            source: try PodcastGlossarySource(track: second, timestamp: 900),
            notes: "",
            origin: "Test",
            impact: 4
        )
        let missing = AudioTrack(url: directory.appendingPathComponent("missing.mp3"), title: "Missing", duration: 100)
        let absent = ReviewReplayMoment(
            title: "Absent",
            source: try PodcastGlossarySource(track: missing, timestamp: 20),
            notes: "",
            origin: "Test",
            impact: 5
        )
        let result = try ReviewReplayBuilder.build(
            moments: [beginning, ending, absent],
            tracks: [first, second],
            options: ReviewReplayOptions()
        )
        XCTAssertEqual(result.clips.count, 2)
        XCTAssertEqual(result.clips[0].start, 0)
        XCTAssertEqual(result.clips[1].start, 840)
        XCTAssertEqual(result.clips[1].end, 900)
        XCTAssertEqual(result.unavailable, 1)
    }

    func testEmptyBuildDoesNotCreatePlaylist() {
        XCTAssertFalse(replay.build(from: .month(ReviewMonth(clock))))
        XCTAssertTrue(replay.saved.playlists.isEmpty)
        XCTAssertNotNil(replay.errorText)
    }

    func testAppendingSkipsDuplicatesAndIndividualEpisodeCanBeAdded() throws {
        try seedReviews()
        let month = ReviewMonth(clock)
        XCTAssertTrue(replay.build(from: .month(month)))
        let id = try XCTUnwrap(replay.playlist).id
        XCTAssertTrue(replay.build(from: .week(ReviewWeek(clock)), appending: true))
        XCTAssertEqual(replay.saved.playlists.count, 1)
        XCTAssertEqual(replay.playlist?.id, id)
        XCTAssertEqual(replay.playlist?.clips.count, 2)

        XCTAssertTrue(replay.createPlaylist(title: "Single Episode"))
        let snapshot = player.monthlyActionReview.saved.liveSnapshot(
            for: month,
            actions: [],
            weekly: player.weeklyActionReview.saved
        )
        let episode = try XCTUnwrap(snapshot.episodes.first(where: { $0.id == second.id }))
        XCTAssertTrue(replay.addEpisode(episode, month: month, player: player))
        XCTAssertEqual(replay.playlist?.clips.map(\.source.trackID), [second.id])
        XCTAssertFalse(replay.addEpisode(episode, month: month, player: player))
    }

    func testCaptureCurrentPlaybackCreatesPlaylistWithoutChangingMainPlayer() throws {
        XCTAssertTrue(player.seek(to: 200))
        XCTAssertTrue(replay.captureCurrentPlayback(), replay.errorText ?? "")
        let clip = try XCTUnwrap(replay.currentClip)
        XCTAssertEqual(clip.source.trackID, first.id)
        XCTAssertEqual(clip.start, 190)
        XCTAssertEqual(clip.end, 250)
        XCTAssertEqual(clip.origin, "Current Playback")
        XCTAssertEqual(player.currentTime, 200)
        XCTAssertFalse(replay.captureCurrentPlayback())
        XCTAssertEqual(replay.playlist?.clips.count, 1)
    }

    func testContinuousPlaybackAdvancesAcrossEpisodesAndFinishes() throws {
        let clips = try makePlaylist()
        XCTAssertTrue(player.seek(to: 400))
        XCTAssertTrue(replay.play())
        XCTAssertEqual(engine.loadedURLs, [first.url])
        XCTAssertEqual(engine.currentTime, 10)

        engine.currentTime = 20
        replay.tick()
        XCTAssertEqual(replay.currentClip?.position, 20)
        XCTAssertEqual(replay.currentClip?.status, .inProgress)

        try finishCurrentClip()
        XCTAssertEqual(replay.currentClip?.id, clips[1].id)
        XCTAssertEqual(engine.loadedURLs.last, second.url)
        XCTAssertEqual(engine.currentTime, 60)
        XCTAssertTrue(replay.isPlaying)

        try finishCurrentClip()
        XCTAssertEqual(replay.currentClip?.id, clips[2].id)
        try finishCurrentClip()
        XCTAssertFalse(replay.isPlaying)
        XCTAssertFalse(engine.isPlaying)
        XCTAssertEqual(replay.playlist?.completedCount, 3)
        XCTAssertEqual(replay.playlist?.progress, 1)
        XCTAssertEqual(player.currentTime, 400)

        XCTAssertTrue(replay.play())
        XCTAssertEqual(replay.currentClip?.id, clips[0].id)
        XCTAssertEqual(replay.playlist?.completedCount, 0)
    }

    func testPauseResumeSkipAndPrevious() throws {
        let clips = try makePlaylist()
        XCTAssertTrue(replay.play())
        engine.currentTime = 18
        replay.pause()
        XCTAssertFalse(engine.isPlaying)
        XCTAssertTrue(replay.play())
        XCTAssertEqual(engine.currentTime, 18)

        XCTAssertTrue(replay.next())
        XCTAssertEqual(replay.playlist?.clips[0].status, .skipped)
        XCTAssertEqual(replay.currentClip?.id, clips[1].id)
        engine.currentTime = 70
        XCTAssertTrue(replay.previous())
        XCTAssertEqual(replay.currentClip?.id, clips[1].id)
        XCTAssertEqual(engine.currentTime, 60)
        XCTAssertTrue(replay.previous())
        XCTAssertEqual(replay.currentClip?.id, clips[0].id)

        XCTAssertTrue(replay.seek(to: 1_000))
        XCTAssertEqual(replay.currentClip?.id, clips[1].id)
        XCTAssertFalse(replay.seek(to: .nan))
    }

    func testSpeedOverridesApplyPerPlaylistAndClipWithoutChangingMainSpeed() throws {
        let clips = try makePlaylist()
        let mainRate = player.rate.value
        XCTAssertTrue(replay.play())
        XCTAssertEqual(engine.rate, mainRate)
        XCTAssertTrue(replay.setSpeed(1.5))
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(engine.rate, 1.5)

        XCTAssertTrue(replay.beginEditing(clips[1].id))
        var draft = try XCTUnwrap(replay.draft)
        draft.speed = 0.75
        replay.draft = draft
        XCTAssertTrue(replay.saveDraft(start: "1:00", end: "1:30"))
        XCTAssertTrue(replay.play(clipID: clips[1].id))
        XCTAssertEqual(engine.rate, 0.75)
        XCTAssertEqual(player.rate.value, mainRate)
        XCTAssertFalse(replay.setSpeed(3))
        XCTAssertEqual(replay.playlist?.speed, 1.5)
        XCTAssertTrue(replay.setSpeed(nil))
        XCTAssertEqual(engine.rate, 0.75)
    }

    func testRepeatsClipAndPlaylist() throws {
        XCTAssertTrue(replay.createPlaylist(title: "Repeat"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Repeat me", start: "10", end: "20"))
        XCTAssertTrue(replay.setPlaybackOptions(repetitions: 2, repeatsPlaylist: true, skipUnavailable: true))
        XCTAssertTrue(replay.play())
        try finishCurrentClip()
        XCTAssertEqual(replay.repetition, 2)
        XCTAssertEqual(engine.currentTime, 10)
        XCTAssertEqual(replay.currentClip?.playCount, 0)
        try finishCurrentClip()
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.repetition, 1)
        XCTAssertEqual(replay.currentClip?.playCount, 1)
        XCTAssertEqual(replay.currentClip?.status, .inProgress)
    }

    func testUnavailableAudioIsSkippedOrStopsAccordingToSettings() throws {
        let clips = try makePlaylist()
        engine.unavailable.insert(second.url)
        XCTAssertTrue(replay.play())
        try finishCurrentClip()
        XCTAssertEqual(replay.currentClip?.id, clips[2].id)
        XCTAssertEqual(replay.playlist?.clips[1].status, .skipped)
        XCTAssertEqual(replay.playbackWarnings.count, 1)

        XCTAssertTrue(replay.setPlaybackOptions(repetitions: 1, repeatsPlaylist: false, skipUnavailable: false))
        XCTAssertFalse(replay.play(clipID: clips[1].id))
        XCTAssertFalse(replay.isPlaying)
        XCTAssertNotNil(replay.errorText)
        XCTAssertEqual(replay.currentClip?.id, clips[1].id)
    }

    func testAudioEndingBeforeSavedClipEndAdvances() throws {
        let clips = try makePlaylist()
        engine.durations[first.url] = 25
        XCTAssertTrue(replay.play())
        engine.currentTime = 0
        engine.isPlaying = false
        replay.tick()
        XCTAssertEqual(replay.currentClip?.id, clips[1].id)
        XCTAssertEqual(replay.playlist?.clips[0].status, .completed)
    }

    func testReviewAndMainPlayerDoNotPlaySimultaneously() throws {
        _ = try makePlaylist()
        XCTAssertTrue(player.playFromLibrary(trackID: first.id))
        XCTAssertTrue(replay.play())
        XCTAssertFalse(player.isPlaying)
        XCTAssertTrue(player.togglePlayPause())
        replay.tick()
        XCTAssertFalse(replay.isPlaying)
        XCTAssertTrue(player.isPlaying)
    }

    func testReorderingKeepsCurrentClipAndSupportsUndo() throws {
        let clips = try makePlaylist()
        XCTAssertTrue(replay.play())
        XCTAssertTrue(replay.moveClip(clips[0].id, by: 1))
        XCTAssertEqual(replay.playlist?.clips.map(\.title), ["Two", "One", "Three"])
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.currentClip?.id, clips[0].id)
        XCTAssertTrue(replay.dropClip(clips[2].id, before: clips[1].id))
        XCTAssertEqual(replay.playlist?.clips.map(\.title), ["Three", "Two", "One"])
        XCTAssertTrue(replay.moveClips(from: IndexSet(integer: 0), to: 3))
        XCTAssertEqual(replay.playlist?.clips.map(\.title), ["Two", "One", "Three"])
        XCTAssertFalse(replay.moveClip(clips[1].id, by: -1))
        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.playlist?.clips.map(\.title), ["Three", "Two", "One"])
        XCTAssertFalse(replay.isPlaying)
    }

    func testEditingValidatesBoundsAndResetsOnlyChangedClip() throws {
        let clips = try makePlaylist()
        XCTAssertTrue(replay.play())
        engine.currentTime = 15
        replay.pause()
        XCTAssertTrue(replay.beginEditing(clips[0].id))
        XCTAssertFalse(replay.saveDraft(start: "0:40", end: "0:30"))
        XCTAssertNotNil(replay.draft)
        XCTAssertFalse(replay.saveDraft(start: "0:10", end: "30:00"))
        XCTAssertFalse(replay.play())
        XCTAssertTrue(replay.saveDraft(start: "0:12.5", end: "0:45"))
        XCTAssertNil(replay.draft)
        XCTAssertEqual(replay.currentClip?.start, 12.5)
        XCTAssertEqual(replay.currentClip?.end, 45)
        XCTAssertEqual(replay.currentClip?.status, .pending)
        XCTAssertEqual(replay.playlist?.clips[1], clips[1])

        XCTAssertTrue(replay.beginEditing(clips[1].id))
        replay.cancelDraft()
        XCTAssertNil(replay.draft)
        XCTAssertFalse(replay.addClip(trackID: first.id, title: "Duplicate", start: "2:00", end: "2:20"))
    }

    func testPlaylistManagementAndRemovalPreserveSelection() throws {
        let clips = try makePlaylist()
        let original = try XCTUnwrap(replay.playlist).id
        XCTAssertTrue(replay.play(clipID: clips[2].id))
        XCTAssertTrue(replay.removeClip(clips[2].id))
        XCTAssertEqual(replay.currentClip?.id, clips[1].id)
        XCTAssertFalse(replay.isPlaying)
        XCTAssertTrue(replay.rename("  Evening Review  "))
        XCTAssertEqual(replay.playlist?.title, "Evening Review")
        XCTAssertFalse(replay.rename("   "))
        XCTAssertTrue(replay.duplicatePlaylist())
        XCTAssertNotEqual(replay.playlist?.id, original)
        XCTAssertEqual(replay.playlist?.clips.count, 2)
        XCTAssertTrue(Set(replay.playlist?.clips.map(\.id) ?? []).isDisjoint(with: Set(clips.map(\.id))))
        XCTAssertTrue(replay.deletePlaylist())
        XCTAssertTrue(replay.select(original))
        XCTAssertTrue(replay.deletePlaylist())
        XCTAssertTrue(replay.saved.playlists.isEmpty)
        XCTAssertNil(replay.saved.selectedID)
        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.playlist?.id, original)
    }

    func testProgressPersistsAndResumesAfterReload() throws {
        let clips = try makePlaylist()
        XCTAssertTrue(replay.play(clipID: clips[1].id))
        engine.currentTime = 72
        replay.tick()
        replay.pause()

        let restored = ReviewReplayModel()
        let restoredEngine = ReviewReplayTestEngine()
        restored.configureEngine(restoredEngine, automaticTimer: false)
        restored.attach(store())
        restored.open(player: player)
        XCTAssertEqual(restored.currentClip?.id, clips[1].id)
        XCTAssertEqual(restored.currentClip?.position, 72)
        XCTAssertFalse(restored.isPlaying)
        XCTAssertTrue(restored.play())
        XCTAssertEqual(restoredEngine.currentTime, 72)
        restored.pause()
        XCTAssertTrue(restored.resetProgress())
        XCTAssertEqual(restored.currentClip?.id, clips[0].id)
        XCTAssertEqual(restored.playlist?.progress, 0)
    }

    func testCorruptStorageBlocksChangesAndRecoversPreviousBackup() throws {
        _ = try makePlaylist()
        XCTAssertTrue(replay.rename("Latest Name"))
        let corrupt = Data("unreadable".utf8)
        try corrupt.write(to: store().fileURL)
        replay.reload()
        XCTAssertTrue(replay.loadFailed)
        XCTAssertFalse(replay.createPlaylist(title: "Should not save"))
        XCTAssertFalse(replay.play())
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)

        XCTAssertTrue(replay.recover(), replay.errorText ?? "")
        XCTAssertFalse(replay.loadFailed)
        XCTAssertEqual(replay.playlist?.title, "Morning Review")
        XCTAssertEqual(replay.playlist?.clips.count, 3)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let archives = files.filter { $0.lastPathComponent.contains(".corrupt-") }
        XCTAssertEqual(archives.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(archives.first)), corrupt)
    }

    func testFailedSaveDoesNotChangePlaylist() throws {
        _ = try makePlaylist()
        let before = replay.saved
        let backup = directory.appendingPathComponent("replay.json.previous")
        if FileManager.default.fileExists(atPath: backup.path) {
            try FileManager.default.removeItem(at: backup)
        }
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        XCTAssertFalse(replay.rename("Cannot Save"))
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(try store().load(), before)
    }

    func testMarkdownExportIncludesOrderProgressAndEscapedNotes() throws {
        let clips = try makePlaylist()
        XCTAssertTrue(replay.beginEditing(clips[0].id))
        var draft = try XCTUnwrap(replay.draft)
        draft.notes = "Remember *this*"
        replay.draft = draft
        XCTAssertTrue(replay.saveDraft(start: "0:10", end: "0:30"))
        XCTAssertTrue(replay.setSpeed(1.25))
        XCTAssertTrue(replay.play())
        try finishCurrentClip()
        replay.pause()

        let url = directory.appendingPathComponent("review.md")
        XCTAssertTrue(replay.export(to: url), replay.errorText ?? "")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("# Morning Review"))
        XCTAssertTrue(text.contains("Completed: 1 of 3"))
        XCTAssertTrue(text.contains("Playback speed: 1.25x"))
        XCTAssertTrue(text.contains("## 1. One"))
        XCTAssertTrue(text.contains("## 3. Three"))
        XCTAssertTrue(text.contains("Time: 1:00 to 1:30"))
        XCTAssertTrue(text.contains("> Remember \\*this\\*"))
        XCTAssertFalse(replay.export(to: directory.appendingPathComponent("review.txt")))

        let audio = AudioTrack(url: directory.appendingPathComponent("audio.md"), title: "Audio", duration: 100)
        let other = PlayerViewModel(
            library: [audio],
            controller: PlaybackController(playlist: Playlist(tracks: [audio], currentTrackID: audio.id), engine: StubAudioEngine())
        )
        other.reviewReplay.attach(store())
        other.reviewReplay.open(player: other)
        try Data("audio".utf8).write(to: audio.url)
        XCTAssertFalse(other.reviewReplay.export(to: audio.url))
        XCTAssertEqual(try Data(contentsOf: audio.url), Data("audio".utf8))
    }

    func testInvalidSavedStateIsRejected() throws {
        _ = try makePlaylist()
        var state = replay.saved
        state.playlists[0].currentClipID = UUID()
        XCTAssertThrowsError(try state.validate())
        state = replay.saved
        state.playlists[0].clips[0].end = 0
        XCTAssertThrowsError(try state.validate())
        XCTAssertEqual(ReviewReplayTime.format(62.25), "1:02.25")
        XCTAssertEqual(ReviewReplayTime.format(3_600), "1:00:00")
    }

    func testLauncherFindsReviewReplayPlaylist() {
        let matches = ToolLauncher.search(query: "Review Replay Playlist")
        XCTAssertTrue(matches.contains { $0.tool == .reviewReplay })
        XCTAssertEqual(ToolLauncher.entries.filter { $0.tool == .reviewReplay }.count, 1)
    }
}
