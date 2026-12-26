import XCTest
@testable import AudioPlayerCore

final class GuestDirectoryTests: XCTestCase {
    func testProfileCRUDValidationAndSafeMerge() throws {
        var profiles: [GuestProfile] = []
        if case .failure(let err) = GuestDirectoryAnalyzer.createProfile(name: "  ", existing: profiles) {
            XCTAssertEqual(err, .emptyPersonName)
        } else {
            return XCTFail("Expected emptyPersonName")
        }

        let jane = try GuestDirectoryAnalyzer.createProfile(name: "Jane Doe", bio: "iOS Architect", existing: profiles).get()
        profiles.append(jane)

        if case .failure(let err) = GuestDirectoryAnalyzer.createProfile(name: "jane doe", existing: profiles) {
            XCTAssertEqual(err, .duplicatePersonName("jane doe"))
        } else {
            return XCTFail("Expected duplicatePersonName")
        }

        let jDoe = try GuestDirectoryAnalyzer.createProfile(name: "J. Doe", bio: "Swift Author", existing: profiles).get()
        profiles.append(jDoe)

        let t1 = UUID()
        let t2 = UUID()
        profiles = try GuestDirectoryAnalyzer.addAppearance(profileID: jane.id, trackID: t1, role: .guest, topicNote: "Concurrency", profiles: profiles).get()
        if case .failure(let err) = GuestDirectoryAnalyzer.addAppearance(profileID: jane.id, trackID: t1, role: .guest, profiles: profiles) {
            XCTAssertEqual(err, .duplicateAppearance)
        } else {
            return XCTFail("Expected duplicateAppearance")
        }
        profiles = try GuestDirectoryAnalyzer.addAppearance(profileID: jDoe.id, trackID: t1, role: .guest, profiles: profiles).get()
        profiles = try GuestDirectoryAnalyzer.addAppearance(profileID: jDoe.id, trackID: t2, role: .panelist, profiles: profiles).get()
        profiles[1].isFavorite = true

        if case .failure(let err) = GuestDirectoryAnalyzer.mergeProfiles(sourceID: jane.id, into: jane.id, profiles: profiles) {
            XCTAssertEqual(err, .cannotMergeSameProfile)
        } else {
            return XCTFail("Expected cannotMergeSameProfile")
        }

        let merged = try GuestDirectoryAnalyzer.mergeProfiles(sourceID: jDoe.id, into: jane.id, profiles: profiles).get()
        XCTAssertEqual(merged.count, 1)
        XCTAssertTrue(merged[0].isFavorite)
        XCTAssertEqual(merged[0].appearances.count, 2)
        XCTAssertTrue(merged[0].bio?.contains("Swift Author") == true)
    }

    func testAutoDetectionSummariesFilteringAndCodableRoundTrip() throws {
        let t1 = UUID()
        let t2 = UUID()
        let t3 = UUID()
        let items = [
            GuestDirectoryInputItem(trackID: t1, title: "Ep 12 - Swift Macros with Alex Kim", showKey: "s1", showName: "Swift Cast", duration: 1800, isPlayed: false),
            GuestDirectoryInputItem(trackID: t2, title: "Ep 45 - Guest: Alex Kim - Testing", showKey: "s2", showName: "Indie Dev", duration: 2400, isPlayed: true),
            GuestDirectoryInputItem(trackID: t3, title: "Hidden Ep with Sam Park", showKey: "s1", showName: "Swift Cast", duration: 900, isPlayed: false, isHidden: true)
        ]

        let suggestions = GuestDirectoryAnalyzer.detectSuggestions(from: items, existingProfiles: [])
        XCTAssertEqual(suggestions.count, 1)
        XCTAssertEqual(suggestions[0].personName, "Alex Kim")
        XCTAssertEqual(suggestions[0].trackIDs.count, 2)

        var profile = GuestProfile(name: "Alex Kim", bio: "Compiler Engineer", isFavorite: true)
        profile.appearances = [
            GuestAppearance(trackID: t1, role: .guest, topicNote: "Macros"),
            GuestAppearance(trackID: t2, role: .host)
        ]

        let summaries = GuestDirectoryAnalyzer.summaries(
            profiles: [profile],
            items: items,
            searchText: "swift",
            favoritesOnly: true,
            roleFilter: .guest,
            sortOrder: .mostAppearances
        )
        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries[0].totalAppearances, 1)
        XCTAssertEqual(summaries[0].unplayedTrackIDs, [t1])

        let markdown = GuestDirectoryAnalyzer.exportMarkdown(summaries: summaries, trackTitles: [t1: "Ep 12", t2: "Ep 45"])
        XCTAssertTrue(markdown.contains("Alex Kim"))
        XCTAssertTrue(markdown.contains("Macros"))

        let prefs = GuestDirectoryPreferences(profiles: [profile], sortOrder: .favoritesFirst, favoritesOnly: true, roleFilter: .guest)
        let data = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(GuestDirectoryPreferences.self, from: data)
        XCTAssertEqual(decoded, prefs)
    }
}
