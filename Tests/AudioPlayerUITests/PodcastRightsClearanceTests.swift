import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastRightsClearanceTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PodcastRightsModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-rights.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-rights-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastRightsModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastRightsProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }


    private func project() throws -> PodcastRightsProject {
        try XCTUnwrap(model.state.selected)
    }

    private func cleared(_ title: String, start: Double, end: Double) -> PodcastRightsAsset {
        PodcastRightsAsset(title: title, start: start, end: end, holder: "Studio",
                           status: .granted, territories: ["KR", "US"], allowsCommercial: true,
                           expires: "2027-01-31", requiresAttribution: true,
                           attribution: "Music by Studio", feeCents: 1250)
    }

    func testDistributionRestrictionsAndSignoff() throws {
        var value = try PodcastRightsProject(name: "Release", track: tracks[0], releaseDay: "2027-01-31")
        XCTAssertThrowsError(try value.signOff(reviewer: "Mina"))
        var asset = cleared("Theme", start: 10, end: 20)
        try value.save(asset)
        XCTAssertEqual(value.issues(for: asset), ["Not licensed for WW"])

        try value.setDistribution(territories: ["KR", "US"], commercial: true,
                                  releaseDay: "2027-01-31", budgetCents: 1000)
        XCTAssertTrue(value.issues(for: asset).isEmpty)
        XCTAssertTrue(value.isOverBudget)
        XCTAssertThrowsError(try value.signOff(reviewer: "Mina"))

        try value.setDistribution(territories: ["KR", "US"], commercial: true,
                                  releaseDay: "2027-01-31", budgetCents: 2000)
        try value.signOff(reviewer: " Mina ")
        XCTAssertEqual(value.signedOffBy, "Mina")
        XCTAssertEqual(value.credits, ["Music by Studio"])
        try value.setMode(.allAssets)
        XCTAssertEqual(value.signedOffBy, "Mina")

        try value.setDistribution(territories: ["JP"], commercial: true,
                                  releaseDay: "2027-02-01", budgetCents: 2000)
        XCTAssertNil(value.signedOffBy)
        XCTAssertEqual(value.issues(for: asset).count, 2)

        asset.allowsCommercial = false
        asset.attribution = ""
        try value.save(asset)
        XCTAssertEqual(value.issues(for: asset).count, 4)
        XCTAssertTrue(value.credits.isEmpty)
    }

    func testRenewalEditingAndPermissionChanges() throws {
        var value = try PodcastRightsProject(name: "Release", track: tracks[0], releaseDay: "2027-02-01")
        let asset = cleared("Theme", start: 10, end: 20)
        try value.setDistribution(territories: ["US"], commercial: false,
                                  releaseDay: "2027-02-01", budgetCents: 2000)
        try value.save(asset)
        XCTAssertEqual(value.blockedAssets.count, 1)
        XCTAssertThrowsError(try value.renew(asset.id, until: "2027-01-01"))
        try value.renew(asset.id, until: "2027-03-01")
        XCTAssertTrue(value.blockedAssets.isEmpty)
        try value.signOff(reviewer: "Mina")

        var edited = value.assets[0]
        edited.end = 25
        try value.save(edited)
        XCTAssertEqual(value.assets[0].status, .pending)
        XCTAssertNil(value.signedOffBy)

        try value.setStatus(.denied, for: asset.id)
        XCTAssertThrowsError(try value.renew(asset.id, until: nil))
        try value.setStatus(.pending, for: asset.id)
        try value.renew(asset.id, until: nil)
        XCTAssertNil(value.assets[0].expires)
        XCTAssertEqual(value.assets[0].status, .granted)

        let unknown = PodcastRightsAsset(title: "Unknown", start: 30, end: 40)
        try value.save(unknown)
        XCTAssertThrowsError(try value.setStatus(.granted, for: unknown.id))
        try value.remove(unknown.id)
        XCTAssertThrowsError(try value.remove(unknown.id))

        try value.signOff(reviewer: "Jun")
        try value.revokeSignoff()
        XCTAssertNil(value.signedOffBy)
        XCTAssertThrowsError(try value.revokeSignoff())
    }

    func testPlaybackSkipsBlockedAssets() throws {
        let id = try XCTUnwrap(model.add(try PodcastRightsProject(
            name: "Release", track: tracks[0], releaseDay: "2027-01-01"
        )))
        let first = PodcastRightsAsset(title: "Pending music", start: 0, end: 10)
        let second = PodcastRightsAsset(title: "Denied voice", start: 8, end: 20, status: .denied)
        let third = PodcastRightsAsset(title: "Archive", start: 50, end: 60, holder: "Archive",
                                       status: .granted)
        XCTAssertTrue(model.edit(id) {
            try $0.save(third)
            try $0.save(first)
            try $0.save(second)
        })
        XCTAssertEqual(try project().assets.map { $0.id }, [first.id, second.id, third.id])
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [20])
        XCTAssertEqual(try project().playbackSegments.map { $0.end }, [100])
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)
        model.stop()
        XCTAssertFalse(model.edit(id) { try $0.select(first.id) })

        XCTAssertTrue(model.edit(id) { try $0.setMode(.blocked) })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [0])
        XCTAssertEqual(try project().playbackSegments.map { $0.end }, [20])

        XCTAssertTrue(model.edit(id) { try $0.setMode(.allAssets) })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [0, 50])
    }

    func testInvalidDatesTerritoriesAndAmounts() throws {
        XCTAssertEqual(try PodcastRightsDay.parse("2028-02-29"), "2028-02-29")
        XCTAssertThrowsError(try PodcastRightsDay.parse("2027-02-29"))
        XCTAssertThrowsError(try PodcastRightsDay.parse("2027-13-01"))
        XCTAssertThrowsError(try PodcastRightsDay.parse("tomorrow"))
        XCTAssertEqual(try PodcastRightsTerritory.parse("us, kr, US"), ["KR", "US"])
        XCTAssertThrowsError(try PodcastRightsTerritory.parse("WW, US"))
        XCTAssertThrowsError(try PodcastRightsTerritory.parse(""))
        XCTAssertThrowsError(try PodcastRightsTerritory.parse("USA"))
        XCTAssertEqual(try PodcastRightsAsset.parseMoney("12.5"), 1250)
        XCTAssertEqual(try PodcastRightsAsset.parseMoney("0.05"), 5)
        XCTAssertEqual(PodcastRightsAsset.money(1205), "12.05")
        XCTAssertThrowsError(try PodcastRightsAsset.parseMoney("-1"))
        XCTAssertThrowsError(try PodcastRightsAsset.parseMoney("1.234"))
        XCTAssertThrowsError(try PodcastRightsAsset.parseMoney("1000001"))

        var value = try PodcastRightsProject(name: "Release", track: tracks[0], releaseDay: "2027-01-01")
        let before = value
        XCTAssertThrowsError(try value.save(PodcastRightsAsset(title: "", start: 0, end: 5)))
        XCTAssertThrowsError(try value.save(PodcastRightsAsset(title: "Bad", start: 90, end: 101)))
        XCTAssertThrowsError(try value.save(PodcastRightsAsset(title: "Bad", status: .granted)))
        XCTAssertThrowsError(try value.setDistribution(territories: ["US"], commercial: false,
                                                       releaseDay: "2027-01-01", budgetCents: -1))
        XCTAssertEqual(value, before)
    }

    func testTransferReplacementPersistenceAndRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastRightsProject(
            name: "Release", track: tracks[0], releaseDay: "2027-01-01"
        )))
        let early = PodcastRightsAsset(title: "Intro, music", start: 5, end: 10,
                                       holder: "Studio", status: .granted)
        let late = PodcastRightsAsset(title: "Outro", start: 50, end: 60,
                                      holder: "Studio", status: .denied)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
        })
        let data = try project().documentData()
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("\"Intro, music\""))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().assets.count, 4)
        XCTAssertEqual(try project().assets.filter { $0.status == .pending }.count, 1)
        XCTAssertEqual(try project().assets.filter { $0.status == .denied }.count, 2)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(PodcastRightsDocument.self, from: data)
        document.version = 3
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        let reloaded = PodcastRightsModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastRightsProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().assets.count, 2)
        XCTAssertTrue(try project().assets.allSatisfy { $0.status == .pending })

        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        document.version = 1
        document.assets = [early]
        let shortened = try JSONEncoder().encode(document)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(shortened, replacing: true) })
        XCTAssertEqual(try project().assets.count, 1)
        XCTAssertEqual(try project().assets.first?.title, "Intro, music")

        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.setMode(.blocked) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastRightsClearances.add(
            try PodcastRightsProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastRightsProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-rights.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
