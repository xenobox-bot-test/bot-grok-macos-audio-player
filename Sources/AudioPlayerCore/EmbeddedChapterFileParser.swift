import Foundation

public enum EmbeddedChapterFileParser {
    public static func markers(in data: Data) -> [EmbeddedChapterMarker] {
        let bytes = [UInt8](data)
        if bytes.count >= 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 {
            return id3ChapterMarkers(bytes)
        }
        return mp4ChapterMarkers(bytes)
    }

    public static func markers(at url: URL) -> [EmbeddedChapterMarker] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        return markers(in: data)
    }

    struct Box {
        let type: String
        let start: Int
        let contentStart: Int
        let end: Int
    }

    static func boxes(_ bytes: [UInt8], from: Int, to: Int) -> [Box] {
        var result: [Box] = []
        var offset = from
        while offset + 8 <= to {
            var size = Int(readUInt32(bytes, offset))
            let type = String(decoding: bytes[(offset + 4)..<(offset + 8)], as: UTF8.self)
            var headerLength = 8
            if size == 1 {
                guard offset + 16 <= to else { break }
                size = Int(readUInt64(bytes, offset + 8))
                headerLength = 16
            } else if size == 0 {
                size = to - offset
            }
            guard size >= headerLength, offset + size <= to else { break }
            result.append(Box(type: type, start: offset, contentStart: offset + headerLength, end: offset + size))
            offset += size
        }
        return result
    }

    static func child(_ bytes: [UInt8], of box: Box, path: [String]) -> Box? {
        var current = box
        for name in path {
            guard let next = boxes(bytes, from: current.contentStart, to: current.end).first(where: { $0.type == name }) else { return nil }
            current = next
        }
        return current
    }

    static func mp4ChapterMarkers(_ bytes: [UInt8]) -> [EmbeddedChapterMarker] {
        guard let moov = boxes(bytes, from: 0, to: bytes.count).first(where: { $0.type == "moov" }) else { return [] }
        let tracks = boxes(bytes, from: moov.contentStart, to: moov.end).filter { $0.type == "trak" }
        let referenced = chapterTrackIDs(bytes, tracks: tracks)
        for track in tracks {
            guard let id = trackID(bytes, track: track), referenced.contains(id) else { continue }
            let markers = textTrackMarkers(bytes, track: track)
            if !markers.isEmpty { return markers }
        }
        if let chpl = child(bytes, of: moov, path: ["udta", "chpl"]) {
            return neroChapterMarkers(bytes, chpl: chpl)
        }
        return []
    }

    static func trackID(_ bytes: [UInt8], track: Box) -> UInt32? {
        guard let tkhd = child(bytes, of: track, path: ["tkhd"]), tkhd.contentStart < tkhd.end else { return nil }
        let version = bytes[tkhd.contentStart]
        let offset = tkhd.contentStart + (version == 1 ? 20 : 12)
        guard offset + 4 <= tkhd.end else { return nil }
        return readUInt32(bytes, offset)
    }

    static func chapterTrackIDs(_ bytes: [UInt8], tracks: [Box]) -> Set<UInt32> {
        var ids = Set<UInt32>()
        for track in tracks {
            guard let chap = child(bytes, of: track, path: ["tref", "chap"]) else { continue }
            var offset = chap.contentStart
            while offset + 4 <= chap.end {
                ids.insert(readUInt32(bytes, offset))
                offset += 4
            }
        }
        return ids
    }

    static func textTrackMarkers(_ bytes: [UInt8], track: Box) -> [EmbeddedChapterMarker] {
        guard let mdia = child(bytes, of: track, path: ["mdia"]),
              let mdhd = child(bytes, of: mdia, path: ["mdhd"]),
              let stbl = child(bytes, of: mdia, path: ["minf", "stbl"]) else { return [] }
        let version = bytes[mdhd.contentStart]
        let timescaleOffset = mdhd.contentStart + (version == 1 ? 20 : 12)
        guard timescaleOffset + 4 <= mdhd.end else { return [] }
        let timescale = Double(readUInt32(bytes, timescaleOffset))
        guard timescale > 0 else { return [] }
        let durations = timeToSample(bytes, stbl: stbl)
        let offsets = chunkOffsets(bytes, stbl: stbl)
        let sampleChunks = sampleToChunk(bytes, stbl: stbl)
        let sizes = sampleSizes(bytes, stbl: stbl)
        guard !offsets.isEmpty, !sizes.isEmpty else { return [] }
        var sampleOffsets: [Int] = []
        for (chunkIndex, chunkOffset) in offsets.enumerated() {
            let samplesInChunk = sampleChunks(chunkIndex + 1)
            var offset = chunkOffset
            for _ in 0..<samplesInChunk {
                let sampleIndex = sampleOffsets.count
                guard sampleIndex < sizes.count else { break }
                sampleOffsets.append(offset)
                offset += sizes[sampleIndex]
            }
        }
        var markers: [EmbeddedChapterMarker] = []
        var time = 0.0
        for (index, offset) in sampleOffsets.enumerated() {
            let size = sizes[index]
            if offset + size <= bytes.count, size >= 2 {
                let length = Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
                let titleEnd = min(offset + 2 + length, offset + size)
                let title = decodeText(Array(bytes[(offset + 2)..<titleEnd]))
                markers.append(EmbeddedChapterMarker(startTime: time / timescale, title: title))
            }
            time += Double(durations(index))
        }
        return markers
    }

    static func timeToSample(_ bytes: [UInt8], stbl: Box) -> (Int) -> UInt32 {
        guard let stts = child(bytes, of: stbl, path: ["stts"]), stts.contentStart + 8 <= stts.end else { return { _ in 0 } }
        let count = Int(readUInt32(bytes, stts.contentStart + 4))
        var entries: [(count: Int, delta: UInt32)] = []
        var offset = stts.contentStart + 8
        for _ in 0..<count where offset + 8 <= stts.end {
            entries.append((Int(readUInt32(bytes, offset)), readUInt32(bytes, offset + 4)))
            offset += 8
        }
        return { index in
            var remaining = index
            for entry in entries {
                if remaining < entry.count { return entry.delta }
                remaining -= entry.count
            }
            return entries.last?.delta ?? 0
        }
    }

    static func chunkOffsets(_ bytes: [UInt8], stbl: Box) -> [Int] {
        if let stco = child(bytes, of: stbl, path: ["stco"]), stco.contentStart + 8 <= stco.end {
            let count = Int(readUInt32(bytes, stco.contentStart + 4))
            return (0..<count).compactMap { index in
                let offset = stco.contentStart + 8 + index * 4
                return offset + 4 <= stco.end ? Int(readUInt32(bytes, offset)) : nil
            }
        }
        if let co64 = child(bytes, of: stbl, path: ["co64"]), co64.contentStart + 8 <= co64.end {
            let count = Int(readUInt32(bytes, co64.contentStart + 4))
            return (0..<count).compactMap { index in
                let offset = co64.contentStart + 8 + index * 8
                return offset + 8 <= co64.end ? Int(readUInt64(bytes, offset)) : nil
            }
        }
        return []
    }

    static func sampleToChunk(_ bytes: [UInt8], stbl: Box) -> (Int) -> Int {
        guard let stsc = child(bytes, of: stbl, path: ["stsc"]), stsc.contentStart + 8 <= stsc.end else { return { _ in 1 } }
        let count = Int(readUInt32(bytes, stsc.contentStart + 4))
        var entries: [(firstChunk: Int, samplesPerChunk: Int)] = []
        var offset = stsc.contentStart + 8
        for _ in 0..<count where offset + 12 <= stsc.end {
            entries.append((Int(readUInt32(bytes, offset)), Int(readUInt32(bytes, offset + 4))))
            offset += 12
        }
        return { chunk in
            var samples = 1
            for entry in entries {
                if entry.firstChunk <= chunk { samples = entry.samplesPerChunk } else { break }
            }
            return samples
        }
    }

    static func sampleSizes(_ bytes: [UInt8], stbl: Box) -> [Int] {
        guard let stsz = child(bytes, of: stbl, path: ["stsz"]), stsz.contentStart + 12 <= stsz.end else { return [] }
        let uniform = Int(readUInt32(bytes, stsz.contentStart + 4))
        let count = Int(readUInt32(bytes, stsz.contentStart + 8))
        if uniform > 0 { return Array(repeating: uniform, count: count) }
        return (0..<count).compactMap { index in
            let offset = stsz.contentStart + 12 + index * 4
            return offset + 4 <= stsz.end ? Int(readUInt32(bytes, offset)) : nil
        }
    }

    static func neroChapterMarkers(_ bytes: [UInt8], chpl: Box) -> [EmbeddedChapterMarker] {
        var offset = chpl.contentStart + 4
        guard offset < chpl.end else { return [] }
        let version = bytes[chpl.contentStart]
        if version != 0 { offset += 4 }
        guard offset < chpl.end else { return [] }
        let count = Int(bytes[offset])
        offset += 1
        var markers: [EmbeddedChapterMarker] = []
        for _ in 0..<count {
            guard offset + 9 <= chpl.end else { break }
            let stamp = readUInt64(bytes, offset)
            let length = Int(bytes[offset + 8])
            offset += 9
            guard offset + length <= chpl.end else { break }
            let title = decodeText(Array(bytes[offset..<(offset + length)]))
            offset += length
            markers.append(EmbeddedChapterMarker(startTime: Double(stamp) / 10_000_000, title: title))
        }
        return markers
    }

    static func id3ChapterMarkers(_ bytes: [UInt8]) -> [EmbeddedChapterMarker] {
        let version = bytes[3]
        let tagSize = syncsafe(bytes, 6)
        let tagEnd = min(bytes.count, 10 + tagSize)
        var offset = 10
        if bytes[5] & 0x40 != 0, offset + 4 <= tagEnd {
            offset += version == 4 ? syncsafe(bytes, offset) : Int(readUInt32(bytes, offset)) + 4
        }
        var markers: [EmbeddedChapterMarker] = []
        while offset + 10 <= tagEnd {
            let id = String(decoding: bytes[offset..<(offset + 4)], as: UTF8.self)
            if bytes[offset] == 0 { break }
            let size = version == 4 ? syncsafe(bytes, offset + 4) : Int(readUInt32(bytes, offset + 4))
            let body = offset + 10
            guard size > 0, body + size <= tagEnd else { break }
            if id == "CHAP", let marker = chapMarker(Array(bytes[body..<(body + size)]), version: version) {
                markers.append(marker)
            }
            offset = body + size
        }
        return markers
    }

    static func chapMarker(_ body: [UInt8], version: UInt8) -> EmbeddedChapterMarker? {
        guard let terminator = body.firstIndex(of: 0), terminator + 17 <= body.count else { return nil }
        let startMilliseconds = readUInt32(body, terminator + 1)
        var offset = terminator + 17
        var title: String?
        while offset + 10 <= body.count {
            let id = String(decoding: body[offset..<(offset + 4)], as: UTF8.self)
            let size = version == 4 ? syncsafe(body, offset + 4) : Int(readUInt32(body, offset + 4))
            let start = offset + 10
            guard size > 0, start + size <= body.count else { break }
            if id == "TIT2" {
                title = decodeID3Text(Array(body[start..<(start + size)]))
                break
            }
            offset = start + size
        }
        return EmbeddedChapterMarker(startTime: Double(startMilliseconds) / 1000, title: title)
    }

    static func decodeID3Text(_ bytes: [UInt8]) -> String? {
        guard let encoding = bytes.first else { return nil }
        let payload = Array(bytes.dropFirst())
        let decoded: String?
        switch encoding {
        case 0:
            decoded = String(bytes: payload.prefix { $0 != 0 }, encoding: .isoLatin1)
        case 1:
            decoded = String(bytes: utf16Units(payload, littleEndianBOM: [0xFF, 0xFE], bigEndianBOM: [0xFE, 0xFF]), encoding: .utf16)
        case 2:
            decoded = String(bytes: utf16Units(payload, littleEndianBOM: nil, bigEndianBOM: nil), encoding: .utf16BigEndian)
        default:
            decoded = String(bytes: payload.prefix { $0 != 0 }, encoding: .utf8)
        }
        guard let decoded else { return nil }
        let scalars = decoded.unicodeScalars.drop { $0 == "\u{FEFF}" }.prefix { $0.value != 0 }
        return String(String.UnicodeScalarView(scalars))
    }

    static func utf16Units(_ payload: [UInt8], littleEndianBOM: [UInt8]?, bigEndianBOM: [UInt8]?) -> [UInt8] {
        var units = payload
        if units.count % 2 == 1 { units.removeLast() }
        var kept: [UInt8] = []
        var index = 0
        while index + 1 < units.count {
            let unit = Array(units[index..<(index + 2)])
            let isBOM = index == 0 && (unit == littleEndianBOM || unit == bigEndianBOM)
            if unit == [0, 0], !isBOM { break }
            kept.append(contentsOf: unit)
            index += 2
        }
        return kept
    }

    static func decodeText(_ bytes: [UInt8]) -> String? {
        if bytes.starts(with: [0xFE, 0xFF]) || bytes.starts(with: [0xFF, 0xFE]) {
            return String(bytes: bytes, encoding: .utf16)
        }
        return String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .isoLatin1)
    }

    static func syncsafe(_ bytes: [UInt8], _ offset: Int) -> Int {
        guard offset + 4 <= bytes.count else { return 0 }
        return (Int(bytes[offset] & 0x7F) << 21) | (Int(bytes[offset + 1] & 0x7F) << 14) | (Int(bytes[offset + 2] & 0x7F) << 7) | Int(bytes[offset + 3] & 0x7F)
    }

    static func readUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset + 4 <= bytes.count else { return 0 }
        return (UInt32(bytes[offset]) << 24) | (UInt32(bytes[offset + 1]) << 16) | (UInt32(bytes[offset + 2]) << 8) | UInt32(bytes[offset + 3])
    }

    static func readUInt64(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
        guard offset + 8 <= bytes.count else { return 0 }
        return (UInt64(readUInt32(bytes, offset)) << 32) | UInt64(readUInt32(bytes, offset + 4))
    }
}
