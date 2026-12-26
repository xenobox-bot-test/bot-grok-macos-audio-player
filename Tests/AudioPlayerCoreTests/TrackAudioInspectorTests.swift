import AVFoundation
import XCTest
@testable import AudioPlayerCore

final class TrackAudioInspectorTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("inspector-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func writeWAV(in directory: URL, name: String, sampleRate: UInt32, channels: UInt16, duration: TimeInterval) throws -> URL {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: duration, sampleRate: sampleRate, channels: channels).write(to: url)
        return url
    }

    func testStereoWAVReportsFormatSampleRateChannelsBitDepthAndSize() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try writeWAV(in: directory, name: "Interview", sampleRate: 44_100, channels: 2, duration: 2)
        let track = AudioTrack(url: url, title: "Interview", artist: "Host", duration: 2)

        let details = TrackAudioInspector.inspect(track)

        XCTAssertEqual(details.availability, .readable)
        XCTAssertNil(details.availability.message)
        XCTAssertEqual(details.formatName, "WAV (Linear PCM)")
        XCTAssertEqual(details.sampleRateText, "44.1 kHz")
        XCTAssertEqual(details.channelLayoutText, "Stereo")
        XCTAssertEqual(details.bitDepthText, "16-bit")
        XCTAssertEqual(details.bitrateText, "1.41 Mbps")
        XCTAssertEqual(details.durationText, "0:02")
        XCTAssertEqual(details.fileName, "Interview.wav")
        XCTAssertEqual(details.path, url.path)
        XCTAssertEqual(details.folderPath, directory.path)
        let size = try XCTUnwrap(details.fileSizeBytes)
        XCTAssertEqual(size, Int64(SilentWAV.data(duration: 2, sampleRate: 44_100, channels: 2).count))
        XCTAssertNotNil(details.modifiedAt)
        XCTAssertEqual(details.title, "Interview")
        XCTAssertEqual(details.artist, "Host")
    }

    func testMonoWAVReportsMonoAndLowerBitrate() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try writeWAV(in: directory, name: "Voice Memo", sampleRate: 8_000, channels: 1, duration: 1)
        let track = AudioTrack(url: url, duration: 1)

        let details = TrackAudioInspector.inspect(track)

        XCTAssertEqual(details.channelLayoutText, "Mono")
        XCTAssertEqual(details.sampleRateText, "8 kHz")
        XCTAssertEqual(details.bitrateText, "128 kbps")
        XCTAssertEqual(details.title, "Voice Memo")
        XCTAssertEqual(details.artist, "Unknown Artist")
    }

    func testMissingFileReportsMissingWithoutAudioProperties() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Gone.mp3")
        let track = AudioTrack(url: url, title: "Gone", duration: 90)

        let details = TrackAudioInspector.inspect(track)

        XCTAssertEqual(details.availability, .missing)
        XCTAssertEqual(details.availability.message, "The file is missing from its original location")
        XCTAssertEqual(details.formatName, "MP3")
        XCTAssertEqual(details.sampleRateText, "Unknown")
        XCTAssertEqual(details.channelLayoutText, "Unknown")
        XCTAssertEqual(details.bitDepthText, "Unknown")
        XCTAssertEqual(details.bitrateText, "Unknown")
        XCTAssertEqual(details.fileSizeText, "Unknown")
        XCTAssertEqual(details.durationText, "1:30")
        XCTAssertNil(details.modifiedAt)
    }

    func testCorruptFileReportsUnreadable() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Broken.m4a")
        try Data("this is not audio".utf8).write(to: url)
        let track = AudioTrack(url: url, title: "Broken", duration: 0)

        let details = TrackAudioInspector.inspect(track)

        XCTAssertEqual(details.availability, .unreadable)
        XCTAssertEqual(details.availability.message, "The file could not be read as audio")
        XCTAssertEqual(details.formatName, "M4A")
        XCTAssertEqual(details.fileSizeText, "17 B")
        XCTAssertEqual(details.durationText, "Unknown")
    }

    func testDirectoryAtTrackPathReportsMissingWithoutFolderSizeOrDate() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Replaced.mp3", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let track = AudioTrack(url: url, title: "Replaced", duration: 45)

        let details = TrackAudioInspector.inspect(track)

        XCTAssertEqual(details.availability, .missing)
        XCTAssertEqual(details.availability.message, "The file is missing from its original location")
        XCTAssertNil(details.fileSizeBytes)
        XCTAssertEqual(details.fileSizeText, "Unknown")
        XCTAssertNil(details.modifiedAt)
        XCTAssertEqual(details.formatName, "MP3")
        XCTAssertEqual(details.sampleRateText, "Unknown")
        XCTAssertEqual(details.bitrateText, "Unknown")
        XCTAssertEqual(details.durationText, "0:45")
    }

    func testRegularFileNextToDirectoryWithAudioNameStillReads() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Folder.wav"), withIntermediateDirectories: true)
        let url = try writeWAV(in: directory, name: "Real", sampleRate: 44_100, channels: 2, duration: 1)

        let details = TrackAudioInspector.inspect(AudioTrack(url: url, duration: 1))

        XCTAssertEqual(details.availability, .readable)
        XCTAssertNotNil(details.fileSizeBytes)
    }

    func testCustomTitleOverridesFileTitle() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try writeWAV(in: directory, name: "raw", sampleRate: 22_050, channels: 1, duration: 1)
        let track = AudioTrack(url: url, title: "raw")

        let details = TrackAudioInspector.inspect(track, title: "Renamed Episode")

        XCTAssertEqual(details.title, "Renamed Episode")
        XCTAssertEqual(details.sampleRateText, "22.05 kHz")
    }

    func testSummaryTextListsEveryAudioPropertyAndPath() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try writeWAV(in: directory, name: "Summary", sampleRate: 48_000, channels: 2, duration: 1)
        let details = TrackAudioInspector.inspect(AudioTrack(url: url, title: "Summary", artist: "Studio"))

        let lines = details.summaryText.components(separatedBy: "\n")

        XCTAssertEqual(lines.first, "Title: Summary")
        XCTAssertTrue(lines.contains("Artist: Studio"))
        XCTAssertTrue(lines.contains("Format: WAV (Linear PCM)"))
        XCTAssertTrue(lines.contains("Sample Rate: 48 kHz"))
        XCTAssertTrue(lines.contains("Channels: Stereo"))
        XCTAssertTrue(lines.contains("Bit Depth: 16-bit"))
        XCTAssertTrue(lines.contains("Bitrate: 1.54 Mbps"))
        XCTAssertTrue(lines.contains("Path: \(url.path)"))
        XCTAssertFalse(lines.contains { $0.hasPrefix("Status:") })
    }

    func testSummaryTextIncludesStatusForMissingFile() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString)/lost.flac"), title: "Lost")
        let details = TrackAudioInspector.inspect(track)
        XCTAssertTrue(details.summaryText.hasSuffix("Status: The file is missing from its original location"))
        XCTAssertEqual(details.formatName, "FLAC")
    }

    func testFormatNamesCombineContainerAndCodec() {
        XCTAssertEqual(TrackAudioInspector.formatName(formatID: kAudioFormatLinearPCM, pathExtension: "wav"), "WAV (Linear PCM)")
        XCTAssertEqual(TrackAudioInspector.formatName(formatID: kAudioFormatMPEG4AAC, pathExtension: "m4a"), "M4A (AAC)")
        XCTAssertEqual(TrackAudioInspector.formatName(formatID: kAudioFormatMPEGLayer3, pathExtension: "mp3"), "MP3")
        XCTAssertEqual(TrackAudioInspector.formatName(formatID: kAudioFormatAppleLossless, pathExtension: "m4a"), "M4A (Apple Lossless)")
        XCTAssertEqual(TrackAudioInspector.formatName(formatID: kAudioFormatFLAC, pathExtension: "flac"), "FLAC")
        XCTAssertEqual(TrackAudioInspector.formatName(formatID: nil, pathExtension: "aiff"), "AIFF")
        XCTAssertEqual(TrackAudioInspector.formatName(formatID: nil, pathExtension: ""), "Unknown")
        XCTAssertEqual(TrackAudioInspector.formatName(formatID: kAudioFormatOpus, pathExtension: ""), "Opus")
        XCTAssertEqual(TrackAudioInspector.formatName(formatID: nil, pathExtension: "xyz"), "XYZ")
    }

    func testSampleRateChannelAndBitrateFormatting() {
        XCTAssertEqual(TrackAudioInspector.sampleRateText(44_100), "44.1 kHz")
        XCTAssertEqual(TrackAudioInspector.sampleRateText(48_000), "48 kHz")
        XCTAssertEqual(TrackAudioInspector.sampleRateText(22_050), "22.05 kHz")
        XCTAssertEqual(TrackAudioInspector.sampleRateText(96_000), "96 kHz")
        XCTAssertEqual(TrackAudioInspector.sampleRateText(500), "500 Hz")
        XCTAssertEqual(TrackAudioInspector.channelLayoutText(1), "Mono")
        XCTAssertEqual(TrackAudioInspector.channelLayoutText(2), "Stereo")
        XCTAssertEqual(TrackAudioInspector.channelLayoutText(6), "5.1 Surround")
        XCTAssertEqual(TrackAudioInspector.channelLayoutText(8), "7.1 Surround")
        XCTAssertEqual(TrackAudioInspector.channelLayoutText(4), "4 Channels")
        XCTAssertEqual(TrackAudioInspector.bitrateText(128_000), "128 kbps")
        XCTAssertEqual(TrackAudioInspector.bitrateText(1_411_200), "1.41 Mbps")
        XCTAssertEqual(TrackAudioInspector.bitrateText(320_400), "320 kbps")
    }
}
