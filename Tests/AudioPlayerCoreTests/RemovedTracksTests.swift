import XCTest
@testable import AudioPlayerCore

final class RemovedTracksTests: XCTestCase {
    private func track(_ name: String, kind: MediaKind = .podcast) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(name).mp3"), title: name, artist: "Host", album: "Daily Brief", duration: 600, kind: kind)
    }

    func testDefaultsAndSummary() {
        let log = RemovedTracksLog.standard
        XCTAssertTrue(log.isRecordingEnabled)
        XCTAssertEqual(log.historyLimit, 50)
        XCTAssertTrue(log.records.isEmpty)
        XCTAssertTrue(log.settingsAreDefault)
        XCTAssertEqual(log.summary, "0 removed tracks, Keeps 50")
        var paused = log
        paused.isRecordingEnabled = false
        XCTAssertEqual(paused.summary, "Not recording removals")
        let one = log.recordsRemoval(RemovedTrackRecord(track: track("One"), source: .queue, index: 0))
        XCTAssertEqual(one.summary, "1 removed track, Keeps 50")
        XCTAssertFalse(one.settingsAreDefault)
        XCTAssertEqual(RemovedTracksLog.normalizedLimit(1), 20)
        XCTAssertEqual(RemovedTracksLog.normalizedLimit(500), 200)
        XCTAssertEqual(RemovedTracksLog.normalizedLimit(100), 100)
    }

    func testRecordingHonorsTogglesAndLimitAndOrdersNewestFirst() {
        let base = Date(timeIntervalSince1970: 1000)
        var log = RemovedTracksLog(historyLimit: 20)
        for index in 0..<25 {
            log = log.recordsRemoval(RemovedTrackRecord(track: track("T\(index)"), source: .queue, index: index, removedAt: base.addingTimeInterval(Double(index))))
        }
        XCTAssertEqual(log.records.count, 20)
        XCTAssertEqual(log.records.first?.title, "T24")
        XCTAssertEqual(log.records.last?.title, "T5")

        var queueOff = RemovedTracksLog(recordsQueueRemovals: false)
        queueOff = queueOff.recordsRemoval(RemovedTrackRecord(track: track("Q"), source: .queue, index: 0))
        XCTAssertTrue(queueOff.records.isEmpty)
        queueOff = queueOff.recordsRemoval(RemovedTrackRecord(track: track("L"), source: .library, index: 0))
        XCTAssertEqual(queueOff.records.map(\.title), ["L"])

        var disabled = RemovedTracksLog(isRecordingEnabled: false)
        disabled = disabled.recordsRemoval(RemovedTrackRecord(track: track("X"), source: .library, index: 0))
        XCTAssertTrue(disabled.records.isEmpty)
    }

    func testFilteringSearchAndSource() {
        var log = RemovedTracksLog.standard
        log = log.recordsRemoval(RemovedTrackRecord(track: track("Morning News"), source: .queue, index: 1, removedAt: Date(timeIntervalSince1970: 10)))
        log = log.recordsRemoval(RemovedTrackRecord(track: track("Evening Song", kind: .music), source: .library, index: 0, removedAt: Date(timeIntervalSince1970: 20)))
        XCTAssertEqual(log.filtered(searchText: "", source: nil).map(\.title), ["Evening Song", "Morning News"])
        XCTAssertEqual(log.filtered(searchText: "morning", source: nil).map(\.title), ["Morning News"])
        XCTAssertEqual(log.filtered(searchText: "HOST", source: nil).count, 2)
        XCTAssertEqual(log.filtered(searchText: "", source: .library).map(\.title), ["Evening Song"])
        XCTAssertEqual(log.filtered(searchText: "song", source: .queue).count, 0)
        let removed = log.removing(recordIDs: [log.records[0].id])
        XCTAssertEqual(removed.records.map(\.title), ["Morning News"])
    }

    func testRecordRoundTripKeepsTrackFields() throws {
        let original = track("Round Trip")
        let record = RemovedTrackRecord(track: original, source: .library, index: 3, removedAt: Date(timeIntervalSince1970: 50))
        let decoded = try JSONDecoder().decode(RemovedTrackRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(decoded, record)
        XCTAssertEqual(decoded.track, original)
        XCTAssertEqual(decoded.track.id, original.id)
    }

    func testDecodingFallsBackAndSkipsInvalidRecords() throws {
        let json = #"{"historyLimit": 5, "recordsQueueRemovals": false, "records": [{"trackID": "\#(UUID().uuidString)", "url": "file:///lib/good.mp3", "source": "library", "index": -4, "kind": "podcast"}, "junk", {"title": "No id"}, {"trackID": "\#(UUID().uuidString)", "url": "file:///lib/next.mp3", "source": "weird"}]}"#
        let decoded = try JSONDecoder().decode(RemovedTracksLog.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.historyLimit, 20)
        XCTAssertFalse(decoded.recordsQueueRemovals)
        XCTAssertTrue(decoded.isRecordingEnabled)
        XCTAssertEqual(decoded.records.count, 2)
        XCTAssertEqual(decoded.records.first?.title, "good")
        XCTAssertEqual(decoded.records.first?.index, 0)
        XCTAssertEqual(decoded.records.first?.source, .library)
        XCTAssertEqual(decoded.records.last?.source, .queue)
        XCTAssertEqual(try JSONDecoder().decode(RemovedTracksLog.self, from: Data("{}".utf8)), .standard)
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("removed-tracks.json")
        let store = FileRemovedTracksStore(fileURL: fileURL)
        let missing = store.loadRemovedTracksWithRecovery()
        XCTAssertEqual(missing.log, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = RemovedTracksLog(restoresToOriginalPosition: false, historyLimit: 100).recordsRemoval(
            RemovedTrackRecord(track: track("Saved"), source: .queue, index: 2, removedAt: Date(timeIntervalSince1970: 5))
        )
        store.saveRemovedTracks(saved)
        XCTAssertEqual(store.loadRemovedTracksWithRecovery().log, saved)

        try Data("{ broken".utf8).write(to: fileURL)
        let recovered = store.loadRemovedTracksWithRecovery()
        XCTAssertEqual(recovered.log, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Removed Tracks history was corrupted and backed up to removed-tracks.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryRemovedTracksStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadRemovedTracksWithRecovery().recoveryWarning, "warn")
        memory.saveRemovedTracks(saved)
        XCTAssertEqual(memory.savedLog, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
