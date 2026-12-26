import XCTest
@testable import AudioPlayerCore

final class ContinuousPlayTests: XCTestCase {
    private let finished = UUID()
    private let next = UUID()
    private let later = UUID()
    private let hidden = UUID()
    private let song = UUID()

    private func decide(
        settings: ContinuousPlaySettings = ContinuousPlaySettings(isEnabled: true),
        armed: Bool = false,
        finishedKind: MediaKind = .podcast,
        repeatMode: RepeatMode = .off,
        shuffle: Bool = false,
        sleep: Bool = false,
        playing: Bool = false,
        current: UUID? = nil,
        upcoming: [ContinuousPlayCandidate]? = nil,
        queue: [ContinuousPlayCandidate]? = nil,
        library: [ContinuousPlayCandidate] = [],
        hiddenIDs: Set<UUID> = []
    ) -> ContinuousPlayDecision {
        ContinuousPlayPlanner.decision(
            settings: settings,
            stopAfterCurrentArmed: armed,
            finishedTrack: ContinuousPlayCandidate(id: finished, kind: finishedKind, status: .played),
            repeatMode: repeatMode,
            isShuffleEnabled: shuffle,
            stoppedBySleep: sleep,
            isPlaying: playing,
            currentTrackID: current ?? finished,
            upcoming: upcoming ?? [ContinuousPlayCandidate(id: next, kind: .podcast), ContinuousPlayCandidate(id: later, kind: .podcast)],
            queue: queue ?? [ContinuousPlayCandidate(id: finished, kind: .podcast), ContinuousPlayCandidate(id: next, kind: .podcast)],
            library: library,
            hiddenTrackIDs: hiddenIDs
        )
    }

    func testStandardSettingsAreOffAndSummariesDescribeChoices() {
        XCTAssertFalse(ContinuousPlaySettings.standard.isEnabled)
        XCTAssertEqual(ContinuousPlaySettings.standard.endBehavior, .stop)
        XCTAssertEqual(ContinuousPlaySettings.standard.summary, "Off")
        let custom = ContinuousPlaySettings(isEnabled: true, endBehavior: .restartQueue, scope: .podcastsOnly, skipsHiddenTracks: false, skipsUnplayableTracks: false)
        XCTAssertTrue(custom.isCustomized)
        XCTAssertEqual(custom.summary, "On, Podcasts Only, At end: Restart Queue")
        XCTAssertEqual(ContinuousPlaySettings(isEnabled: true).summary, "On, All Tracks, At end: Stop, Skips hidden, Skips unplayable")
        XCTAssertEqual(ContinuousPlayEndBehavior.allCases.map(\.title), ["Stop", "Restart Queue", "Play Next Unplayed"])
        XCTAssertEqual(ContinuousPlayScope.allCases.map(\.title), ["All Tracks", "Podcasts Only"])
    }

