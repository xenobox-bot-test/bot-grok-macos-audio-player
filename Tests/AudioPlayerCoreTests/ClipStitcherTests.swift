import Foundation
import XCTest
@testable import AudioPlayerCore

final class ClipStitcherTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let a = directory.appendingPathComponent("A.wav")
        let b = directory.appendingPathComponent("B.wav")
        try Data().write(to: a)
        try Data().write(to: b)
        first = AudioTrack(url: a, title: "A", duration: 120, kind: .podcast)
        second = AudioTrack(url: b, title: "B", duration: 120, kind: .podcast)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func clip(_ track: AudioTrack, _ start: Double, _ end: Double, key: String = UUID().uuidString) -> StitchClip {
        StitchClip(
            trackID: track.id,
            trackTitle: track.title,
            sourceKey: key,
            kind: .transcript,
            title: "Clip \(Int(start))",
            quote: "Words & <ideas>",
            start: start,
            end: end
        )
    }

    private var sources: [StitchSource] {
        [StitchSource(track: first), StitchSource(track: second)]
    }

    func testCrossfadePlanBuildsContinuousChaptersAndFades() throws {
        var project = StitchProject(title: "Reel", now: date)
        project.transitionSeconds = 2
        try project.add(clip(first, 0, 10))
        try project.add(clip(second, 20, 22))
        try project.add(clip(first, 30, 40))
        let plan = try ClipStitchPlanner.plan(project: project, sources: sources)
        XCTAssertEqual(plan.timeline[1].crossfadeIn, 1, accuracy: 0.001)
        XCTAssertEqual(plan.timeline[1].outputStart, 9, accuracy: 0.001)
        XCTAssertEqual(plan.timeline[1].outputEnd, 11, accuracy: 0.001)
        XCTAssertEqual(plan.timeline[2].outputStart, 10, accuracy: 0.001)
        XCTAssertEqual(plan.totalDuration, 20, accuracy: 0.001)
        XCTAssertEqual(plan.chapters.map(\.start), [0, 9, 10])
        XCTAssertEqual(plan.chapters.last?.end, 20)
        XCTAssertEqual(plan.timeline[1].gain(atLocalTime: 0.5), 0.5, accuracy: 0.001)
        XCTAssertEqual(plan.timeline[0].gain(atLocalTime: 10), 0, accuracy: 0.001)
    }

    func testGapTransitionsAndDurationLimit() throws {
        var project = StitchProject(title: "Reel", now: date)
        project.transition = .gap
        project.transitionSeconds = 3
        try project.add(clip(first, 0, 10))
        var next = clip(second, 0, 10)
        next.incomingTransition = 1
        try project.add(next)
        let plan = try ClipStitchPlanner.plan(project: project, sources: sources)
        XCTAssertEqual(plan.timeline[1].outputStart, 11)
        XCTAssertEqual(plan.totalDuration, 21)
        XCTAssertEqual(plan.timeline[1].crossfadeIn, 0)

        project.maximumDuration = 15
        XCTAssertThrowsError(try ClipStitchPlanner.plan(project: project, sources: sources))
        XCTAssertThrowsError(try ClipStitchPlanner.plan(project: StitchProject(title: "Empty", now: date), sources: sources))
    }

    func testReorderingSplittingMergingAndDuplicateRejection() throws {
        var project = StitchProject(title: "Reel", now: date)
        let a = clip(first, 0, 10, key: "a")
        let b = clip(second, 0, 8, key: "b")
        let c = clip(first, 8, 15, key: "c")
        try project.add(a)
        try project.add(b)
        try project.add(c)
        XCTAssertThrowsError(try project.add(clip(first, 0, 10, key: "a")))

        try project.move(c.id, to: 1)
        XCTAssertEqual(project.clips.map(\.id), [a.id, c.id, b.id])
        XCTAssertEqual(project.mergeAdjacent(), 1)
        XCTAssertEqual(project.clips.count, 2)
        XCTAssertEqual(project.clips[0].end, 15)

        try project.split(a.id, at: 5)
        XCTAssertEqual(project.clips.count, 3)
        XCTAssertEqual(project.clips[0].end, 5)
        XCTAssertEqual(project.clips[1].start, 5)
        XCTAssertEqual(project.clips[1].incomingTransition, 0)
        XCTAssertThrowsError(try project.split(a.id, at: 20))
        XCTAssertThrowsError(try project.move(a.id, to: 9))
        try project.remove(b.id)
        XCTAssertEqual(project.clips.count, 2)
    }

    func testMissingSourcesAndRepair() throws {
        var project = StitchProject(title: "Reel", now: date)
        try project.add(clip(first, 100, 130))
        try project.add(clip(second, 0, 10))
        XCTAssertEqual(ClipStitchPlanner.issues(for: project, sources: sources).map(\.kind), [.outOfBounds])
        XCTAssertEqual(ClipStitchPlanner.repair(&project, sources: sources, removeUnavailable: false), 1)
        XCTAssertEqual(project.clips[0].end, 120)

        try FileManager.default.removeItem(at: second.url)
        XCTAssertEqual(ClipStitchPlanner.issues(for: project, sources: sources).map(\.kind), [.missingFile])
        XCTAssertEqual(ClipStitchPlanner.repair(&project, sources: sources, removeUnavailable: false), 0)
        XCTAssertEqual(ClipStitchPlanner.repair(&project, sources: sources, removeUnavailable: true), 1)
        XCTAssertEqual(project.clips.count, 1)
        XCTAssertEqual(ClipStitchPlanner.issues(for: project, sources: []).map(\.kind), [.missingTrack])
    }

    func testExportsImportAndDestinationProtection() throws {
        var project = StitchProject(title: "Morning Reel", now: date)
        try project.add(clip(first, 1, 5))
        try project.add(clip(second, 10, 14))
        let plan = try ClipStitchPlanner.plan(project: project, sources: sources)
        let data = try ClipStitchPlanner.text(for: plan, format: .manifest)
        let imported = try ClipStitchPlanner.importedProject(from: data, now: date)
        XCTAssertNotEqual(imported.id, project.id)
        XCTAssertEqual(imported.title, project.title)
        XCTAssertEqual(imported.clips, project.clips)

        let chapters = String(decoding: try ClipStitchPlanner.text(for: plan, format: .chapters), as: UTF8.self)
        XCTAssertEqual(chapters, "00:00:00.000 Clip 1\n00:00:03.500 Clip 10\n")
        let subtitles = String(decoding: try ClipStitchPlanner.text(for: plan, format: .subtitles), as: UTF8.self)
        XCTAssertTrue(subtitles.hasPrefix("WEBVTT"))
        XCTAssertTrue(subtitles.contains("Words &amp; &lt;ideas&gt;"))

        XCTAssertThrowsError(try ClipStitchPlanner.validateDestination(first.url, format: .audio, sources: sources))
        XCTAssertThrowsError(try ClipStitchPlanner.validateDestination(directory.appendingPathComponent("reel.txt"), format: .manifest, sources: sources))
        XCTAssertNoThrow(try ClipStitchPlanner.validateDestination(directory.appendingPathComponent("reel.json"), format: .manifest, sources: sources))
        XCTAssertThrowsError(try ClipStitchPlanner.importedProject(from: Data("{}".utf8), now: date))
    }

    func testTimeParsing() throws {
        XCTAssertEqual(try ClipStitchPlanner.parseTime("12.5"), 12.5)
        XCTAssertEqual(try ClipStitchPlanner.parseTime("01:02:03.250"), 3_723.25)
        XCTAssertThrowsError(try ClipStitchPlanner.parseTime("1:60"))
        XCTAssertThrowsError(try ClipStitchPlanner.parseTime("-2"))
        XCTAssertThrowsError(try ClipStitchPlanner.parseTime(""))
        XCTAssertThrowsError(try ClipStitchPlanner.parseTime("nan"))
    }

    func testRenderWaveAudioWithCrossfade() throws {
        func writeWave(_ url: URL, amplitude: Int16) throws {
            var data = Data()
            func append<T: FixedWidthInteger>(_ value: T) {
                var little = value.littleEndian
                withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
            }
            let frames = 8_000
            data.append(Data("RIFF".utf8))
            append(UInt32(36 + frames * 2))
            data.append(Data("WAVEfmt ".utf8))
            append(UInt32(16))
            append(UInt16(1))
            append(UInt16(1))
            append(UInt32(8_000))
            append(UInt32(16_000))
            append(UInt16(2))
            append(UInt16(16))
            data.append(Data("data".utf8))
            append(UInt32(frames * 2))
            for _ in 0..<frames { append(amplitude) }
            try data.write(to: url)
        }
        try writeWave(first.url, amplitude: 8_000)
        try writeWave(second.url, amplitude: 16_000)
        var project = StitchProject(title: "Audio", now: date)
        project.transitionSeconds = 0.25
        try project.add(clip(first, 0, 1))
        try project.add(clip(second, 0, 1))
        let plan = try ClipStitchPlanner.plan(project: project, sources: sources)
        let output = directory.appendingPathComponent("out.wav")
        try ClipStitchAudioRenderer.render(manifest: plan, to: output)
        let rendered = try Data(contentsOf: output)
        XCTAssertEqual(String(decoding: rendered.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertEqual(rendered.count, 44 + Int(1.75 * 44_100) * 2)

        XCTAssertThrowsError(try ClipStitchAudioRenderer.render(manifest: plan, to: output, isCancelled: { true }))
        XCTAssertEqual(try Data(contentsOf: output), rendered)
    }
}
