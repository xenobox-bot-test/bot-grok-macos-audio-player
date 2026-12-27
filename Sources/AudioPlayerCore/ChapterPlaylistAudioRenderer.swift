import AVFoundation
import Foundation

private struct ExportAudioFrame {
    var left: Float
    var right: Float

    static let silence = ExportAudioFrame(left: 0, right: 0)

    func mixed(with other: ExportAudioFrame, amount: Float) -> ExportAudioFrame {
        ExportAudioFrame(
            left: left + (other.left - left) * amount,
            right: right + (other.right - right) * amount
        )
    }

    var mono: Float { (left + right) * 0.5 }
}

private final class ChapterExportSource {
    private struct Chunk {
        let index: Int64
        let left: [Float]
        let right: [Float]
    }

    private let file: AVAudioFile
    private let buffer: AVAudioPCMBuffer
    private let segment: ChapterPlaylistAudioSegment
    private let chunkSize: Int64 = 8_192
    private var chunks: [Int64: Chunk] = [:]
    private var order: [Int64] = []
    private var recent: Chunk?

    init(segment: ChapterPlaylistAudioSegment) throws {
        self.segment = segment
        do {
            file = try AVAudioFile(forReading: segment.source)
        } catch {
            throw ChapterPlaylistError.invalid("Could not read \(segment.episodeTitle): \(error.localizedDescription)")
        }
        guard file.processingFormat.channelCount > 0,
              file.processingFormat.sampleRate > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8_192) else {
            throw ChapterPlaylistError.invalid("The audio format for \(segment.episodeTitle) is not supported")
        }
        let availableDuration = Double(file.length) / file.processingFormat.sampleRate
        guard segment.sourceEnd <= availableDuration else {
            throw ChapterPlaylistError.invalid("The audio file for \(segment.episodeTitle) is shorter than when the export was prepared. Check Files Again before exporting \(segment.title)")
        }
        self.buffer = buffer
    }

    private func chunk(_ index: Int64) throws -> Chunk {
        if let recent, recent.index == index { return recent }
        if let cached = chunks[index] {
            recent = cached
            return cached
        }
        let start = index * chunkSize
        let count = AVAudioFrameCount(max(0, min(chunkSize, file.length - start)))
        guard count > 0 else {
            return Chunk(index: index, left: [], right: [])
        }
        file.framePosition = start
        try file.read(into: buffer, frameCount: count)
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else {
            throw ChapterPlaylistError.invalid("Could not decode the audio for \(segment.title)")
        }
        let length = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        var left = [Float](repeating: 0, count: length)
        var right = [Float](repeating: 0, count: length)
        if channelCount == 1 {
            for i in 0..<length {
                left[i] = channels[0][i]
                right[i] = channels[0][i]
            }
        } else if channelCount == 2 {
            for i in 0..<length {
                left[i] = channels[0][i]
                right[i] = channels[1][i]
            }
        } else {
            for i in 0..<length {
                var l: Float = 0
                var r: Float = 0
                for channel in 0..<channelCount {
                    if channel % 2 == 0 {
                        l += channels[channel][i]
                    } else {
                        r += channels[channel][i]
                    }
                }
                left[i] = l / Float((channelCount + 1) / 2)
                right[i] = r / Float(channelCount / 2)
            }
        }
        let loaded = Chunk(index: index, left: left, right: right)
        if order.count >= 6 {
            let removed = order.removeFirst()
            chunks.removeValue(forKey: removed)
        }
        chunks[index] = loaded
        order.append(index)
        recent = loaded
        return loaded
    }

    private func raw(_ index: Int64) throws -> ExportAudioFrame {
        guard index >= 0, index < file.length else { return .silence }
        let key = index / chunkSize
        let offset = Int(index % chunkSize)
        if let recent, recent.index == key {
            guard offset < recent.left.count else { return .silence }
            return ExportAudioFrame(left: recent.left[offset], right: recent.right[offset])
        }
        let loaded = try chunk(key)
        guard offset < loaded.left.count else { return .silence }
        return ExportAudioFrame(left: loaded.left[offset], right: loaded.right[offset])
    }

    func frame(at relativeTime: Double) throws -> ExportAudioFrame {
        guard relativeTime >= 0 else { return .silence }
        let time = segment.sourceStart + relativeTime
        guard time < segment.sourceEnd else { return .silence }
        let position = time * file.processingFormat.sampleRate
        let lower = Int64(position.rounded(.down))
        let fraction = Float(position - Double(lower))
        let first = try raw(lower)
        if fraction == 0 { return first }
        let nextTime = Double(lower + 1) / file.processingFormat.sampleRate
        if nextTime >= segment.sourceEnd || lower + 1 >= file.length { return first }
        let second = try raw(lower + 1)
        return first.mixed(with: second, amount: fraction)
    }
}

