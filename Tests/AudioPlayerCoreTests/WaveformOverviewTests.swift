import XCTest
@testable import AudioPlayerCore

@MainActor
final class WaveformOverviewTests: XCTestCase {
    func testPeaksFollowLoudAndQuietSectionsOfTheSamples() {
        var samples = Array(repeating: Float(0.1), count: 40)
        for index in 20..<30 {
            samples[index] = 0.8
        }
        let peaks = WaveformAnalyzer.peaks(samples: samples, peakCount: 4)
        XCTAssertEqual(peaks.count, 4)
        XCTAssertEqual(peaks[0], 0.1, accuracy: 0.0001)
        XCTAssertEqual(peaks[1], 0.1, accuracy: 0.0001)
        XCTAssertEqual(peaks[2], 0.8, accuracy: 0.0001)
        XCTAssertEqual(peaks[3], 0.1, accuracy: 0.0001)
    }

    func testPeaksClampAboveFullScaleAndIgnoreNonFiniteSamples() {
        let peaks = WaveformAnalyzer.peaks(samples: [1.4, -1.8, .nan, .infinity, 0.2], peakCount: 1)
        XCTAssertEqual(peaks, [1])
    }

    func testEmptySamplesProduceSilentBuckets() {
        let peaks = WaveformAnalyzer.peaks(samples: [], peakCount: 3)
        XCTAssertEqual(peaks, [0, 0, 0])
    }

    func testPeakCountGrowsWithDurationAndStaysInsideLimits() {
        XCTAssertEqual(WaveformAnalyzer.peakCount(forDuration: 1), WaveformAnalyzer.minimumPeakCount)
        XCTAssertEqual(WaveformAnalyzer.peakCount(forDuration: 60), 240)
        XCTAssertEqual(WaveformAnalyzer.peakCount(forDuration: 20_000), WaveformAnalyzer.maximumPeakCount)
    }

    func testOverviewFromSamplesUsesSampleRateForDuration() {
        let overview = WaveformAnalyzer.overview(samples: Array(repeating: 0.5, count: 8_000), sampleRate: 8_000)
        XCTAssertEqual(overview.duration, 1, accuracy: 0.0001)
        XCTAssertFalse(overview.isSilent)
        XCTAssertEqual(overview.loudestPeak, 0.5, accuracy: 0.0001)
    }

    func testSilentOverviewIsDetected() {
        let overview = WaveformOverview(duration: 10, peaks: [0, 0, 0.00001])
        XCTAssertTrue(overview.isSilent)
    }

    func testFileOverviewReadsAmplitudeChangesFromAWAV() throws {
        let url = try writeToneWAV(quietFrames: 4_000, loudFrames: 4_000, sampleRate: 8_000)
        defer { try? FileManager.default.removeItem(at: url) }
        let overview = try WaveformAnalyzer.overview(fromFileAt: url)
        XCTAssertEqual(overview.duration, 1, accuracy: 0.02)
        XCTAssertGreaterThan(overview.peaks.count, 1)
        let firstHalf = overview.peaks.prefix(overview.peaks.count / 2)
        let secondHalf = overview.peaks.suffix(overview.peaks.count / 2)
        XCTAssertLessThan(firstHalf.max() ?? 1, 0.25)
        XCTAssertGreaterThan(secondHalf.max() ?? 0, 0.6)
    }

