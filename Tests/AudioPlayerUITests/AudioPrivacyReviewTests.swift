import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioPrivacyReviewTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioPrivacyReviewModel!

    private var storeURL: URL { directory.appendingPathComponent("audio-privacy-review.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-privacy-review-\(UUID().uuidString)", isDirectory: true)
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
        model = AudioPrivacyReviewModel()
        model.attach(StudyFileStore<AudioProjectState<AudioPrivacyProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try AudioPrivacyProject(name: "Privacy", track: tracks[0])))
    }

    private func project() throws -> AudioPrivacyProject {
        try XCTUnwrap(model.state.selected)
    }

    func testSharedPlaybackSkipsPendingAndExcludedDetails() throws {
        let id = try create()
        let first = PrivacyDetail(title: "Phone number", start: 10, end: 20, category: .contact)
        let second = PrivacyDetail(title: "Address", start: 21, end: 30, category: .location, decision: .exclude)
        let third = PrivacyDetail(title: "Public name", start: 60, end: 70, category: .name, decision: .cleared)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.save(third)
        })
        XCTAssertEqual(try project().sharedSegments.map(\.start), [0, 31])
        XCTAssertEqual(try project().sharedSegments.map(\.end), [9, 100])
        XCTAssertEqual(try project().sharedDuration, 78, accuracy: 0.001)
        XCTAssertEqual(try project().sharedTime(forOriginal: 15), 9, accuracy: 0.001)
        XCTAssertEqual(try project().sharedTime(forOriginal: 40), 18, accuracy: 0.001)
        XCTAssertEqual(try project().originalTime(forShared: 18), 40, accuracy: 0.001)

        XCTAssertTrue(model.play(id))
        engine.currentTime = 9
        model.check()
        XCTAssertEqual(player.currentTime, 31, accuracy: 0.001)
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)

        XCTAssertTrue(model.edit(id) { try $0.setMode(.pendingReview) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 9, accuracy: 0.001)
        engine.currentTime = 21
        model.check()
        XCTAssertFalse(model.isActive)

        XCTAssertTrue(model.edit(id) {
            try $0.decidePending(category: .contact, decision: .exclude)
        })
        XCTAssertEqual(try project().pendingCount, 0)
        XCTAssertFalse(model.edit(id) { try $0.decidePending(category: nil, decision: .cleared) })
        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
    }

    func testEditingMergingAndBoundaryPadding() throws {
        let id = try create()
        let first = PrivacyDetail(title: "Account", start: 0.5, end: 10, category: .financial, decision: .exclude, note: "First")
        let second = PrivacyDetail(title: "Card", start: 8, end: 15, category: .financial, decision: .exclude, note: "Second")
        let last = PrivacyDetail(title: "Ending", start: 95, end: 100, category: .health, decision: .cleared)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.save(last)
        })
        XCTAssertEqual(try project().mergeableCount, 1)
        XCTAssertTrue(model.edit(id) { try $0.mergeOverlapping() })
        XCTAssertEqual(try project().details.count, 2)
        XCTAssertEqual(try project().details[0].id, first.id)
        XCTAssertEqual(try project().details[0].end, 15)
        XCTAssertEqual(try project().sharedSegments.first?.start, 16)

        var edited = last
        edited.start = 90
        let changed = edited
        XCTAssertTrue(model.edit(id) { try $0.save(changed) })
        XCTAssertEqual(try project().details.last?.decision, .pending)
        XCTAssertEqual(try project().sharedSegments.last?.end, 89)

        XCTAssertTrue(model.edit(id) { try $0.setPadding(30) })
        XCTAssertEqual(try project().sharedSegments.map(\.start), [45])
        XCTAssertEqual(try project().sharedSegments.map(\.end), [60])
        let middle = PrivacyDetail(title: "Middle detail", start: 50, end: 55, category: .other, decision: .exclude)
        XCTAssertTrue(model.edit(id) { try $0.save(middle) })
        XCTAssertTrue(try project().sharedSegments.isEmpty)
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) {
            try $0.setPadding(0)
            try $0.remove(first.id)
            try $0.remove(middle.id)
            try $0.decide(last.id, decision: .cleared)
        })
        XCTAssertEqual(try project().sharedDuration, 100, accuracy: 0.001)
        model.undo()
        XCTAssertEqual(try project().padding, 30)
    }

    func testTranscriptScanningAndInvalidInput() throws {
        let id = try create()
        let transcript = """
        0:05-0:15 | Email alex@example.com or call +1 212 555 0198
        0:20-0:40 | José visited the studio
        0:50-1:00 | Nothing personal here
        """
        var count = 0
        XCTAssertTrue(model.edit(id) { count = try $0.scanTranscript(transcript, customTerms: "Jose, jose") })
        XCTAssertEqual(count, 3)
        XCTAssertEqual(try project().orderedDetails.filter { $0.category == .contact }.count, 2)
        XCTAssertTrue(try project().details.allSatisfy { $0.decision == .pending })
        XCTAssertTrue(model.edit(id) { count = try $0.scanTranscript(transcript, customTerms: "Jose") })
        XCTAssertEqual(count, 0)

        let before = model.state
        for invalid in ["", "missing timestamp", "0:10 | text", "10-101 | outside", "20-10 | reversed",
                        "0-5 | alex@example.com\n90-120 | later", "0-5 | "] {
            XCTAssertFalse(model.edit(id) { try $0.scanTranscript(invalid, customTerms: "") })
            XCTAssertEqual(model.state, before)
        }
        for detail in [
            PrivacyDetail(title: " ", start: 0, end: 5),
            PrivacyDetail(title: "Outside", start: 90, end: 101),
            PrivacyDetail(title: "Invalid", start: .nan, end: 10),
            PrivacyDetail(title: "Short", start: 1, end: 1.01)
        ] {
            XCTAssertFalse(model.edit(id) { try $0.save(detail) })
        }
        XCTAssertFalse(model.edit(id) { try $0.setPadding(-1) })
        XCTAssertFalse(model.edit(id) { try $0.setPadding(.infinity) })
        XCTAssertFalse(model.edit(id) { try $0.seekShared(100) })
        XCTAssertEqual(model.state, before)

        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().details.count, 2)
        XCTAssertTrue(try project().details.allSatisfy { $0.category == .contact && $0.end == 15 })
        XCTAssertThrowsError(try AudioPrivacyProject(name: "", track: tracks[0]))
        XCTAssertThrowsError(try AudioPrivacyProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try audioProjectTrack(player, nil))
    }

    func testTransferReportsAndCorruptStorage() throws {
        let id = try create()
        let detail = PrivacyDetail(title: "Private, address", start: 40, end: 50, category: .location, decision: .cleared)
        let pending = PrivacyDetail(title: "=Secret", start: 70, end: 80)
        XCTAssertTrue(model.edit(id) {
            try $0.save(detail)
            try $0.save(pending)
        })
        XCTAssertThrowsError(try project().sharedReportData())
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().pendingCount, 2)
        XCTAssertFalse(try project().details.contains { $0.id == detail.id })
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("\"'=Secret\""))
        XCTAssertTrue(model.edit(id) { try $0.decidePending(category: nil, decision: .exclude) })
        let report = String(decoding: try project().sharedReportData(), as: UTF8.self)
        XCTAssertFalse(report.contains("Private, address"))
        XCTAssertFalse(report.contains("Secret"))
        XCTAssertTrue(report.contains("Shared Listening Timeline"))

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("damaged".utf8), replacing: true) })
        var document = try JSONDecoder().decode(AudioPrivacyDocument.self, from: data)
        document.details[0].end = 200
        let outside = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(outside, replacing: true) })
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertEqual(model.state, before)

        let reloaded = AudioPrivacyReviewModel()
        reloaded.attach(StudyFileStore<AudioProjectState<AudioPrivacyProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
    }
}
