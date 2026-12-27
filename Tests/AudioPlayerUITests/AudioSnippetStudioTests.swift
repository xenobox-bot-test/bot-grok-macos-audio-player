import AVFoundation
import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

private final class SnippetTestControl: @unchecked Sendable {
    private let lock = NSLock()
    private var failure = false
    private var cancel = false

    func set(failure: Bool = false, cancel: Bool = false) {
        lock.lock()
        self.failure = failure
        self.cancel = cancel
        lock.unlock()
    }

    func values() -> (Bool, Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (failure, cancel)
    }
}

private final class SnippetRenderGate: @unchecked Sendable {
    let started = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)

    func wait() {
        started.signal()
        _ = release.wait(timeout: .now() + 10)
    }

    func hasStarted() -> Bool {
        started.wait(timeout: .now()) == .success
    }
}

@MainActor
final class AudioSnippetStudioTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var episode: AudioTrack!
    private var model: AudioSnippetStudioModel!
    private var control: SnippetTestControl!

    private var storeURL: URL { directory.appendingPathComponent("snippets.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("snippet-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let audio = directory.appendingPathComponent("episode.wav")
        try Self.writeWave(to: audio, duration: 40)
        episode = AudioTrack(url: audio, title: "Morning Episode", duration: 40, kind: .podcast)
        player = PlayerViewModel(
            library: [episode],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: StubAudioEngine()),
            chapters: [
                Chapter(trackID: episode.id, title: "Introduction", startTime: 0),
                Chapter(trackID: episode.id, title: "Interview", startTime: 15)
            ]
        )
        control = SnippetTestControl()
        let control = self.control!
        model = AudioSnippetStudioModel(renderer: { snippet, url, cancellation, progress in
            let values = control.values()
            if values.0 {
                throw ChapterPlaylistError.invalid("Simulated extraction failure")
            }
            let result = try AudioSnippetRenderer.render(snippet, to: url, cancellation: cancellation, progress: progress)
            if values.1 { cancellation.cancel() }
            return result
        })
        model.attach(StudyFileStore<AudioSnippetState>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stopPreview()
        model.cancelRendering()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private static func writeWave(to url: URL, duration: Int) throws {
        let rate = 8_000
        let frames = rate * duration
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        data.append(Data("RIFF".utf8))
        append(UInt32(36 + frames * 2))
        data.append(Data("WAVE".utf8))
        data.append(Data("fmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(Data("data".utf8))
        append(UInt32(frames * 2))
        for frame in 0..<frames {
            let value = 0.2 * sin(2 * Double.pi * 220 * Double(frame) / Double(rate))
            append(Int16(value * 32_767))
        }
        try data.write(to: url)
    }

    private func makeClip(title: String = "Opening", format: SnippetFormat = .wav) -> AudioSnippet {
        var clip = AudioSnippet(trackID: episode.id, sourceURL: episode.url, episodeTitle: episode.title, title: title, start: 2, end: 12)
        clip.format = format
        clip.fadeIn = 1
        clip.fadeOut = 1
        return clip
    }

    private func saved(_ id: UUID) throws -> AudioSnippet {
        try XCTUnwrap(model.state.clips.first { $0.id == id })
    }

    func testWAVExtractionAppliesSpeedFadesAndNormalization() throws {
        var clip = makeClip()
        clip.speed = 2
        clip.normalization = .peak
        let output = directory.appendingPathComponent("clip.wav")
        let result = try AudioSnippetRenderer.render(clip, to: output)
        XCTAssertEqual(result.duration, 5, accuracy: 0.01)
        XCTAssertEqual(result.peak, 0.89125, accuracy: 0.01)
        let file = try AVAudioFile(forReading: output)
        XCTAssertEqual(Double(file.length) / file.processingFormat.sampleRate, 5, accuracy: 0.01)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 100))
        try file.read(into: buffer, frameCount: 100)
        let samples = try XCTUnwrap(buffer.floatChannelData)
        XCTAssertEqual(samples[0][0], 0, accuracy: 0.001)
        XCTAssertLessThan(abs(samples[0][50]), 0.01)
    }

    func testM4AExtractionAndProcessingOptions() throws {
        var clip = makeClip(format: .m4a)
        clip.preservePitch = false
        clip.speed = 0.5
        clip.normalization = .none
        let output = directory.appendingPathComponent("clip.m4a")
        let result = try AudioSnippetRenderer.render(clip, to: output)
        XCTAssertEqual(result.duration, 20, accuracy: 0.01)
        XCTAssertEqual(result.gain, 1, accuracy: 0.001)
        XCTAssertEqual(try AudioSnippetRenderer.duration(of: output), 20, accuracy: 0.2)

        let silence = [[Float](repeating: 0, count: 44_100 * 10)]
        clip.speed = 1
        clip.normalization = .speech
        let processed = try AudioSnippetRenderer.process(silence, sourceRate: 44_100, snippet: clip)
        XCTAssertEqual(processed.peak, 0)
    }

    func testInvalidRangesAndMissingOrShortSourcesAreRejected() throws {
        var clip = makeClip()
        clip.end = 5
        XCTAssertThrowsError(try clip.validate())
        clip.end = 190
        XCTAssertThrowsError(try clip.validate())
        clip = makeClip()
        clip.fadeIn = 6
        clip.fadeOut = 6
        XCTAssertThrowsError(try clip.validate())
        clip = makeClip()
        clip.start = 35
        clip.end = 45
        let output = directory.appendingPathComponent("invalid.wav")
        XCTAssertThrowsError(try AudioSnippetRenderer.render(clip, to: output))
        clip = makeClip()
        XCTAssertThrowsError(try AudioSnippetRenderer.render(clip, to: episode.url))
        try FileManager.default.removeItem(at: episode.url)
        XCTAssertThrowsError(try AudioSnippetRenderer.render(clip, to: output))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testCreateChapterClipSaveAndRestoreDraft() throws {
        model.newClip(trackID: episode.id)
        let chapter = try XCTUnwrap(model.chapters(for: episode.id).last)
        model.chooseChapter(chapter)
        XCTAssertEqual(model.draft?.start, 15)
        XCTAssertEqual(model.draft?.end, 40)
        model.tagText = "Interview, interview, Learning"
        XCTAssertTrue(model.keepDraft())

        let reopened = AudioSnippetStudioModel()
        reopened.attach(StudyFileStore<AudioSnippetState>(fileURL: storeURL))
        XCTAssertEqual(reopened.draft?.title, "Interview")
        XCTAssertEqual(reopened.draft?.tags, ["Interview", "Learning"])

        let id = try XCTUnwrap(model.saveDraft())
        XCTAssertEqual(try saved(id).tags, ["Interview", "Learning"])
        XCTAssertNil(try StudyFileStore<AudioSnippetState>(fileURL: storeURL).load()?.draft)
        model.filter = .all
        model.query = "learning"
        XCTAssertEqual(model.visibleClips.map { $0.id }, [id])
        model.renameTag("Learning", to: "Study")
        XCTAssertEqual(try saved(id).tags, ["Interview", "Study"])
        model.renameTag("Study", to: "")
        XCTAssertEqual(try saved(id).tags, ["Interview"])
    }

    func testExtractionFailureAndCancellationPreservePreviousAudio() async throws {
        model.draft = makeClip()
        await model.extractDraft()
        let id = try XCTUnwrap(model.draft?.id)
        let original = try saved(id)
        let originalURL = try XCTUnwrap(model.availableFile(for: original))
        let originalData = try Data(contentsOf: originalURL)

        model.draft?.speed = 1.5
        control.set(failure: true)
        await model.extractDraft()
        XCTAssertNotNil(model.errorText)
        XCTAssertEqual(try saved(id).renderedFile, original.renderedFile)
        XCTAssertEqual(try Data(contentsOf: originalURL), originalData)
        XCTAssertNotNil(try saved(id).lastError)

        control.set(cancel: true)
        await model.renderClips([id])
        XCTAssertEqual(try saved(id).renderedFile, original.renderedFile)
        XCTAssertEqual(try Data(contentsOf: originalURL), originalData)

        control.set()
        await model.retryUnfinished()
        let updated = try saved(id)
        XCTAssertFalse(updated.needsRendering)
        XCTAssertNil(updated.lastError)
        XCTAssertNotEqual(updated.renderedFile, original.renderedFile)
        XCTAssertFalse(FileManager.default.fileExists(atPath: originalURL.path))
        XCTAssertEqual(updated.renderedDuration ?? 0, 10 / 1.5, accuracy: 0.01)
    }

    func testExportSubtitlesCardsAndAvoidOverwriting() async throws {
        var clip = makeClip(title: "Quote/One")
        clip.speed = 2
        clip.cardText = "Remember this idea"
        clip.setCaptions(from: [
            TranscriptCue(id: 0, startTime: 0, endTime: 4, text: "Beginning"),
            TranscriptCue(id: 1, startTime: 10, endTime: 14, text: "Ending"),
            TranscriptCue(id: 2, startTime: 20, endTime: 22, text: "Outside")
        ])
        model.draft = clip
        await model.extractDraft()
        let id = try XCTUnwrap(model.draft?.id)
        let folder = directory.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = model.export([id], to: folder, includeText: true)
        XCTAssertEqual(first.count, 3)
        let subtitle = try XCTUnwrap(first.first { $0.pathExtension == "srt" })
        let text = try String(contentsOf: subtitle, encoding: .utf8)
        XCTAssertTrue(text.contains("00:00:00,000 --> 00:00:01,000"))
        XCTAssertTrue(text.contains("00:00:04,000 --> 00:00:05,000"))
        XCTAssertFalse(text.contains("Outside"))
        let card = try XCTUnwrap(first.first { $0.pathExtension == "md" })
        XCTAssertTrue(try String(contentsOf: card, encoding: .utf8).contains("Remember this idea"))

        let second = model.export([id], to: folder, includeText: false)
        XCTAssertEqual(second.count, 1)
        XCTAssertNotEqual(first.first, second.first)

        model.draft?.fadeIn = 2
        _ = model.saveDraft()
        XCTAssertTrue(model.export([id], to: folder, includeText: true).isEmpty)
        XCTAssertNotNil(model.errorText)
    }

    func testDuplicateTrashRestoreAndPermanentDeletion() async throws {
        model.draft = makeClip()
        await model.extractDraft()
        let id = try XCTUnwrap(model.draft?.id)
        let copyID = try XCTUnwrap(model.duplicate(id))
        let originalURL = try XCTUnwrap(model.availableFile(for: saved(id)))
        let copyURL = try XCTUnwrap(model.availableFile(for: saved(copyID)))
        XCTAssertNotEqual(originalURL, copyURL)

        model.toggleFavorite(copyID)
        model.filter = .favorites
        XCTAssertEqual(model.visibleClips.map { $0.id }, [copyID])

        model.moveToTrash(id)
        model.filter = .trash
        XCTAssertEqual(model.visibleClips.map { $0.id }, [id])
        model.restoreFromTrash(id)
        XCTAssertNil(try saved(id).deletedAt)
        model.deletePermanently(id)
        XCTAssertTrue(model.state.clips.contains { $0.id == id })
        model.moveToTrash(id)
        model.deletePermanently(id)
        XCTAssertFalse(model.state.clips.contains { $0.id == id })
        XCTAssertFalse(FileManager.default.fileExists(atPath: originalURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: copyURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: episode.url.path))
    }

    func testPresetsRelocationAndStorageRecovery() async throws {
        model.draft = makeClip()
        model.draft?.speed = 1.25
        model.savePreset(name: "Faster")
        let preset = try XCTUnwrap(model.state.presets.first)
        model.draft?.speed = 1
        model.applyPreset(preset.id)
        XCTAssertEqual(model.draft?.speed, 1.25)

        let moved = directory.appendingPathComponent("moved.wav")
        try FileManager.default.moveItem(at: episode.url, to: moved)
        model.relocateDraft(to: directory.appendingPathComponent("missing.wav"))
        XCTAssertNotNil(model.errorText)
        model.relocateDraft(to: moved)
        let id = try XCTUnwrap(model.saveDraft())
        XCTAssertEqual(try saved(id).sourceURL, moved)

        let before = model.state
        try FileManager.default.removeItem(at: storeURL)
        try FileManager.default.createDirectory(at: storeURL, withIntermediateDirectories: true)
        model.draft?.title = "Cannot Save"
        XCTAssertNil(model.saveDraft())
        XCTAssertEqual(model.state, before)

        try FileManager.default.removeItem(at: storeURL)
        try Data("broken".utf8).write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertNil(model.saveDraft())
        model.recoverUnreadableClips()
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.clips.isEmpty)
        let backup = StudyFileStore<AudioSnippetState>(fileURL: storeURL).backupURL
        XCTAssertEqual(try Data(contentsOf: backup), Data("broken".utf8))
    }

    func testPreviewOfMissingExtractedFileReportsError() {
        model.draft = makeClip()
        guard let id = model.saveDraft() else {
            XCTFail("Could not save clip")
            return
        }
        model.preview(id)
        XCTAssertNil(model.previewID)
        XCTAssertNotNil(model.errorText)
        model.filter = .needsAttention
        XCTAssertEqual(model.visibleClips.map { $0.id }, [id])
    }

    func testSwitchingLibrariesDuringExtractionLoadsTheNewLibrary() async throws {
        let gate = SnippetRenderGate()
        let studio = AudioSnippetStudioModel(renderer: { _, url, _, _ in
            gate.wait()
            try Data([1, 2, 3]).write(to: url)
            return SnippetRenderResult(duration: 10, peak: 0.2, gain: 1)
        })
        studio.attach(StudyFileStore<AudioSnippetState>(fileURL: storeURL))
        studio.connect(player: player)
        studio.draft = makeClip(title: "First Library")
        let firstID = try XCTUnwrap(studio.saveDraft())

        let otherURL = directory.appendingPathComponent("other-snippets.json")
        var otherState = AudioSnippetState()
        otherState.clips = [makeClip(title: "Second Library")]
        try StudyFileStore<AudioSnippetState>(fileURL: otherURL).save(otherState)

        let task = Task { @MainActor in
            await studio.renderClips([firstID])
        }
        var started = false
        for _ in 0..<500 {
            if gate.hasStarted() {
                started = true
                break
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(started)
        studio.attach(StudyFileStore<AudioSnippetState>(fileURL: otherURL))
        XCTAssertEqual(studio.state, otherState)
        gate.release.signal()
        await task.value

        XCTAssertFalse(studio.isRendering)
        XCTAssertEqual(studio.state, otherState)
        XCTAssertEqual(try StudyFileStore<AudioSnippetState>(fileURL: otherURL).load(), otherState)
        XCTAssertNil(try StudyFileStore<AudioSnippetState>(fileURL: storeURL).load()?.clips.first?.renderedFile)
    }

    func testExportingLongMultibyteTitlesCreatesReadableFiles() async throws {
        model.draft = makeClip(title: String(repeating: "가", count: 120))
        await model.extractDraft()
        let id = try XCTUnwrap(model.draft?.id)
        let folder = directory.appendingPathComponent("unicode-exports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let first = model.export([id], to: folder, includeText: true)
        XCTAssertEqual(first.count, 2)
        let second = model.export([id], to: folder, includeText: true)
        XCTAssertEqual(second.count, 2)
        XCTAssertTrue(Set(first).isDisjoint(with: Set(second)))
        for url in first + second {
            XCTAssertLessThanOrEqual(url.lastPathComponent.utf8.count, 255)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }
        XCTAssertEqual(try saved(id).title.count, 120)
    }
}