private final class ChapterExportStream {
    private let source: ChapterExportSource
    private let segment: ChapterPlaylistAudioSegment
    private let hop = 1_024
    private var position: Int64 = 0
    private var block = 0
    private var offset = 0
    private var previous: [ExportAudioFrame] = []
    private var output: [ExportAudioFrame] = []

    init(segment: ChapterPlaylistAudioSegment) throws {
        self.segment = segment
        self.source = try ChapterExportSource(segment: segment)
    }

    private func loadBlock(start: Int) throws -> [ExportAudioFrame] {
        var frames: [ExportAudioFrame] = []
        frames.reserveCapacity(hop * 2)
        for i in 0..<(hop * 2) {
            frames.append(try source.frame(at: Double(start + i) / Double(ChapterPlaylistAudioPlan.sampleRate)))
        }
        return frames
    }

    private func bestStart(nominal: Int) throws -> Int {
        var referenceEnergy: Float = 0
        for i in stride(from: 0, to: hop, by: 32) {
            let value = previous[hop + i].mono
            referenceEnergy += value * value
        }
        if referenceEnergy < 0.00001 { return nominal }

        func score(_ shift: Int) throws -> Float {
            let start = nominal + shift
            guard start >= 0 else { return .greatestFiniteMagnitude }
            var difference: Float = 0
            for i in stride(from: 0, to: hop, by: 32) {
                let candidate = try source.frame(
                    at: Double(start + i) / Double(ChapterPlaylistAudioPlan.sampleRate)
                )
                let delta = previous[hop + i].mono - candidate.mono
                difference += delta * delta
            }
            return difference
        }

        var best = 0
        var bestScore = try score(0)
        for shift in stride(from: -256, through: 256, by: 32) where shift != 0 {
            let value = try score(shift)
            if value < bestScore {
                bestScore = value
                best = shift
            }
        }
        let coarse = best
        for shift in stride(from: coarse - 24, through: coarse + 24, by: 8) where shift != coarse {
            let value = try score(shift)
            if value < bestScore {
                bestScore = value
                best = shift
            }
        }
        return nominal + best
    }

    private func prepareBlock() throws {
        if block == 0 {
            previous = try loadBlock(start: 0)
            output = Array(previous[0..<hop])
        } else {
            let nominal = Int((Double(block * hop) * segment.rate).rounded())
            let start = try bestStart(nominal: nominal)
            let current = try loadBlock(start: start)
            for i in 0..<hop {
                let amount = Float(i) / Float(hop)
                output[i] = previous[hop + i].mixed(with: current[i], amount: amount)
            }
            previous = current
        }
        block += 1
        offset = 0
    }

    func next() throws -> ExportAudioFrame {
        defer { position += 1 }
        if abs(segment.rate - 1) < 0.0001 {
            return try source.frame(at: Double(position) / Double(ChapterPlaylistAudioPlan.sampleRate))
        }
        if output.isEmpty || offset >= hop {
            try prepareBlock()
        }
        let frame = output[offset]
        offset += 1
        return frame
    }
}

