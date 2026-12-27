import Foundation
import XCTest
@testable import AudioPlayerCore

final class PodcastPredictionsTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func prediction(_ title: String = "Solar capacity doubles", speaker: String = "Alex",
                            confidence: Int = 80, listener: Int? = nil, days: Double = 10,
                            track: UUID = UUID()) -> PodcastPrediction {
        PodcastPrediction(
            title: title, speaker: speaker, topic: "Energy", confidence: confidence,
            listenerConfidence: listener, deadline: date.addingTimeInterval(days * 86_400),
            sources: [PodcastGlossarySource(trackID: track, episodeTitle: "Future Hour", show: "Daily", timestamp: 65)],
            createdAt: date
        )
    }

    func testSaveValidationAndEditHistory() throws {
        var state = PodcastPredictionState()
        let first = prediction("  Solar capacity doubles  ")
        try state.save(first, now: date)
        XCTAssertEqual(state.items[0].title, "Solar capacity doubles")
        XCTAssertThrowsError(try state.save(prediction("SOLAR CAPACITY DOUBLES", speaker: "alex"), now: date))
        XCTAssertThrowsError(try state.save(prediction("Other", confidence: 101), now: date))
        XCTAssertThrowsError(try state.save(prediction("Other", listener: -1), now: date))
        XCTAssertThrowsError(try state.save(prediction("Other", speaker: " "), now: date))

        var edited = state.items[0]
        edited.confidence = 60
        edited.deadline = date.addingTimeInterval(20 * 86_400)
        try state.save(edited, now: date)
        XCTAssertEqual(state.items[0].updates.count, 2)
        XCTAssertEqual(state.items[0].confidence, 60)
        let stale = first
        try state.save(stale, now: date)
        XCTAssertEqual(state.items[0].updates.count, 4)
    }

    func testDueReviewsAndSnoozing() throws {
        var state = PodcastPredictionState()
        let item = prediction()
        try state.save(item, now: date)
        XCTAssertTrue(state.due(at: date).isEmpty)
        let deadline = item.deadline
        XCTAssertEqual(state.due(at: deadline).map(\.id), [item.id])
        XCTAssertThrowsError(try state.snooze(item.id, days: 0, now: deadline))
        try state.snooze(item.id, days: 7, now: deadline)
        XCTAssertTrue(state.due(at: deadline.addingTimeInterval(6 * 86_400)).isEmpty)
        XCTAssertEqual(state.due(at: deadline.addingTimeInterval(7 * 86_400)).count, 1)
        try state.clearSnooze(item.id, now: deadline)
        XCTAssertEqual(state.due(at: deadline).count, 1)
        try state.resolve(item.id, outcome: .correct, resolution: "Capacity doubled", now: deadline)
        XCTAssertTrue(state.due(at: deadline).isEmpty)
        XCTAssertThrowsError(try state.snooze(item.id, days: 1, now: deadline))
    }

    func testResolutionAndReopening() throws {
        var state = PodcastPredictionState()
        let item = prediction(listener: 30)
        try state.save(item, now: date)
        XCTAssertThrowsError(try state.resolve(item.id, outcome: .pending, resolution: "Unknown", now: date))
        XCTAssertThrowsError(try state.resolve(item.id, outcome: .correct, resolution: " ", now: date))
        try state.resolve(item.id, outcome: .incorrect, resolution: "  Grew by only 20%  ", now: date)
        let resolved = state.items[0]
        XCTAssertEqual(resolved.resolution, "Grew by only 20%")
        XCTAssertEqual(try XCTUnwrap(resolved.speakerBrierScore), 0.64, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(resolved.listenerBrierScore), 0.09, accuracy: 0.0001)
        XCTAssertThrowsError(try state.resolve(item.id, outcome: .correct, resolution: "Changed", now: date))

        try state.save(item, now: date)
        XCTAssertEqual(state.items[0].outcome, .incorrect)
        try state.reopen(item.id, now: date)
        XCTAssertEqual(state.items[0].outcome, .pending)
        XCTAssertNil(state.items[0].resolvedAt)
        XCTAssertNil(state.items[0].speakerBrierScore)
        XCTAssertEqual(state.items[0].updates.count, 2)
        XCTAssertThrowsError(try state.reopen(item.id, now: date))
    }

    func testSpeakerAndTopicScores() throws {
        var state = PodcastPredictionState()
        let a = prediction("A", confidence: 80, listener: 60)
        let b = prediction("B", speaker: "alex", confidence: 90)
        let c = prediction("C")
        let d = prediction("D", speaker: "Sam")
        for item in [a, b, c, d] { try state.save(item, now: date) }
        try state.resolve(a.id, outcome: .correct, resolution: "Yes", now: date)
        try state.resolve(b.id, outcome: .incorrect, resolution: "No", now: date)
        try state.resolve(c.id, outcome: .inconclusive, resolution: "No data", now: date)
        try state.setArchived(true, for: a.id, now: date)

        let alex = try XCTUnwrap(state.speakerScores.first { $0.id == "alex" })
        XCTAssertEqual(alex.total, 3)
        XCTAssertEqual(alex.correct, 1)
        XCTAssertEqual(alex.incorrect, 1)
        XCTAssertEqual(alex.inconclusive, 1)
        XCTAssertEqual(alex.accuracy, 0.5)
        XCTAssertEqual(try XCTUnwrap(alex.brierScore), (0.04 + 0.81) / 2, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(alex.pairedSpeakerBrierScore), 0.04, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(alex.listenerBrierScore), 0.16, accuracy: 0.0001)
        let sam = try XCTUnwrap(state.speakerScores.first { $0.id == "sam" })
        XCTAssertNil(sam.accuracy)
        XCTAssertEqual(state.topicScores.count, 1)
        XCTAssertEqual(state.topicScores[0].total, 4)
    }

    func testArchiveRenameUpdatesAndDelete() throws {
        var state = PodcastPredictionState()
        let a = prediction("A")
        let b = prediction("B")
        let c = prediction("C", speaker: "Sam")
        for item in [a, b, c] { try state.save(item, now: date) }
        XCTAssertThrowsError(try state.setArchived(true, for: a.id, now: date))
        XCTAssertThrowsError(try state.addUpdate(" ", to: a.id, now: date))
        try state.addUpdate("  New report  ", to: a.id, now: date)
        let update = try XCTUnwrap(state.items[0].updates.first)
        XCTAssertEqual(update.text, "New report")
        try state.removeUpdate(update.id, from: a.id)
        XCTAssertTrue(state.items[0].updates.isEmpty)

        try state.resolve(a.id, outcome: .correct, resolution: "Yes", now: date)
        XCTAssertEqual(try state.archiveResolved(now: date), 1)
        XCTAssertEqual(try state.archiveResolved(now: date), 0)
        XCTAssertEqual(try state.renameSpeaker("ALEX", to: "Sam", now: date), 2)
        XCTAssertEqual(state.speakers, ["Sam"])
        XCTAssertThrowsError(try state.renameSpeaker("Nobody", to: "Sam", now: date))
        try state.reopen(a.id, now: date)
        XCTAssertFalse(state.items[0].archived)
        try state.remove(a.id)
        XCTAssertEqual(state.items.count, 2)
        XCTAssertThrowsError(try state.remove(a.id))
    }

    func testFilteringSortingAndExports() throws {
        var state = PodcastPredictionState()
        let track = UUID()
        let a = prediction("Alpha", confidence: 40, days: 2, track: track)
        var b = prediction("=Beta", speaker: "Sam", confidence: 95, days: 1)
        b.topic = "Technology"
        let c = prediction("Gamma", confidence: 70, days: 3)
        try state.save(a, now: date)
        try state.save(b, now: date.addingTimeInterval(1))
        try state.save(c, now: date.addingTimeInterval(2))
        try state.resolve(c.id, outcome: .correct, resolution: "Confirmed, \"official\"", now: date.addingTimeInterval(3))

        var filter = PodcastPredictionFilter()
        XCTAssertEqual(state.filtered(filter, now: date).map(\.id), [b.id, a.id, c.id])
        filter.sort = .confidence
        XCTAssertEqual(state.filtered(filter, now: date).map(\.id), [b.id, c.id, a.id])
        filter.sort = .recent
        XCTAssertEqual(state.filtered(filter, now: date).first?.id, c.id)
        filter = PodcastPredictionFilter()
        filter.scope = .due
        XCTAssertEqual(state.filtered(filter, now: date.addingTimeInterval(86_400)).map(\.id), [b.id])
        filter = PodcastPredictionFilter()
        filter.query = "future alpha"
        filter.currentEpisode = track
        XCTAssertEqual(state.filtered(filter, now: date).map(\.id), [a.id])
        filter = PodcastPredictionFilter()
        filter.speaker = "sam"
        filter.topic = "technology"
        XCTAssertEqual(state.filtered(filter, now: date).map(\.id), [b.id])
        try state.setArchived(true, for: c.id, now: date)
        filter = PodcastPredictionFilter()
        filter.scope = .archived
        XCTAssertEqual(state.filtered(filter, now: date).map(\.id), [c.id])

        let csv = PodcastPredictionState.csv(state.items)
        XCTAssertTrue(csv.contains("\"'=Beta\""))
        XCTAssertTrue(csv.contains("\"Confirmed, \"\"official\"\"\""))
        let markdown = PodcastPredictionState.markdown(state.items)
        XCTAssertTrue(markdown.contains("## Alpha"))
        XCTAssertTrue(markdown.contains("Future Hour at 1:05"))
    }

    func testPersistenceAndInvalidData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StudyFileStore<PodcastPredictionState>(fileURL: directory.appendingPathComponent("predictions.json"))
        var state = PodcastPredictionState()
        try state.save(prediction(), now: date)
        try store.save(state)
        XCTAssertEqual(try store.load(), state)
        var invalid = state
        invalid.items[0].outcome = .correct
        XCTAssertThrowsError(try store.save(invalid))
        XCTAssertEqual(try store.load(), state)
        invalid = state
        invalid.version = 2
        XCTAssertThrowsError(try invalid.validate())
        invalid = state
        invalid.items.append(state.items[0])
        XCTAssertThrowsError(try invalid.validate())
    }
}
