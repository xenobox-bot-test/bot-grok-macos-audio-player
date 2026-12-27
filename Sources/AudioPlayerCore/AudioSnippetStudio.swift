import AVFoundation
import Foundation

public enum SnippetFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case m4a
    case wav

    public var id: String { rawValue }
    public var title: String { rawValue.uppercased() }
}

public enum SnippetNormalization: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case peak
    case speech

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "Original Volume"
        case .peak: return "Normalize Peak"
        case .speech: return "Normalize Speech"
        }
    }
}

public struct SnippetCaption: Codable, Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public var text: String

    public init(start: TimeInterval, end: TimeInterval, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

public struct AudioSnippet: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var trackID: UUID
    public var sourceURL: URL
    public var episodeTitle: String
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var fadeIn: TimeInterval = 0.3
    public var fadeOut: TimeInterval = 0.5
    public var speed: Double = 1
    public var preservePitch = true
    public var normalization: SnippetNormalization = .speech
    public var format: SnippetFormat = .m4a
    public var cardText = ""
    public var captions: [SnippetCaption] = []
    public var tags: [String] = []
    public var favorite = false
    public var createdAt = Date()
    public var updatedAt = Date()
    public var renderedFile: String?
    public var renderedDuration: TimeInterval?
    public var renderedSettings: AudioSnippetSettings?
    public var lastError: String?
    public var deletedAt: Date?

    public init(trackID: UUID, sourceURL: URL, episodeTitle: String, title: String, start: TimeInterval, end: TimeInterval) {
        self.trackID = trackID
        self.sourceURL = sourceURL
        self.episodeTitle = episodeTitle
        self.title = title
        self.start = start
        self.end = end
    }

    public var settings: AudioSnippetSettings {
        AudioSnippetSettings(
            sourceURL: sourceURL,
            start: start,
            end: end,
            fadeIn: fadeIn,
            fadeOut: fadeOut,
            speed: speed,
            preservePitch: preservePitch,
            normalization: normalization,
            format: format
        )
    }

    public var needsRendering: Bool {
        renderedFile == nil || renderedSettings != settings
    }

    public var outputDuration: TimeInterval {
        guard speed > 0 else { return 0 }
        return (end - start) / speed
    }

    public var safeFileName: String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        let cleaned = title.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        var result = ""
        var bytes = 0
        for character in cleaned.prefix(100) {
            let text = String(character)
            let size = max(text.utf8.count, text.decomposedStringWithCanonicalMapping.utf8.count)
            if bytes + size > 220 { break }
            result.append(character)
            bytes += size
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return result.isEmpty ? "Audio Clip" : result
    }

    public func validate() throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 120 else {
            throw ChapterPlaylistError.invalid("Enter a clip title of 1 to 120 characters")
        }
        guard sourceURL.isFileURL else {
            throw ChapterPlaylistError.invalid("Choose a local audio file")
        }
        guard start.isFinite, end.isFinite, start >= 0, end > start,
              end - start >= 10 - 0.000_001, end - start <= 180 + 0.000_001 else {
            throw ChapterPlaylistError.invalid("Choose a clip between 10 seconds and 3 minutes long")
        }
        guard speed.isFinite, speed >= 0.5, speed <= 2 else {
            throw ChapterPlaylistError.invalid("Choose a clip speed between 0.5x and 2x")
        }
        guard fadeIn.isFinite, fadeOut.isFinite, fadeIn >= 0, fadeOut >= 0,
              fadeIn + fadeOut <= outputDuration else {
            throw ChapterPlaylistError.invalid("The fade-in and fade-out must fit within the exported clip")
        }
        guard cardText.count <= 5_000 else {
            throw ChapterPlaylistError.invalid("Use 5,000 characters or fewer for the note card")
        }
        guard tags.count <= 30, tags.allSatisfy({ !$0.isEmpty && $0.count <= 60 }),
              Set(tags.map { SnippetText.fold($0) }).count == tags.count else {
            throw ChapterPlaylistError.invalid("Use up to 30 different tags of 1 to 60 characters")
        }
        for caption in captions {
            guard caption.start.isFinite, caption.end.isFinite,
                  caption.start >= start - 0.001, caption.end <= end + 0.001,
                  caption.end > caption.start else {
                throw ChapterPlaylistError.invalid("A subtitle is outside the selected clip")
            }
        }
        if let renderedFile {
            guard !renderedFile.isEmpty,
                  renderedFile == (renderedFile as NSString).lastPathComponent,
                  renderedFile != ".", renderedFile != "..",
                  ["wav", "m4a"].contains((renderedFile as NSString).pathExtension.lowercased()) else {
                throw ChapterPlaylistError.invalid("The saved clip file name is invalid")
            }
        }
        if let renderedDuration {
            guard renderedDuration.isFinite, renderedDuration > 0 else {
                throw ChapterPlaylistError.invalid("The saved clip duration is invalid")
            }
        }
    }

    public mutating func setCaptions(from cues: [TranscriptCue]) {
        captions = cues.compactMap { cue in
            guard cue.startTime.isFinite, cue.endTime.isFinite else { return nil }
            let a = max(start, cue.startTime)
            let b = min(end, cue.endTime)
            let text = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard b > a, !text.isEmpty else { return nil }
            return SnippetCaption(start: a, end: b, text: text)
        }
    }

    public func subtitles() -> String {
        var lines: [String] = []
        let valid = captions.compactMap { caption -> SnippetCaption? in
            let a = max(start, caption.start)
            let b = min(end, caption.end)
            guard b > a else { return nil }
            return SnippetCaption(start: (a - start) / speed, end: (b - start) / speed, text: caption.text)
        }
        let source = valid.isEmpty && !cardText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? [SnippetCaption(start: 0, end: outputDuration, text: cardText)]
            : valid
        for (index, caption) in source.enumerated() {
            lines.append(String(index + 1))
            lines.append(SnippetText.subtitleTime(caption.start) + " --> " + SnippetText.subtitleTime(caption.end))
            lines.append(caption.text)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public func card() -> String {
        var lines = [
            "# " + title,
            "",
            episodeTitle + " · " + PracticeTime.format(start) + "–" + PracticeTime.format(end),
            ""
        ]
        if !cardText.isEmpty {
            lines.append(cardText)
            lines.append("")
        }
        if !captions.isEmpty {
            let transcript = captions.map { $0.text }.joined(separator: " ")
            if transcript != cardText {
                lines.append("> " + transcript)
                lines.append("")
            }
        }
        if !tags.isEmpty {
            lines.append(tags.map { "#" + $0 }.joined(separator: " "))
        }
        return lines.joined(separator: "\n")
    }
}

public struct AudioSnippetSettings: Codable, Equatable, Sendable {
    public var sourceURL: URL
    public var start: TimeInterval
    public var end: TimeInterval
    public var fadeIn: TimeInterval
    public var fadeOut: TimeInterval
    public var speed: Double
    public var preservePitch: Bool
    public var normalization: SnippetNormalization
    public var format: SnippetFormat
}

public struct SnippetPreset: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    public var fadeIn: Double
    public var fadeOut: Double
    public var speed: Double
    public var preservePitch: Bool
    public var normalization: SnippetNormalization
    public var format: SnippetFormat

    public init(name: String, snippet: AudioSnippet) {
        self.name = name
        fadeIn = snippet.fadeIn
        fadeOut = snippet.fadeOut
        speed = snippet.speed
        preservePitch = snippet.preservePitch
        normalization = snippet.normalization
        format = snippet.format
    }

    public func apply(to snippet: AudioSnippet) -> AudioSnippet {
        var result = snippet
        result.fadeIn = fadeIn
        result.fadeOut = fadeOut
        result.speed = speed
        result.preservePitch = preservePitch
        result.normalization = normalization
        result.format = format
        return result
    }
}

