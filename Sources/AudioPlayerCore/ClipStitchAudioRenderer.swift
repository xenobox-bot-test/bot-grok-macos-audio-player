import AVFoundation
import Foundation

public enum ClipStitchAudioRenderer {
    private final class Reader {
        let file: AVAudioFile
        let buffer: AVAudioPCMBuffer
        var bufferStart: Int64 = 0
        var bufferCount: Int = 0

        init(url: URL, title: String) throws {
            do {
                file = try AVAudioFile(forReading: url)
            } catch {
                throw ClipStitchError.invalid("Could not read audio for \(title): \(error.localizedDescription)")
            }
            guard file.processingFormat.channelCount > 0,
                  file.processingFormat.sampleRate > 0,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8_192) else {
                throw ClipStitchError.invalid("The audio format for \(title) is not supported")
            }
            self.buffer = buffer
        }

        func sample(at index: Int64) throws -> Float {
            guard index >= 0, index < file.length else { return 0 }
            if index < bufferStart || index >= bufferStart + Int64(bufferCount) {
                file.framePosition = index
                let count = AVAudioFrameCount(min(Int64(buffer.frameCapacity), file.length - index))
                try file.read(into: buffer, frameCount: count)
                bufferStart = index
                bufferCount = Int(buffer.frameLength)
                guard bufferCount > 0 else {
                    throw ClipStitchError.invalid("The audio file ended unexpectedly")
                }
            }
            guard let channels = buffer.floatChannelData else {
                throw ClipStitchError.invalid("Could not decode the audio samples")
            }
            let offset = Int(index - bufferStart)
            let channelCount = Int(buffer.format.channelCount)
            var sum: Float = 0
            for channel in 0..<channelCount {
                sum += channels[channel][offset]
            }
            return sum / Float(channelCount)
        }
    }

    public static func render(
        manifest: StitchManifest,
        to destination: URL,
        isCancelled: () -> Bool = { false },
        progress: (Double) -> Void = { _ in }
    ) throws {
        let manager = FileManager.default
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".stitch-\(UUID().uuidString).wav")
        guard manager.createFile(atPath: temporary.path, contents: Data(repeating: 0, count: 44)) else {
            throw ClipStitchError.invalid("Could not create a temporary audio file in the export folder")
        }
        defer { try? manager.removeItem(at: temporary) }

        let sampleRate = 44_100
        let handle = try FileHandle(forUpdating: temporary)
        var closed = false
        defer {
            if !closed { try? handle.close() }
        }

        var writtenFrames: Int64 = 0
        let totalFrames = Int64((manifest.totalDuration * Double(sampleRate)).rounded())

        func appendLittle<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }

        func encode(_ sample: Float) -> Int16 {
            let safe = sample.isFinite ? max(-1, min(1, sample)) : 0
            return Int16((safe * 32_767).rounded())
        }

        for (clipIndex, item) in manifest.timeline.enumerated() {
            if isCancelled() { throw CancellationError() }
            let reader = try Reader(url: URL(fileURLWithPath: item.sourcePath), title: item.clip.trackTitle)
            let sourceRate = reader.file.processingFormat.sampleRate
            let sourceDuration = Double(reader.file.length) / sourceRate
            guard item.clip.end <= sourceDuration + 0.05 else {
                throw ClipStitchError.invalid("\(item.clip.title) extends beyond the audio in \(item.clip.trackTitle)")
            }

            let startFrame = Int64((item.outputStart * Double(sampleRate)).rounded())
            let endFrame = Int64((item.outputEnd * Double(sampleRate)).rounded())
            let frameCount = max(0, endFrame - startFrame)

            if startFrame > writtenFrames {
                try handle.seek(toOffset: UInt64(44 + writtenFrames * 2))
                var remaining = startFrame - writtenFrames
                while remaining > 0 {
                    if isCancelled() { throw CancellationError() }
                    let count = Int(min(remaining, 8_192))
                    try handle.write(contentsOf: Data(repeating: 0, count: count * 2))
                    remaining -= Int64(count)
                }
                writtenFrames = startFrame
            }

            var position: Int64 = 0
            while position < frameCount {
                if isCancelled() { throw CancellationError() }
                let count = Int(min(Int64(4_096), frameCount - position))
                let absolute = startFrame + position
                let overlap = Int(max(0, min(Int64(count), writtenFrames - absolute)))
                var existing: [UInt8] = []
                if overlap > 0 {
                    try handle.seek(toOffset: UInt64(44 + absolute * 2))
                    existing = Array(try handle.read(upToCount: overlap * 2) ?? Data())
                    guard existing.count == overlap * 2 else {
                        throw ClipStitchError.invalid("Could not mix overlapping audio clips")
                    }
                }

                var data = Data(capacity: count * 2)
                for offset in 0..<count {
                    let local = Double(position + Int64(offset)) / Double(sampleRate)
                    let sourcePosition = (item.clip.start + local) * sourceRate
                    let lower = Int64(sourcePosition.rounded(.down))
                    let fraction = Float(sourcePosition - Double(lower))
                    let first = try reader.sample(at: lower)
                    let second = try reader.sample(at: lower + 1)
                    var value = (first + (second - first) * fraction) * Float(item.gain(atLocalTime: local))
                    if offset < overlap {
                        let bits = UInt16(existing[offset * 2]) | (UInt16(existing[offset * 2 + 1]) << 8)
                        value += Float(Int16(bitPattern: bits)) / 32_767
                    }
                    appendLittle(encode(value), to: &data)
                }
                try handle.seek(toOffset: UInt64(44 + absolute * 2))
                try handle.write(contentsOf: data)
                position += Int64(count)
                writtenFrames = max(writtenFrames, startFrame + position)
                if totalFrames > 0 {
                    progress(min(1, Double(writtenFrames) / Double(totalFrames)))
                }
            }
            progress(Double(clipIndex + 1) / Double(manifest.timeline.count))
        }

        if isCancelled() { throw CancellationError() }
        guard writtenFrames > 0, writtenFrames * 2 <= Int64(UInt32.max) - 36 else {
            throw ClipStitchError.invalid("The rendered audio is empty or too large for a WAV file")
        }

        let byteCount = UInt32(writtenFrames * 2)
        var header = Data("RIFF".utf8)
        appendLittle(UInt32(36) + byteCount, to: &header)
        header.append(Data("WAVE".utf8))
        header.append(Data("fmt ".utf8))
        appendLittle(UInt32(16), to: &header)
        appendLittle(UInt16(1), to: &header)
        appendLittle(UInt16(1), to: &header)
        appendLittle(UInt32(sampleRate), to: &header)
        appendLittle(UInt32(sampleRate * 2), to: &header)
        appendLittle(UInt16(2), to: &header)
        appendLittle(UInt16(16), to: &header)
        header.append(Data("data".utf8))
        appendLittle(byteCount, to: &header)
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: header)
        try handle.close()
        closed = true

        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try manager.moveItem(at: temporary, to: destination)
        }
    }
}
