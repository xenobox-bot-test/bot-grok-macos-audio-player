import Foundation

public enum SmartPlaylistMatchMode: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case all
    case any

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "Match All Rules"
        case .any: return "Match Any Rule"
        }
    }
}

public enum SmartPlaylistTextComparison: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case contains
    case doesNotContain
    case isExactly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .contains: return "contains"
        case .doesNotContain: return "does not contain"
        case .isExactly: return "is"
        }
    }
}

public enum SmartPlaylistRule: Codable, Equatable, Hashable, Sendable {
    case tag(String)
    case withoutTag(String)
    case minimumRating(Int)
    case unrated
    case listeningStatus(ListeningStatus)
    case durationMinutes(minimum: Double?, maximum: Double?)
    case show(SmartPlaylistTextComparison, String)
    case title(SmartPlaylistTextComparison, String)
    case kind(MediaKind)
    case favorite(Bool)
    case hasNote(Bool)

    private enum CodingKeys: String, CodingKey {
        case type
        case text
        case stars
        case status
        case minimumMinutes
        case maximumMinutes
        case comparison
        case kind
        case flag
    }

    private enum RuleType: String {
        case tag
        case withoutTag
        case minimumRating
        case unrated
        case listeningStatus
        case durationMinutes
        case show
        case title
        case kind
        case favorite
        case hasNote
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawType = try container.decode(String.self, forKey: .type)
        guard let type = RuleType(rawValue: rawType) else {
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown smart playlist rule")
        }
        switch type {
        case .tag:
            self = .tag(try container.decodeIfPresent(String.self, forKey: .text) ?? "")
        case .withoutTag:
            self = .withoutTag(try container.decodeIfPresent(String.self, forKey: .text) ?? "")
        case .minimumRating:
            self = .minimumRating(try container.decodeIfPresent(Int.self, forKey: .stars) ?? 0)
        case .unrated:
            self = .unrated
        case .listeningStatus:
            let raw = try container.decodeIfPresent(String.self, forKey: .status) ?? ""
            guard let status = ListeningStatus(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(forKey: .status, in: container, debugDescription: "Unknown listening status")
            }
            self = .listeningStatus(status)
        case .durationMinutes:
            self = .durationMinutes(
                minimum: try container.decodeIfPresent(Double.self, forKey: .minimumMinutes),
                maximum: try container.decodeIfPresent(Double.self, forKey: .maximumMinutes)
            )
        case .show, .title:
            let rawComparison = try container.decodeIfPresent(String.self, forKey: .comparison) ?? SmartPlaylistTextComparison.contains.rawValue
            let comparison = SmartPlaylistTextComparison(rawValue: rawComparison) ?? .contains
            let text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
            self = type == .show ? .show(comparison, text) : .title(comparison, text)
        case .kind:
            let raw = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
            guard let kind = MediaKind(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "Unknown media kind")
            }
            self = .kind(kind)
        case .favorite:
            self = .favorite(try container.decodeIfPresent(Bool.self, forKey: .flag) ?? true)
        case .hasNote:
            self = .hasNote(try container.decodeIfPresent(Bool.self, forKey: .flag) ?? true)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .tag(let name):
            try container.encode(RuleType.tag.rawValue, forKey: .type)
            try container.encode(name, forKey: .text)
        case .withoutTag(let name):
            try container.encode(RuleType.withoutTag.rawValue, forKey: .type)
            try container.encode(name, forKey: .text)
        case .minimumRating(let stars):
            try container.encode(RuleType.minimumRating.rawValue, forKey: .type)
            try container.encode(stars, forKey: .stars)
        case .unrated:
            try container.encode(RuleType.unrated.rawValue, forKey: .type)
        case .listeningStatus(let status):
            try container.encode(RuleType.listeningStatus.rawValue, forKey: .type)
            try container.encode(status.rawValue, forKey: .status)
        case .durationMinutes(let minimum, let maximum):
            try container.encode(RuleType.durationMinutes.rawValue, forKey: .type)
            try container.encodeIfPresent(minimum, forKey: .minimumMinutes)
            try container.encodeIfPresent(maximum, forKey: .maximumMinutes)
        case .show(let comparison, let text):
            try container.encode(RuleType.show.rawValue, forKey: .type)
            try container.encode(comparison.rawValue, forKey: .comparison)
            try container.encode(text, forKey: .text)
        case .title(let comparison, let text):
            try container.encode(RuleType.title.rawValue, forKey: .type)
            try container.encode(comparison.rawValue, forKey: .comparison)
            try container.encode(text, forKey: .text)
        case .kind(let kind):
            try container.encode(RuleType.kind.rawValue, forKey: .type)
            try container.encode(kind.rawValue, forKey: .kind)
        case .favorite(let flag):
            try container.encode(RuleType.favorite.rawValue, forKey: .type)
            try container.encode(flag, forKey: .flag)
        case .hasNote(let flag):
            try container.encode(RuleType.hasNote.rawValue, forKey: .type)
            try container.encode(flag, forKey: .flag)
        }
    }

    public var summaryText: String {
        switch self {
        case .tag(let name):
            return "Tag is \(name)"
        case .withoutTag(let name):
            return "Tag is not \(name)"
        case .minimumRating(let stars):
            return stars == 1 ? "Rated 1 star or more" : "Rated \(stars) stars or more"
        case .unrated:
            return "Not rated"
        case .listeningStatus(let status):
            return "Listening status is \(status.title)"
        case .durationMinutes(let minimum, let maximum):
            switch (minimum, maximum) {
            case (let minimum?, let maximum?):
                return "Length between \(SmartPlaylistRule.minutesText(minimum)) and \(SmartPlaylistRule.minutesText(maximum)) min"
            case (let minimum?, nil):
                return "Length at least \(SmartPlaylistRule.minutesText(minimum)) min"
            case (nil, let maximum?):
                return "Length at most \(SmartPlaylistRule.minutesText(maximum)) min"
            case (nil, nil):
                return "Any length"
            }
        case .show(let comparison, let text):
            return "Show or artist \(comparison.title) \(text)"
        case .title(let comparison, let text):
            return "Title \(comparison.title) \(text)"
        case .kind(let kind):
            return kind == .podcast ? "Podcasts" : "Music"
        case .favorite(let flag):
            return flag ? "Favorites" : "Not favorites"
        case .hasNote(let flag):
            return flag ? "Has a note" : "Has no note"
        }
    }

    public static func minutesText(_ minutes: Double) -> String {
        if minutes == minutes.rounded(), let whole = Int(exactly: minutes) {
            return String(whole)
        }
        return String(format: "%.1f", minutes)
    }
}