public enum ChapterPlaylistAudioRenderer {
    public static func sameFile(_ first: URL, _ second: URL) -> Bool {
        let a = first.standardizedFileURL.resolvingSymlinksInPath()
        let b = second.standardizedFileURL.resolvingSymlinksInPath()
        if a.path == b.path { return true }
        let manager = FileManager.default
        guard let left = try? manager.attributesOfItem(atPath: a.path),
              let right = try? manager.attributesOfItem(atPath: b.path),
              let leftNumber = left[.systemFileNumber] as? NSNumber,
              let rightNumber = right[.systemFileNumber] as? NSNumber,
              let leftDevice = left[.systemNumber] as? NSNumber,
              let rightDevice = right[.systemNumber] as? NSNumber else { return false }
        return leftNumber == rightNumber && leftDevice == rightDevice
    }

    public static func validateDestination(
        _ destination: URL,
        plan: ChapterPlaylistAudioPlan,
        protectedFiles: [URL] = []
    ) throws {
        let manager = FileManager.default
        guard destination.isFileURL else {
            throw ChapterPlaylistError.invalid("Choose a location on this Mac")
        }
        let parent = destination.deletingLastPathComponent()
        var parentIsDirectory: ObjCBool = false
        guard manager.fileExists(atPath: parent.path, isDirectory: &parentIsDirectory),
              parentIsDirectory.boolValue else {
            throw ChapterPlaylistError.invalid("The export folder does not exist")
        }
        let protected = protectedFiles + plan.segments.map { $0.source }
        if protected.contains(where: { sameFile($0, destination) }) {
            throw ChapterPlaylistError.invalid("Choose a new file name to keep the audio already in your library")
        }
        var isDirectory: ObjCBool = false
        let exists = manager.fileExists(atPath: destination.path, isDirectory: &isDirectory)
        switch plan.options.layout {
        case .combined:
            guard destination.pathExtension.lowercased() == plan.options.format.fileExtension else {
                throw ChapterPlaylistError.invalid("Save this audio with the .\(plan.options.format.fileExtension) extension")
            }
            if exists && isDirectory.boolValue {
                throw ChapterPlaylistError.invalid("Choose a file, not a folder, for the export")
            }
        case .separate:
            if exists {
                throw ChapterPlaylistError.invalid("A file or folder with this name already exists. Choose a new folder name")
            }
        }
    }

