import Foundation

public struct EpisodeSpeedOverride: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var rate: Float

    public var id: UUID { trackID }

    public init(trackID: UUID, rate: Float) {
        self.trackID = trackID
        self.rate = PlaybackRate(rate).value
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case rate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackID = try container.decode(UUID.self, forKey: .trackID)
        let raw = try container.decode(Float.self, forKey: .rate)
        guard raw.isFinite, raw > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .rate, in: container, debugDescription: "Invalid episode speed")
        }
        rate = PlaybackRate(raw).value
    }
}

public struct EpisodeSpeedOverrideRow: Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var title: String
    public var showName: String?
    public var rate: Float
    public var showRate: Float?

    public var id: UUID { trackID }

    public init(trackID: UUID, title: String, showName: String?, rate: Float, showRate: Float?) {
        self.trackID = trackID
        self.title = title
        self.showName = showName
        self.rate = rate
        self.showRate = showRate
    }
}

public enum EpisodeSpeedOverrideError: Error, Equatable, Sendable {
    case noTrackLoaded
    case trackMissing
    case invalidRate
    case overrideMissing
    case alreadyUsingRate
    case nothingToClear

    public var message: String {
        switch self {
        case .noTrackLoaded: return "Play an episode before saving a speed just for it"
        case .trackMissing: return "That episode is no longer in the library"
        case .invalidRate: return "Episode speeds must be between 0.5x and 2x"
        case .overrideMissing: return "That episode has no saved speed of its own"
        case .alreadyUsingRate: return "That episode already uses this speed"
        case .nothingToClear: return "No episode speeds to clear"
        }
    }
}

public enum EpisodeSpeedOverrideLog {
    public static let presetRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    public static func isValid(_ rate: Float) -> Bool {
        rate.isFinite && rate >= PlaybackRate.minimum && rate <= PlaybackRate.maximum
    }

    public static func normalized(_ overrides: [EpisodeSpeedOverride]) -> [EpisodeSpeedOverride] {
        var seen = Set<UUID>()
        return overrides.filter { $0.rate.isFinite && seen.insert($0.trackID).inserted }
    }

    public static func override(for trackID: UUID, in overrides: [EpisodeSpeedOverride]) -> EpisodeSpeedOverride? {
        overrides.first { $0.trackID == trackID }
    }

    public static func rate(for trackID: UUID, in overrides: [EpisodeSpeedOverride]) -> PlaybackRate? {
        override(for: trackID, in: overrides).map { PlaybackRate($0.rate) }
    }

    public static func setting(_ rate: Float, for trackID: UUID, in overrides: [EpisodeSpeedOverride]) -> [EpisodeSpeedOverride] {
        var updated = normalized(overrides).filter { $0.trackID != trackID }
        updated.append(EpisodeSpeedOverride(trackID: trackID, rate: rate))
        return updated
    }

    public static func removing(trackID: UUID, from overrides: [EpisodeSpeedOverride]) -> [EpisodeSpeedOverride] {
        overrides.filter { $0.trackID != trackID }
    }

    public static func keeping(trackIDs present: Set<UUID>, in overrides: [EpisodeSpeedOverride]) -> [EpisodeSpeedOverride] {
        overrides.filter { present.contains($0.trackID) }
    }

    public static func rows(
        overrides: [EpisodeSpeedOverride],
        tracks: [AudioTrack],
        title: (AudioTrack) -> String,
        showRate: (AudioTrack) -> Float?
    ) -> [EpisodeSpeedOverrideRow] {
        var byID: [UUID: AudioTrack] = [:]
        for track in tracks where byID[track.id] == nil {
            byID[track.id] = track
        }
        return normalized(overrides).compactMap { override -> EpisodeSpeedOverrideRow? in
            guard let track = byID[override.trackID] else { return nil }
            return EpisodeSpeedOverrideRow(
                trackID: track.id,
                title: title(track),
                showName: ShowIdentity.name(for: track),
                rate: override.rate,
                showRate: showRate(track)
            )
        }
        .sorted { lhs, rhs in
            let order = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.trackID.uuidString < rhs.trackID.uuidString
        }
    }

    public static func matching(search: String, in rows: [EpisodeSpeedOverrideRow]) -> [EpisodeSpeedOverrideRow] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return rows }
        return rows.filter { row in
            [row.title, row.showName ?? ""].contains {
                $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    public static func rateText(_ rate: Float) -> String {
        let value = PlaybackRate(rate).value
        if value == value.rounded() {
            return String(format: "%.1fx", value)
        }
        return String(format: "%gx", value)
    }

    public static func summaryText(count: Int) -> String {
        switch count {
        case 0: return "No episode speeds"
        case 1: return "1 episode speed"
        default: return "\(count) episode speeds"
        }
    }

    public static func detailText(for row: EpisodeSpeedOverrideRow) -> String {
        var parts: [String] = []
        if let show = row.showName, !show.isEmpty, show != row.title {
            parts.append(show)
        }
        parts.append("Plays at \(rateText(row.rate))")
        if let showRate = row.showRate {
            parts.append("show remembers \(rateText(showRate))")
        }
        return parts.joined(separator: ", ")
    }

    public static func savedStatusText(title: String, rate: Float) -> String {
        "Saved \(rateText(rate)) for \(title) only"
    }

    public static func removedStatusText(title: String) -> String {
        "Removed the episode speed for \(title)"
    }
}
