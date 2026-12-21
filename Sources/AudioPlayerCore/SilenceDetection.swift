import AVFoundation
import Foundation

public struct SilenceRange: Equatable, Hashable, Sendable {
    public let start: TimeInterval
    public let end: TimeInterval

    public init(start: TimeInterval, end: TimeInterval) {
        self.start = max(0, start)
        self.end = max(self.start, end)
    }

    public var duration: TimeInterval { end - start }

    public func contains(_ time: TimeInterval) -> Bool {
        time >= start && time < end
    }
}

public struct SilenceDetectionSettings: Equatable, Sendable {
    public var thresholdDBFS: Double
    public var minimumSilenceDuration: TimeInterval
    public var windowDuration: TimeInterval

    public init(thresholdDBFS: Double = -40, minimumSilenceDuration: TimeInterval = 0.5, windowDuration: TimeInterval = 0.05) {
        self.thresholdDBFS = thresholdDBFS
        self.minimumSilenceDuration = max(0, minimumSilenceDuration)
        self.windowDuration = windowDuration > 0 ? windowDuration : 0.05
    }

    public var amplitudeThreshold: Double {
        pow(10, thresholdDBFS / 20)
    }
}

public enum SilenceDetectionError: Error, Equatable, Sendable {
    case unreadableFile
    case emptyAudio
}

public enum SilenceDetector {
    public static func detectSilence(
        samples: [Float],
        sampleRate: Double,
        settings: SilenceDetectionSettings = SilenceDetectionSettings()
    ) -> [SilenceRange] {
        guard sampleRate > 0, !samples.isEmpty else { return [] }
        let windowSize = max(1, Int((settings.windowDuration * sampleRate).rounded()))
        let threshold = settings.amplitudeThreshold
        var ranges: [SilenceRange] = []
        var silenceStartWindow: Int?
        var windowIndex = 0
        var offset = 0
        while offset < samples.count {
            let end = min(offset + windowSize, samples.count)
            let silent = rms(samples[offset..<end]) <= threshold
            if silent {
                if silenceStartWindow == nil { silenceStartWindow = windowIndex }
            } else if let startWindow = silenceStartWindow {
                ranges.append(SilenceRange(
                    start: Double(startWindow * windowSize) / sampleRate,
                    end: Double(offset) / sampleRate
                ))
                silenceStartWindow = nil
            }
            offset = end
            windowIndex += 1
        }
        if let startWindow = silenceStartWindow {
            ranges.append(SilenceRange(
                start: Double(startWindow * windowSize) / sampleRate,
                end: Double(samples.count) / sampleRate
            ))
        }
        return ranges.filter { $0.duration + 1e-9 >= settings.minimumSilenceDuration }
    }

    public static func detectSilence(
        inWAV data: Data,
        settings: SilenceDetectionSettings = SilenceDetectionSettings()
    ) throws -> [SilenceRange] {
        let decoded = try WAVDecoder.decode(data)
        return detectSilence(samples: decoded.samples, sampleRate: decoded.sampleRate, settings: settings)
    }

    public static func detectSilence(
        inFileAt url: URL,
        settings: SilenceDetectionSettings = SilenceDetectionSettings()
    ) throws -> [SilenceRange] {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw SilenceDetectionError.unreadableFile
        }
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0, format.channelCount > 0 else { throw SilenceDetectionError.emptyAudio }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw SilenceDetectionError.unreadableFile
        }
        do {
            try file.read(into: buffer)
        } catch {
            throw SilenceDetectionError.unreadableFile
        }
        guard let channels = buffer.floatChannelData else { throw SilenceDetectionError.unreadableFile }
        let frames = Int(buffer.frameLength)
        let channelCount = Int(format.channelCount)
        var mono = [Float](repeating: 0, count: frames)
        for channel in 0..<channelCount {
            let pointer = channels[channel]
            for frame in 0..<frames {
                mono[frame] += pointer[frame] / Float(channelCount)
            }
        }
        return detectSilence(samples: mono, sampleRate: format.sampleRate, settings: settings)
    }

    static func rms(_ window: ArraySlice<Float>) -> Double {
        guard !window.isEmpty else { return 0 }
        var sum = 0.0
        for sample in window {
            sum += Double(sample) * Double(sample)
        }
        return (sum / Double(window.count)).squareRoot()
    }
}

