import Foundation

public struct AudioClip: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var trackID: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var note: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        title: String? = nil,
        start: TimeInterval,
        end: TimeInterval,
        note: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.trackID = trackID
        self.start = start.isFinite ? max(0, start) : 0
        self.end = end.isFinite ? max(0, end) : 0
        self.title = AudioClipLog.normalizedTitle(title) ?? AudioClipLog.defaultTitle(start: self.start, end: self.end)
        self.note = AudioClipLog.normalizedNote(note)
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case trackID
        case title
        case start
        case end
        case note
        case createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let start = try container.decode(TimeInterval.self, forKey: .start)
        let end = try container.decode(TimeInterval.self, forKey: .end)
        guard start.isFinite, end.isFinite, start >= 0, end - start >= AudioClipLog.minimumLength - 0.000_1 else {
            throw DecodingError.dataCorruptedError(forKey: .end, in: container, debugDescription: "Clip range is invalid")
        }
        self.init(
            id: try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            trackID: try container.decode(UUID.self, forKey: .trackID),
            title: try container.decodeIfPresent(String.self, forKey: .title),
            start: start,
            end: end,
            note: try container.decodeIfPresent(String.self, forKey: .note),
            createdAt: ((try? container.decodeIfPresent(Date.self, forKey: .createdAt)) ?? nil) ?? Date(timeIntervalSince1970: 0)
        )
    }

    public var duration: TimeInterval {
        max(0, end - start)
    }

    public var rangeText: String {
        "\(AudioClipLog.clock(start)) to \(AudioClipLog.clock(end))"
    }

    public func contains(_ time: TimeInterval) -> Bool {
        time >= start && time < end
    }
}

public enum AudioClipError: Error, LocalizedError, Equatable, Sendable {
    case noTrackLoaded
    case startNotMarked
    case endNotMarked
    case invalidTime(String)
    case endBeforeStart
    case tooShort(TimeInterval)
    case endAfterTrackEnd
    case titleTooLong(Int)
    case duplicateRange(String)
    case tooManyClipsForTrack(Int)
    case notFound
    case trackMissing

    public var errorDescription: String? {
        switch self {
        case .noTrackLoaded:
            return "Play a track before saving a clip"
        case .startNotMarked:
            return "Set the clip start first"
        case .endNotMarked:
            return "Set the clip end first"
        case .invalidTime(let text):
            return "\(text) is not a time like 1:23 or 1:02:03"
        case .endBeforeStart:
            return "The clip end must come after the clip start"
        case .tooShort(let minimum):
            return "A clip must be at least \(Int(minimum)) second long"
        case .endAfterTrackEnd:
            return "The clip end is past the end of the track"
        case .titleTooLong(let limit):
            return "Clip titles can be up to \(limit) characters"
        case .duplicateRange(let title):
            return "This track already has a clip for that range named \(title)"
        case .tooManyClipsForTrack(let limit):
            return "A track can have up to \(limit) clips"
        case .notFound:
            return "That clip no longer exists"
        case .trackMissing:
            return "The track for this clip is no longer in the library"
        }
    }
}

public enum AudioClipSortOrder: String, CaseIterable, Identifiable, Sendable {
    case trackOrder
    case newestFirst
    case title

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .trackOrder: return "Track and Start Time"
        case .newestFirst: return "Newest First"
        case .title: return "Title"
        }
    }
}

public enum AudioClipLog {
    public static let minimumLength: TimeInterval = 1
    public static let maximumTitleLength = 80
    public static let maximumNoteLength = 500
    public static let maximumClipsPerTrack = 100

