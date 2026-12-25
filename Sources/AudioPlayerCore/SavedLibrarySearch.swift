import Foundation

public struct SavedLibrarySearchCriteria: Codable, Equatable, Hashable, Sendable {
    public var searchText: String
    public var section: LibrarySection
    public var listeningStatusFilter: ListeningStatusFilter
    public var durationFilter: LibraryDurationFilter
    public var ratingFilter: LibraryRatingFilter
    public var showsOnlyTracksWithNotes: Bool

    public init(
        searchText: String = "",
        section: LibrarySection = .allTracks,
        listeningStatusFilter: ListeningStatusFilter = .all,
        durationFilter: LibraryDurationFilter = .anyLength,
        ratingFilter: LibraryRatingFilter = .anyRating,
        showsOnlyTracksWithNotes: Bool = false
    ) {
        self.searchText = SavedLibrarySearchCollection.normalizedSearchText(searchText)
        self.section = section
        self.listeningStatusFilter = listeningStatusFilter
        self.durationFilter = durationFilter
        self.ratingFilter = ratingFilter
        self.showsOnlyTracksWithNotes = showsOnlyTracksWithNotes
    }

    private enum CodingKeys: String, CodingKey {
        case searchText
        case section
        case listeningStatusFilter
        case durationFilter
        case ratingFilter
        case showsOnlyTracksWithNotes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            searchText: (try? container.decodeIfPresent(String.self, forKey: .searchText)) ?? "",
            section: LibrarySection(rawValue: ((try? container.decodeIfPresent(String.self, forKey: .section)) ?? nil) ?? "") ?? .allTracks,
            listeningStatusFilter: ListeningStatusFilter(rawValue: ((try? container.decodeIfPresent(String.self, forKey: .listeningStatusFilter)) ?? nil) ?? "") ?? .all,
            durationFilter: LibraryDurationFilter(rawValue: ((try? container.decodeIfPresent(String.self, forKey: .durationFilter)) ?? nil) ?? "") ?? .anyLength,
            ratingFilter: LibraryRatingFilter(rawValue: ((try? container.decodeIfPresent(String.self, forKey: .ratingFilter)) ?? nil) ?? "") ?? .anyRating,
            showsOnlyTracksWithNotes: ((try? container.decodeIfPresent(Bool.self, forKey: .showsOnlyTracksWithNotes)) ?? nil) ?? false
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(searchText, forKey: .searchText)
        try container.encode(section.rawValue, forKey: .section)
        try container.encode(listeningStatusFilter.rawValue, forKey: .listeningStatusFilter)
        try container.encode(durationFilter.rawValue, forKey: .durationFilter)
        try container.encode(ratingFilter.rawValue, forKey: .ratingFilter)
        try container.encode(showsOnlyTracksWithNotes, forKey: .showsOnlyTracksWithNotes)
    }

    public var hasAnyCondition: Bool {
        !searchText.isEmpty
            || section != .allTracks
            || listeningStatusFilter != .all
            || durationFilter != .anyLength
            || ratingFilter != .anyRating
            || showsOnlyTracksWithNotes
    }

    public var summaryParts: [String] {
        var parts: [String] = []
        if section != .allTracks {
            parts.append(section.title)
        }
        if !searchText.isEmpty {
            parts.append("Search \u{201C}\(searchText)\u{201D}")
        }
        if listeningStatusFilter != .all {
            parts.append(listeningStatusFilter.title)
        }
        if durationFilter != .anyLength {
            parts.append(durationFilter.title)
        }
        if ratingFilter != .anyRating {
            parts.append(ratingFilter.title)
        }
        if showsOnlyTracksWithNotes {
            parts.append("With Notes")
        }
        return parts
    }

    public var summaryText: String {
        let parts = summaryParts
        return parts.isEmpty ? "All tracks" : parts.joined(separator: ", ")
    }
}

public struct SavedLibrarySearch: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var criteria: SavedLibrarySearchCriteria

    public init(id: UUID = UUID(), name: String, criteria: SavedLibrarySearchCriteria) {
        self.id = id
        self.name = SavedLibrarySearchCollection.normalizedName(name) ?? ""
        self.criteria = criteria
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case criteria
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        guard SavedLibrarySearchCollection.normalizedName(name) != nil else {
            throw DecodingError.dataCorruptedError(forKey: .name, in: container, debugDescription: "Saved search name is empty")
        }
        self.init(
            id: try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            name: name,
            criteria: try container.decodeIfPresent(SavedLibrarySearchCriteria.self, forKey: .criteria) ?? SavedLibrarySearchCriteria()
        )
    }

    public var sidebarTitle: String {
        name
    }
}

