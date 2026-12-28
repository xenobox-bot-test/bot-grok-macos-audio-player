import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioQualityReportTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioQualityReportModel!

    private var storeURL: URL { directory.appendingPathComponent("audio-quality.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-quality-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = AudioQualityReportModel()
        model.attach(StudyFileStore<AudioProjectState<AudioQualityProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create() throws -> UUID {
        try XCTUnwrap(model.add(try AudioQualityProject(name: "Quality", track: tracks[0])))
    }

    private func project() throws -> AudioQualityProject {
        try XCTUnwrap(model.state.selected)
    }

    func testSkipAndReviewIssuesBySeverity() throws {
        let id = try create()
        let first = AudioQualityIssue(kind: .clipping, severity: .severe, start: 10, end: 20)
        let overlap = AudioQualityIssue(kind: .backgroundNoise, severity: .moderate, start: 18, end: 25)
        let minor = AudioQualityIssue(kind: .crosstalk, severity: .minor, start: 40, end: 45)
        let last = AudioQualityIssue(kind: .dropout, severity: .severe, start: 70, end: 80)
        XCTAssertTrue(model.edit(id) {
            try $0.save(last)
            try $0.save(first)
            try $0.save(overlap)
            try $0.save(minor)
            try $0.configure(mode: .skipIssues, minimumSeverity: .moderate, padding: 1)
        })
        XCTAssertEqual(try project().issues.map(\.start), [10, 18, 40, 70])
        XCTAssertEqual(try project().unresolvedDuration, 30, accuracy: 0.001)
        XCTAssertEqual(try project().affectedFraction, 0.3, accuracy: 0.001)
        XCTAssertEqual(try project().playbackSegments.map(\.start), [0, 26, 81])
        XCTAssertEqual(try project().playbackSegments.map(\.end), [9, 69, 100])

        XCTAssertTrue(model.play(id))
        engine.currentTime = 9
        model.check()
        XCTAssertEqual(player.currentTime, 26, accuracy: 0.001)
        XCTAssertTrue(model.seek(id, to: 15))
        XCTAssertEqual(player.currentTime, 26, accuracy: 0.001)
        XCTAssertFalse(model.edit(id) { try $0.select(first.id) })

        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .reviewIssues, minimumSeverity: .severe, padding: 0)
        })
        XCTAssertEqual(try project().playbackSegments.map(\.start), [10, 70])
        XCTAssertTrue(model.edit(id) { try $0.select(last.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 70, accuracy: 0.001)
        engine.currentTime = 80
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().timeline.finished)
    }

    func testResolveReopenSplitAndMerge() throws {
        var value = try AudioQualityProject(name: "Report", track: tracks[0])
        let a = AudioQualityIssue(kind: .dropout, severity: .minor, start: 10, end: 20, note: "First")
        let b = AudioQualityIssue(kind: .dropout, severity: .severe, start: 30, end: 40, note: "Second")
        let bridge = AudioQualityIssue(kind: .dropout, severity: .moderate, start: 20, end: 30)
        try value.save(a)
        try value.save(b)
        try value.save(bridge)
        XCTAssertEqual(try value.mergeOverlapping(), 2)
        XCTAssertEqual(value.issues.count, 1)
        let merged = try XCTUnwrap(value.issues.first)
        XCTAssertEqual(merged.start, 10)
        XCTAssertEqual(merged.end, 40)
        XCTAssertEqual(merged.severity, .severe)
        XCTAssertEqual(merged.note, "First\nSecond")

        try value.split(merged.id, at: 25)
        XCTAssertEqual(value.issues.map(\.start), [10, 25])
        XCTAssertEqual(value.issues.map(\.end), [25, 40])
        let secondID = value.issues[1].id
        XCTAssertNotEqual(secondID, merged.id)

        try value.resolve(merged.id, resolution: "  Replaced the recording  ")
        XCTAssertTrue(value.issues[0].resolved)
        XCTAssertEqual(value.issues[0].resolution, "Replaced the recording")
        XCTAssertEqual(value.unresolvedDuration, 15, accuracy: 0.001)
        XCTAssertEqual(value.summaries.first?.unresolved, 1)
        XCTAssertEqual(try value.mergeOverlapping(), 0)

        try value.reopen(merged.id)
        XCTAssertFalse(value.issues[0].resolved)
        XCTAssertEqual(value.issues[0].resolution, "")
        try value.remove(secondID)
        XCTAssertEqual(value.issues.count, 1)
    }

    func testInvalidInputAndUnavailablePlayback() throws {
        let id = try create()
        let issue = AudioQualityIssue(severity: .severe, start: 0, end: 100)
        XCTAssertTrue(model.edit(id) { try $0.save(issue) })
        let before = model.state

        var candidates: [AudioQualityIssue] = []
        var candidate = issue
        candidate.start = -1
        candidates.append(candidate)
        candidate = issue
        candidate.end = 101
        candidates.append(candidate)
        candidate = issue
        candidate.end = .nan
        candidates.append(candidate)
        candidate = issue
        candidate.resolved = true
        candidates.append(candidate)
        candidate = issue
        candidate.note = String(repeating: "a", count: 2001)
        candidates.append(candidate)
        for item in candidates {
            XCTAssertFalse(model.edit(id) { try $0.save(item) })
            XCTAssertEqual(model.state, before)
        }
        XCTAssertFalse(model.edit(id) { try $0.resolve(issue.id, resolution: "   ") })
        XCTAssertFalse(model.edit(id) { try $0.split(issue.id, at: 0) })
        XCTAssertFalse(model.edit(id) { try $0.remove(UUID()) })
        XCTAssertFalse(model.edit(id) {
            try $0.configure(mode: .skipIssues, minimumSeverity: .minor, padding: 11)
        })
        XCTAssertThrowsError(try AudioQualityProject(name: " ", track: tracks[0]))
        XCTAssertThrowsError(try AudioQualityProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try audioProjectTrack(player, UUID()))

        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .skipIssues, minimumSeverity: .minor, padding: 0)
        })
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) {
            try $0.resolve(issue.id, resolution: "Fixed")
        })
        XCTAssertTrue(model.play(id))
        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .reviewIssues, minimumSeverity: .minor, padding: 0)
        })
        XCTAssertFalse(model.play(id))

        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .entireEpisode, minimumSeverity: .minor, padding: 0)
        })
        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
    }

    func testTransferReplacementAndCorruptStorage() throws {
        let id = try create()
        let early = AudioQualityIssue(kind: .clipping, start: 5, end: 10, note: "Loud, distorted")
        let late = AudioQualityIssue(kind: .dropout, start: 50, end: 60)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
        })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().issues.count, 4)
        XCTAssertEqual(Set(try project().issues.map(\.id)).count, 4)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().issues.count, 2)

        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Loud, distorted\""))

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("damaged".utf8), replacing: true) })
        var document = try JSONDecoder().decode(AudioQualityDocument.self, from: data)
        document.version = 99
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().issues.count, 1)

        let reloaded = AudioQualityReportModel()
        reloaded.attach(StudyFileStore<AudioProjectState<AudioQualityProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.remove(early.id) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.audioQualityReports.add(
            try AudioQualityProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<AudioQualityProject>>(
            fileURL: directory.appendingPathComponent("chapters-audio-quality.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
