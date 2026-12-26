import XCTest
@testable import AudioPlayerCore

final class SponsorSegmentTests: XCTestCase {
    func testValidateAndCreateRejectsInvalidShortExceedingAndOverlappingRanges() {
        let trackID = UUID()

        let invalid = SponsorSegmentEngine.validateAndCreateSegment(
            trackID: trackID,
            startTime: 100,
            endTime: 90,
            trackDuration: 600,
            category: .sponsor,
            existing: []
        )
        XCTAssertEqual(invalid, .failure(.invalidTimeRange))

        let tooShort = SponsorSegmentEngine.validateAndCreateSegment(
            trackID: trackID,
            startTime: 10,
            endTime: 10.4,
            trackDuration: 600,
            category: .sponsor,
            existing: []
        )
        XCTAssertEqual(tooShort, .failure(.durationTooShort(minimumSeconds: 1.0)))

        let exceeds = SponsorSegmentEngine.validateAndCreateSegment(
            trackID: trackID,
            startTime: 550,
            endTime: 650,
            trackDuration: 600,
            category: .outro,
            existing: []
        )
        XCTAssertEqual(exceeds, .failure(.exceedsTrackDuration(trackDuration: 600)))

        let first = SponsorSegmentEngine.validateAndCreateSegment(
            trackID: trackID,
            startTime: 60,
            endTime: 120,
            trackDuration: 600,
            category: .sponsor,
            label: "Mid-roll",
            existing: []
        )
        guard case .success(let seg1) = first else {
            return XCTFail("Expected valid segment")
        }

        let overlap = SponsorSegmentEngine.validateAndCreateSegment(
            trackID: trackID,
            startTime: 100,
            endTime: 150,
            trackDuration: 600,
            category: .promo,
            existing: [seg1]
        )
        XCTAssertEqual(overlap, .failure(.overlappingSegment))
    }

    func testDetectSegmentsFromChaptersMatchesKeywordsAndSkipsDuplicates() {
        let trackID = UUID()
        let chapters = [
            Chapter(trackID: trackID, title: "Intro & Welcome", startTime: 0),
            Chapter(trackID: trackID, title: "Main Topic", startTime: 45),
            Chapter(trackID: trackID, title: "Sponsor: CloudKit", startTime: 300),
            Chapter(trackID: trackID, title: "Deep Dive", startTime: 390),
            Chapter(trackID: trackID, title: "Promo & Outro", startTime: 1100)
        ]

        let detected = SponsorSegmentEngine.detectSponsorSegmentsFromChapters(
            trackID: trackID,
            trackDuration: 1200,
            chapters: chapters,
            keywords: ["sponsor", "promo", "intro"],
            existing: []
        )

        XCTAssertEqual(detected.count, 3)
        XCTAssertEqual(detected[0].category, .intro)
        XCTAssertEqual(detected[0].startTime, 0)
        XCTAssertEqual(detected[0].endTime, 45)
        XCTAssertEqual(detected[1].category, .sponsor)
        XCTAssertEqual(detected[1].startTime, 300)
        XCTAssertEqual(detected[1].endTime, 390)
        XCTAssertEqual(detected[2].category, .outro)
        XCTAssertEqual(detected[2].startTime, 1100)
        XCTAssertEqual(detected[2].endTime, 1200)

        let secondPass = SponsorSegmentEngine.detectSponsorSegmentsFromChapters(
            trackID: trackID,
            trackDuration: 1200,
            chapters: chapters,
            keywords: ["sponsor", "promo", "intro"],
            existing: detected
        )
        XCTAssertTrue(secondPass.isEmpty)
    }

    func testActiveSkipTargetEffectiveDurationAndTimestampParsing() {
        let trackID = UUID()
        let seg1 = SponsorSegment(trackID: trackID, startTime: 60, endTime: 120, category: .sponsor)
        let seg2 = SponsorSegment(trackID: trackID, startTime: 300, endTime: 360, category: .promo)
        let prefs = SponsorSkipPreferences(
            isAutoSkipEnabled: true,
            enabledCategories: [.sponsor],
            segments: [seg1, seg2]
        )

        XCTAssertEqual(SponsorSegmentEngine.activeSkipTarget(for: trackID, at: 75, preferences: prefs)?.id, seg1.id)
        XCTAssertNil(SponsorSegmentEngine.activeSkipTarget(for: trackID, at: 310, preferences: prefs))
        XCTAssertEqual(SponsorSegmentEngine.effectiveDuration(for: trackID, rawDuration: 600, preferences: prefs), 540, accuracy: 0.01)

        XCTAssertEqual(SponsorSegmentEngine.parseTimestamp("90"), 90)
        XCTAssertEqual(SponsorSegmentEngine.parseTimestamp("2:30"), 150)
        XCTAssertEqual(SponsorSegmentEngine.parseTimestamp("1:02:05"), 3725)
        XCTAssertNil(SponsorSegmentEngine.parseTimestamp("abc"))
        XCTAssertEqual(SponsorSegmentEngine.formatTimestamp(3725), "1:02:05")
    }

    func testPreferencesCodableBackwardCompatibility() throws {
        let emptyJSON = Data("{}".utf8)
        let decoded = try JSONDecoder().decode(SponsorSkipPreferences.self, from: emptyJSON)
        XCTAssertEqual(decoded, SponsorSkipPreferences.standard)
    }
}