public enum SmartPlaylistError: Error, LocalizedError, Equatable, Sendable {
    case emptyName
    case nameTooLong(Int)
    case duplicateName(String)
    case noRules
    case tooManyRules(Int)
    case emptyRuleText(Int)
    case invalidRating(Int)
    case invalidDuration(Int)
    case notFound

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return "Enter a smart playlist name"
        case .nameTooLong(let limit):
            return "Smart playlist names can be up to \(limit) characters"
        case .duplicateName(let name):
            return "A smart playlist named \(name) already exists"
        case .noRules:
            return "Add at least one rule"
        case .tooManyRules(let limit):
            return "A smart playlist can have up to \(limit) rules"
        case .emptyRuleText(let index):
            return "Rule \(index + 1) needs a value"
        case .invalidRating(let index):
            return "Rule \(index + 1) needs a rating from 1 to 5 stars"
        case .invalidDuration(let index):
            return "Rule \(index + 1) needs a length in minutes, with the shortest no longer than the longest"
        case .notFound:
            return "That smart playlist no longer exists"
        }
    }
}

public struct SmartPlaylist: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var matchMode: SmartPlaylistMatchMode
    public var rules: [SmartPlaylistRule]

    public init(id: UUID = UUID(), name: String, matchMode: SmartPlaylistMatchMode = .all, rules: [SmartPlaylistRule] = []) {
        self.id = id
        self.name = SmartPlaylistCollection.normalizedName(name) ?? ""
        self.matchMode = matchMode
        self.rules = rules
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case matchMode
        case rules
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawMode = try container.decodeIfPresent(String.self, forKey: .matchMode) ?? SmartPlaylistMatchMode.all.rawValue
        self.init(
            id: try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            name: try container.decodeIfPresent(String.self, forKey: .name) ?? "",
            matchMode: SmartPlaylistMatchMode(rawValue: rawMode) ?? .all,
            rules: try container.decodeIfPresent([SmartPlaylistRule].self, forKey: .rules) ?? []
        )
    }

    public var rulesSummaryText: String {
        guard !rules.isEmpty else { return "No rules" }
        let joiner = matchMode == .all ? " and " : " or "
        return rules.map(\.summaryText).joined(separator: joiner)
    }
}

