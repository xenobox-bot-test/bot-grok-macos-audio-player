import XCTest
@testable import AudioPlayerCore

final class EpisodeSeriesTrackerTests: XCTestCase {
    func testCreateAddRemoveAndMoveTrackValidation() {
        let t1 = UUID()
        let t2 = UUID()
        let t3 = UUID()

        XCTAssertEqual(
            EpisodeSeriesAnalyzer.createArc(name: "   ", trackIDs: [t1], existing: []),
            .failure(.emptyName)
        )
        XCTAssertEqual(
            EpisodeSeriesAnalyzer.createArc(name: "Arc 1", trackIDs: [], existing: []),
            .failure(.notEnoughTracks)
        )

        guard case .success(let arc) = EpisodeSeriesAnalyzer.createArc(name: "Deep Space", trackIDs: [t1, t2], existing: []) else {
            return XCTFail("Expected created arc")
        }

        XCTAssertEqual(
            EpisodeSeriesAnalyzer.createArc(name: "deep space", trackIDs: [t3], existing: [arc]),
            .failure(.duplicateName)
        )

        XCTAssertEqual(
            EpisodeSeriesAnalyzer.addTrack(t1, to: arc.id, in: [arc]),
            .failure(.trackAlreadyInArc)
        )

        guard case .success(let withThree) = EpisodeSeriesAnalyzer.addTrack(t3, to: arc.id, in: [arc]) else {
            return XCTFail("Expected addTrack to succeed")
        }
        XCTAssertEqual(withThree[0].trackIDs, [t1, t2, t3])

        guard case .success(let moved) = EpisodeSeriesAnalyzer.moveTrack(in: arc.id, from: 2, to: 0, arcs: withThree) else {
            return XCTFail("Expected moveTrack to succeed")
        }
        XCTAssertEqual(moved[0].trackIDs, [t3, t1, t2])

        guard case .success(let removed) = EpisodeSeriesAnalyzer.removeTrack(t1, from: arc.id, in: moved) else {
            return XCTFail("Expected removeTrack to succeed")
        }
        XCTAssertEqual(removed[0].trackIDs, [t3, t2])
    }

    func testDetectMultiPartSuggestionsParsesPartPatternsAndOrdersSequentially() {
        let p2 = UUID()
        let p1 = UUID()
        let p3 = UUID()
        let standalone = UUID()

        let inputs = [
            SeriesTrackInput(trackID: p2, title: "Supernova in the East - Part 2", showKey: "album:hh", showName: "Hardcore History", duration: 3600),
            SeriesTrackInput(trackID: p1, title: "Supernova in the East - Part 1", showKey: "album:hh", showName: "Hardcore History", duration: 3600),
            SeriesTrackInput(trackID: p3, title: "Supernova in the East - Part 3", showKey: "album:hh", showName: "Hardcore History", duration: 3600),
            SeriesTrackInput(trackID: standalone, title: "Standalone Special", showKey: "album:hh", showName: "Hardcore History", duration: 1800)
        ]

        let suggestions = EpisodeSeriesAnalyzer.detectMultiPartSuggestions(inputs: inputs, existingArcs: [])
        XCTAssertEqual(suggestions.count, 1)
        XCTAssertEqual(suggestions[0].suggestedName, "Supernova in the East")
        XCTAssertEqual(suggestions[0].trackIDs, [p1, p2, p3])
    }

    func testProgressComputationAndEffectiveRemainingTime() {
        let t1 = UUID()
        let t2 = UUID()
        let t3 = UUID()
        let missingID = UUID()
        let arc = EpisodeSeriesArc(name: "Compiler Series", trackIDs: [t1, t2, t3, missingID])

        let inputs: [UUID: SeriesTrackInput] = [
            t1: SeriesTrackInput(trackID: t1, title: "Ep 1", showKey: "k", showName: "Show", duration: 1200, playbackRate: 1.0, status: .played),
            t2: SeriesTrackInput(trackID: t2, title: "Ep 2", showKey: "k", showName: "Show", duration: 1200, playbackRate: 2.0, status: .inProgress),
            t3: SeriesTrackInput(trackID: t3, title: "Ep 3", showKey: "k", showName: "Show", duration: 1200, playbackRate: 1.0, status: .unplayed)
        ]

        let summary = EpisodeSeriesAnalyzer.progress(for: arc, inputsByID: inputs)
        XCTAssertEqual(summary.totalEpisodes, 3)
        XCTAssertEqual(summary.completedEpisodes, 1)
        XCTAssertEqual(summary.inProgressEpisodes, 1)
        XCTAssertEqual(summary.unplayedEpisodes, 1)
        XCTAssertEqual(summary.missingTrackCount, 1)
        XCTAssertEqual(summary.status, .inProgress)
        XCTAssertEqual(summary.nextTrackID, t2)
        XCTAssertEqual(summary.remainingTrackIDs, [t2, t3])
        XCTAssertEqual(summary.remainingSeconds, 1800, accuracy: 0.01)
    }

    func testPreferencesCodableBackwardCompatibility() throws {
        let decoded = try JSONDecoder().decode(SeriesTrackerPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, SeriesTrackerPreferences.standard)
    }
}
