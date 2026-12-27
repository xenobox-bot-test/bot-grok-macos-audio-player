import AVFoundation
import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ChapterProfileTestEngine: AudioEngine, ChapterAudioProcessingEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 300
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1
    var processing: ChapterAudioProcessing?
    var failProcessing = false

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        currentTime = 0
        processing = nil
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

    func setChapterAudioProcessing(_ processing: ChapterAudioProcessing?, level: ChapterAudioLevel?) throws {
        if processing != nil && failProcessing {
            throw ChapterPlaylistError.invalid("Processing failed")
        }
        self.processing = processing
    }
}

@MainActor
final class ChapterAudioProfileTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: ChapterProfileTestEngine!
    private var episode: AudioTrack!
    private var other: AudioTrack!
    private var unrelated: AudioTrack!
    private var first: Chapter!
    private var second: Chapter!
    private var model: ChapterAudioProfileModel!

    private var url: URL { directory.appendingPathComponent("profiles.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("chapter-audio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("one.wav"), title: "One", album: "Daily", duration: 300, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("two.wav"), title: "Two", album: "Daily", duration: 300, kind: .podcast)
        unrelated = AudioTrack(url: directory.appendingPathComponent("three.wav"), title: "Three", album: "Other", duration: 300, kind: .podcast)
        first = Chapter(trackID: episode.id, title: "Introduction", startTime: 0)
        second = Chapter(trackID: episode.id, title: "Interview", startTime: 100)
        engine = ChapterProfileTestEngine()
        player = PlayerViewModel(
            library: [episode, other, unrelated],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: [
                first, second,
                Chapter(trackID: other.id, title: "Other Interview", startTime: 0),
                Chapter(trackID: unrelated.id, title: "Unrelated", startTime: 0)
            ]
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = makeModel()
    }

    override func tearDown() async throws {
        model.stopMonitoring()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        engine = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeModel() -> ChapterAudioProfileModel {
        let result = ChapterAudioProfileModel(analyzer: { _, _, _ in
            ChapterAudioLevel(rms: 0.05, peak: 0.3)
        })
        result.attach(StudyFileStore<ChapterAudioProfileState>(fileURL: url))
        result.connect(player: player)
        return result
    }

    private func profile(_ name: String, rate: Float, processing: Bool = false) throws -> UUID {
        var settings = ChapterAudioSettings()
        settings.rate = rate
        settings.skipSilence = true
        settings.silenceThreshold = -35
        settings.minimumSilence = 0.8
        settings.voiceBoost = processing
        settings.normalize = processing
        return try XCTUnwrap(model.saveProfile(ChapterAudioProfile(name: name, settings: settings)))
    }

    private func waitForAnalysis() async throws {
        for _ in 0..<200 {
            if !model.isAnalyzing { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("Audio analysis did not finish")
    }

    func testSpecificityAndPriorityResolveConflicts() throws {
        let all = try profile("All", rate: 1)
        let show = try profile("Show", rate: 1.1)
        let ep = try profile("Episode", rate: 1.2)
        let keyword = try profile("Keyword", rate: 1.3)
        let higher = try profile("Higher Keyword", rate: 1.4)
        let chapter = try profile("Chapter", rate: 1.5)
        let key = try XCTUnwrap(ShowIdentity.key(for: episode))

        XCTAssertNotNil(model.saveAssignment(ChapterAudioAssignment(profileID: all, scope: .all, priority: 10)))
        XCTAssertNotNil(model.saveAssignment(ChapterAudioAssignment(profileID: show, scope: .show, showKey: key)))
        XCTAssertNotNil(model.saveAssignment(ChapterAudioAssignment(profileID: ep, scope: .episode, trackID: episode.id)))
        XCTAssertNotNil(model.saveAssignment(ChapterAudioAssignment(profileID: keyword, scope: .chapterTitle, showKey: key, text: "interview")))
        let highID = try XCTUnwrap(model.saveAssignment(ChapterAudioAssignment(profileID: higher, scope: .chapterTitle, text: "view", priority: 2)))
        let chapterID = try XCTUnwrap(model.saveAssignment(ChapterAudioAssignment(profileID: chapter, scope: .chapter, trackID: episode.id, chapterID: second.id)))

        XCTAssertEqual(model.state.resolve(track: episode, chapter: second)?.profile.id, chapter)
        XCTAssertEqual(model.state.resolve(track: episode, chapter: second)?.alternatives.count, 5)
        XCTAssertEqual(model.state.resolve(track: episode, chapter: first)?.profile.id, ep)
        XCTAssertEqual(model.state.resolve(track: other, chapter: nil)?.profile.id, show)
        XCTAssertEqual(model.state.resolve(track: unrelated, chapter: nil)?.profile.id, all)

        XCTAssertTrue(model.setAssignmentEnabled(chapterID, enabled: false))
        XCTAssertEqual(model.state.resolve(track: episode, chapter: second)?.profile.id, higher)
        XCTAssertTrue(model.removeAssignment(highID))
        XCTAssertEqual(model.state.resolve(track: episode, chapter: second)?.profile.id, keyword)
    }

    func testAutomaticApplicationAcrossChaptersAndEpisodes() async throws {
        let voice = try profile("Voice", rate: 1.4, processing: true)
        let quick = try profile("Quick", rate: 1.8)
        XCTAssertNotNil(model.saveAssignment(ChapterAudioAssignment(profileID: voice, scope: .show, showKey: ShowIdentity.key(for: episode))))
        XCTAssertNotNil(model.saveAssignment(ChapterAudioAssignment(profileID: quick, scope: .chapter, trackID: episode.id, chapterID: second.id)))

        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        model.synchronize()
        try await waitForAnalysis()
        XCTAssertEqual(player.controller.rate.value, 1.4, accuracy: 0.001)
        XCTAssertTrue(player.controller.isSilenceSkippingEnabled)
        XCTAssertEqual(player.controller.silenceSettings.thresholdDBFS, -35)
        XCTAssertEqual(player.controller.silenceSettings.minimumSilenceDuration, 0.8)
        XCTAssertEqual(engine.processing?.voiceBoost, true)
        XCTAssertNotNil(model.appliedGain)

        XCTAssertTrue(player.seek(to: 120))
        model.synchronize()
        XCTAssertEqual(model.active?.profile.id, quick)
        XCTAssertEqual(player.controller.rate.value, 1.8, accuracy: 0.001)
        XCTAssertNil(engine.processing)

        XCTAssertTrue(player.playFromLibrary(trackID: unrelated.id))
        model.synchronize()
        XCTAssertNil(model.active)
        XCTAssertEqual(player.controller.rate.value, 1, accuracy: 0.001)
        XCTAssertFalse(player.controller.isSilenceSkippingEnabled)
        XCTAssertNil(engine.processing)
    }

    func testTemporaryOverrideSuspensionAndManualChanges() throws {
        let saved = try profile("Saved", rate: 1.2)
        let temporary = try profile("Temporary", rate: 1.6)
        XCTAssertNotNil(model.saveAssignment(ChapterAudioAssignment(profileID: saved, scope: .episode, trackID: episode.id)))
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        model.synchronize()

        model.useTemporarily(temporary)
        XCTAssertEqual(model.active?.profile.id, temporary)
        XCTAssertEqual(player.controller.rate.value, 1.6, accuracy: 0.001)

        XCTAssertTrue(player.seek(to: 110))
        model.synchronize()
        XCTAssertNil(model.temporaryProfileID)
        XCTAssertEqual(model.active?.profile.id, saved)

        model.suspendCurrentChapter()
        XCTAssertNil(model.active)
        XCTAssertEqual(player.controller.rate.value, 1, accuracy: 0.001)
        model.synchronize()
        XCTAssertTrue(model.isSuspended)

        model.resumeAutomatic()
        XCTAssertEqual(model.active?.profile.id, saved)
        player.controller.setRate(1.9)
        model.synchronize()
        XCTAssertEqual(player.controller.rate.value, 1.9, accuracy: 0.001)
        XCTAssertTrue(model.setAutomatic(false))
        XCTAssertNil(model.active)
        XCTAssertEqual(player.controller.rate.value, 1.9, accuracy: 0.001)
        XCTAssertFalse(player.controller.isSilenceSkippingEnabled)
    }

    func testChapterPlaylistSpeedPreference() throws {
        let id = try profile("Profile", rate: 1.3)
        XCTAssertNotNil(model.saveAssignment(ChapterAudioAssignment(profileID: id, scope: .all)))
        let candidates = player.chapterPlaylists.candidates(for: episode.id, player: player)
        let playlistID = try XCTUnwrap(player.chapterPlaylists.create(name: "Speed", candidates: candidates))
        var next = player.chapterPlaylists.saved
        let index = try XCTUnwrap(next.playlists.firstIndex(where: { $0.id == playlistID }))
        next.playlists[index].entries[0].playbackRate = 0.8
        XCTAssertTrue(player.chapterPlaylists.commit(next))
        XCTAssertTrue(player.chapterPlaylists.start(player: player, playlistID: playlistID))

        model.synchronize()
        XCTAssertEqual(player.controller.rate.value, 0.8, accuracy: 0.001)
        XCTAssertTrue(model.setRespectPlaylistSpeed(false))
        XCTAssertEqual(player.controller.rate.value, 1.3, accuracy: 0.001)
    }

    func testPersistenceDeletionUndoAndTransfer() throws {
        let id = try profile("Original", rate: 1.2)
        let assignment = try XCTUnwrap(model.saveAssignment(ChapterAudioAssignment(profileID: id, scope: .all)))
        let restored = makeModel()
        XCTAssertEqual(restored.state, model.state)

        let exported = directory.appendingPathComponent("export.json")
        XCTAssertTrue(model.exportProfiles(to: exported))
        XCTAssertTrue(model.importProfiles(from: exported))
        XCTAssertEqual(model.state.profiles.map { $0.name }, ["Original", "Original Imported"])

        XCTAssertTrue(model.deleteProfile(id))
        XCTAssertFalse(model.state.assignments.contains(where: { $0.id == assignment }))
        XCTAssertTrue(model.undoDeletion())
        XCTAssertTrue(model.state.profiles.contains(where: { $0.id == id }))
        XCTAssertTrue(model.state.assignments.contains(where: { $0.id == assignment }))

        let before = model.state
        try Data("invalid".utf8).write(to: exported)
        XCTAssertFalse(model.importProfiles(from: exported))
        XCTAssertEqual(model.state, before)
        XCTAssertFalse(model.exportProfiles(to: url))
    }

    func testInvalidProfilesAndAssignmentsAreRejected() throws {
        var invalid = ChapterAudioProfile(name: "Invalid")
        invalid.settings.rate = 3
        XCTAssertNil(model.saveProfile(invalid))
        invalid.settings.rate = 1
        invalid.settings.bass = .infinity
        XCTAssertNil(model.saveProfile(invalid))

        let id = try profile("Valid", rate: 1)
        XCTAssertNil(model.saveProfile(ChapterAudioProfile(name: "valid")))
        XCTAssertNil(model.saveAssignment(ChapterAudioAssignment(profileID: id, scope: .chapter, trackID: episode.id)))
        XCTAssertNil(model.saveAssignment(ChapterAudioAssignment(profileID: id, scope: .chapterTitle, text: " ")))
        XCTAssertTrue(model.state.assignments.isEmpty)
    }

    func testAnalysisAndProcessingFailuresKeepSpeedAndAllowRetry() async throws {
        let failing = ChapterAudioProfileModel(analyzer: { _, _, _ in
            throw AudioEngineError.cannotDecode
        })
        failing.attach(StudyFileStore<ChapterAudioProfileState>(fileURL: url))
        failing.connect(player: player)
        let id = try profile("Voice", rate: 1.5, processing: true)
        XCTAssertNotNil(model.saveAssignment(ChapterAudioAssignment(profileID: id, scope: .all)))
        failing.reload()

        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        failing.synchronize()
        for _ in 0..<200 where failing.isAnalyzing {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertFalse(failing.isAnalyzing)
        XCTAssertNotNil(failing.errorText)
        XCTAssertEqual(player.controller.rate.value, 1.5, accuracy: 0.001)
        XCTAssertNil(engine.processing)
        failing.restorePlayback()

        engine.failProcessing = true
        model.synchronize()
        try await waitForAnalysis()
        XCTAssertNotNil(model.errorText)
        XCTAssertNil(engine.processing)

        engine.failProcessing = false
        model.synchronize(force: true)
        try await waitForAnalysis()
        XCTAssertNil(model.errorText)
        XCTAssertNotNil(engine.processing)
    }

    func testSaveFailureAndCorruptFileRecovery() throws {
        let id = try profile("Saved", rate: 1.2)
        let before = model.state
        let backup = directory.appendingPathComponent("backup.json")
        try FileManager.default.moveItem(at: url, to: backup)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertFalse(model.deleteProfile(id))
        XCTAssertEqual(model.state, before)

        try FileManager.default.removeItem(at: url)
        try Data("broken".utf8).write(to: url)
        let store = StudyFileStore<ChapterAudioProfileState>(fileURL: url)
        model.attach(store)
        XCTAssertTrue(model.loadFailed)
        XCTAssertNil(model.saveProfile(ChapterAudioProfile(name: "Blocked")))
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(try String(contentsOf: store.backupURL, encoding: .utf8), "broken")
    }

    func testLoudnessAnalysisAndPeakProtection() throws {
        let fileURL = directory.appendingPathComponent("tone.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8_000))
        buffer.frameLength = 8_000
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for index in 0..<8_000 {
            samples[index] = index < 4_000 ? 0.05 : 0.2
        }
        do {
            let file = try AVAudioFile(forWriting: fileURL, settings: format.settings)
            try file.write(from: buffer)
        }
        let quiet = try ChapterAudioAnalyzer.measure(url: fileURL, start: 0, end: 0.5)
        let loud = try ChapterAudioAnalyzer.measure(url: fileURL, start: 0.5, end: 1)
        XCTAssertEqual(quiet.rms, 0.05, accuracy: 0.002)
        XCTAssertEqual(loud.rms, 0.2, accuracy: 0.002)

        let processing = ChapterAudioProcessing(normalize: true, targetLoudness: -18)
        XCTAssertGreaterThan(processing.outputGain(rms: quiet.rms, peak: quiet.peak), 0)
        XCTAssertLessThan(processing.outputGain(rms: loud.rms, peak: loud.peak), 0)
        let boosted = ChapterAudioProcessing(gain: 12)
        XCTAssertLessThanOrEqual(boosted.outputGain(rms: 0.5, peak: 0.9), 0)
        XCTAssertThrowsError(try ChapterAudioAnalyzer.measure(url: directory.appendingPathComponent("missing.wav"), start: 0, end: nil))
    }

    func testAnalysisClampsExtremelyLargeEndTimesAndRejectsStartBeyondFile() throws {
        let fileURL = directory.appendingPathComponent("boundary.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800))
        buffer.frameLength = 800
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for index in 0..<800 {
            samples[index] = 0.1
        }
        do {
            let file = try AVAudioFile(forWriting: fileURL, settings: format.settings)
            try file.write(from: buffer)
        }
        let whole = try ChapterAudioAnalyzer.measure(url: fileURL, start: 0, end: nil)
        let huge = try ChapterAudioAnalyzer.measure(url: fileURL, start: 0, end: .greatestFiniteMagnitude)
        XCTAssertEqual(huge, whole)
        XCTAssertThrowsError(try ChapterAudioAnalyzer.measure(
            url: fileURL, start: .greatestFiniteMagnitude, end: nil
        ))

        let profile = ChapterAudioProfile(name: "Temporary")
        let resolution = ChapterAudioResolution(profile: profile, assignment: nil, alternatives: [])
        XCTAssertEqual(resolution.profile, profile)
        XCTAssertEqual(resolution.sourceTitle, "Temporary Override")
    }
}