public enum SilenceSkipper {
    public static func skipTarget(at time: TimeInterval, ranges: [SilenceRange]) -> TimeInterval? {
        ranges.first { $0.contains(time) && $0.end > time }?.end
    }

    public static func merged(_ ranges: [SilenceRange]) -> [SilenceRange] {
        let ordered = ranges.sorted { $0.start < $1.start }
        var result: [SilenceRange] = []
        for range in ordered {
            if let last = result.last, range.start <= last.end {
                result[result.count - 1] = SilenceRange(start: last.start, end: max(last.end, range.end))
            } else {
                result.append(range)
            }
        }
        return result
    }
}

struct DecodedWAV: Equatable {
    let samples: [Float]
    let sampleRate: Double
}

enum WAVDecoder {
    static func decode(_ data: Data) throws -> DecodedWAV {
        let bytes = [UInt8](data)
        guard bytes.count >= 12,
              Array(bytes[0..<4]) == Array("RIFF".utf8),
              Array(bytes[8..<12]) == Array("WAVE".utf8) else {
            throw SilenceDetectionError.unreadableFile
        }
        var offset = 12
        var formatCode: UInt16 = 0
        var channels = 0
        var sampleRate = 0.0
        var bitsPerSample = 0
        var audioFormatSeen = false
        while offset + 8 <= bytes.count {
            let chunkID = String(decoding: bytes[offset..<offset + 4], as: UTF8.self)
            let chunkSize = Int(readUInt32(bytes, offset + 4))
            let body = offset + 8
            if chunkID == "fmt ", body + 16 <= bytes.count {
                formatCode = readUInt16(bytes, body)
                channels = Int(readUInt16(bytes, body + 2))
                sampleRate = Double(readUInt32(bytes, body + 4))
                bitsPerSample = Int(readUInt16(bytes, body + 14))
                audioFormatSeen = true
            } else if chunkID == "data" {
                guard audioFormatSeen, channels > 0, sampleRate > 0 else {
                    throw SilenceDetectionError.unreadableFile
                }
                let end = min(body + chunkSize, bytes.count)
                let samples = try decodeSamples(
                    Array(bytes[body..<end]),
                    formatCode: formatCode,
                    channels: channels,
                    bitsPerSample: bitsPerSample
                )
                return DecodedWAV(samples: samples, sampleRate: sampleRate)
            }
            offset = body + chunkSize + (chunkSize % 2)
        }
        throw SilenceDetectionError.unreadableFile
    }

    static func decodeSamples(_ bytes: [UInt8], formatCode: UInt16, channels: Int, bitsPerSample: Int) throws -> [Float] {
        let bytesPerSample = bitsPerSample / 8
        guard bytesPerSample > 0 else { throw SilenceDetectionError.unreadableFile }
        let frameSize = bytesPerSample * channels
        let frames = bytes.count / frameSize
        var result = [Float](repeating: 0, count: frames)
        for frame in 0..<frames {
            var sum: Float = 0
            for channel in 0..<channels {
                let index = frame * frameSize + channel * bytesPerSample
                sum += sample(bytes, at: index, formatCode: formatCode, bitsPerSample: bitsPerSample)
            }
            result[frame] = sum / Float(channels)
        }
        return result
    }

    static func sample(_ bytes: [UInt8], at index: Int, formatCode: UInt16, bitsPerSample: Int) -> Float {
        switch (formatCode, bitsPerSample) {
        case (1, 8):
            return (Float(bytes[index]) - 128) / 128
        case (1, 16):
            let value = Int16(bitPattern: readUInt16(bytes, index))
            return Float(value) / 32768
        case (1, 24):
            var value = Int32(bytes[index]) | Int32(bytes[index + 1]) << 8 | Int32(bytes[index + 2]) << 16
            if value & 0x800000 != 0 { value |= ~0xFFFFFF }
            return Float(value) / 8_388_608
        case (1, 32):
            return Float(Int32(bitPattern: readUInt32(bytes, index))) / 2_147_483_648
        case (3, 32):
            return Float(bitPattern: readUInt32(bytes, index))
        default:
            return 0
        }
    }

    static func readUInt16(_ bytes: [UInt8], _ index: Int) -> UInt16 {
        UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8
    }

    static func readUInt32(_ bytes: [UInt8], _ index: Int) -> UInt32 {
        UInt32(bytes[index]) | UInt32(bytes[index + 1]) << 8 | UInt32(bytes[index + 2]) << 16 | UInt32(bytes[index + 3]) << 24
    }
}