    public static func collapsed(_ text: String) -> String {
        text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func normalizedTitle(_ title: String?) -> String? {
        guard let title else { return nil }
        let value = collapsed(title)
        return value.isEmpty ? nil : value
    }

    public static func normalizedNote(_ note: String?) -> String? {
        guard let note else { return nil }
        let lines = note
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var result: [String] = []
        for line in lines {
            if line.isEmpty, result.last?.isEmpty ?? true { continue }
            result.append(line)
        }
        while result.last?.isEmpty == true { result.removeLast() }
        let joined = result.joined(separator: "\n")
        return joined.isEmpty ? nil : String(joined.prefix(maximumNoteLength))
    }

    public static func clock(_ time: TimeInterval) -> String {
        let total = Int(max(0, time.isFinite ? time : 0).rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public static func clockWithFraction(_ time: TimeInterval) -> String {
        let safe = max(0, time.isFinite ? time : 0)
        let whole = safe.rounded(.down)
        let fraction = Int(((safe - whole) * 1000).rounded(.down))
        guard fraction > 0 else { return clock(safe) }
        return clock(safe) + String(format: ".%03d", fraction)
    }

    public static func defaultTitle(start: TimeInterval, end: TimeInterval) -> String {
        "Clip \(clock(start)) to \(clock(end))"
    }

    public static func durationText(_ duration: TimeInterval) -> String {
        let total = Int(max(0, duration).rounded())
        if total < 60 { return "\(total) sec" }
        let minutes = total / 60
        let seconds = total % 60
        return seconds == 0 ? "\(minutes) min" : "\(minutes) min \(seconds) sec"
    }

    public static func parseTime(_ text: String) -> Result<TimeInterval, AudioClipError> {
        switch GoToTimeInput.parse(text) {
        case .time(let time):
            return .success(time)
        case .empty, .invalid:
            return .failure(.invalidTime(text.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
    }

    public static func rangeError(start: TimeInterval, end: TimeInterval, trackDuration: TimeInterval?) -> AudioClipError? {
        guard start.isFinite, end.isFinite, start >= 0, end >= 0 else { return .endBeforeStart }
        guard end > start else { return .endBeforeStart }
        guard end - start >= minimumLength - 0.000_1 else { return .tooShort(minimumLength) }
        if let trackDuration, trackDuration > 0, end > trackDuration + 0.5 {
            return .endAfterTrackEnd
        }
        return nil
    }

    public static func sameRange(_ lhs: AudioClip, trackID: UUID, start: TimeInterval, end: TimeInterval) -> Bool {
        lhs.trackID == trackID && abs(lhs.start - start) < 0.5 && abs(lhs.end - end) < 0.5
    }

    public static func clips(for trackID: UUID, in clips: [AudioClip]) -> [AudioClip] {
        clips.filter { $0.trackID == trackID }.sorted { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.end < rhs.end
        }
    }

    public static func normalized(_ clips: [AudioClip]) -> [AudioClip] {
        var seenIDs = Set<UUID>()
        var counts: [UUID: Int] = [:]
        var result: [AudioClip] = []
        for clip in clips {
            guard clip.start.isFinite, clip.end.isFinite, clip.start >= 0, clip.end - clip.start >= minimumLength - 0.000_1 else { continue }
            guard seenIDs.insert(clip.id).inserted else { continue }
            guard !result.contains(where: { sameRange($0, trackID: clip.trackID, start: clip.start, end: clip.end) }) else { continue }
            let count = counts[clip.trackID, default: 0]
            guard count < maximumClipsPerTrack else { continue }
            counts[clip.trackID] = count + 1
            var cleaned = clip
            cleaned.title = String(clip.title.prefix(maximumTitleLength))
            result.append(cleaned)
        }
        return result
    }

    public static func keeping(trackIDs present: Set<UUID>, in clips: [AudioClip]) -> [AudioClip] {
        clips.filter { present.contains($0.trackID) }
    }

    public static func sorted(_ clips: [AudioClip], by order: AudioClipSortOrder, trackOrder: [UUID], titles: [UUID: String]) -> [AudioClip] {
        switch order {
        case .newestFirst:
            return clips.sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        case .title:
            return clips.sorted { lhs, rhs in
                let comparison = lhs.title.localizedStandardCompare(rhs.title)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return lhs.start < rhs.start
            }
        case .trackOrder:
            var positions: [UUID: Int] = [:]
            for (index, id) in trackOrder.enumerated() where positions[id] == nil {
                positions[id] = index
            }
            return clips.sorted { lhs, rhs in
                let left = positions[lhs.trackID] ?? Int.max
                let right = positions[rhs.trackID] ?? Int.max
                if left != right { return left < right }
                if lhs.trackID != rhs.trackID {
                    let leftTitle = titles[lhs.trackID] ?? ""
                    let rightTitle = titles[rhs.trackID] ?? ""
                    let comparison = leftTitle.localizedStandardCompare(rightTitle)
                    if comparison != .orderedSame { return comparison == .orderedAscending }
                    return lhs.trackID.uuidString < rhs.trackID.uuidString
                }
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                return lhs.end < rhs.end
            }
        }
    }

    public static func matches(_ clip: AudioClip, search: String, trackTitle: String?) -> Bool {
        let query = collapsed(search).precomposedStringWithCanonicalMapping.lowercased()
        guard !query.isEmpty else { return true }
        let fields = [clip.title, clip.note ?? "", trackTitle ?? "", clip.rangeText]
        return fields.contains { $0.precomposedStringWithCanonicalMapping.lowercased().contains(query) }
    }

    public static func exportText(_ clips: [AudioClip], trackTitle: (UUID) -> String?) -> String {
        clips.map { clip in
            var line = "\(trackTitle(clip.trackID) ?? "Unknown Track")\t\(clip.title)\t\(clock(clip.start))\t\(clock(clip.end))"
            if let note = clip.note {
                line += "\t" + note.replacingOccurrences(of: "\n", with: " ")
            }
            return line
        }.joined(separator: "\n")
    }
}

struct SkippedAudioClipEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedAudioClipEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedAudioClipEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotAudioClipKeys: String, CodingKey {
    case audioClips
}

extension LibrarySnapshot {
    static func decodeAudioClips(from decoder: Decoder) -> [AudioClip] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotAudioClipKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .audioClips) else { return [] }
        var clips: [AudioClip] = []
        while !array.isAtEnd {
            if let clip = try? array.decode(AudioClip.self) {
                clips.append(clip)
            } else if (try? array.decode(SkippedAudioClipEntry.self)) == nil {
                break
            }
        }
        return AudioClipLog.normalized(clips)
    }
}