public struct AudioSnippetState: StudyPersistedState {
    public var clips: [AudioSnippet] = []
    public var presets: [SnippetPreset] = []
    public var selectedID: UUID?
    public var draft: AudioSnippet?
    public var defaultFormat: SnippetFormat = .m4a

    public init() {}

    public func validate() throws {
        guard Set(clips.map { $0.id }).count == clips.count,
              Set(presets.map { $0.id }).count == presets.count,
              Set(presets.map { SnippetText.fold($0.name) }).count == presets.count else {
            throw ChapterPlaylistError.invalid("The saved audio clips contain duplicates")
        }
        var files = Set<String>()
        for clip in clips {
            try clip.validate()
            if let file = clip.renderedFile {
                guard files.insert(file).inserted else {
                    throw ChapterPlaylistError.invalid("Two saved clips refer to the same audio file")
                }
            }
        }
        for preset in presets {
            guard !preset.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  preset.name.count <= 120,
                  preset.speed.isFinite, (0.5...2).contains(preset.speed),
                  preset.fadeIn.isFinite, preset.fadeOut.isFinite,
                  preset.fadeIn >= 0, preset.fadeOut >= 0 else {
                throw ChapterPlaylistError.invalid("A saved clip preset is invalid")
            }
        }
    }
}

public enum SnippetText {
    public static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func tags(_ text: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for part in text.components(separatedBy: ",") {
            let value = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty, seen.insert(fold(value)).inserted {
                result.append(value)
            }
        }
        return result
    }