public enum SavedLibrarySearchError: Error, LocalizedError, Equatable, Sendable {
    case emptyName
    case nameTooLong(Int)
    case duplicateName(String)
    case noConditions
    case tooManySavedSearches(Int)
    case notFound

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return "Enter a name for this saved search"
        case .nameTooLong(let limit):
            return "Saved search names can be up to \(limit) characters"
        case .duplicateName(let name):
            return "A saved search named \(name) already exists"
        case .noConditions:
            return "Type a search or choose a section or filter before saving"
        case .tooManySavedSearches(let limit):
            return "You can keep up to \(limit) saved searches"
        case .notFound:
            return "That saved search no longer exists"
        }
    }
}

public enum SavedLibrarySearchCollection {
    public static let maximumNameLength = 60
    public static let maximumSavedSearches = 50
    public static let maximumSearchTextLength = 200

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

    public static func normalizedSearchText(_ text: String) -> String {
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return String(collapsed.prefix(maximumSearchTextLength))
    }

    public static func containsName(_ name: String, in searches: [SavedLibrarySearch], excluding excludedID: UUID? = nil) -> Bool {
        let key = nameKey(name)
        return searches.contains { $0.id != excludedID && nameKey($0.name) == key }
    }

    public static func validationError(
        name: String,
        criteria: SavedLibrarySearchCriteria,
        existing: [SavedLibrarySearch],
        excluding excludedID: UUID? = nil,
        checksLimit: Bool = true
    ) -> SavedLibrarySearchError? {
        guard let normalized = normalizedName(name) else { return .emptyName }
        guard normalized.count <= maximumNameLength else { return .nameTooLong(maximumNameLength) }
        if containsName(normalized, in: existing, excluding: excludedID) {
            return .duplicateName(normalized)
        }
        guard criteria.hasAnyCondition else { return .noConditions }
        if checksLimit, excludedID == nil, existing.count >= maximumSavedSearches {
            return .tooManySavedSearches(maximumSavedSearches)
        }
        return nil
    }

    public static func normalized(_ searches: [SavedLibrarySearch]) -> [SavedLibrarySearch] {
        var seenIDs = Set<UUID>()
        var seenNames = Set<String>()
        var result: [SavedLibrarySearch] = []
        for search in searches {
            guard let name = normalizedName(search.name), name.count <= maximumNameLength else { continue }
            guard search.criteria.hasAnyCondition else { continue }
            guard seenIDs.insert(search.id).inserted else { continue }
            guard seenNames.insert(nameKey(name)).inserted else { continue }
            guard result.count < maximumSavedSearches else { break }
            var cleaned = search
            cleaned.name = name
            result.append(cleaned)
        }
        return result
    }

    public static func suggestedName(for criteria: SavedLibrarySearchCriteria, existing: [SavedLibrarySearch]) -> String {
        let base: String
        if !criteria.searchText.isEmpty {
            base = criteria.searchText
        } else if criteria.section != .allTracks {
            base = criteria.section.title
        } else if let first = criteria.summaryParts.first {
            base = first
        } else {
            base = "Saved Search"
        }
        let trimmedBase = String(base.prefix(maximumNameLength))
        guard containsName(trimmedBase, in: existing) else { return trimmedBase }
        var counter = 2
        while true {
            let suffix = " \(counter)"
            let candidate = String(trimmedBase.prefix(maximumNameLength - suffix.count)) + suffix
            if !containsName(candidate, in: existing) {
                return candidate
            }
            counter += 1
        }
    }

    public static func duplicateName(for name: String, existing: [SavedLibrarySearch]) -> String {
        let base = normalizedName(name) ?? "Saved Search"
        var counter = 1
        while true {
            let suffix = counter == 1 ? " Copy" : " Copy \(counter)"
            let candidate = String(base.prefix(maximumNameLength - suffix.count)) + suffix
            if !containsName(candidate, in: existing) {
                return candidate
            }
            counter += 1
        }
    }
}

struct SkippedSavedLibrarySearchEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedSavedLibrarySearchEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedSavedLibrarySearchEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotSavedSearchKeys: String, CodingKey {
    case savedLibrarySearches
}

extension LibrarySnapshot {
    static func decodeSavedLibrarySearches(from decoder: Decoder) -> [SavedLibrarySearch] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotSavedSearchKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .savedLibrarySearches) else { return [] }
        var searches: [SavedLibrarySearch] = []
        while !array.isAtEnd {
            if let search = try? array.decode(SavedLibrarySearch.self) {
                searches.append(search)
            } else if (try? array.decode(SkippedSavedLibrarySearchEntry.self)) == nil {
                break
            }
        }
        return SavedLibrarySearchCollection.normalized(searches)
    }
}
