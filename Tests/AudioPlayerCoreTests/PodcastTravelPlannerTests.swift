import Foundation
import XCTest
@testable import AudioPlayerCore

final class PodcastTravelPlannerTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func source(_ track: UUID = UUID(), _ time: TimeInterval = 30) -> PodcastGlossarySource {
        PodcastGlossarySource(trackID: track, episodeTitle: "City Stories", show: "Travel Hour", timestamp: time)
    }

    private func place(_ title: String = "City Museum", city: String = "Seoul") -> PodcastTravelPlace {
        PodcastTravelPlace(title: title, city: city, country: "Korea", address: "1 Main Street",
                           category: .museum, estimatedCost: 20, sources: [source()], createdAt: date)
    }

    private func fixture() throws -> (PodcastTravelState, PodcastTravelPlace, PodcastTravelTrip) {
        var state = PodcastTravelState()
        let first = place()
        let trip = PodcastTravelTrip(title: "Seoul Weekend", start: date, end: date.addingTimeInterval(2 * 86_400), budget: 100)
        try state.save(first, now: date)
        try state.saveTrip(trip)
        return (state, first, trip)
    }

    func testPlaceValidationAndDuplicates() throws {
        var state = PodcastTravelState()
        let first = place("  City Museum  ")
        try state.save(first, now: date)
        XCTAssertEqual(state.items[0].title, "City Museum")
        XCTAssertThrowsError(try state.save(place("CITY MUSEUM", city: "seoul"), now: date))
        try state.save(place("City Museum", city: "Busan"), now: date)
        var invalid = place("Other")
        invalid.website = "javascript:alert(1)"
        XCTAssertThrowsError(try state.save(invalid, now: date))
        invalid.website = ""
        invalid.currency = "US"
        XCTAssertThrowsError(try state.save(invalid, now: date))
        invalid.currency = "USD"
        invalid.estimatedCost = .nan
        XCTAssertThrowsError(try state.save(invalid, now: date))
        XCTAssertEqual(state.items.count, 2)
        let map = try XCTUnwrap(state.items[0].mapURL)
        XCTAssertEqual(map.host, "maps.apple.com")
        XCTAssertTrue(URLComponents(url: map, resolvingAgainstBaseURL: false)?.queryItems?.first?.value?.contains("City Museum") == true)
    }

    func testOverlapsBoundariesAndFreeTime() throws {
        var (state, first, trip) = try fixture()
        let stop = PodcastTravelStop(tripID: trip.id, placeID: first.id, start: date.addingTimeInterval(3_600), minutes: 60, cost: 20)
        try state.saveStop(stop)
        let before = state
        let overlapping = PodcastTravelStop(tripID: trip.id, placeID: first.id, start: date.addingTimeInterval(5_400), minutes: 30, cost: 0)
        XCTAssertThrowsError(try state.saveStop(overlapping))
        XCTAssertEqual(state, before)
        let outside = PodcastTravelStop(tripID: trip.id, placeID: first.id, start: trip.end, minutes: 30, cost: 0)
        XCTAssertThrowsError(try state.saveStop(outside))
        let suggested = try state.suggestedStart(tripID: trip.id, after: date.addingTimeInterval(3_600), minutes: 30)
        XCTAssertEqual(suggested, stop.end.addingTimeInterval(900))
        let adjacent = PodcastTravelStop(tripID: trip.id, placeID: first.id, start: stop.end, minutes: 30, cost: 0)
        try state.saveStop(adjacent)
        XCTAssertEqual(state.itinerary(trip.id).count, 2)
        XCTAssertThrowsError(try state.suggestedStart(tripID: trip.id, after: trip.end.addingTimeInterval(-60), minutes: 30))
    }

    func testBudgetVisitsAndDeletion() throws {
        var (state, first, trip) = try fixture()
        let stop = PodcastTravelStop(tripID: trip.id, placeID: first.id, start: date, minutes: 60, cost: 120)
        try state.saveStop(stop)
        XCTAssertEqual(try state.summary(trip.id).remainingBudget, -20)
        try state.recordVisit(first.id, rating: 4, review: "  Excellent  ", stopID: stop.id, now: date)
        XCTAssertTrue(state.stops[0].completed)
        XCTAssertEqual(state.items[0].visits[0].review, "Excellent")
        XCTAssertEqual(state.items[0].averageRating, 4)
        XCTAssertThrowsError(try state.recordVisit(first.id, rating: 5, review: "", stopID: stop.id, now: date))
        XCTAssertThrowsError(try state.recordVisit(first.id, rating: 0, review: "", stopID: nil, now: date))
        var edited = first
        edited.notes = "Book ahead"
        try state.save(edited, now: date)
        XCTAssertEqual(state.items[0].visits.count, 1)
        let visit = try XCTUnwrap(state.items[0].visits.first)
        try state.removeVisit(visit.id, from: first.id)
        XCTAssertNil(state.items[0].averageRating)
        try state.remove(first.id)
        XCTAssertTrue(state.stops.isEmpty)
        XCTAssertEqual(state.trips.count, 1)
        try state.removeTrip(trip.id)
        XCTAssertTrue(state.trips.isEmpty)
    }

    func testTripChangesAndCurrencyProtection() throws {
        var (state, first, trip) = try fixture()
        let stop = PodcastTravelStop(tripID: trip.id, placeID: first.id, start: date, minutes: 60, cost: 20)
        try state.saveStop(stop)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        try state.shiftTrip(trip.id, days: 2, calendar: calendar)
        XCTAssertEqual(state.trips[0].start, date.addingTimeInterval(2 * 86_400))
        XCTAssertEqual(state.stops[0].start, date.addingTimeInterval(2 * 86_400))
        var changed = state.trips[0]
        changed.currency = "KRW"
        XCTAssertThrowsError(try state.saveTrip(changed))
        changed.currency = "USD"
        changed.start = changed.start.addingTimeInterval(7_200)
        XCTAssertThrowsError(try state.saveTrip(changed))
        try state.removeStop(stop.id)
        changed.start = state.trips[0].start
        changed.currency = "krw"
        try state.saveTrip(changed)
        XCTAssertEqual(state.trips[0].currency, "KRW")
    }

    func testMergeMovesReferencesVisitsAndStops() throws {
        var (state, first, trip) = try fixture()
        var second = place("Museum Downtown")
        second.notes = "Closed Mondays"
        try state.save(second, now: date)
        try state.recordVisit(second.id, rating: 5, review: "", stopID: nil, now: date)
        let stop = PodcastTravelStop(tripID: trip.id, placeID: second.id, start: date, minutes: 30, cost: 0)
        try state.saveStop(stop)
        XCTAssertThrowsError(try state.merge(first.id, into: first.id, now: date))
        try state.merge(second.id, into: first.id, now: date)
        XCTAssertEqual(state.items.count, 1)
        XCTAssertEqual(state.items[0].sources.count, 2)
        XCTAssertEqual(state.items[0].visits.count, 1)
        XCTAssertEqual(state.items[0].notes, "Closed Mondays")
        XCTAssertEqual(state.stops[0].placeID, first.id)
    }

    func testFilteringAndExports() throws {
        var (state, first, trip) = try fixture()
        var cafe = place("Blue Cafe", city: "Busan")
        cafe.category = .cafe
        try state.save(cafe, now: date)
        try state.recordVisit(cafe.id, rating: 3, review: "", stopID: nil, now: date)
        var filter = PodcastTravelFilter()
        XCTAssertEqual(state.filtered(filter).map(\.id), [cafe.id, first.id])
        filter.query = "seoul museum"
        XCTAssertEqual(state.filtered(filter).map(\.id), [first.id])
        filter = PodcastTravelFilter()
        filter.unvisitedOnly = true
        filter.currentEpisode = first.sources[0].trackID
        XCTAssertEqual(state.filtered(filter).map(\.id), [first.id])
        filter = PodcastTravelFilter()
        filter.city = "busan"
        filter.category = .cafe
        XCTAssertEqual(state.filtered(filter).map(\.id), [cafe.id])

        XCTAssertThrowsError(try state.calendarExport(tripID: trip.id, now: date))
        let stop = PodcastTravelStop(tripID: trip.id, placeID: first.id, start: date, minutes: 60, cost: 20,
                                     reservation: "Table 2; ask for Kim, please\n" + String(repeating: "예약", count: 40))
        try state.saveStop(stop)
        let calendar = try state.calendarExport(tripID: trip.id, now: date)
        XCTAssertTrue(calendar.hasPrefix("BEGIN:VCALENDAR\r\n"))
        XCTAssertTrue(calendar.contains("DTSTART:" + PodcastTravelText.calendarDate(date)))
        XCTAssertTrue(calendar.contains("LOCATION:1 Main Street\\, Seoul\\, Korea"))
        let unfolded = calendar.replacingOccurrences(of: "\r\n ", with: "")
        XCTAssertTrue(unfolded.contains("Table 2\\; ask for Kim\\, please\\n"))
        for line in calendar.components(separatedBy: "\r\n") {
            XCTAssertLessThanOrEqual(line.utf8.count, 75)
        }
        XCTAssertTrue(state.markdown(places: [], tripID: trip.id).contains("City Museum"))
        XCTAssertTrue(state.markdown(places: [first], tripID: nil).contains("City Stories at 0:30"))
    }

    func testPersistenceAndBrokenReferences() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StudyFileStore<PodcastTravelState>(fileURL: directory.appendingPathComponent("travel.json"))
        var (state, first, trip) = try fixture()
        try state.saveStop(PodcastTravelStop(tripID: trip.id, placeID: first.id, start: date, minutes: 60, cost: 20))
        try store.save(state)
        XCTAssertEqual(try store.load(), state)
        var invalid = state
        invalid.trips = []
        XCTAssertThrowsError(try store.save(invalid))
        XCTAssertEqual(try store.load(), state)
        invalid = state
        invalid.version = 2
        XCTAssertThrowsError(try invalid.validate())
    }
}
