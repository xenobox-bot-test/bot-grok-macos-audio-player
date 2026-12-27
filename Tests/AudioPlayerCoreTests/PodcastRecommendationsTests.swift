import Foundation
import XCTest
@testable import AudioPlayerCore

final class PodcastRecommendationsTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func track(_ title: String = "Space Science", album: String = "Science") -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/tmp/recommendation.mp3"), title: title, album: album, duration: 600, kind: .podcast)
    }

    private func fixture() throws -> (PodcastRecommendationState, PodcastRecommendationContact, PodcastRecommendation) {
        var state = PodcastRecommendationState()
        let contact = PodcastRecommendationContact(name: "Alex", interests: ["Science", "Space"])
        try state.saveContact(contact)
        let item = PodcastRecommendation(
            contactID: contact.id,
            source: try PodcastGlossarySource(track: track(), timestamp: 60),
            message: "A great explanation of orbit",
            createdAt: date
        )
        try state.save(item)
        return (state, contact, item)
    }

    func testContactsAreNormalizedAndUnique() throws {
        var state = PodcastRecommendationState()
        let contact = PodcastRecommendationContact(name: " Alex ", interests: ["Science", "science", ""], notes: " Friend ")
        try state.saveContact(contact)
        XCTAssertEqual(state.contacts.first?.name, "Alex")
        XCTAssertEqual(state.contacts.first?.interests, ["Science"])
        XCTAssertEqual(state.contacts.first?.notes, "Friend")
        XCTAssertThrowsError(try state.saveContact(PodcastRecommendationContact(name: "ALEX")))
        XCTAssertThrowsError(try state.saveContact(PodcastRecommendationContact(name: "")))
        XCTAssertEqual(state.contacts.count, 1)
        var edited = try XCTUnwrap(state.contacts.first)
        edited.name = "Alexander"
        try state.saveContact(edited)
        XCTAssertEqual(state.contacts.first?.name, "Alexander")
    }

    func testDuplicateAndMissingContactValidation() throws {
        var (state, _, item) = try fixture()
        let duplicate = PodcastRecommendation(contactID: item.contactID, source: item.source, message: "Again")
        XCTAssertThrowsError(try state.save(duplicate))
        var incoming = duplicate
        incoming.direction = .incoming
        XCTAssertNoThrow(try state.save(incoming))
        let missing = PodcastRecommendation(contactID: UUID(), source: item.source, message: "Unknown person")
        XCTAssertThrowsError(try state.save(missing))
        var empty = item
        empty.message = " "
        XCTAssertThrowsError(try state.save(empty))
        XCTAssertEqual(state.recommendations.count, 2)
    }

    func testExchangeFollowUpAndFeedbackLifecycle() throws {
        var (state, _, item) = try fixture()
        XCTAssertThrowsError(try state.recordFeedback(item.id, rating: 5, feedback: "", now: date))
        try state.markExchanged(item.id, now: date, followUpDays: 2)
        XCTAssertEqual(state.recommendations[0].status, .exchanged)
        XCTAssertFalse(state.recommendations[0].isDue(at: date))
        let due = date.addingTimeInterval(2 * 86_400)
        XCTAssertTrue(state.recommendations[0].isDue(at: due))
        try state.snooze(item.id, days: 1, now: due)
        XCTAssertEqual(state.recommendations[0].followUp, due.addingTimeInterval(86_400))
        XCTAssertThrowsError(try state.recordFeedback(item.id, rating: 6, feedback: "", now: due))
        XCTAssertEqual(state.recommendations[0].status, .exchanged)
        try state.recordFeedback(item.id, rating: 4, feedback: "Very interesting", now: due)
        XCTAssertEqual(state.recommendations[0].status, .discussed)
        XCTAssertNil(state.recommendations[0].followUp)
        XCTAssertEqual(state.recommendations[0].rating, 4)
        XCTAssertThrowsError(try state.snooze(item.id, days: 1, now: due))
        try state.reopen(item.id)
        XCTAssertEqual(state.recommendations[0].status, .planned)
        XCTAssertNil(state.recommendations[0].rating)
        XCTAssertEqual(state.recommendations[0].feedback, "")
        XCTAssertNoThrow(try state.validate())
    }

    func testDeclineAndCascadeDeletion() throws {
        var (state, contact, item) = try fixture()
        try state.decline(item.id, reason: "Already heard it")
        XCTAssertEqual(state.recommendations[0].status, .declined)
        XCTAssertEqual(state.recommendations[0].feedback, "Already heard it")
        XCTAssertThrowsError(try state.markExchanged(item.id, now: date, followUpDays: 1))
        XCTAssertThrowsError(try state.decline(item.id, reason: ""))
        try state.removeContact(contact.id)
        XCTAssertTrue(state.contacts.isEmpty)
        XCTAssertTrue(state.recommendations.isEmpty)
        XCTAssertThrowsError(try state.remove(item.id))
    }

    func testFilteringAndInterestSuggestions() throws {
        var (state, contact, item) = try fixture()
        let incoming = PodcastRecommendation(
            contactID: contact.id,
            source: try PodcastGlossarySource(track: track("Ancient Rome", album: "History"), timestamp: 0),
            message: "History lesson",
            direction: .incoming,
            message: "History lesson",
            followUp: date,
            createdAt: date.addingTimeInterval(-10)
        )
        try state.save(incoming)
        let due = state.filtered(query: "", contactID: nil, direction: nil, filter: .due, now: date)
        XCTAssertEqual(due.map(\.id), [incoming.id])
        XCTAssertEqual(state.filtered(query: "alex orbit", contactID: contact.id, direction: .outgoing, filter: .all, now: date).map(\.id), [item.id])
        XCTAssertTrue(state.filtered(query: "", contactID: UUID(), direction: nil, filter: .all, now: date).isEmpty)
        let used = AudioTrack(id: item.source.trackID, url: URL(fileURLWithPath: "/tmp/used.mp3"), title: "Space Science", duration: 600)
        let space = track("Space Travel", album: "Science")
        let biology = track("Biology", album: "Science")
        let history = track("Ancient Rome", album: "History")
        let suggestions = state.suggestions(for: contact.id, tracks: [biology, history, used, space])
        XCTAssertEqual(suggestions.map(\.id), [space.id, biology.id])
        XCTAssertEqual(suggestions.first?.matchedInterests, ["Science", "Space"])
    }

    func testMessagesReportsAndCoding() throws {
        let (state, _, item) = try fixture()
        let message = state.message(for: item)
        XCTAssertTrue(message.hasPrefix("Hi Alex,"))
        XCTAssertTrue(message.contains("Start at 1:00."))
        XCTAssertTrue(message.contains("A great explanation of orbit"))
        let report = state.report(state.recommendations)
        XCTAssertTrue(report.contains("Person: Alex"))
        XCTAssertTrue(report.contains("Status: Planned"))
        let data = try JSONEncoder().encode(state)
        XCTAssertEqual(try JSONDecoder().decode(PodcastRecommendationState.self, from: data), state)
        var invalid = state
        invalid.version = 2
        XCTAssertThrowsError(try invalid.validate())
        invalid = state
        invalid.contacts = []
        XCTAssertThrowsError(try invalid.validate())
    }
}
