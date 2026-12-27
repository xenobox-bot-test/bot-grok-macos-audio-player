import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewClipSegmentsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func fixture() -> (ReviewReplayState, ReviewAnnotationLocation, AudioTrack) {
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/segment-episode.mp3"), title: "Episode", duration: 300, kind: .podcast)
        var clip = ReviewReplayClip(
            title: "Long Discussion",
            source: PodcastGlossarySource(trackID: track.id, episodeTitle: track.title, show: "Show", timestamp: 20),
            notes: "Keep these notes",
            impact: 4,
            start: 20,
            end: 140
        )
        clip.tags = ["study"]
        clip.speed = 1.5
        clip.position = 90
        clip.status = .inProgress
        let playlist = ReviewReplayPlaylist(title: "Review", clips: [clip], createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [playlist]
        state.selectedID = playlist.id
        var cues = ReviewMemoryCueState()
        cues.cues = [ReviewMemoryCue(key: ReviewRecallKey(clip), text: "Main idea", updatedAt: now)]
        state.memoryCues = cues
        state.recallRecords = [ReviewRecallRecord(key: ReviewRecallKey(clip), schedule: ReviewRecallSchedule())]
        return (state, ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id), track)
    }

    func testEqualSplitPreservesMetadataCuesAndCurrentPosition() throws {
        var (state, location, track) = fixture()
        let request = ReviewSegmentRequest(start: 20, end: 140, mode: .equal, parts: 3, preserveRecall: true)
        let preview = try state.previewSegments(location: location, request: request, tracks: [track])
        try state.applySegments(preview, tracks: [track])
        let clips = state.playlists[0].clips
        XCTAssertEqual(clips.map(\.start), [20, 60, 100])
        XCTAssertEqual(clips.map(\.end), [60, 100, 140])
        XCTAssertEqual(clips[0].id, location.clipID)
        XCTAssertEqual(state.playlists[0].currentClipID, clips[1].id)
        XCTAssertTrue(clips.allSatisfy { $0.notes == "Keep these notes" && $0.tags == ["study"] && $0.speed == 1.5 })
        XCTAssertTrue(clips.allSatisfy { $0.status == .pending && $0.position == $0.start })
        for clip in clips {
            XCTAssertEqual(state.memoryCues?.cues.first(where: { $0.key == ReviewRecallKey(clip) })?.text, "Main idea")
            XCTAssertTrue(state.recallRecords?.contains(where: { $0.key == ReviewRecallKey(clip) }) == true)
        }
        XCTAssertNoThrow(try state.validate())
    }

    func testTrimAndCustomSplits() throws {
        var (state, location, track) = fixture()
        let trim = try state.previewSegments(
            location: location,
            request: ReviewSegmentRequest(start: 30, end: 120),
            tracks: [track]
        )
        try state.applySegments(trim, tracks: [track])
        let trimmed = state.playlists[0].clips[0]
        XCTAssertEqual(trimmed.start, 30)
        XCTAssertEqual(trimmed.source.timestamp, 30)
        XCTAssertFalse(state.recallRecords?.contains(where: { $0.key == ReviewRecallKey(trimmed) }) ?? false)

        let custom = try state.previewSegments(
            location: location,
            request: ReviewSegmentRequest(start: 30, end: 120, mode: .custom, splitPoints: [100, 50]),
            tracks: [track]
        )
        XCTAssertEqual(custom.changes[0].segments.map(\.duration), [20, 50, 20])
        let unchanged = try state.previewSegments(location: location, request: ReviewSegmentRequest(start: 30, end: 120), tracks: [track])
        XCTAssertTrue(unchanged.changes.isEmpty)
        XCTAssertThrowsError(try state.applySegments(unchanged, tracks: [track]))
    }

    func testInvalidRangesAndStalePreviewLeaveStateUnchanged() throws {
        var (state, location, track) = fixture()
        let before = state
        let invalid = [
            ReviewSegmentRequest(start: 140, end: 20),
            ReviewSegmentRequest(start: 20, end: 301),
            ReviewSegmentRequest(start: .nan, end: 100),
            ReviewSegmentRequest(start: 20, end: 140, mode: .equal, parts: 1),
            ReviewSegmentRequest(start: 20, end: 140, mode: .custom, splitPoints: [20]),
            ReviewSegmentRequest(start: 20, end: 140, mode: .custom, splitPoints: [50, 50]),
            ReviewSegmentRequest(start: 20, end: 140, mode: .custom, splitPoints: [50, 50.2]),
            ReviewSegmentRequest(start: 20, end: 140, mode: .maximumDuration, maximumSeconds: 1)
        ]
        for request in invalid {
            XCTAssertThrowsError(try state.previewSegments(location: location, request: request, tracks: [track]))
        }
        XCTAssertEqual(state, before)
        let preview = try state.previewSegments(location: location, request: ReviewSegmentRequest(start: 20, end: 140, mode: .equal), tracks: [track])
        state.playlists[0].clips[0].notes = "Changed elsewhere"
        let changed = state
        XCTAssertThrowsError(try state.applySegments(preview, tracks: [track]))
        XCTAssertEqual(state, changed)
    }

    func testPresetsAndBatchExpansionRespectEpisodeBounds() throws {
        var (state, location, track) = fixture()
        var preset = ReviewSegmentPreset(name: "  Context  ", mode: .maximumDuration, maximumSeconds: 60, expandBefore: 30, expandAfter: 200)
        try state.saveSegmentPreset(preset)
        XCTAssertEqual(state.segmentPresets?.first?.name, "Context")
        XCTAssertThrowsError(try state.saveSegmentPreset(ReviewSegmentPreset(name: "context")))
        preset.name = "Short Segments"
        preset.expandAfter = 10
        try state.saveSegmentPreset(preset)
        let preview = try state.previewSegmentPreset(locations: [location, location], preset: preset, tracks: [track])
        XCTAssertEqual(preview.changes.count, 1)
        XCTAssertEqual(preview.changes[0].segments.first?.start, 0)
        XCTAssertEqual(preview.changes[0].segments.last?.end, 150)
        XCTAssertTrue(preview.changes[0].segments.allSatisfy { $0.duration <= 60 })

        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded.segmentPresets, state.segmentPresets)
        try state.deleteSegmentPreset(preset.id)
        XCTAssertNil(state.segmentPresets)
        XCTAssertThrowsError(try state.deleteSegmentPreset(preset.id))
        let legacy = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        XCTAssertNil(legacy.segmentPresets)
        XCTAssertNoThrow(try legacy.validate())
    }

    func testDuplicateAndCapacityErrorsAreAtomic() throws {
        var (state, location, track) = fixture()
        let original = state.playlists[0].clips[0]
        let duplicate = ReviewReplayClip(title: "Existing", source: original.source, start: 20, end: 80)
        state.playlists[0].clips.append(duplicate)
        XCTAssertThrowsError(try state.previewSegments(
            location: location,
            request: ReviewSegmentRequest(start: 20, end: 140, mode: .equal),
            tracks: [track]
        ))
        state.playlists[0].clips = [original]
        for index in 1..<500 {
            state.playlists[0].clips.append(ReviewReplayClip(
                title: "Other \(index)",
                source: original.source,
                start: Double(200 + index),
                end: Double(201 + index)
            ))
        }
        let before = state
        XCTAssertThrowsError(try state.previewSegments(
            location: location,
            request: ReviewSegmentRequest(start: 20, end: 140, mode: .equal),
            tracks: []
        ))
        XCTAssertEqual(state, before)
    }
}
