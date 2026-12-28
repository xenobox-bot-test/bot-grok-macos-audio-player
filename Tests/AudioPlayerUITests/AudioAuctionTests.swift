import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioAuctionTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioAuctionModel!

    private var storeURL: URL { directory.appendingPathComponent("audio-auction.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-auction-\(UUID().uuidString)", isDirectory: true)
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
        model = AudioAuctionModel()
        model.attach(StudyFileStore<AudioProjectState<AudioAuctionProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }


    private func project() throws -> AudioAuctionProject {
        try XCTUnwrap(model.state.selected)
    }
    func testBiddingHoldsAndReleasesCredits() throws {
        var value = try AudioAuctionProject(name: "Auction", track: tracks[0])
        try value.addBidder(name: " Mina ", budget: 100)
        try value.addBidder(name: "Jun", budget: 60)
        let mina = value.bidders[0].id
        let jun = value.bidders[1].id
        let first = AuctionLot(title: "Intro", start: 10, end: 20, startingBid: 10,
                               increment: 10, reserve: 30)
        let second = AuctionLot(title: "Outro", start: 40, end: 50, startingBid: 20,
                                increment: 5, reserve: 20, buyNow: 50)
        try value.save(second)
        try value.save(first)
        XCTAssertEqual(value.lots.map { $0.id }, [first.id, second.id])

        try value.placeBid(first.id, bidder: mina, amount: 10)
        XCTAssertEqual(value.available(for: mina), 90)
        XCTAssertThrowsError(try value.placeBid(first.id, bidder: mina, amount: 20))
        XCTAssertThrowsError(try value.placeBid(first.id, bidder: jun, amount: 15))
        try value.placeBid(first.id, bidder: jun, amount: 20)
        XCTAssertEqual(value.available(for: mina), 100)
        XCTAssertEqual(value.committed(for: jun, status: .open), 20)

        try value.retractLastBid(first.id)
        XCTAssertEqual(value.lots[0].leadingBid, AuctionBid(bidderID: mina, amount: 10))
        try value.placeBid(first.id, bidder: jun, amount: 30)
        try value.placeBid(second.id, bidder: mina, amount: 50)
        XCTAssertEqual(value.lots[1].status, .sold)
        XCTAssertEqual(value.revenue, 50)

        try value.closeLot(first.id)
        XCTAssertEqual(value.lots[0].status, .sold)
        XCTAssertEqual(value.revenue, 80)
        XCTAssertEqual(value.committed(for: jun, status: .sold), 30)
        XCTAssertThrowsError(try value.placeBid(first.id, bidder: mina, amount: 40))
        XCTAssertThrowsError(try value.remove(first.id))
        XCTAssertThrowsError(try value.removeBidder(mina))
        XCTAssertThrowsError(try value.setBudget(49, for: mina))
        try value.setBudget(120, for: mina)
        XCTAssertEqual(value.available(for: mina), 70)
    }

    func testReserveWithdrawalRelistingAndLocks() throws {
        var value = try AudioAuctionProject(name: "Auction", track: tracks[0])
        try value.addBidder(name: "Mina", budget: 40)
        try value.addBidder(name: "Jun", budget: 40)
        try value.addBidder(name: "Lee", budget: 40)
        let mina = value.bidders[0].id
        let jun = value.bidders[1].id
        let lee = value.bidders[2].id
        XCTAssertThrowsError(try value.addBidder(name: "MINA", budget: 10))
        try value.removeBidder(lee)
        XCTAssertEqual(value.bidders.count, 2)

        let first = AuctionLot(title: "Rare clip", start: 5, end: 10, startingBid: 10,
                               increment: 10, reserve: 30, buyNow: 35)
        let second = AuctionLot(title: "Other clip", start: 20, end: 25)
        try value.save(first)
        try value.save(second)
        try value.placeBid(first.id, bidder: mina, amount: 30)

        var edited = value.lots[0]
        edited.details = "Updated description"
        try value.save(edited)
        XCTAssertEqual(value.lots[0].bids.count, 1)
        edited.reserve = 35
        XCTAssertThrowsError(try value.save(edited))

        XCTAssertThrowsError(try value.placeBid(first.id, bidder: jun, amount: 32))
        XCTAssertThrowsError(try value.placeBid(first.id, bidder: jun, amount: 40))
        XCTAssertThrowsError(try value.placeBid(second.id, bidder: mina, amount: 15))

        try value.withdraw(first.id)
        XCTAssertEqual(value.available(for: mina), 40)
        XCTAssertThrowsError(try value.retractLastBid(first.id))
        try value.relist(first.id)
        XCTAssertTrue(value.lots[0].bids.isEmpty)

        try value.placeBid(first.id, bidder: jun, amount: 10)
        try value.closeAllOpenLots()
        XCTAssertEqual(value.lots.map { $0.status }, [.unsold, .unsold])
        XCTAssertEqual(value.available(for: jun), 40)
        XCTAssertEqual(value.revenue, 0)
        XCTAssertThrowsError(try value.closeAllOpenLots())

        try value.relist(first.id)
        try value.placeBid(first.id, bidder: mina, amount: 30)
        try value.placeBid(first.id, bidder: jun, amount: 35)
        XCTAssertEqual(value.lots[0].status, .sold)
        XCTAssertEqual(value.revenue, 35)
    }

    func testFilteredPlaybackAndInvalidChanges() throws {
        let id = try XCTUnwrap(model.add(try AudioAuctionProject(name: "Auction", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let first = AuctionLot(title: "First", start: 10, end: 20)
        let second = AuctionLot(title: "Second", start: 40, end: 50)
        XCTAssertTrue(model.edit(id) {
            try $0.addBidder(name: "Mina", budget: 30)
            try $0.save(first)
            try $0.save(second)
            let mina = $0.bidders[0].id
            try $0.placeBid(first.id, bidder: mina, amount: 10)
            try $0.closeLot(first.id)
            try $0.configure(mode: .sold, bidder: mina)
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [10])
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        model.stop()
        XCTAssertFalse(model.edit(id) { try $0.select(second.id) })

        XCTAssertTrue(model.edit(id) { try $0.configure(mode: .open, bidder: nil) })
        XCTAssertEqual(try project().visibleLots.map { $0.id }, [second.id])

        let before = model.state
        let mina = try project().bidders[0].id
        XCTAssertFalse(model.edit(id) { try $0.save(AuctionLot(title: "", start: 0, end: 5)) })
        XCTAssertFalse(model.edit(id) {
            try $0.save(AuctionLot(title: "Bad", start: 0, end: 5, startingBid: 20, reserve: 10))
        })
        XCTAssertFalse(model.edit(id) { try $0.placeBid(second.id, bidder: mina, amount: 25) })
        XCTAssertFalse(model.edit(id) { try $0.placeBid(second.id, bidder: UUID(), amount: 10) })
        XCTAssertFalse(model.edit(id) { try $0.addBidder(name: "Jun", budget: 0) })
        XCTAssertFalse(model.edit(id) { try $0.configure(mode: .all, bidder: UUID()) })
        XCTAssertEqual(model.state, before)
    }

    func testRetractionCannotExceedAnotherBiddersBudget() throws {
        var value = try AudioAuctionProject(name: "Auction", track: tracks[0])
        try value.addBidder(name: "Mina", budget: 30)
        try value.addBidder(name: "Jun", budget: 30)
        let mina = value.bidders[0].id
        let jun = value.bidders[1].id
        let first = AuctionLot(title: "First", start: 0, end: 10)
        let second = AuctionLot(title: "Second", start: 20, end: 30)
        try value.save(first)
        try value.save(second)
        try value.placeBid(first.id, bidder: mina, amount: 10)
        try value.placeBid(first.id, bidder: jun, amount: 15)
        try value.placeBid(second.id, bidder: mina, amount: 25)
        let before = value
        XCTAssertThrowsError(try value.retractLastBid(first.id))
        XCTAssertEqual(value, before)
    }

    func testTransferReplacementPersistenceAndRecovery() throws {
        let id = try XCTUnwrap(model.add(try AudioAuctionProject(name: "Auction", track: tracks[0])))
        let early = AuctionLot(title: "Opening, live", start: 5, end: 10)
        let late = AuctionLot(title: "Closing", start: 50, end: 60)
        XCTAssertTrue(model.edit(id) {
            try $0.addBidder(name: "Mina", budget: 100)
            try $0.save(early)
            try $0.save(late)
            try $0.placeBid(early.id, bidder: $0.bidders[0].id, amount: 10)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Opening, live\""))
        XCTAssertTrue(csv.contains("\"Mina\",10"))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().lots.count, 4)
        XCTAssertEqual(Set(try project().lots.map { $0.id }).count, 4)
        XCTAssertEqual(try project().bidders.count, 1)
        let mina = try project().bidders[0].id
        XCTAssertEqual(try project().available(for: mina), 80)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(AuctionDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        document.version = 1
        var mismatch = document
        mismatch.bidders[0].budget = 200
        let mismatchData = try JSONEncoder().encode(mismatch)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(mismatchData, replacing: false) })
        var orphan = document
        orphan.lots[0].bids[0].bidderID = UUID()
        let orphanData = try JSONEncoder().encode(orphan)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(orphanData, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        let reloaded = AudioAuctionModel()
        reloaded.attach(StudyFileStore<AudioProjectState<AudioAuctionProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().lots.count, 2)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })

        mismatch.lots = [early]
        let replacement = try JSONEncoder().encode(mismatch)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(replacement, replacing: true) })
        XCTAssertEqual(try project().lots.count, 1)
        XCTAssertEqual(try project().bidders.first?.budget, 200)

        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.remove(early.id) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.audioAuctions.add(
            try AudioAuctionProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<AudioAuctionProject>>(
            fileURL: directory.appendingPathComponent("chapters-audio-auction.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