    func testDecodingFallsBackForMissingAndUnknownValues() throws {
        let partial = try JSONDecoder().decode(ContinuousPlaySettings.self, from: Data(#"{"isEnabled": true, "endBehavior": "shuffleForever", "scope": 3}"#.utf8))
        XCTAssertTrue(partial.isEnabled)
        XCTAssertEqual(partial.endBehavior, .stop)
        XCTAssertEqual(partial.scope, .allTracks)
        XCTAssertTrue(partial.skipsHiddenTracks)
        let empty = try JSONDecoder().decode(ContinuousPlaySettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .standard)
        let full = ContinuousPlaySettings(isEnabled: true, endBehavior: .playNextUnplayed, scope: .podcastsOnly, skipsHiddenTracks: false)
        XCTAssertEqual(try JSONDecoder().decode(ContinuousPlaySettings.self, from: JSONEncoder().encode(full)), full)
    }

    func testDisabledSleepRepeatAndScopeDecisions() {
        XCTAssertEqual(decide(settings: .standard), .disabled)
        XCTAssertEqual(decide(sleep: true), .stoppedBySleep)
        XCTAssertEqual(decide(repeatMode: .all), .alreadyContinued)
        XCTAssertEqual(decide(shuffle: true), .alreadyContinued)
        XCTAssertEqual(decide(playing: true), .alreadyContinued)
        XCTAssertEqual(decide(current: next), .alreadyContinued)
        XCTAssertEqual(decide(settings: ContinuousPlaySettings(isEnabled: true, scope: .podcastsOnly), finishedKind: .music), .outOfScope)
        XCTAssertEqual(decide(armed: true, settings: .standard), .stopAfterCurrent(wasPlaying: false))
        XCTAssertEqual(decide(armed: true, repeatMode: .all, playing: true, current: next), .stopAfterCurrent(wasPlaying: true))
        XCTAssertEqual(decide(armed: true, sleep: true), .stoppedBySleep)
    }

    func testNextQueueTrackHonorsHiddenAndScopeFilters() {
        XCTAssertEqual(decide(), .playQueueTrack(next))
        let upcoming = [
            ContinuousPlayCandidate(id: hidden, kind: .podcast),
            ContinuousPlayCandidate(id: song, kind: .music),
            ContinuousPlayCandidate(id: later, kind: .podcast)
        ]
        XCTAssertEqual(decide(upcoming: upcoming, hiddenIDs: [hidden]), .playQueueTrack(song))
        XCTAssertEqual(decide(upcoming: upcoming, hiddenIDs: [hidden], settings: ContinuousPlaySettings(isEnabled: true, skipsHiddenTracks: false)), .playQueueTrack(hidden))
        XCTAssertEqual(decide(settings: ContinuousPlaySettings(isEnabled: true, scope: .podcastsOnly), upcoming: upcoming, hiddenIDs: [hidden]), .playQueueTrack(later))
        XCTAssertEqual(decide(settings: ContinuousPlaySettings(isEnabled: true, scope: .podcastsOnly), upcoming: [ContinuousPlayCandidate(id: song, kind: .music)]), .stopAtEnd)
    }

    func testEndOfQueueBehaviors() {
        let queue = [
            ContinuousPlayCandidate(id: next, kind: .podcast),
            ContinuousPlayCandidate(id: finished, kind: .podcast),
            ContinuousPlayCandidate(id: hidden, kind: .podcast),
            ContinuousPlayCandidate(id: song, kind: .music)
        ]
        XCTAssertEqual(decide(upcoming: [], queue: queue), .stopAtEnd)
        XCTAssertEqual(decide(settings: ContinuousPlaySettings(isEnabled: true, endBehavior: .restartQueue), upcoming: [], queue: queue, hiddenIDs: [hidden]), .restartQueue(next))
        XCTAssertEqual(
            ContinuousPlayPlanner.restartCandidates(queue: queue, finishedTrackID: finished, settings: ContinuousPlaySettings(isEnabled: true, skipsHiddenTracks: false), hiddenTrackIDs: [hidden]),
            [hidden, song, next, finished]
        )
        XCTAssertEqual(
            ContinuousPlayPlanner.restartCandidates(queue: [ContinuousPlayCandidate(id: finished, kind: .podcast)], finishedTrackID: finished, settings: .standard, hiddenTrackIDs: []),
            [finished]
        )
        let library = [
            ContinuousPlayCandidate(id: finished, kind: .podcast, status: .played),
            ContinuousPlayCandidate(id: song, kind: .music, status: .unplayed),
            ContinuousPlayCandidate(id: later, kind: .podcast, status: .played),
            ContinuousPlayCandidate(id: hidden, kind: .podcast, status: .unplayed),
            ContinuousPlayCandidate(id: next, kind: .podcast, status: .inProgress)
        ]
        let settings = ContinuousPlaySettings(isEnabled: true, endBehavior: .playNextUnplayed)
        XCTAssertEqual(decide(settings: settings, upcoming: [], library: library, hiddenIDs: [hidden]), .playLibraryTrack(next))
        XCTAssertEqual(
            ContinuousPlayPlanner.libraryCandidates(library: library, finishedTrackID: finished, settings: settings, hiddenTrackIDs: []),
            [next, song, hidden]
        )
        XCTAssertEqual(decide(settings: settings, upcoming: [], library: [ContinuousPlayCandidate(id: later, kind: .podcast, status: .played)]), .noCandidate)
        XCTAssertEqual(
            decide(settings: ContinuousPlaySettings(isEnabled: true, endBehavior: .restartQueue), upcoming: [], queue: [ContinuousPlayCandidate(id: song, kind: .music)], finishedKind: .podcast),
            .restartQueue(song)
        )
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("continuous-play.json")
        let store = FileContinuousPlayStore(fileURL: fileURL)
        let missing = store.loadContinuousPlaySettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = ContinuousPlaySettings(isEnabled: true, endBehavior: .playNextUnplayed, scope: .podcastsOnly, skipsUnplayableTracks: false)
        store.saveContinuousPlaySettings(saved)
        XCTAssertEqual(store.loadContinuousPlaySettingsWithRecovery().settings, saved)

        try Data("{ not json".utf8).write(to: fileURL)
        let recovered = store.loadContinuousPlaySettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Continuous Play settings were corrupted and backed up to continuous-play.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryContinuousPlayStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadContinuousPlaySettingsWithRecovery().recoveryWarning, "warn")
        memory.saveContinuousPlaySettings(saved)
        XCTAssertEqual(memory.savedSettings, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
