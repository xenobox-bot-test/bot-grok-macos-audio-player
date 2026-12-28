import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastSponsorshipTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastSponsorshipModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-sponsorship.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-sponsorship-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil),
                                           engine: StubAudioEngine())
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = PodcastSponsorshipModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastSponsorshipProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastSponsorshipProject {
        try XCTUnwrap(model.state.selected)
    }

    private func delivered(_ value: inout PodcastSponsorshipProject, _ read: SponsorshipRead) throws {
        try value.save(read)
        try value.setDisclosed(read.id, true)
        for point in read.talkingPoints {
            try value.setTalkingPoint(read.id, pointID: point.id, covered: true)
        }
        try value.approve(read.id)
        try value.deliver(read.id)
    }

    func testReviewPaymentsConversionsAndSummaries() throws {
        var value = try PodcastSponsorshipProject(name: "Sponsors", track: tracks[0])
        try value.configureLedger(currency: "EUR", maximumShare: 30)
        let point = SponsorshipTalkingPoint(text: " Mention free shipping ")
        let first = SponsorshipRead(sponsor: " Acme ", start: 10, end: 20, category: "Coffee",
                                    promoCode: "acme10", fee: 12550, talkingPoints: [point])
        let second = SponsorshipRead(sponsor: "Beans", start: 40, end: 50, category: "coffee", fee: 5000)
        try value.save(first)
        try value.save(second)
        XCTAssertEqual(value.read(first.id)?.sponsor, "Acme")
        XCTAssertEqual(value.read(first.id)?.promoCode, "ACME10")
        XCTAssertEqual(value.exclusivityConflicts(for: try XCTUnwrap(value.read(first.id))).map { $0.id },
                       [second.id])
        XCTAssertThrowsError(try value.approve(first.id))
        XCTAssertThrowsError(try value.recordPayment(first.id, amount: 100, reference: "P1"))

        try value.setDisclosed(first.id, true)
        XCTAssertThrowsError(try value.approve(first.id))
        try value.setTalkingPoint(first.id, pointID: point.id, covered: true)
        try value.approve(first.id)
        try value.deliver(first.id)
        try value.recordPayment(first.id, amount: 5000, reference: "P1", date: Date(timeIntervalSince1970: 1000))
        try value.setConversions(first.id, count: 12)
        XCTAssertEqual(value.read(first.id)?.outstanding, 7550)
        XCTAssertEqual(value.contracted, 17550)
        XCTAssertEqual(value.paid, 5000)
        XCTAssertEqual(value.outstanding, 12550)
        XCTAssertEqual(value.summaries.first?.sponsor, "Acme")
        XCTAssertEqual(value.summaries.first?.conversions, 12)

        XCTAssertThrowsError(try value.remove(first.id))
        XCTAssertThrowsError(try value.cancel(first.id))
        XCTAssertThrowsError(try value.reopen(first.id))
        XCTAssertThrowsError(try value.recordPayment(first.id, amount: 7551, reference: "P2"))
        XCTAssertThrowsError(try value.recordPayment(first.id, amount: 100, reference: "p1"))
        XCTAssertThrowsError(try value.configureLedger(currency: "USD", maximumShare: 30))

        var notes = try XCTUnwrap(value.read(first.id))
        notes.notes = "Invoice sent"
        try value.save(notes)
        XCTAssertEqual(value.read(first.id)?.status, .delivered)

        let payment = try XCTUnwrap(value.read(first.id)?.payments.first)
        try value.removePayment(first.id, paymentID: payment.id)
        var changed = try XCTUnwrap(value.read(first.id))
        changed.fee = 10000
        try value.save(changed)
        XCTAssertEqual(value.read(first.id)?.status, .draft)
        XCTAssertEqual(value.read(first.id)?.disclosed, false)
        XCTAssertEqual(value.read(first.id)?.conversions, 0)

        try value.cancel(second.id)
        XCTAssertEqual(value.contracted, 10000)
        try value.reopen(second.id)
        XCTAssertEqual(value.read(second.id)?.status, .draft)
        try value.remove(second.id)
        XCTAssertEqual(value.reads.count, 1)
    }

    func testValidationAndMoneyParsing() throws {
        XCTAssertEqual(try SponsorshipMoney.parse("125.5"), 12550)
        XCTAssertEqual(try SponsorshipMoney.parse("0"), 0)
        XCTAssertEqual(SponsorshipMoney.format(12505), "125.05")
        for invalid in ["", "-1", "1.234", "1.", "abc", "1.2.3", "1000000.01", "999999999"] {
            XCTAssertThrowsError(try SponsorshipMoney.parse(invalid), invalid)
        }

        var value = try PodcastSponsorshipProject(name: "Sponsors", track: tracks[0])
        let first = SponsorshipRead(sponsor: "Acme", start: 0.2, end: 0.3, promoCode: "SAVE")
        try value.save(first)
        let before = value
        XCTAssertThrowsError(try value.save(SponsorshipRead(sponsor: "", start: 1, end: 2)))
        XCTAssertThrowsError(try value.save(SponsorshipRead(sponsor: "Short", start: 1, end: 1.05)))
        XCTAssertThrowsError(try value.save(SponsorshipRead(sponsor: "Outside", start: 99, end: 101)))
        XCTAssertThrowsError(try value.save(SponsorshipRead(sponsor: "Overlap", start: 0.25, end: 2)))
        XCTAssertThrowsError(try value.save(SponsorshipRead(sponsor: "Other", start: 5, end: 10, promoCode: "save")))
        XCTAssertThrowsError(try value.save(SponsorshipRead(sponsor: "Code", start: 5, end: 10, promoCode: "bad code")))
        XCTAssertThrowsError(try value.save(SponsorshipRead(sponsor: "Fee", start: 5, end: 10, fee: -1)))
        XCTAssertThrowsError(try value.configureLedger(currency: "USD", maximumShare: 0))
        XCTAssertThrowsError(try value.configureLedger(currency: "XXX", maximumShare: 20))
        XCTAssertEqual(value, before)

        try value.save(SponsorshipRead(sponsor: "Long", start: 10, end: 40))
        XCTAssertTrue(value.exceedsShare)
        try value.configureLedger(currency: "USD", maximumShare: 40)
        XCTAssertFalse(value.exceedsShare)
        XCTAssertThrowsError(try PodcastSponsorshipProject(name: "Empty", track: tracks[2]))
    }

    func testPlaybackCursorAdvanceAndSeek() throws {
        let id = try XCTUnwrap(model.add(try PodcastSponsorshipProject(name: "Sponsors", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let late = SponsorshipRead(sponsor: "Late", start: 50, end: 60)
        let early = SponsorshipRead(sponsor: "Early", start: 10, end: 20)
        let adjacent = SponsorshipRead(sponsor: "Adjacent", start: 20, end: 25)
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        XCTAssertEqual(try project().position, 50)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(adjacent)
        })
        var value = try project()
        XCTAssertEqual(value.position, 10)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [10, 50])
        XCTAssertEqual(value.playbackSegments.map { $0.end }, [25, 60])

        try value.preparePlayback()
        value.recordPlayback(25)
        XCTAssertEqual(try value.advancePlayback(), .continuePlaying)
        XCTAssertEqual(try value.playbackCursor().segment.start, 50)
        value.recordPlayback(60)
        XCTAssertEqual(try value.advancePlayback(), .stop("Finished listening with the sponsorship filter"))
        XCTAssertTrue(value.timeline.finished)
        try value.preparePlayback()
        XCTAssertEqual(value.position, 10)

        try value.seekPlayback(to: 30)
        XCTAssertEqual(value.position, 50)
        XCTAssertThrowsError(try value.seekPlayback(to: 70))
        XCTAssertThrowsError(try value.seekPlayback(to: .nan))
        try value.seekPlayback(to: 15)
        try value.save(SponsorshipRead(sponsor: "Middle", start: 35, end: 40))
        XCTAssertEqual(value.position, 15)

        try value.configure(mode: .withoutSponsors)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [0, 25, 40, 60])
        XCTAssertEqual(value.playbackSegments.map { $0.end }, [10, 35, 50, 100])
        XCTAssertEqual(value.position, 0)
        try value.select(early.id)
        XCTAssertEqual(value.position, 25)

        XCTAssertTrue(model.edit(id, undo: false) { try $0.select(late.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 50, accuracy: 0.001)
        model.stop()
    }

    func testTransferAndAudioReplacement() throws {
        let id = try XCTUnwrap(model.add(try PodcastSponsorshipProject(name: "Sponsors", track: tracks[0])))
        let early = SponsorshipRead(sponsor: "Acme, \"Inc\"", start: 5, end: 10, fee: 1000)
        let late = SponsorshipRead(sponsor: "Beans", start: 50, end: 60, fee: 2000)
        XCTAssertTrue(model.edit(id) {
            try $0.save(late)
            try $0.save(early)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.hasPrefix("sponsor,start_seconds,end_seconds,placement"))
        XCTAssertTrue(csv.contains("\"Acme, \"\"Inc\"\"\""))
        XCTAssertTrue(csv.contains("20.00"))

        var target = try PodcastSponsorshipProject(name: "Target", track: tracks[0])
        var document = try JSONDecoder().decode(SponsorshipDocument.self, from: data)
        document.reads.reverse()
        try target.importDocument(JSONEncoder().encode(document), replacing: false)
        XCTAssertEqual(target.reads.map { $0.start }, [5, 50])
        XCTAssertFalse(target.reads.contains { $0.id == early.id || $0.id == late.id })
        XCTAssertEqual(target.position, 5)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        document.version = 1
        document.currency = "EUR"
        let differentCurrency = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(differentCurrency, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) {
            try $0.setDisclosed(late.id, true)
            try $0.approve(late.id)
            try $0.deliver(late.id)
            try $0.recordPayment(late.id, amount: 2000, reference: "PAID-1")
        })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        let payment = try XCTUnwrap(try project().read(late.id)?.payments.first)
        XCTAssertTrue(model.edit(id) { try $0.removePayment(late.id, paymentID: payment.id) })
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().reads.count, 2)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().reads.map { $0.sponsor }, ["Acme, \"Inc\""])
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
    }

    func testPersistenceAndCorruptedStoreRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastSponsorshipProject(name: "Sponsors", track: tracks[0])))
        let read = SponsorshipRead(sponsor: "Acme", start: 10, end: 30, fee: 3000)
        XCTAssertTrue(model.edit(id) {
            try $0.save(read)
            try $0.setDisclosed(read.id, true)
            try $0.approve(read.id)
            try $0.deliver(read.id)
            try $0.recordPayment(read.id, amount: 1000, reference: "P1")
        })
        let reloaded = PodcastSponsorshipModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastSponsorshipProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.configure(mode: .unpaid) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastSponsorships.add(
            try PodcastSponsorshipProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastSponsorshipProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-sponsorship.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