    public static func subtitleTime(_ time: TimeInterval) -> String {
        let safe = time.isFinite ? max(0, min(time, 1_000_000)) : 0
        let ms = Int((safe * 1000).rounded())
        return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, (ms / 60_000) % 60, (ms / 1000) % 60, ms % 1000)
    }
}

public final class SnippetCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public func check() throws {
        lock.lock()
        let value = cancelled
        lock.unlock()
        if value { throw CancellationError() }
    }
}

public struct SnippetRenderResult: Equatable, Sendable {
    public var duration: TimeInterval
    public var peak: Float
    public var gain: Float
}

public enum AudioSnippetRenderer {
    public static let sampleRate = 44_100.0

    public static func duration(of url: URL) throws -> TimeInterval {
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else {
            throw ChapterPlaylistError.invalid("The audio file is missing. Locate the file and try again")
        }
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw ChapterPlaylistError.invalid("Could not open the audio file: \(error.localizedDescription)")
        }
        guard file.length > 0, file.processingFormat.sampleRate > 0, file.processingFormat.channelCount > 0 else {
            throw ChapterPlaylistError.invalid("The audio file is empty or uses an unsupported format")
        }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    public static func resample(
        _ input: [[Float]],
        from sourceRate: Double,
        to targetRate: Double,
        cancellation: SnippetCancellation = SnippetCancellation()
    ) throws -> [[Float]] {
        guard let first = input.first, !first.isEmpty, sourceRate > 0, targetRate > 0 else {
            throw ChapterPlaylistError.invalid("There is no audio to process")
        }
        if abs(sourceRate - targetRate) < 0.000_1 { return input }
        let ratio = sourceRate / targetRate
        let count = max(1, Int((Double(first.count) / ratio).rounded()))
        var output = input.map { _ in [Float](repeating: 0, count: count) }
        for channel in input.indices {
            for index in 0..<count {
                if index % 32_768 == 0 { try cancellation.check() }
                let position = min(Double(input[channel].count - 1), Double(index) * ratio)
                let lower = Int(position)
                let upper = min(input[channel].count - 1, lower + 1)
                let fraction = Float(position - Double(lower))
                output[channel][index] = input[channel][lower] + (input[channel][upper] - input[channel][lower]) * fraction
            }
        }
        return output
    }

    public static func stretch(
        _ input: [[Float]],
        speed: Double,
        cancellation: SnippetCancellation = SnippetCancellation()
    ) throws -> [[Float]] {
        guard speed.isFinite, speed >= 0.5, speed <= 2 else {
            throw ChapterPlaylistError.invalid("Choose a clip speed between 0.5x and 2x")
        }
        guard let first = input.first, !first.isEmpty else {
            throw ChapterPlaylistError.invalid("There is no audio to process")
        }
        if abs(speed - 1) < 0.000_001 { return input }
        let window = 1_024
        let hop = window / 2
        let count = max(1, Int((Double(first.count) / speed).rounded()))
        var output = input.map { _ in [Float](repeating: 0, count: count) }
        var weights = [Float](repeating: 0, count: count)
        var coefficients = [Float](repeating: 0, count: window)
        for index in 0..<window {
            coefficients[index] = Float(0.5 - 0.5 * cos(2 * Double.pi * Double(index) / Double(window)))
        }
        var outputStart = -hop
        while outputStart < count {
            try cancellation.check()
            let inputStart = Int((Double(outputStart) * speed).rounded())
            for offset in 0..<window {
                let target = outputStart + offset
                guard target >= 0, target < count else { continue }
                let source = inputStart + offset
                let weight = coefficients[offset]
                weights[target] += weight
                if source >= 0, source < first.count {
                    for channel in input.indices {
                        output[channel][target] += input[channel][source] * weight
                    }
                }
            }
            outputStart += hop
        }
        for index in 0..<count where weights[index] > 0.000_01 {
            for channel in output.indices {
                output[channel][index] /= weights[index]
            }
        }
        return output
    }

