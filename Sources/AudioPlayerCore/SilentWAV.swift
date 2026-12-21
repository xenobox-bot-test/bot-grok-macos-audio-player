import Foundation

public enum SilentWAV {
    public static func data(duration: TimeInterval = 1.0, sampleRate: UInt32 = 8_000, channels: UInt16 = 1) -> Data {
        let bitsPerSample: UInt16 = 16
        let frames = UInt32(max(0, duration) * Double(sampleRate))
        let blockAlign = channels * bitsPerSample / 8
        let dataSize = frames * UInt32(blockAlign)
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.appendLittleEndian(36 + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.appendLittleEndian(UInt32(16))
        data.appendLittleEndian(UInt16(1))
        data.appendLittleEndian(channels)
        data.appendLittleEndian(sampleRate)
        data.appendLittleEndian(sampleRate * UInt32(blockAlign))
        data.appendLittleEndian(blockAlign)
        data.appendLittleEndian(bitsPerSample)
        data.append(contentsOf: Array("data".utf8))
        data.appendLittleEndian(dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }

    public static func writeTemporaryFile(duration: TimeInterval = 1.0, name: String = UUID().uuidString) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("silent-\(name)")
            .appendingPathExtension("wav")
        try data(duration: duration).write(to: url)
        return url
    }
}

extension Data {
    fileprivate mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}