    func testMissingFileThrowsMissingFile() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("missing-waveform-\(UUID().uuidString).wav")
        XCTAssertThrowsError(try WaveformAnalyzer.overview(fromFileAt: url)) { error in
            XCTAssertEqual(error as? WaveformError, .missingFile)
        }
    }

    func testUnreadableFileThrowsUnreadableFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("broken-waveform-\(UUID().uuidString).wav")
        try Data("not audio".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try WaveformAnalyzer.overview(fromFileAt: url)) { error in
            XCTAssertEqual(error as? WaveformError, .unreadableFile)
        }
    }

    func testEntireTrackZoomShowsTheWholeDuration() {
        let range = WaveformLayout.visibleRange(duration: 600, playhead: 300, zoom: .entireTrack)
        XCTAssertEqual(range.start, 0)
        XCTAssertEqual(range.end, 600)
    }

    func testTwoMinuteZoomCentersOnThePlayhead() {
        let range = WaveformLayout.visibleRange(duration: 600, playhead: 300, zoom: .twoMinutes)
        XCTAssertEqual(range.start, 240, accuracy: 0.001)
        XCTAssertEqual(range.end, 360, accuracy: 0.001)
    }

    func testZoomNearTheStartStaysInsideTheTrack() {
        let range = WaveformLayout.visibleRange(duration: 600, playhead: 10, zoom: .thirtySeconds)
        XCTAssertEqual(range.start, 0, accuracy: 0.001)
        XCTAssertEqual(range.end, 30, accuracy: 0.001)
    }

    func testZoomNearTheEndStaysInsideTheTrack() {
        let range = WaveformLayout.visibleRange(duration: 600, playhead: 590, zoom: .thirtySeconds)
        XCTAssertEqual(range.start, 570, accuracy: 0.001)
        XCTAssertEqual(range.end, 600, accuracy: 0.001)
    }

    func testZoomWiderThanTheTrackFallsBackToTheEntireTrack() {
        let range = WaveformLayout.visibleRange(duration: 20, playhead: 5, zoom: .twoMinutes)
        XCTAssertEqual(range.start, 0)
        XCTAssertEqual(range.end, 20)
    }

    func testFractionMapsToTimeInsideTheVisibleRange() {
        let range = WaveformVisibleRange(start: 100, end: 200)
        XCTAssertEqual(WaveformLayout.time(atFraction: 0.25, in: range), 125, accuracy: 0.001)
        XCTAssertEqual(WaveformLayout.time(atFraction: -1, in: range), 100, accuracy: 0.001)
        XCTAssertEqual(WaveformLayout.time(atFraction: 2, in: range), 200, accuracy: 0.001)
        XCTAssertEqual(WaveformLayout.fraction(of: 150, in: range) ?? -1, 0.5, accuracy: 0.001)
        XCTAssertNil(WaveformLayout.fraction(of: 20, in: range))
    }

    func testResampledPeaksKeepTheLoudSectionInsideAZoomedRange() {
        var peaks = Array(repeating: Float(0.1), count: 100)
        for index in 50..<60 {
            peaks[index] = 0.9
        }
        let overview = WaveformOverview(duration: 100, peaks: peaks)
        let zoomed = overview.resampledPeaks(in: WaveformVisibleRange(start: 50, end: 60), count: 5)
        XCTAssertEqual(zoomed.count, 5)
        XCTAssertTrue(zoomed.allSatisfy { abs($0 - 0.9) < 0.0001 })
        let full = overview.resampledPeaks(in: WaveformVisibleRange(start: 0, end: 100), count: 10)
        XCTAssertEqual(full[0], 0.1, accuracy: 0.0001)
        XCTAssertEqual(full[5], 0.9, accuracy: 0.0001)
    }

    func testMarkersKeepOnlyChaptersAndBookmarksInsideTheVisibleRange() {
        let chapterID = UUID()
        let bookmarkID = UUID()
        let outsideID = UUID()
        let markers = WaveformLayout.markers(
            chapters: [
                (title: "Intro", time: 10, id: chapterID),
                (title: "Later", time: 400, id: outsideID)
            ],
            bookmarks: [
                (title: "Quote", time: 20, id: bookmarkID)
            ],
            in: WaveformVisibleRange(start: 0, end: 60)
        )
        XCTAssertEqual(markers.map(\.title), ["Intro", "Quote"])
        XCTAssertEqual(markers.map(\.kind), [.chapter, .bookmark])
    }

    func testPreferencesDecodeMissingAndUnknownValuesAsDefaults() throws {
        let decoded = try JSONDecoder().decode(WaveformPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, WaveformPreferences())
        let unknown = try JSONDecoder().decode(WaveformPreferences.self, from: Data(#"{"zoom":"nope","showsWaveform":false}"#.utf8))
        XCTAssertFalse(unknown.showsWaveform)
        XCTAssertEqual(unknown.zoom, .entireTrack)
        XCTAssertTrue(unknown.showsMarkers)
    }

    func testFilePreferencesRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("waveform-prefs-\(UUID().uuidString)", isDirectory: true)
        let url = directory.appendingPathComponent("waveform-preferences.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileWaveformPreferencesStore(fileURL: url)
        XCTAssertEqual(store.loadWaveformPreferences(), WaveformPreferences())
        let saved = WaveformPreferences(showsWaveform: false, zoom: .thirtySeconds, showsMarkers: false)
        store.saveWaveformPreferences(saved)
        XCTAssertEqual(store.loadWaveformPreferences(), saved)
    }

    private func writeToneWAV(quietFrames: Int, loudFrames: Int, sampleRate: Int) throws -> URL {
        let frames = quietFrames + loudFrames
        let dataSize = frames * 2
        var data = Data()
        func append(_ string: String) { data.append(contentsOf: Array(string.utf8)) }
        func append16(_ value: UInt16) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        func append32(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        append("RIFF")
        append32(UInt32(36 + dataSize))
        append("WAVE")
        append("fmt ")
        append32(16)
        append16(1)
        append16(1)
        append32(UInt32(sampleRate))
        append32(UInt32(sampleRate * 2))
        append16(2)
        append16(16)
        append("data")
        append32(UInt32(dataSize))
        for index in 0..<frames {
            let amplitude: Int16 = index < quietFrames ? 3_000 : 26_000
            let sample: Int16 = index % 2 == 0 ? amplitude : -amplitude
            append16(UInt16(bitPattern: sample))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("waveform-tone-\(UUID().uuidString).wav")
        try data.write(to: url)
        return url
    }
}
