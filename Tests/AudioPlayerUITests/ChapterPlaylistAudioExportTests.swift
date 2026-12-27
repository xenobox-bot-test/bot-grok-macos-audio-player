import AVFoundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ChapterPlaylistAudioExportTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var playlist: ChapterPlaylist!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("chapter-audio-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let firstURL = directory.appendingPathComponent("first.wav")
        let secondURL = directory.appendingPathComponent("second.wav")
        try writeWave(firstURL, sampleRate: 44_100, channels: 2, duration: 4) { time, channel in
            if time < 2 {
                return channel == 0 ? 0.2 : -0.4
            }
            return channel == 0 ? 0.6 : 0.3
        }
        try writeWave(secondURL, sampleRate: 22_050, channels: 1, duration: 4) { time, _ in
            Float(sin(2 * Double.pi * 440 * time)) * 0.3
        }
        first = AudioTrack(url: firstURL, title: "Ocean Stories", duration: 4, kind: .podcast)
        second = AudioTrack(url: secondURL, title: "Sleep Science", duration: 4, kind: .podcast)
        playlist = ChapterPlaylist(name: "Commute")
        playlist.entries = [
            entry(first, "Opening", 0, 1),
            entry(second, "Dreams", 1, 3),
            entry(first, "Closing", 2, 3)
        ]
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func entry(_ track: AudioTrack, _ title: String, _ start: Double, _ end: Double) -> ChapterPlaylistEntry {
        ChapterPlaylistEntry(
            trackID: track.id,
            chapterID: UUID(),
            title: title,
            episodeTitle: track.title,
            startTime: start,
            endTime: end
        )
    }

    private func writeWave(
        _ url: URL,
        sampleRate: Int,
        channels: Int,
        duration: Double,
        sample: (Double, Int) -> Float
    ) throws {
        let frames = Int(Double(sampleRate) * duration)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        let bytes = frames * channels * 2
        data.append(Data("RIFF".utf8))
        append(UInt32(36 + bytes))
        data.append(Data("WAVE".utf8))
        data.append(Data("fmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(channels))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * channels * 2))
        append(UInt16(channels * 2))
        append(UInt16(16))
        data.append(Data("data".utf8))
        append(UInt32(bytes))
        for frame in 0..<frames {
            for channel in 0..<channels {
                let value = sample(Double(frame) / Double(sampleRate), channel)
                append(Int16((value * 32_767).rounded()))
            }
        }
        try data.write(to: url)
    }

    private struct Decoded {
        let left: [Float]
        let right: [Float]
        let sampleRate: Double
        let channels: Int

        func at(_ time: Double) -> Int {
            min(left.count - 1, max(0, Int(time * sampleRate)))
        }

        var duration: Double { Double(left.count) / sampleRate }
    }

    private func decode(_ url: URL) throws -> Decoded {
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(file.length)
        ))
        try file.read(into: buffer)
        let channels = try XCTUnwrap(buffer.floatChannelData)
        let count = Int(buffer.frameLength)
        let left = Array(UnsafeBufferPointer(start: channels[0], count: count))
        let rightIndex = file.processingFormat.channelCount > 1 ? 1 : 0
        let right = Array(UnsafeBufferPointer(start: channels[rightIndex], count: count))
        return Decoded(
            left: left,
            right: right,
            sampleRate: file.processingFormat.sampleRate,
            channels: Int(file.processingFormat.channelCount)
        )
    }

    private func makePlan(
        _ options: ChapterPlaylistAudioOptions = ChapterPlaylistAudioOptions(),
        tracks: [AudioTrack]? = nil
    ) throws -> ChapterPlaylistAudioPlan {
        try ChapterPlaylistAudioPlan.make(
            playlist: playlist,
            tracks: tracks ?? [first, second],
            options: options
        )
    }

    private func destination(_ name: String = "export.wav") -> URL {
        directory.appendingPathComponent(name)
    }

    private func rms(_ values: ArraySlice<Float>) -> Float {
        guard !values.isEmpty else { return 0 }
        return sqrt(values.reduce(Float(0)) { $0 + $1 * $1 } / Float(values.count))
    }

    func testCombinedExportKeepsOrderTrimmedRangesAndStereoChannels() throws {
        try playlist.move(entryID: playlist.entries[2].id, to: 0)
        try playlist.entries[1].trim(start: 0.25, end: 0.75)
        let plan = try makePlan()
        XCTAssertEqual(plan.segments.map { $0.title }, ["Closing", "Opening", "Dreams"])
        XCTAssertEqual(plan.duration, 3.5, accuracy: 0.0001)

        let result = try ChapterPlaylistAudioRenderer.render(plan: plan, to: destination())
        XCTAssertEqual(result.audio.count, 1)
        let audio = try decode(destination())
        XCTAssertEqual(audio.channels, 2)
        XCTAssertEqual(audio.sampleRate, 44_100)
        XCTAssertEqual(audio.duration, 3.5, accuracy: 0.0001)
        XCTAssertEqual(audio.left[audio.at(0.5)], 0.6, accuracy: 0.002)
        XCTAssertEqual(audio.right[audio.at(0.5)], 0.3, accuracy: 0.002)
        XCTAssertEqual(audio.left[audio.at(1.25)], 0.2, accuracy: 0.002)
        XCTAssertEqual(audio.right[audio.at(1.25)], -0.4, accuracy: 0.002)
        let middle = audio.at(2.5)
        XCTAssertEqual(audio.left[middle], audio.right[middle], accuracy: 0.0001)
        XCTAssertEqual(rms(audio.left[audio.at(1.6)..<audio.at(3.4)]), 0.212, accuracy: 0.01)
    }

    func testPausesAndFadesAreAppliedOnlyAroundIncludedChapters() throws {
        var options = ChapterPlaylistAudioOptions()
        options.pauseSeconds = 0.5
        options.fadeSeconds = 0.25
        options.excludedEntryIDs = [playlist.entries[1].id]
        let plan = try makePlan(options)
        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments[0].outputStart, 0)
        XCTAssertEqual(plan.segments[1].outputStart, 1.5, accuracy: 0.0001)
        XCTAssertEqual(plan.duration, 2.5, accuracy: 0.0001)

        _ = try ChapterPlaylistAudioRenderer.render(plan: plan, to: destination())
        let audio = try decode(destination())
        XCTAssertEqual(audio.left.first ?? 1, 0, accuracy: 0.0001)
        XCTAssertEqual(audio.left.last ?? 1, 0, accuracy: 0.0001)
        XCTAssertEqual(audio.left[audio.at(0.125)], 0.1, accuracy: 0.003)
        XCTAssertEqual(audio.left[audio.at(0.5)], 0.2, accuracy: 0.002)
        XCTAssertTrue(audio.left[audio.at(1.0)..<audio.at(1.5)].allSatisfy { $0 == 0 })
        XCTAssertEqual(audio.left[audio.at(2.0)], 0.6, accuracy: 0.002)
    }

    func testSpeedChangesDurationAndPreservesPitch() throws {
        playlist.entries = [playlist.entries[1]]
        playlist.entries[0].playbackRate = 2
        var options = ChapterPlaylistAudioOptions()
        let fast = try makePlan(options)
        XCTAssertEqual(fast.duration, 1, accuracy: 0.0001)
        _ = try ChapterPlaylistAudioRenderer.render(plan: fast, to: destination())
        let audio = try decode(destination())
        XCTAssertEqual(audio.duration, 1, accuracy: 0.0001)

        let start = audio.at(0.2)
        let end = audio.at(0.8)
        var crossings = 0
        for index in (start + 1)..<end {
            if audio.left[index - 1] <= 0 && audio.left[index] > 0 {
                crossings += 1
            }
        }
        XCTAssertEqual(Double(crossings) / 0.6, 440, accuracy: 25)
        XCTAssertGreaterThan(rms(audio.left[start..<end]), 0.1)

        options.applyChapterSpeeds = false
        let original = try makePlan(options)
        XCTAssertEqual(original.duration, 2, accuracy: 0.0001)

        playlist.entries[0].playbackRate = 0.5
        options.applyChapterSpeeds = true
        let slow = try makePlan(options)
        XCTAssertEqual(slow.duration, 4, accuracy: 0.0001)
        _ = try ChapterPlaylistAudioRenderer.render(plan: slow, to: destination("slow.wav"))
        XCTAssertEqual(try decode(destination("slow.wav")).duration, 4, accuracy: 0.0001)
    }

    func testRemainingExportStartsAtSavedPosition() throws {
        playlist.checkpoint = ChapterPlaylistCheckpoint(entryID: playlist.entries[1].id, position: 2.5)
        var options = ChapterPlaylistAudioOptions()
        options.remainingOnly = true
        let plan = try makePlan(options)
        XCTAssertEqual(plan.segments.map { $0.title }, ["Dreams", "Closing"])
        XCTAssertEqual(plan.segments[0].sourceStart, 2.5)
        XCTAssertEqual(plan.duration, 1.5, accuracy: 0.0001)

        playlist.checkpoint = nil
        XCTAssertThrowsError(try makePlan(options))
    }

    func testSeparateExportCreatesNumberedFilesAndChapterList() throws {
        playlist.entries[0].title = "Opening/Intro"
        var options = ChapterPlaylistAudioOptions()
        options.layout = .separate
        options.pauseSeconds = 2
        let plan = try makePlan(options)
        let folder = destination("Chapters")
        let result = try ChapterPlaylistAudioRenderer.render(plan: plan, to: folder)
        XCTAssertEqual(result.audio.count, 3)
        XCTAssertEqual(
            Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)),
            Set(["01 Opening-Intro.wav", "02 Dreams.wav", "03 Closing.wav", "Chapters.txt"])
        )
        XCTAssertEqual(try decode(result.audio[0].url).duration, 1, accuracy: 0.0001)
        XCTAssertEqual(try decode(result.audio[1].url).duration, 2, accuracy: 0.0001)
        XCTAssertTrue(plan.segments.allSatisfy { $0.outputStart == 0 })
        let text = try String(contentsOf: folder.appendingPathComponent("Chapters.txt"), encoding: .utf8)
        XCTAssertTrue(text.contains("02 Dreams.wav  Dreams (Sleep Science)"))
        XCTAssertThrowsError(try ChapterPlaylistAudioRenderer.render(plan: plan, to: folder))
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.audio[0].url.path))
    }

    func testMissingAndDamagedAudioAreReportedAndCanBeSkipped() throws {
        try FileManager.default.removeItem(at: first.url)
        try Data("not audio".utf8).write(to: second.url)
        var options = ChapterPlaylistAudioOptions()
        var plan = try makePlan(options)
        XCTAssertEqual(plan.issues.count, 3)
        XCTAssertFalse(plan.canExport)
        XCTAssertTrue(plan.issues[0].reason.contains("could not be found"))
        XCTAssertTrue(plan.issues[1].reason.contains("Could not read"))

        try writeWave(second.url, sampleRate: 22_050, channels: 1, duration: 4) { _, _ in 0.1 }
        plan = try makePlan(options)
        XCTAssertEqual(plan.issues.count, 2)
        XCTAssertThrowsError(try ChapterPlaylistAudioRenderer.render(plan: plan, to: destination()))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination().path))

        options.skipUnavailable = true
        plan = try makePlan(options)
        XCTAssertTrue(plan.canExport)
        let result = try ChapterPlaylistAudioRenderer.render(plan: plan, to: destination())
        XCTAssertEqual(result.skipped.count, 2)
        XCTAssertEqual(try decode(destination()).duration, 2, accuracy: 0.0001)

        let removed = try makePlan(options, tracks: [first])
        XCTAssertTrue(removed.segments.isEmpty)
        XCTAssertFalse(removed.canExport)
    }

    func testChapterBeyondActualAudioLengthIsUnavailable() throws {
        playlist.entries = [entry(first, "Too long", 3, 5)]
        let plan = try makePlan()
        XCTAssertEqual(plan.issues.count, 1)
        XCTAssertFalse(plan.canExport)
    }

    func testCancellationAndSourceFailurePreserveExistingExportAndCleanTemporaryFiles() throws {
        let original = Data("previous export".utf8)
        try original.write(to: destination())
        let plan = try makePlan()
        var cancelled = false
        XCTAssertThrowsError(try ChapterPlaylistAudioRenderer.render(
            plan: plan,
            to: destination(),
            isCancelled: { cancelled },
            progress: { value in
                if value > 0.1 { cancelled = true }
            }
        )) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(try Data(contentsOf: destination()), original)

        try FileManager.default.removeItem(at: second.url)
        XCTAssertThrowsError(try ChapterPlaylistAudioRenderer.render(plan: plan, to: destination()))
        XCTAssertEqual(try Data(contentsOf: destination()), original)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix(".chapter-export-") }
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testExportCannotOverwriteSourceOrProtectedLibraryFiles() throws {
        let plan = try makePlan()
        let original = try Data(contentsOf: first.url)
        XCTAssertThrowsError(try ChapterPlaylistAudioRenderer.render(plan: plan, to: first.url))
        let link = destination("linked.wav")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: first.url)
        XCTAssertThrowsError(try ChapterPlaylistAudioRenderer.render(plan: plan, to: link))
        let other = destination("other.wav")
        XCTAssertThrowsError(try ChapterPlaylistAudioRenderer.render(
            plan: plan,
            to: other,
            protectedFiles: [other]
        ))
        XCTAssertThrowsError(try ChapterPlaylistAudioRenderer.render(plan: plan, to: destination("wrong.mp3")))
        XCTAssertEqual(try Data(contentsOf: first.url), original)
    }

    func testSuccessfulExportReplacesExistingFileAndReportsProgress() throws {
        try Data("old".utf8).write(to: destination())
        var values: [Double] = []
        _ = try ChapterPlaylistAudioRenderer.render(
            plan: try makePlan(),
            to: destination(),
            progress: { values.append($0) }
        )
        XCTAssertEqual(try decode(destination()).duration, 4, accuracy: 0.0001)
        XCTAssertEqual(values.last, 1)
        XCTAssertEqual(values, values.sorted())
        XCTAssertGreaterThan(values.count, 2)
    }

    func testBalancingVolumeRaisesQuietChaptersWithoutClipping() throws {
        try writeWave(first.url, sampleRate: 44_100, channels: 2, duration: 4) { time, _ in
            Float(sin(2 * Double.pi * 300 * time)) * (time < 2 ? 0.03 : 0.8)
        }
        playlist.entries = [
            entry(first, "Quiet", 0, 1),
            entry(first, "Loud", 2, 3)
        ]
        var options = ChapterPlaylistAudioOptions()
        options.balanceVolume = true
        _ = try ChapterPlaylistAudioRenderer.render(plan: try makePlan(options), to: destination())
        let audio = try decode(destination())
        let quiet = rms(audio.left[audio.at(0.1)..<audio.at(0.9)])
        let loud = rms(audio.left[audio.at(1.1)..<audio.at(1.9)])
        XCTAssertGreaterThan(quiet, 0.06)
        XCTAssertLessThan(loud, 0.2)
        XCTAssertLessThan(audio.left.map { abs($0) }.max() ?? 0, 1)
    }

    func testCompressedExportProducesPlayableM4A() throws {
        var options = ChapterPlaylistAudioOptions()
        options.format = .m4a
        let plan = try makePlan(options)
        let url = destination("compressed.m4a")
        _ = try ChapterPlaylistAudioRenderer.render(plan: plan, to: url)
        let audio = try decode(url)
        XCTAssertEqual(audio.channels, 2)
        XCTAssertEqual(audio.duration, 4, accuracy: 0.15)
        XCTAssertGreaterThan(rms(audio.left[audio.at(0.2)..<audio.at(0.8)]), 0.05)
    }

    func testFileNamesChapterListAndInvalidOptions() throws {
        playlist.name = "../My: Commute"
        var options = ChapterPlaylistAudioOptions()
        options.pauseSeconds = 1
        let plan = try makePlan(options)
        XCTAssertEqual(plan.suggestedFileName, "-My- Commute.wav")
        XCTAssertFalse(plan.suggestedFileName.contains("/"))
        XCTAssertFalse(plan.suggestedFileName.hasPrefix("."))
        XCTAssertTrue(plan.chapterListText.contains("00:00:02.000  Dreams (Sleep Science)"))
        XCTAssertEqual(ChapterPlaylistAudioPlan.safeFileName("..."), "Chapter Playlist")

        options.fadeSeconds = -1
        XCTAssertThrowsError(try makePlan(options))
        options.fadeSeconds = 0
        options.excludedEntryIDs = Set(playlist.entries.map { $0.id })
        XCTAssertFalse(try makePlan(options).canExport)
    }

    func testSourceShortenedAfterPreviewFailsWithoutReplacingExistingExport() throws {
        playlist.entries = [
            entry(first, "Opening", 0, 1),
            entry(first, "Closing", 2, 4)
        ]
        for balance in [false, true] {
            for layout in [ChapterPlaylistAudioLayout.combined, .separate] {
                try writeWave(first.url, sampleRate: 44_100, channels: 2, duration: 4) { _, _ in 0.2 }
                var options = ChapterPlaylistAudioOptions()
                options.layout = layout
                options.balanceVolume = balance
                options.skipUnavailable = true
                let plan = try makePlan(options)
                XCTAssertTrue(plan.canExport)

                let name = "shortened-\(balance)-\(layout.rawValue)"
                let target = destination(layout == .combined ? name + ".wav" : name)
                let original = Data("previous export".utf8)
                if layout == .combined {
                    try original.write(to: target)
                }
                try writeWave(first.url, sampleRate: 22_050, channels: 1, duration: 3) { _, _ in 0.4 }

                XCTAssertThrowsError(try ChapterPlaylistAudioRenderer.render(plan: plan, to: target)) { error in
                    XCTAssertTrue(error.localizedDescription.contains("Ocean Stories"))
                    XCTAssertTrue(error.localizedDescription.contains("Check Files Again"))
                }
                if layout == .combined {
                    XCTAssertEqual(try Data(contentsOf: target), original)
                } else {
                    XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
                }
                let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
                    .filter { $0.hasPrefix(".chapter-export-") }
                XCTAssertTrue(leftovers.isEmpty)

                let refreshed = try makePlan(options)
                XCTAssertEqual(refreshed.issues.map { $0.title }, ["Closing"])
            }
        }
    }

    func testExportSucceedsWhenShortenedSourceStillContainsSelectedChapter() throws {
        playlist.entries = [entry(first, "Opening", 0, 2)]
        let plan = try makePlan()
        try writeWave(first.url, sampleRate: 22_050, channels: 1, duration: 2) { _, _ in 0.4 }

        _ = try ChapterPlaylistAudioRenderer.render(plan: plan, to: destination())
        let audio = try decode(destination())
        XCTAssertEqual(audio.duration, 2, accuracy: 0.0001)
        XCTAssertEqual(audio.left[audio.at(1.9)], 0.4, accuracy: 0.002)
    }

    private func makePlayer() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: StubAudioEngine()
        )
        let chapters = playlist.entries.map {
            Chapter(id: $0.chapterID, trackID: $0.trackID, title: $0.title, startTime: $0.startTime)
        }
        let player = PlayerViewModel(library: [first, second], controller: controller, chapters: chapters)
        player.chapterPlaylists.automaticMonitoring = false
        return player
    }

    func testExportModelAddsCombinedAudioWithChaptersToLibraryOnlyOnce() async throws {
        let player = makePlayer()
        let exporter = ChapterPlaylistAudioExportModel(playlist: playlist, player: player)
        exporter.options.pauseSeconds = 1
        exporter.prepare()
        XCTAssertFalse(exporter.canExport)
        await exporter.waitForPreparation()
        XCTAssertTrue(exporter.canExport)
        XCTAssertTrue(exporter.export(to: destination()))
        XCTAssertTrue(exporter.isExporting)
        await exporter.waitForExport()
        XCTAssertFalse(exporter.isExporting)
        XCTAssertNil(exporter.errorText)
        XCTAssertNotNil(exporter.result)

        let ids = exporter.addToLibrary()
        XCTAssertEqual(ids.count, 1)
        let id = try XCTUnwrap(ids.first)
        let track = try XCTUnwrap(player.library.first(where: { $0.id == id }))
        XCTAssertEqual(track.title, "Commute")
        XCTAssertEqual(track.duration, 6, accuracy: 0.0001)
        let chapters = player.batchTranscriptChapters(for: id)
        XCTAssertEqual(chapters.map { $0.title }, ["Opening", "Dreams", "Closing"])
        XCTAssertEqual(chapters.map { $0.startTime }, [0, 2, 5])
        XCTAssertEqual(exporter.addToLibrary(), ids)
        XCTAssertEqual(player.library.count, 3)
        XCTAssertEqual(player.batchTranscriptChapters(for: id).count, 3)

        let list = destination("list.txt")
        XCTAssertTrue(exporter.saveChapterList(to: list))
        XCTAssertTrue(try String(contentsOf: list, encoding: .utf8).contains("Closing (Ocean Stories)"))

        exporter.playExported()
        XCTAssertEqual(player.currentTrack?.id, id)
        XCTAssertTrue(player.isPlaying)
    }

    func testExportModelReflectsSelectionChangesAndCancellation() async throws {
        let player = makePlayer()
        let exporter = ChapterPlaylistAudioExportModel(playlist: playlist, player: player)
        exporter.prepare()
        await exporter.waitForPreparation()

        exporter.setIncluded(false, entryID: playlist.entries[0].id)
        XCTAssertFalse(exporter.canExport)
        exporter.prepare()
        exporter.setIncluded(false, entryID: playlist.entries[1].id)
        exporter.prepare()
        await exporter.waitForPreparation()
        XCTAssertEqual(exporter.plan?.segments.map { $0.title }, ["Closing"])

        XCTAssertTrue(exporter.export(to: destination()))
        exporter.cancelExport()
        await exporter.waitForExport()
        XCTAssertFalse(exporter.isExporting)
        XCTAssertNil(exporter.result)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination().path))
        XCTAssertTrue(exporter.statusText?.contains("cancelled") == true)

        exporter.options.layout = .separate
        exporter.options.excludedEntryIDs = []
        exporter.prepare()
        await exporter.waitForPreparation()
        XCTAssertTrue(exporter.export(to: destination("Separate")))
        await exporter.waitForExport()
        XCTAssertEqual(exporter.addToLibrary().count, 3)
        XCTAssertEqual(player.library.count, 5)

        let exported = try XCTUnwrap(exporter.result)
        XCTAssertEqual(exported.audio.count, 3)
    }

    func testExportModelUsesCurrentPlaybackPositionAndDetectsPlaylistChanges() async throws {
        let player = makePlayer()
        let model = player.chapterPlaylists
        let candidates = player.chapterPlaylists.candidates(player: player)
        let id = try XCTUnwrap(model.create(name: "Live", candidates: candidates))
        XCTAssertTrue(model.start(player: player, playlistID: id))
        let active = try XCTUnwrap(model.activeEntry)
        XCTAssertTrue(model.seek(to: active.startTime + 0.25))
        let saved = try XCTUnwrap(model.saved.selected)
        let exporter = ChapterPlaylistAudioExportModel(playlist: saved, player: player)
        XCTAssertEqual(exporter.playlist.checkpoint?.entryID, active.id)
        XCTAssertEqual(exporter.playlist.checkpoint?.position ?? -1, active.startTime + 0.25, accuracy: 0.001)
        exporter.options.remainingOnly = true
        exporter.prepare()
        await exporter.waitForPreparation()
        XCTAssertEqual(exporter.plan?.segments.first?.sourceStart ?? -1, active.startTime + 0.25, accuracy: 0.001)

        XCTAssertFalse(exporter.sourcePlaylistChanged)
        XCTAssertTrue(model.rename("Renamed"))
        XCTAssertTrue(exporter.sourcePlaylistChanged)
        exporter.reloadPlaylist()
        await exporter.waitForPreparation()
        XCTAssertEqual(exporter.playlist.name, "Renamed")
        XCTAssertFalse(exporter.sourcePlaylistChanged)
        model.stop()
    }
}