    public static func process(
        _ input: [[Float]],
        sourceRate: Double,
        snippet: AudioSnippet,
        cancellation: SnippetCancellation = SnippetCancellation()
    ) throws -> (samples: [[Float]], peak: Float, gain: Float) {
        try snippet.validate()
        var samples: [[Float]]
        if snippet.preservePitch {
            let converted = try resample(input, from: sourceRate, to: sampleRate, cancellation: cancellation)
            samples = try stretch(converted, speed: snippet.speed, cancellation: cancellation)
        } else {
            samples = try resample(input, from: sourceRate * snippet.speed, to: sampleRate, cancellation: cancellation)
        }
        guard let first = samples.first, !first.isEmpty else {
            throw ChapterPlaylistError.invalid("The selected audio is empty")
        }
        var peak: Float = 0
        var squares: Double = 0
        for channel in samples.indices {
            try cancellation.check()
            for index in samples[channel].indices {
                if !samples[channel][index].isFinite { samples[channel][index] = 0 }
                let value = samples[channel][index]
                peak = max(peak, abs(value))
                squares += Double(value) * Double(value)
            }
        }
        var gain: Float = 1
        if peak > 0.000_001 {
            let ceiling: Float = 0.891_250_9
            switch snippet.normalization {
            case .none:
                gain = peak > 1 ? 1 / peak : 1
            case .peak:
                gain = min(100, ceiling / peak)
            case .speech:
                let rms = Float(sqrt(squares / Double(first.count * samples.count)))
                if rms > 0 {
                    gain = min(100, min(0.125_892_5 / rms, ceiling / peak))
                }
            }
        }
        let count = first.count
        var resultPeak: Float = 0
        for index in 0..<count {
            if index % 32_768 == 0 { try cancellation.check() }
            let time = Double(index) / sampleRate
            let remaining = Double(count - 1 - index) / sampleRate
            var envelope = 1.0
            if snippet.fadeIn > 0, time < snippet.fadeIn {
                envelope = min(envelope, time / snippet.fadeIn)
            }
            if snippet.fadeOut > 0, remaining < snippet.fadeOut {
                envelope = min(envelope, remaining / snippet.fadeOut)
            }
            for channel in samples.indices {
                let value = max(-1, min(1, samples[channel][index] * gain * Float(envelope)))
                samples[channel][index] = value
                resultPeak = max(resultPeak, abs(value))
            }
        }
        return (samples, resultPeak, gain)
    }