    public static func render(
        plan: ChapterPlaylistAudioPlan,
        to destination: URL,
        protectedFiles: [URL] = [],
        isCancelled: () -> Bool = { false },
        progress: (Double) -> Void = { _ in }
    ) throws -> ChapterPlaylistAudioResult {
        if isCancelled() { throw CancellationError() }
        guard !plan.segments.isEmpty else {
            throw ChapterPlaylistError.invalid("Select at least one available chapter to export")
        }
        guard plan.canExport else {
            let issue = plan.issues[0]
            throw ChapterPlaylistError.invalid("\(issue.title): \(issue.reason)")
        }
        try validateDestination(destination, plan: plan, protectedFiles: protectedFiles)
        let manager = FileManager.default
        let working = destination.deletingLastPathComponent()
            .appendingPathComponent(".chapter-export-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: working, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: working) }

        let analysisWeight = plan.options.balanceVolume ? 0.15 : 0
        let encodingWeight = plan.options.format == .m4a ? 0.2 : 0
        let renderWeight = 1 - analysisWeight - encodingWeight
        var analyzed: Int64 = 0
        var rendered: Int64 = 0
        var encoded: Int64 = 0
        let total = Double(max(1, plan.totalFrames))
        var lastReported = -1.0

        func report(force: Bool = false) {
            let value = analysisWeight * Double(analyzed) / total
                + renderWeight * Double(rendered) / total
                + encodingWeight * Double(encoded) / total
            if force || value - lastReported >= 0.01 {
                lastReported = value
                progress(min(0.99, max(0, value)))
            }
        }

        var gains: [Float] = []
        for segment in plan.segments {
            if isCancelled() { throw CancellationError() }
            if plan.options.balanceVolume {
                let source = try ChapterExportSource(segment: segment)
                var sum: Double = 0
                var count = 0
                var peak: Float = 0
                let length = segment.sourceEnd - segment.sourceStart
                let step = 8.0 / Double(ChapterPlaylistAudioPlan.sampleRate)
                var time = 0.0
                while time < length {
                    if count % 4_096 == 0 && isCancelled() { throw CancellationError() }
                    let frame = try source.frame(at: time)
                    let l = frame.left.isFinite ? frame.left : 0
                    let r = frame.right.isFinite ? frame.right : 0
                    peak = max(peak, max(abs(l), abs(r)))
                    sum += Double(l * l + r * r) * 0.5
                    count += 1
                    time += step
                }
                var gain: Double = 1
                if count > 0, peak > 0.0001, sum > 0 {
                    let rms = sqrt(sum / Double(count))
                    gain = min(4, max(0.25, 0.12 / rms))
                    gain = min(gain, 0.98 / Double(peak))
                }
                gains.append(Float(gain))
                analyzed += segment.frameCount + segment.pauseAfterFrames
                report()
            } else {
                gains.append(1)
            }
        }

        let groups: [[Int]] = plan.options.layout == .combined
            ? [Array(plan.segments.indices)]
            : plan.segments.indices.map { [$0] }

        let outputFolder = working.appendingPathComponent("output", isDirectory: true)
        try manager.createDirectory(at: outputFolder, withIntermediateDirectories: false)
        var exported: [ChapterPlaylistExportedAudio] = []

        for (groupIndex, group) in groups.enumerated() {
            if isCancelled() { throw CancellationError() }
            let name = plan.options.layout == .combined
                ? "audio.\(plan.options.format.fileExtension)"
                : plan.fileName(forChapter: groupIndex)
            let final = outputFolder.appendingPathComponent(name)
            let wav = plan.options.format == .wav
                ? final
                : working.appendingPathComponent("intermediate-\(groupIndex).wav")
            guard manager.createFile(atPath: wav.path, contents: Data(repeating: 0, count: 44)) else {
                throw ChapterPlaylistError.invalid("Could not create a temporary audio file in the export folder")
            }
            let handle = try FileHandle(forUpdating: wav)
            var closed = false
            defer {
                if !closed { try? handle.close() }
            }
            try handle.seek(toOffset: 44)
            var written: Int64 = 0

            for index in group {
                let segment = plan.segments[index]
                let stream = try ChapterExportStream(segment: segment)
                let gain = gains[index]
                let fade = min(
                    Int64((plan.options.fadeSeconds * Double(ChapterPlaylistAudioPlan.sampleRate)).rounded()),
                    segment.frameCount / 2
                )
                var local: Int64 = 0
                while local < segment.frameCount {
                    if isCancelled() { throw CancellationError() }
                    let count = Int(min(Int64(4_096), segment.frameCount - local))
                    var samples: [Int16] = []
                    samples.reserveCapacity(count * 2)
                    for _ in 0..<count {
                        let frame = try stream.next()
                        var envelope: Float = 1
                        if fade > 0 {
                            if local < fade {
                                envelope = Float(local) / Float(fade)
                            }
                            let remaining = segment.frameCount - 1 - local
                            if remaining < fade {
                                envelope = min(envelope, Float(remaining) / Float(fade))
                            }
                        }
                        samples.append(encode(frame.left * gain * envelope).littleEndian)
                        samples.append(encode(frame.right * gain * envelope).littleEndian)
                        local += 1
                    }
                    try samples.withUnsafeBytes { bytes in
                        try handle.write(contentsOf: Data(bytes))
                    }
                    written += Int64(count)
                    rendered += Int64(count)
                    report()
                }
                var silence = segment.pauseAfterFrames
                while silence > 0 {
                    if isCancelled() { throw CancellationError() }
                    let count = Int(min(silence, 4_096))
                    try handle.write(contentsOf: Data(repeating: 0, count: count * 4))
                    silence -= Int64(count)
                    written += Int64(count)
                    rendered += Int64(count)
                    report()
                }
            }
            guard written > 0, written * 4 <= Int64(UInt32.max) - 36 else {
                throw ChapterPlaylistError.invalid("The rendered audio is empty or too large")
            }
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: wavHeader(frames: written))
            try handle.close()
            closed = true

            if plan.options.format == .m4a {
                try encodeM4A(from: wav, to: final, isCancelled: isCancelled) { frames in
                    encoded += frames
                    report()
                }
                try manager.removeItem(at: wav)
            }

            let chapters = group.map { plan.segments[$0] }
            let title = plan.options.layout == .combined ? plan.name : plan.segments[group[0]].title
            let finalURL = plan.options.layout == .combined
                ? destination
                : destination.appendingPathComponent(name)
            exported.append(ChapterPlaylistExportedAudio(
                url: finalURL,
                title: title,
                duration: Double(written) / Double(ChapterPlaylistAudioPlan.sampleRate),
                chapters: chapters
            ))
        }

        if plan.options.layout == .separate {
            try Data(plan.chapterListText.utf8).write(
                to: outputFolder.appendingPathComponent("Chapters.txt"),
                options: .atomic
            )
        }
        if isCancelled() { throw CancellationError() }
        try validateDestination(destination, plan: plan, protectedFiles: protectedFiles)

        switch plan.options.layout {
        case .combined:
            let temporary = outputFolder.appendingPathComponent("audio.\(plan.options.format.fileExtension)")
            if manager.fileExists(atPath: destination.path) {
                _ = try manager.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try manager.moveItem(at: temporary, to: destination)
            }
        case .separate:
            try manager.moveItem(at: outputFolder, to: destination)
        }
        progress(1)
        return ChapterPlaylistAudioResult(destination: destination, audio: exported, skipped: plan.issues)
    }

