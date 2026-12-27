import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastTravelPlannerModelTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var player: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-travel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("episode.mp3"), title: "City Stories", album: "Travel Hour", duration: 1_200, kind: .podcast)
        player = PlayerViewModel(
            library: [episode],
            controller: PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        player.podcastTravelPlanner.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: episode.id))
        player.podcastTravelPlanner.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastTravelState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("travel.json"))
    }

    @discardableResult
    private func createPlace(_ title: String = "City Museum") throws -> UUID {
        let travel = player.podcastTravelPlanner
        XCTAssertTrue(travel.beginNew(trackID: episode.id, timeText: nil))
        travel.draft?.title = title
        travel.draft?.city = "Seoul"
        travel.costText = "25"
        XCTAssertTrue(travel.saveDraft())
        return try XCTUnwrap(travel.selectedID)
    }

    @discardableResult
    private func createTrip(currency: String = "USD") throws -> UUID {
        let travel = player.podcastTravelPlanner
        travel.beginTrip()
        travel.tripDraft?.title = "Weekend"
        travel.tripDraft?.currency = currency
        travel.budgetText = "200"
        XCTAssertTrue(travel.saveTripDraft())
        return try XCTUnwrap(travel.selectedTripID)
    }

    func testCapturePersistAndPlayback() throws {
        let travel = player.podcastTravelPlanner
        XCTAssertTrue(player.seek(to: 60))
        let id = try createPlace()
        XCTAssertEqual(travel.selected?.estimatedCost, 25)
        XCTAssertEqual(travel.selected?.sources.first?.timestamp, 60)
        let restored = PodcastTravelPlannerModel()
        restored.attach(store())
        XCTAssertEqual(restored.saved, travel.saved)
        XCTAssertEqual(restored.selectedID, id)
        XCTAssertTrue(player.seek(to: 0))
        XCTAssertTrue(travel.play(try XCTUnwrap(travel.selected?.sources.first)))
        XCTAssertEqual(player.currentTime, 60, accuracy: 0.01)
        XCTAssertFalse(travel.play(PodcastGlossarySource(trackID: UUID(), episodeTitle: "Missing", show: "", timestamp: 0)))
    }

    func testInvalidDraftsAndReferences() throws {
        let travel = player.podcastTravelPlanner
        XCTAssertFalse(travel.beginNew(trackID: nil, timeText: "0"))
        XCTAssertFalse(travel.beginNew(trackID: episode.id, timeText: "40:00"))
        XCTAssertTrue(travel.beginNew(trackID: episode.id, timeText: "1:00"))
        travel.draft?.title = "Park"
        travel.draft?.city = "Seoul"
        travel.costText = "-1"
        XCTAssertFalse(travel.saveDraft())
        XCTAssertTrue(travel.saved.items.isEmpty)
        XCTAssertTrue(travel.addReference(trackID: episode.id, timeText: "2:00"))
        XCTAssertFalse(travel.addReference(trackID: episode.id, timeText: "2:00"))
        let first = try XCTUnwrap(travel.draft?.sources.first?.id)
        XCTAssertTrue(travel.removeReference(first))
        XCTAssertFalse(travel.removeReference(try XCTUnwrap(travel.draft?.sources.first?.id)))
        travel.costText = "0"
        XCTAssertTrue(travel.saveDraft())

        travel.beginTrip()
        XCTAssertTrue(travel.isEditing)
        XCTAssertFalse(travel.saveTripDraft())
        XCTAssertFalse(travel.beginNew(trackID: episode.id, timeText: "0"))
        travel.cancelDraft()
        XCTAssertFalse(travel.isEditing)
        XCTAssertTrue(travel.saved.trips.isEmpty)
    }

    func testTripSchedulingEditingAndUndo() throws {
        let travel = player.podcastTravelPlanner
        let first = try createPlace()
        let second = try createPlace("River Park")
        XCTAssertFalse(travel.beginStop(placeID: first, tripID: nil))
        let trip = try createTrip(currency: "KRW")
        XCTAssertTrue(travel.beginStop(placeID: first, tripID: trip))
        XCTAssertEqual(travel.stopCostText, "0.0")
        travel.stopCostText = "10000"
        XCTAssertTrue(travel.saveStopDraft())
        let stop = try XCTUnwrap(travel.saved.stops.first)

        XCTAssertTrue(travel.beginStop(placeID: second, tripID: trip))
        XCTAssertEqual(travel.stopDraft?.start, stop.end.addingTimeInterval(900))
        travel.stopDraft?.start = stop.start
        XCTAssertFalse(travel.saveStopDraft())
        XCTAssertNotNil(travel.stopDraft)
        XCTAssertTrue(travel.findFreeTime(travelMinutes: 30))
        XCTAssertEqual(travel.stopDraft?.start, stop.end.addingTimeInterval(1_800))
        XCTAssertTrue(travel.saveStopDraft())

        travel.editStop(stop.id)
        XCTAssertTrue(travel.findFreeTime(travelMinutes: 0))
        XCTAssertEqual(travel.stopDraft?.start, stop.start)
        travel.stopDraft?.reservation = "Confirmed"
        XCTAssertTrue(travel.saveStopDraft())

        XCTAssertTrue(travel.merge(second, into: first))
        XCTAssertEqual(travel.saved.items.count, 1)
        XCTAssertTrue(travel.change("Deleted trip") { try $0.removeTrip(trip) })
        XCTAssertNil(travel.selectedTripID)
        XCTAssertTrue(travel.undo())
        XCTAssertEqual(travel.saved.stops.count, 2)
        XCTAssertEqual(try store().load(), travel.saved)
    }

    func testExportsAndRestore() throws {
        let travel = player.podcastTravelPlanner
        let calendar = directory.appendingPathComponent("trip.ics")
        XCTAssertFalse(travel.export(to: calendar, format: .calendar))
        let place = try createPlace()
        let trip = try createTrip()
        XCTAssertTrue(travel.beginStop(placeID: place, tripID: trip))
        XCTAssertTrue(travel.saveStopDraft())
        XCTAssertTrue(travel.export(to: calendar, format: .calendar))
        XCTAssertTrue(try String(contentsOf: calendar, encoding: .utf8).contains("SUMMARY:City Museum"))
        let markdown = directory.appendingPathComponent("trip.md")
        XCTAssertTrue(travel.export(to: markdown, format: .itinerary))
        XCTAssertTrue(try String(contentsOf: markdown, encoding: .utf8).contains("Weekend"))
        XCTAssertTrue(travel.export(to: markdown, format: .markdown))
        let backup = directory.appendingPathComponent("backup.json")
        XCTAssertTrue(travel.export(to: backup, format: .backup))
        XCTAssertFalse(travel.export(to: store().fileURL, format: .backup))
        XCTAssertTrue(travel.change("Deleted") { try $0.remove(place) })
        XCTAssertTrue(travel.restoreBackup(from: backup))
        XCTAssertEqual(travel.saved.items.first?.id, place)
        try Data("bad".utf8).write(to: backup)
        XCTAssertFalse(travel.restoreBackup(from: backup))
        XCTAssertEqual(travel.saved.items.count, 1)
    }

    func testCorruptFileRecovery() throws {
        let travel = player.podcastTravelPlanner
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: store().fileURL)
        travel.attach(store())
        XCTAssertTrue(travel.loadFailed)
        XCTAssertFalse(travel.beginNew(trackID: episode.id, timeText: "0"))
        travel.beginTrip()
        XCTAssertNil(travel.tripDraft)
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(travel.recover())
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        _ = try createPlace()
    }

    func testSaveFailurePreservesDraft() throws {
        let travel = player.podcastTravelPlanner
        let id = try createPlace()
        let before = travel.saved
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: true)
        travel.beginEditing(id)
        travel.draft?.title = "Changed"
        XCTAssertFalse(travel.saveDraft())
        XCTAssertEqual(travel.saved, before)
        XCTAssertEqual(travel.draft?.title, "Changed")
        XCTAssertNotNil(travel.errorText)
    }
}