    @discardableResult
    public static func render(
        _ snippet: AudioSnippet,
        to destination: URL,
        cancellation: SnippetCancellation = SnippetCancellation(),
        progress: @Sendable (Double) -> Void = { _ in }
    ) throws -> SnippetRenderResult {
        try snippet.validate()
        try cancellation.check()
        let manager = FileManager.default
        guard snippet.sourceURL.standardizedFileURL.resolvingSymlinksInPath() !=
                destination.standardizedFileURL.resolvingSymlinksInPath() else {
            throw ChapterPlaylistError.invalid("A clip cannot overwrite its source audio")
        }
        guard manager.fileExists(atPath: snippet.sourceURL.path) else {
            throw ChapterPlaylistError.invalid("The audio file is missing. Locate the file and try again")
        }
        let file = try AVAudioFile(forReading: snippet.sourceURL)
        let format = file.processingFormat
        let rate = format.sampleRate
        guard rate.isFinite, rate > 0, file.length > 0, format.channelCount > 0 else {
            throw ChapterPlaylistError.invalid("The audio file is empty or uses an unsupported format")
        }
        let actualDuration = Double(file.length) / rate
        guard snippet.end <= actualDuration + 0.02 else {
            throw ChapterPlaylistError.invalid("The clip ends after the audio file ends. Shorten the clip or locate the original file")
        }
        let first = min(file.length, Int64((snippet.start * rate).rounded()))
        let last = min(file.length, Int64((snippet.end * rate).rounded()))
        guard last > first else {
            throw ChapterPlaylistError.invalid("The selected audio is empty")
        }
        let channelCount = min(2, Int(format.channelCount))
        let sourceChannels = Int(format.channelCount)
        let count = Int(last - first)
        var input = [[Float]](repeating: [Float](repeating: 0, count: count), count: channelCount)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_384) else {
            throw ChapterPlaylistError.invalid("Could not prepare the audio decoder")
        }
        file.framePosition = first
        var offset = 0
        while offset < count {
            try cancellation.check()
            let requested = AVAudioFrameCount(min(16_384, count - offset))
            try file.read(into: buffer, frameCount: requested)
            let read = Int(buffer.frameLength)
            guard read > 0, let data = buffer.floatChannelData else {
                throw ChapterPlaylistError.invalid("The audio file ended unexpectedly or could not be decoded")
            }
            for channel in 0..<channelCount {
                for index in 0..<read {
                    if sourceChannels > 2 {
                        var sum: Float = 0
                        for source in 0..<sourceChannels { sum += data[source][index] }
                        input[channel][offset + index] = sum / Float(sourceChannels)
                    } else {
                        input[channel][offset + index] = data[channel][index]
                    }
                }
            }
            offset += read
            progress(0.3 * Double(offset) / Double(count))
        }
        let processed = try process(input, sourceRate: rate, snippet: snippet, cancellation: cancellation)
        input = []
        progress(0.7)
        try cancellation.check()
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let token = UUID().uuidString
        let wav = destination.deletingLastPathComponent().appendingPathComponent(".snippet-\(token).wav")
        let compressed = destination.deletingLastPathComponent().appendingPathComponent(".snippet-\(token).m4a")
        defer {
            try? manager.removeItem(at: wav)
            try? manager.removeItem(at: compressed)
        }
        try writeWAV(processed.samples, to: wav, cancellation: cancellation)
        var finished = wav
        if snippet.format == .m4a {
            try encodeM4A(from: wav, to: compressed, cancellation: cancellation)
            finished = compressed
        }
        try cancellation.check()
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: finished)
        } else {
            try manager.moveItem(at: finished, to: destination)
        }
        progress(1)
        return SnippetRenderResult(
            duration: Double(processed.samples[0].count) / sampleRate,
            peak: processed.peak,
            gain: processed.gain
        )
    }

    private static func writeWAV(_ samples: [[Float]], to url: URL, cancellation: SnippetCancellation) throws {
        let channels = samples.count
        let frames = samples.first?.count ?? 0
        guard channels > 0, frames > 0 else {
            throw ChapterPlaylistError.invalid("The rendered clip is empty")
        }
        var data = Data(capacity: 44 + frames * channels * 2)
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(frames * channels * 2)
        data.append(Data("RIFF".utf8))
        append(UInt32(36) + bytes)
        data.append(Data("WAVE".utf8))
        data.append(Data("fmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(channels))
        append(UInt32(sampleRate))
        append(UInt32(Int(sampleRate) * channels * 2))
        append(UInt16(channels * 2))
        append(UInt16(16))
        data.append(Data("data".utf8))
        append(bytes)
        for frame in 0..<frames {
            if frame % 32_768 == 0 { try cancellation.check() }
            for channel in 0..<channels {
                let value = samples[channel][frame]
                append(Int16((max(-1, min(1, value)) * 32_767).rounded()))
            }
        }
        try data.write(to: url, options: .atomic)
    }

    private static func encodeM4A(from wav: URL, to destination: URL, cancellation: SnippetCancellation) throws {
        try autoreleasepool {
            let input = try AVAudioFile(forReading: wav)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: Int(input.processingFormat.channelCount),
                AVEncoderBitRateKey: input.processingFormat.channelCount == 1 ? 96_000 : 128_000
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
                try cancellation.check()
                let count = AVAudioFrameCount(min(Int64(buffer.frameCapacity), input.length - input.framePosition))
                try input.read(into: buffer, frameCount: count)
                guard buffer.frameLength > 0 else {
                    throw ChapterPlaylistError.invalid("Could not read the audio to compress it")
                }
                try output?.write(from: buffer)
            }
            output = nil
        }
    }
}