    private static func encode(_ sample: Float) -> Int16 {
        let safe = sample.isFinite ? max(-1, min(1, sample)) : 0
        return Int16((safe * 32_767).rounded())
    }

    private static func wavHeader(frames: Int64) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(frames * 4)
        let rate = UInt32(ChapterPlaylistAudioPlan.sampleRate)
        data.append(Data("RIFF".utf8))
        append(UInt32(36) + bytes)
        data.append(Data("WAVE".utf8))
        data.append(Data("fmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(2))
        append(rate)
        append(rate * 4)
        append(UInt16(4))
        append(UInt16(16))
        data.append(Data("data".utf8))
        append(bytes)
        return data
    }

    private static func encodeM4A(
        from wav: URL,
        to destination: URL,
        isCancelled: () -> Bool,
        progress: (Int64) -> Void
    ) throws {
        try autoreleasepool {
            let input = try AVAudioFile(forReading: wav)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: Double(ChapterPlaylistAudioPlan.sampleRate),
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 128_000
            ]
            var output: AVAudioFile? = try AVAudioFile(
                forWriting: destination,
                settings: settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 8_192) else {
                throw ChapterPlaylistError.invalid("Could not prepare compressed audio")
            }
            while input.framePosition < input.length {
                if isCancelled() { throw CancellationError() }
                let count = AVAudioFrameCount(min(Int64(buffer.frameCapacity), input.length - input.framePosition))
                try input.read(into: buffer, frameCount: count)
                guard buffer.frameLength > 0 else {
                    throw ChapterPlaylistError.invalid("Could not read the audio to compress it")
                }
                try output?.write(from: buffer)
                progress(Int64(buffer.frameLength))
            }
            output = nil
        }
    }
}