public struct SmartPlaylistContext: Sendable {
    public var tags: [TrackTagAssignment]
    public var ratings: [TrackRating]
    public var listeningStatuses: [ListeningStatusRecord]
    public var favoriteTrackIDs: Set<UUID>
    public var notedTrackIDs: Set<UUID>

    public init(
        tags: [TrackTagAssignment] = [],
        ratings: [TrackRating] = [],
        listeningStatuses: [ListeningStatusRecord] = [],
        favoriteTrackIDs: Set<UUID> = [],
        notedTrackIDs: Set<UUID> = []
    ) {
        self.tags = tags
        self.ratings = ratings
        self.listeningStatuses = listeningStatuses
        self.favoriteTrackIDs = favoriteTrackIDs
        self.notedTrackIDs = notedTrackIDs
    }
}

public enum SmartPlaylistCollection {
    public static let maximumNameLength = 60
    public static let maximumRules = 10
    public static let maximumTextLength = 100

    public static func normalizedName(_ name: String) -> String? {
        let collapsed = name
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    public static func nameKey(_ name: String) -> String {
        (normalizedName(name) ?? "")
            .precomposedStringWithCanonicalMapping
            .lowercased()
    }

    public static func normalizedText(_ text: String) -> String? {
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty, collapsed.count <= maximumTextLength else { return nil }
        return collapsed
    }

    public static func normalizedRule(_ rule: SmartPlaylistRule) -> SmartPlaylistRule? {
        switch rule {
        case .tag(let name):
            guard let normalized = TrackTagLog.normalizedName(name) else { return nil }
            return .tag(normalized)
        case .withoutTag(let name):
            guard let normalized = TrackTagLog.normalizedName(name) else { return nil }
            return .withoutTag(normalized)
        case .minimumRating(let stars):
            guard TrackRatingLog.isValid(stars) else { return nil }
            return rule
        case .durationMinutes(let minimum, let maximum):
            if let minimum, !minimum.isFinite || minimum < 0 { return nil }
            if let maximum, !maximum.isFinite || maximum < 0 { return nil }
            if minimum == nil, maximum == nil { return nil }
            if let minimum, let maximum, minimum > maximum { return nil }
            return rule
        case .show(let comparison, let text):
            guard let normalized = normalizedText(text) else { return nil }
            return .show(comparison, normalized)
        case .title(let comparison, let text):
            guard let normalized = normalizedText(text) else { return nil }
            return .title(comparison, normalized)
        case .unrated, .listeningStatus, .kind, .favorite, .hasNote:
            return rule
        }
    }

    public static func validationError(name: String, rules: [SmartPlaylistRule], existing: [SmartPlaylist], excluding excludedID: UUID? = nil) -> SmartPlaylistError? {
        guard let normalized = normalizedName(name) else { return .emptyName }
        guard normalized.count <= maximumNameLength else { return .nameTooLong(maximumNameLength) }
        if containsName(normalized, in: existing, excluding: excludedID) {
            return .duplicateName(normalized)
        }
        guard !rules.isEmpty else { return .noRules }
        guard rules.count <= maximumRules else { return .tooManyRules(maximumRules) }
        for (index, rule) in rules.enumerated() {
            guard normalizedRule(rule) == nil else { continue }
            switch rule {
            case .minimumRating:
                return .invalidRating(index)
            case .durationMinutes:
                return .invalidDuration(index)
            default:
                return .emptyRuleText(index)
            }
        }
        return nil
    }

    public static func normalized(_ playlists: [SmartPlaylist]) -> [SmartPlaylist] {
        var seenIDs = Set<UUID>()
        var seenNames = Set<String>()
        var result: [SmartPlaylist] = []
        for playlist in playlists {
            guard let name = normalizedName(playlist.name), name.count <= maximumNameLength else { continue }
            guard seenIDs.insert(playlist.id).inserted else { continue }
            guard seenNames.insert(nameKey(name)).inserted else { continue }
            let rules = playlist.rules.compactMap(normalizedRule)
            guard !rules.isEmpty, rules.count <= maximumRules else { continue }
            result.append(SmartPlaylist(id: playlist.id, name: name, matchMode: playlist.matchMode, rules: rules))
        }
        return result
    }

    public static func containsName(_ name: String, in playlists: [SmartPlaylist], excluding excludedID: UUID? = nil) -> Bool {
        let key = nameKey(name)
        guard !key.isEmpty else { return false }
        return playlists.contains { $0.id != excludedID && nameKey($0.name) == key }
    }

    public static func duplicateName(for name: String, in playlists: [SmartPlaylist]) -> String {
        let base = normalizedName(name) ?? "Smart Playlist"
        var candidate = "\(base) Copy"
        var counter = 2
        while containsName(candidate, in: playlists) {
            candidate = "\(base) Copy \(counter)"
            counter += 1
        }
        return candidate
    }

    private static func folded(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func textMatches(_ value: String?, comparison: SmartPlaylistTextComparison, text: String) -> Bool {
        let needle = folded(text)
        guard let value else { return comparison == .doesNotContain }
        let haystack = folded(value)
        switch comparison {
        case .contains:
            return haystack.contains(needle)
        case .doesNotContain:
            return !haystack.contains(needle)
        case .isExactly:
            return haystack == needle
        }
    }

    public static func matches(_ rule: SmartPlaylistRule, track: AudioTrack, context: SmartPlaylistContext) -> Bool {
        switch rule {
        case .tag(let name):
            return TrackTagLog.contains(name, trackID: track.id, in: context.tags)
        case .withoutTag(let name):
            return !TrackTagLog.contains(name, trackID: track.id, in: context.tags)
        case .minimumRating(let stars):
            guard let rated = TrackRatingLog.stars(for: track.id, in: context.ratings) else { return false }
            return rated >= stars
        case .unrated:
            return TrackRatingLog.stars(for: track.id, in: context.ratings) == nil
        case .listeningStatus(let status):
            return ListeningStatusLog.status(of: track.id, in: context.listeningStatuses) == status
        case .durationMinutes(let minimum, let maximum):
            let minutes = (track.duration.isFinite ? max(0, track.duration) : 0) / 60
            if let minimum, minutes < minimum { return false }
            if let maximum, minutes > maximum { return false }
            return true
        case .show(let comparison, let text):
            if comparison == .doesNotContain {
                return textMatches(track.album, comparison: comparison, text: text)
                    && textMatches(track.artist, comparison: comparison, text: text)
            }
            return textMatches(track.album, comparison: comparison, text: text)
                || textMatches(track.artist, comparison: comparison, text: text)
        case .title(let comparison, let text):
            return textMatches(track.title, comparison: comparison, text: text)
        case .kind(let kind):
            return track.kind == kind
        case .favorite(let flag):
            return context.favoriteTrackIDs.contains(track.id) == flag
        case .hasNote(let flag):
            return context.notedTrackIDs.contains(track.id) == flag
        }
    }

    public static func matches(_ playlist: SmartPlaylist, track: AudioTrack, context: SmartPlaylistContext) -> Bool {
        guard !playlist.rules.isEmpty else { return false }
        switch playlist.matchMode {
        case .all:
            return playlist.rules.allSatisfy { matches($0, track: track, context: context) }
        case .any:
            return playlist.rules.contains { matches($0, track: track, context: context) }
        }
    }

    public static func tracks(matching playlist: SmartPlaylist, in tracks: [AudioTrack], context: SmartPlaylistContext) -> [AudioTrack] {
        var seen = Set<UUID>()
        return tracks.filter { track in
            guard seen.insert(track.id).inserted else { return false }
            return matches(playlist, track: track, context: context)
        }
    }
}

struct SkippedSmartPlaylistEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedSmartPlaylistEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedSmartPlaylistEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}
