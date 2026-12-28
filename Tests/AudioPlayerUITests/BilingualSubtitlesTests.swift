import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BilingualSubtitlesTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: BilingualSubtitlesModel!

    private var storeURL: URL { directory.appendingPathComponent("subtitles.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("bilingual-subtitles-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = BilingualSubtitlesModel()
        model.attach(StudyFileStore<AudioProjectState<BilingualSubtitleProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create() throws -> UUID {
        var value = try BilingualSubtitleProject(name: "Language episode", track: tracks[0])
        try value.save(BilingualSubtitleLine(start: 10, end: 20, original: "Good morning everyone", translation: "Buenos días a todos"))
        try value.save(BilingualSubtitleLine(start: 30, end: 40, original: "Welcome to the show"))
        try value.save(BilingualSubtitleLine(start: 60, end: 70, original: "See you tomorrow"))
        return try XCTUnwrap(model.add(value))
    }

    private func project() throws -> BilingualSubtitleProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPauseAfterEachLineAndDisplayPreference() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) { $0.setMode(.pauseAfterLine) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 12
        model.check()
        XCTAssertEqual(try project().displayedText, ["Good morning everyone", "Buenos días a todos"])
        XCTAssertTrue(model.updateDisplayPreference { $0.display = .translation })
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(try project().displayedText, ["Buenos días a todos"])

        engine.currentTime = 20
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().pausedAfterID, try project().lines[0].id)

        let restored = BilingualSubtitlesModel()
        restored.attach(StudyFileStore<AudioProjectState<BilingualSubtitleProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)

        XCTAssertTrue(model.play(id))
        XCTAssertNil(try project().pausedAfterID)
        XCTAssertEqual(try project().playbackCursor().segment.end, 40)
        engine.currentTime = 40
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.play(id))
        engine.currentTime = 70
        model.check()
        XCTAssertTrue(model.play(id))
        engine.currentTime = 100
        model.check()
        XCTAssertTrue(try project().finished)
        XCTAssertFalse(model.isActive)
    }

    func testRepeatingLinesAndPlayingOnlyUntranslatedLines() throws {
        let id = try create()
        let first = try project().lines[0]
        XCTAssertTrue(model.edit(id) { try $0.focus(first.id, repetitions: 2) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 20
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        XCTAssertEqual(try project().completedRepetitions, 1)
        engine.currentTime = 20
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id) {
            $0.restart()
            $0.setMode(.untranslatedOnly)
        })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 30, accuracy: 0.001)
        engine.currentTime = 40
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 60, accuracy: 0.001)
        engine.currentTime = 70
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id) {
            for index in $0.lines.indices { $0.lines[index].translation = "Traducción" }
        })
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
    }

    func testSeekingSplittingMergingAndValidation() throws {
        let id = try create()
        let first = try project().lines[0]
        XCTAssertTrue(model.play(id))
        XCTAssertTrue(model.seek(id, to: 15))
        XCTAssertTrue(model.isActive)
        model.togglePause()
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.seek(id, to: 100))
        XCTAssertFalse(model.seek(id, to: .nan))
        XCTAssertFalse(model.seek(id, to: -0.1))
        model.stop()

        let before = try project()
        let invalid = [
            BilingualSubtitleLine(start: 19, end: 25, original: "Overlap"),
            BilingualSubtitleLine(start: 25, end: 25.05, original: "Short"),
            BilingualSubtitleLine(start: 95, end: 101, original: "Outside"),
            BilingualSubtitleLine(start: 25, end: 26, original: " "),
            BilingualSubtitleLine(start: 25, end: 26, original: "Review", reviewed: true)
        ]
        for line in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(line) })
            XCTAssertEqual(try project(), before)
        }
        XCTAssertFalse(model.edit(id) { try $0.setLanguages(original: "French", translation: "french") })
        XCTAssertTrue(model.edit(id) { try $0.setLanguages(original: "English", translation: "French") })

        XCTAssertFalse(model.edit(id) { try $0.split(first.id, at: 10.05) })
        XCTAssertTrue(model.edit(id) { try $0.split(first.id, at: 15) })
        XCTAssertEqual(try project().lines.count, 4)
        let splitLines = try project().lines
        XCTAssertEqual(splitLines[0].original + " " + splitLines[1].original, "Good morning everyone")
        XCTAssertTrue(model.edit(id) { try $0.mergeWithNext(first.id) })
        XCTAssertEqual(try project().lines.count, 3)

        XCTAssertTrue(model.edit(id) { try $0.setReviewed(first.id, reviewed: true) })
        var edited = try project().lines[0]
        edited.translation = "Bonjour à tous"
        let changed = edited
        XCTAssertTrue(model.edit(id) { try $0.save(changed) })
        XCTAssertFalse(try project().lines[0].reviewed)

        XCTAssertTrue(model.edit(id) { try $0.setReviewed(first.id, reviewed: true) })
        var cleared = try project().lines[0]
        cleared.translation = ""
        let untranslated = cleared
        XCTAssertTrue(model.edit(id) { try $0.save(untranslated) })
        XCTAssertEqual(try project().lines[0].translation, "")
        XCTAssertFalse(try project().lines[0].reviewed)

        XCTAssertFalse(model.edit(id) { try $0.shift(by: 31) })
        XCTAssertTrue(model.edit(id) { try $0.shift(by: -10) })
        XCTAssertEqual(try project().lines[0].start, 0)
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().lines.count, 2)
        XCTAssertTrue(model.edit(id) { try $0.remove(first.id) })
        XCTAssertEqual(try project().lines.count, 1)
    }

    func testSubtitleImportMatchingAndExports() throws {
        let id = try create()
        let srt = """
        1
        00:00:01,000 --> 00:00:05,000
        Hello & welcome

        2
        00:00:06,000 --> 00:00:09,500
        Let's begin
        """
        XCTAssertTrue(model.edit(id) { try $0.importOriginal(Data(srt.utf8), format: .subRip) })
        XCTAssertEqual(try project().lines.count, 2)

        let vtt = """
        WEBVTT

        00:00.500 --> 00:04.000
        Hola

        00:04.000 --> 00:05.500
        Bienvenidos
        """
        XCTAssertTrue(model.edit(id) { try $0.importTranslation(Data(vtt.utf8), format: .webVTT, overwrite: false) })
        XCTAssertEqual(try project().lines[0].translation, "Hola Bienvenidos")
        XCTAssertEqual(try project().lines[1].translation, "")

        let replacement = "WEBVTT\n\n00:01.000 --> 00:05.000\nOtro\n\n00:06.000 --> 00:09.000\nOtro\n"
        XCTAssertTrue(model.edit(id) { try $0.importTranslation(Data(replacement.utf8), format: .webVTT, overwrite: false) })
        XCTAssertEqual(try project().lines[0].translation, "Hola Bienvenidos")
        XCTAssertEqual(try project().lines[1].translation, "Otro")

        let exportedVTT = try project().exportData(.vtt, display: .both)
        let vttText = String(decoding: exportedVTT, as: UTF8.self)
        XCTAssertTrue(vttText.hasPrefix("WEBVTT"))
        XCTAssertTrue(vttText.contains("Hello &amp; welcome"))
        let parsed = try BilingualSubtitleProject.parseSubtitles(exportedVTT, format: .webVTT)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertTrue(parsed[0].text.contains("Hello & welcome"))

        let exportedSRT = try project().exportData(.srt, display: .original)
        XCTAssertEqual(try BilingualSubtitleProject.parseSubtitles(exportedSRT, format: .subRip).map(\.text),
                       ["Hello & welcome", "Let's begin"])

        let json = try project().exportData(.json)
        let oldIDs = Set(try project().lines.map(\.id))
        XCTAssertTrue(model.edit(id) { try $0.importDocument(json) })
        XCTAssertTrue(oldIDs.isDisjoint(with: Set(try project().lines.map(\.id))))

        let before = try project()
        XCTAssertFalse(model.edit(id) { try $0.importOriginal(Data("invalid".utf8), format: .subRip) })
        XCTAssertFalse(model.edit(id) { try $0.importOriginal(Data(srt.utf8), format: .webVTT) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("{}".utf8)) })
        let outside = "1\n00:02:00,000 --> 00:02:05,000\nOutside\n"
        XCTAssertFalse(model.edit(id) { try $0.importOriginal(Data(outside.utf8), format: .subRip) })
        XCTAssertEqual(try project(), before)
    }

    func testRecoveryMissingAudioAndMutualExclusion() throws {
        let id = try create()
        let warnings = player.contentWarnings
        warnings.connect(player: player)
        let other = try XCTUnwrap(warnings.add(try ContentWarningProject(name: "Warnings", track: tracks[1])))
        XCTAssertTrue(model.play(id))
        engine.currentTime = 8
        model.check()
        XCTAssertTrue(warnings.play(other))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 8, accuracy: 0.001)
        XCTAssertTrue(model.play(id))
        XCTAssertFalse(warnings.isActive)
        model.stop()

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storeURL)) as? [String: Any])
        var projects = try XCTUnwrap(object["projects"] as? [Any])
        projects.append(NSNull())
        object["projects"] = projects
        try JSONSerialization.data(withJSONObject: object).write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertEqual(model.state.projects.map(\.id), [id])

        let broken = Data([0xff, 0x00])
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertFalse(model.delete(id))
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), broken)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attachedID = try XCTUnwrap(player.bilingualSubtitles.add(
            try BilingualSubtitleProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<BilingualSubtitleProject>>(
            fileURL: directory.appendingPathComponent("chapters-bilingual-subtitles.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }

    func testSpecialCharactersSurviveBothSubtitleExports() throws {
        let id = try create()
        let original = "Use <tag> & keep &amp; literal &#65; and a < b"
        let line = BilingualSubtitleLine(start: 80, end: 85, original: original,
                                         translation: "&lt;texto&gt; & más")
        XCTAssertTrue(model.edit(id) { try $0.save(line) })

        for (format, parser) in [(BilingualExportFormat.srt, TranscriptFormat.subRip),
                                 (BilingualExportFormat.vtt, TranscriptFormat.webVTT)] {
            let data = try project().exportData(format, display: .original)
            let cues = try BilingualSubtitleProject.parseSubtitles(data, format: parser)
            XCTAssertEqual(cues.last?.text, original)
            let translated = try project().exportData(format, display: .translation)
            let translatedCues = try BilingualSubtitleProject.parseSubtitles(translated, format: parser)
            XCTAssertEqual(translatedCues.last?.text, line.translation)
        }

        let exported = try project().exportData(.srt, display: .original)
        XCTAssertTrue(model.edit(id) { try $0.importOriginal(exported, format: .subRip) })
        XCTAssertEqual(try project().lines.last?.original, original)
        model.reload()
        XCTAssertEqual(try project().lines.last?.original, original)
    }

    func testSplittingClearsStalePausedSubtitle() throws {
        let id = try create()
        let first = try project().lines[0]
        XCTAssertTrue(model.edit(id) { $0.setMode(.pauseAfterLine) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 20
        model.check()
        XCTAssertEqual(try project().pausedAfterID, first.id)
        XCTAssertTrue(model.edit(id) { try $0.split(first.id, at: 15) })
        XCTAssertNil(try project().pausedAfterID)
        XCTAssertEqual(try project().lines.count, 4)
        XCTAssertNoThrow(try project().validate())
    }
}
