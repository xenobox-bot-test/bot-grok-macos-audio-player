import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastCrowdfundingTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastCrowdfundingModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-crowdfunding.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-crowdfunding-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastCrowdfundingModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastCrowdfundingProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastCrowdfundingProject {
        try XCTUnwrap(model.state.selected)
    }

    private func sample() throws -> PodcastCrowdfundingProject {
        var value = try PodcastCrowdfundingProject(name: "Campaign", track: tracks[0])
        let tier = PodcastCrowdfundingTier(title: "Sticker", minimum: 1000, capacity: 2, details: "Signed sticker")
        try value.saveTier(tier)
        try value.saveGoal(PodcastCrowdfundingGoal(title: "Early bonus", threshold: 1000, start: 10, end: 30))
        try value.saveGoal(PodcastCrowdfundingGoal(title: "Late bonus", threshold: 3000, start: 50, end: 60))
        let first = PodcastCrowdfundingPledge(supporter: "Mina", amount: 1500, tierID: tier.id)
        try value.savePledge(first)
        try value.setStatus(first.id, to: .received)
        try value.savePledge(PodcastCrowdfundingPledge(supporter: "Leo", amount: 2000))
        return value
    }

    func testPledgesUnlockAndRefundsLockBonuses() throws {
        var value = try sample()
        XCTAssertEqual(value.received, 1500)
        XCTAssertEqual(value.outstanding, 2000)
        XCTAssertEqual(value.supporterCount, 2)
        XCTAssertEqual(value.unlockedGoals.map { $0.title }, ["Early bonus"])
        let late = value.goals[1]
        XCTAssertThrowsError(try value.selectGoal(late.id))

        let leo = value.pledges[1].id
        try value.setStatus(leo, to: .received)
        XCTAssertEqual(value.received, 3500)
        XCTAssertEqual(value.playbackSegments.count, 2)
        try value.selectGoal(late.id)
        XCTAssertEqual(value.position, 50)
        try value.preparePlayback()

        try value.setStatus(leo, to: .refunded)
        XCTAssertEqual(value.refunded, 2000)
        XCTAssertEqual(value.unlockedGoals.map { $0.title }, ["Early bonus"])
        XCTAssertThrowsError(try value.setStatus(leo, to: .received))
        try value.removePledge(leo)
        XCTAssertEqual(value.pledges.count, 1)
    }

    func testRewardCapacityDeliveryAndEditing() throws {
        var value = try sample()
        let tier = value.tiers[0]
        let second = PodcastCrowdfundingPledge(supporter: "Ari", amount: 1000, tierID: tier.id)
        try value.savePledge(second)
        XCTAssertEqual(value.claimed(tier.id), 2)
        let before = value
        XCTAssertThrowsError(try value.savePledge(PodcastCrowdfundingPledge(supporter: "Sam", amount: 1000, tierID: tier.id)))
        XCTAssertThrowsError(try value.removeTier(tier.id))
        XCTAssertThrowsError(try value.setDelivered(second.id, delivered: true))
        XCTAssertEqual(value, before)

        var edited = second
        edited.amount = 1200
        edited.anonymous = true
        try value.savePledge(edited)
        XCTAssertEqual(value.pledges.last?.amount, 1200)
        try value.setStatus(second.id, to: .cancelled)
        XCTAssertEqual(value.claimed(tier.id), 1)

        let first = value.pledges[0].id
        try value.setDelivered(first, delivered: true)
        XCTAssertTrue(value.pledges[0].delivered)
        XCTAssertThrowsError(try value.removePledge(first))
        XCTAssertThrowsError(try value.savePledge(value.pledges[0]))
        var expensive = tier
        expensive.minimum = 5000
        XCTAssertThrowsError(try value.saveTier(expensive))

        try value.setStatus(first, to: .refunded)
        XCTAssertFalse(value.pledges[0].delivered)
        XCTAssertTrue(value.playbackSegments.isEmpty)
        for pledge in value.pledges { try value.removePledge(pledge.id) }
        try value.removeTier(tier.id)
        XCTAssertTrue(value.tiers.isEmpty)
    }

    func testMoneyValidationAndCampaignClosing() throws {
        XCTAssertEqual(try PodcastCrowdfundingMoney.parse(" 12 "), 1200)
        XCTAssertEqual(try PodcastCrowdfundingMoney.parse("12.5"), 1250)
        XCTAssertEqual(try PodcastCrowdfundingMoney.parse("0.05"), 5)
        XCTAssertEqual(PodcastCrowdfundingMoney.format(1205), "12.05")
        for invalid in ["", "0", "-1", "1.234", "1.", ".5", "abc", "1.2.3", "1000001", "nan"] {
            XCTAssertThrowsError(try PodcastCrowdfundingMoney.parse(invalid), invalid)
        }

        var empty = try PodcastCrowdfundingProject(name: "Empty", track: tracks[0])
        XCTAssertThrowsError(try empty.preparePlayback())
        XCTAssertThrowsError(try empty.setClosed(true))
        try empty.configure(currency: " eur ", target: 5000)
        XCTAssertEqual(empty.currency, "EUR")
        XCTAssertThrowsError(try empty.configure(currency: "EU", target: 5000))

        var value = try sample()
        let before = value
        XCTAssertThrowsError(try value.configure(currency: "EUR", target: 5000))
        XCTAssertThrowsError(try value.saveTier(PodcastCrowdfundingTier(title: "sticker")))
        XCTAssertThrowsError(try value.savePledge(PodcastCrowdfundingPledge(supporter: " ", amount: 100)))
        XCTAssertThrowsError(try value.savePledge(PodcastCrowdfundingPledge(supporter: "Sam", amount: 500, tierID: value.tiers[0].id)))
        XCTAssertThrowsError(try value.savePledge(PodcastCrowdfundingPledge(supporter: "Sam", amount: 500, tierID: UUID())))
        XCTAssertThrowsError(try value.saveGoal(PodcastCrowdfundingGoal(title: "Outside", start: 90, end: 110)))
        XCTAssertEqual(value, before)

        try value.setClosed(true)
        XCTAssertThrowsError(try value.savePledge(PodcastCrowdfundingPledge(supporter: "Sam")))
        XCTAssertThrowsError(try value.removeGoal(value.goals[0].id))
        XCTAssertThrowsError(try value.replaceAudio(with: tracks[1], removeOutOfRange: true))
        try value.setStatus(value.pledges[1].id, to: .received)
        XCTAssertEqual(value.received, 3500)
        try value.setClosed(false)
        XCTAssertFalse(value.closed)
    }

    func testTransferCreditsAndAudioReplacement() throws {
        var value = try sample()
        let anonymous = PodcastCrowdfundingPledge(supporter: "Hidden Listener", amount: 500, anonymous: true)
        try value.savePledge(anonymous)
        try value.setStatus(anonymous.id, to: .received)
        XCTAssertEqual(value.publicCredits(), "Mina\nAnonymous supporter")
        XCTAssertTrue(String(decoding: value.csvData(), as: UTF8.self).contains("\"Mina\",\"USD\",\"15.00\""))

        let data = try value.documentData()
        var target = try PodcastCrowdfundingProject(name: "Target", track: tracks[0])
        try target.importDocument(data, replacing: false)
        XCTAssertEqual(target.pledges.count, 3)
        XCTAssertEqual(target.pledges[0].tierID, target.tiers[0].id)
        XCTAssertNotEqual(target.tiers[0].id, value.tiers[0].id)
        let imported = target
        XCTAssertThrowsError(try target.importDocument(data, replacing: false))
        XCTAssertEqual(target, imported)

        var other = try PodcastCrowdfundingProject(name: "Other", track: tracks[0])
        try other.configure(currency: "EUR", target: 1000)
        XCTAssertThrowsError(try other.importDocument(data, replacing: false))
        try other.importDocument(data, replacing: true)
        XCTAssertEqual(other.currency, "USD")

        var broken = try ListenerEntryValidation.decode(PodcastCrowdfundingDocument.self, from: data)
        broken.tiers = []
        let brokenData = try ListenerEntryValidation.encode(broken)
        XCTAssertThrowsError(try target.importDocument(brokenData, replacing: true))
        XCTAssertEqual(target, imported)

        try value.replaceAudio(with: tracks[1], removeOutOfRange: true)
        XCTAssertEqual(value.goals.map { $0.title }, ["Early bonus"])
        XCTAssertEqual(value.pledges.count, 3)
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let initial = try sample()
        let id = try XCTUnwrap(model.add(try PodcastCrowdfundingProject(name: "Saved", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let data = try initial.documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.setClosed(true) })
        XCTAssertNotEqual(model.state, savedState)
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastCrowdfundingModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastCrowdfundingProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastCrowdfundingProject.self, from: encoded), try project())

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        object["version"] = 1
        object["format"] = "another-format"
        let wrongFormat = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(wrongFormat, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.play(id))
        model.stop()

        var damaged = try project()
        damaged.id = UUID()
        damaged.goals[0].end = 1000
        let readableObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try project()))
        let damagedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(damaged))
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.setClosed(true) })
        XCTAssertEqual(try Data(contentsOf: storeURL), mixed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(model.state.projects.map { $0.id }, [id])

        try Data("[]".utf8).write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastCrowdfundings.add(initial))
        let saved = try StudyFileStore<AudioProjectState<PodcastCrowdfundingProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-crowdfunding.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, initial)
        XCTAssertThrowsError(try PodcastCrowdfundingProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastCrowdfundingProject(name: " ", track: tracks[0]))
    }
}
