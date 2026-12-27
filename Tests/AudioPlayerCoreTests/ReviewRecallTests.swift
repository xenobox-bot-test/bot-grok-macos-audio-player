import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewRecallTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func clip(_ title: String, start: TimeInterval = 10, end: TimeInterval = 40, track: UUID = UUID(), impact: Int? = nil) -> ReviewReplayClip {
        ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: track, episodeTitle: "Episode", show: "Show", timestamp: start),
            impact: impact,
            start: start,
            end: end
        )
    }

    private func state(_ clips: [ReviewReplayClip]) -> ReviewReplayState {
        var state = ReviewReplayState()
        let playlist = ReviewReplayPlaylist(title: "Review", clips: clips, createdAt: date)
        state.playlists = [playlist]
        state.selectedID = playlist.id
        return state
    }

    func testInitialRatingsScheduleDistinctIntervals() throws {
        let initial = ReviewRecallSchedule()
        let expected: [(ReviewRecallRating, TimeInterval)] = [
            (.again, 600), (.hard, 86_400), (.good, 3 * 86_400), (.easy, 7 * 86_400)
        ]
        for (rating, delay) in expected {
            let result = try initial.rated(rating, at: date)
            XCTAssertEqual(result.dueAt, date.addingTimeInterval(delay))
            XCTAssertEqual(result.reviewCount, 1)
            XCTAssertEqual(result.history.first?.rating, rating)
            try result.validate()
        }
    }

    func testSuccessfulRecallExpandsIntervalsAndForgettingRestartsLearning() throws {
        let first = try ReviewRecallSchedule().rated(.good, at: date)
        let second = try first.rated(.good, at: try XCTUnwrap(first.dueAt))
        XCTAssertEqual(second.intervalDays, 8)
        let third = try second.rated(.good, at: try XCTUnwrap(second.dueAt))
        XCTAssertEqual(third.intervalDays, 20)
        XCTAssertEqual(third.successes, 3)

        let forgottenDate = try XCTUnwrap(third.dueAt)
        let forgotten = try third.rated(.again, at: forgottenDate)
        XCTAssertEqual(forgotten.intervalDays, 0)
        XCTAssertEqual(forgotten.successes, 0)
        XCTAssertEqual(forgotten.lapses, 1)
        XCTAssertEqual(forgotten.ease, 2.3, accuracy: 0.0001)
        XCTAssertEqual(forgotten.dueAt, forgottenDate.addingTimeInterval(600))
        let repeated = try forgotten.rated(.again, at: forgottenDate.addingTimeInterval(600))
        XCTAssertEqual(repeated.lapses, 1)
        XCTAssertEqual(try repeated.rated(.good, at: date).intervalDays, 3)
    }

    func testDifficultyChangesAndIntervalsRemainBounded() throws {
        var easy = ReviewRecallSchedule()
        var hard = ReviewRecallSchedule()
        for _ in 0..<30 {
            easy = try easy.rated(.easy, at: date)
            hard = try hard.rated(.hard, at: date)
        }
        XCTAssertEqual(easy.intervalDays, 365)
        XCTAssertEqual(easy.ease, 3.5, accuracy: 0.0001)
        XCTAssertEqual(hard.ease, 1.3, accuracy: 0.0001)
        XCTAssertEqual(easy.reviewCount, 30)
        XCTAssertEqual(easy.history.count, 20)
        try easy.validate()
        try hard.validate()

        let base = try ReviewRecallSchedule().rated(.good, at: date)
        let h = try base.rated(.hard, at: date)
        let g = try base.rated(.good, at: date)
        let e = try base.rated(.easy, at: date)
        XCTAssertLessThan(h.intervalDays, g.intervalDays)
        XCTAssertLessThan(g.intervalDays, e.intervalDays)
    }

    func testSnoozeSuspendAndResumePreserveLearning() throws {
        let learned = try ReviewRecallSchedule().rated(.good, at: date)
        let snoozed = try learned.snoozed(days: 2, at: date)
        XCTAssertEqual(snoozed.dueAt, date.addingTimeInterval(5 * 86_400))
        XCTAssertEqual(snoozed.intervalDays, learned.intervalDays)
        XCTAssertEqual(snoozed.reviewCount, 1)

        let later = date.addingTimeInterval(10 * 86_400)
        XCTAssertEqual(try learned.snoozed(days: 1, at: later).dueAt, later.addingTimeInterval(86_400))
        let suspended = learned.withSuspended(true)
        XCTAssertTrue(suspended.suspended)
        XCTAssertThrowsError(try suspended.snoozed(days: 1, at: date))
        XCTAssertEqual(suspended.withSuspended(false), learned)
        let now = try suspended.dueNow(at: date)
        XCTAssertFalse(now.suspended)
        XCTAssertEqual(now.dueAt, date)
        XCTAssertThrowsError(try learned.snoozed(days: 0, at: date))
        XCTAssertThrowsError(try learned.snoozed(days: 31, at: date))
    }

    func testQueuePrioritizesOverdueReviewsThenNewHighImpactClips() throws {
        let low = clip("Low", impact: 1)
        let high = clip("High", impact: 5)
        let recent = clip("Recent")
        let older = clip("Older")
        let future = clip("Future")
        let suspended = clip("Suspended")
        var value = state([low, high, recent, older, future, suspended])
        try value.updateRecall(ReviewRecallKey(recent)) { try $0.rated(.again, at: date.addingTimeInterval(-1_200)) }
        try value.updateRecall(ReviewRecallKey(older)) { try $0.rated(.again, at: date.addingTimeInterval(-3_600)) }
        try value.updateRecall(ReviewRecallKey(future)) { try $0.rated(.good, at: date) }
        try value.updateRecall(ReviewRecallKey(suspended)) { $0.withSuspended(true) }

        let items = value.recallItems()
        XCTAssertEqual(ReviewRecallPlanner.due(items, at: date).map { $0.clip.title }, ["Older", "Recent", "High", "Low"])
        XCTAssertEqual(ReviewRecallPlanner.upcoming(items, at: date).map { $0.clip.title }, ["Future"])
        let boundary = date.addingTimeInterval(3 * 86_400)
        XCTAssertTrue(ReviewRecallPlanner.due(items, at: boundary).contains { $0.clip.title == "Future" })
    }

    func testDuplicateMomentsShareScheduleAcrossPlaylists() throws {
        let track = UUID()
        let original = clip("Original", track: track)
        let duplicate = clip("Duplicate", track: track)
        let different = clip("Different", start: 50, end: 80, track: track)
        var value = state([original, different])
        value.playlists.append(ReviewReplayPlaylist(title: "Other", clips: [duplicate], createdAt: date))
        try value.updateRecall(ReviewRecallKey(duplicate)) { try $0.rated(.easy, at: date) }

        let items = value.recallItems()
        XCTAssertEqual(items.map { $0.clip.title }, ["Original", "Different"])
        XCTAssertEqual(value.recallSchedule(for: duplicate), value.recallSchedule(for: original))
        XCTAssertEqual(ReviewRecallPlanner.due(items, at: date).map { $0.clip.title }, ["Different"])

        value.playlists.removeAll()
        let replacement = ReviewReplayPlaylist(title: "Replacement", clips: [different], createdAt: date)
        value.playlists = [replacement]
        value.selectedID = replacement.id
        try value.updateRecall(ReviewRecallKey(different)) { try $0.rated(.hard, at: date) }
        XCTAssertEqual(value.recallRecords?.count, 1)
        XCTAssertThrowsError(try value.updateRecall(ReviewRecallKey(original)) { $0 })
    }

    func testSessionUsesSpeedAndSkipsUnavailableAndOversizedClips() throws {
        let long = clip("Long", start: 0, end: 180, impact: 5)
        let missing = clip("Missing", start: 0, end: 20, impact: 4)
        let short = clip("Short", start: 0, end: 60, impact: 3)
        let extra = clip("Extra", start: 0, end: 100, impact: 2)
        var value = state([long, missing, short, extra])
        value.playlists[0].speed = 2

        let session = ReviewRecallPlanner.session(value.recallItems(), at: date, minutes: 1) {
            $0.id != missing.id
        }
        XCTAssertEqual(session.items.map { $0.clip.title }, ["Short"])
        XCTAssertEqual(session.listeningTime, 30)
        XCTAssertEqual(session.unavailable, 1)
        XCTAssertEqual(session.excludedByLimit, 2)

        let unlimited = ReviewRecallPlanner.session(value.recallItems(), at: date, minutes: 0) { _ in true }
        XCTAssertEqual(unlimited.items.count, 4)
        XCTAssertEqual(unlimited.listeningTime, 180)
    }

    func testForecastGroupsCalendarDaysAndExcludesSuspendedClips() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 6, hour: 12)))
        let clips = (0..<5).map { clip("Clip \($0)") }
        var value = state(clips)
        try value.updateRecall(ReviewRecallKey(clips[1])) { try $0.rated(.again, at: noon) }
        try value.updateRecall(ReviewRecallKey(clips[2])) { try $0.rated(.good, at: noon) }
        try value.updateRecall(ReviewRecallKey(clips[3])) { try $0.rated(.easy, at: noon) }
        try value.updateRecall(ReviewRecallKey(clips[4])) { $0.withSuspended(true) }

        let days = ReviewRecallPlanner.forecast(value.recallItems(), at: noon, calendar: calendar)
        XCTAssertEqual(days.map(\.count), [2, 0, 0, 1, 0, 0, 0])
        XCTAssertEqual(days[0].listeningTime, 60)
        XCTAssertEqual(days[0].date, calendar.startOfDay(for: noon))
    }

    func testLegacyStateLoadsAndInvalidRecallDataIsRejected() throws {
        let savedClip = clip("Saved")
        let original = state([savedClip])
        let legacy = try JSONEncoder().encode(original)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        XCTAssertNil(object["recallRecords"])
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: legacy)
        XCTAssertEqual(decoded, original)
        XCTAssertTrue(try XCTUnwrap(decoded.recallItems().first).isNew)

        var changed = original
        try changed.updateRecall(ReviewRecallKey(savedClip)) { try $0.rated(.good, at: date) }
        let restored = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(restored, changed)
        try restored.validate()

        let duplicateRecord = try XCTUnwrap(changed.recallRecords?.first)
        changed.recallRecords?.append(duplicateRecord)
        XCTAssertThrowsError(try changed.validate())

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(restored)) as? [String: Any])
        var records = try XCTUnwrap(json["recallRecords"] as? [[String: Any]])
        var schedule = try XCTUnwrap(records[0]["schedule"] as? [String: Any])
        schedule["intervalDays"] = -1
        records[0]["schedule"] = schedule
        json["recallRecords"] = records
        let invalid = try JSONDecoder().decode(ReviewReplayState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertThrowsError(try invalid.validate())
    }
}
