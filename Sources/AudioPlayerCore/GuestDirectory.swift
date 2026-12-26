import Foundation

public enum GuestRole: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case guest
    case host
    case coHost
    case panelist

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .guest: return "Guest"
        case .host: return "Host"
        case .coHost: return "Co-Host"
        case .panelist: return "Panelist"
        }
    }
}

public enum GuestDirectorySortOrder: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case mostAppearances
    case alphabetical
    case recentlyAdded
    case favoritesFirst

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mostAppearances: return "Most Appearances"
        case .alphabetical: return "Name (A-Z)"
        case .recentlyAdded: return "Recently Added"
        case .favoritesFirst: return "Favorites First"
        }
    }
}

public struct GuestAppearance: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let trackID: UUID
    public var role: GuestRole
    public var topicNote: String?
    public let addedAt: Date

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        role: GuestRole = .guest,
        topicNote: String? = nil,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.trackID = trackID
        self.role = role
        self.topicNote = GuestDirectoryAnalyzer.cleanedOptional(topicNote)
        self.addedAt = addedAt
    }
}

public struct GuestProfile: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var bio: String?
    public var isFavorite: Bool
    public var appearances: [GuestAppearance]
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        bio: String? = nil,
        isFavorite: Bool = false,
        appearances: [GuestAppearance] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = GuestDirectoryAnalyzer.normalizedName(name)
        self.bio = GuestDirectoryAnalyzer.cleanedOptional(bio)
        self.isFavorite = isFavorite
        self.appearances = appearances
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct GuestDirectoryInputItem: Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let duration: TimeInterval
    public let isPlayed: Bool
    public let isHidden: Bool
    public let noteText: String?

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        duration: TimeInterval,
        isPlayed: Bool,
        isHidden: Bool = false,
        noteText: String? = nil
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.isPlayed = isPlayed
        self.isHidden = isHidden
        self.noteText = noteText
    }
}

public struct GuestAutoSuggestion: Identifiable, Equatable, Sendable {
    public let id: String
    public let personName: String
    public let role: GuestRole
    public let trackIDs: [UUID]

    public init(personName: String, role: GuestRole = .guest, trackIDs: [UUID]) {
        let cleaned = GuestDirectoryAnalyzer.normalizedName(personName)
        self.id = cleaned.lowercased()
        self.personName = cleaned
        self.role = role
        self.trackIDs = trackIDs
    }
}

public struct GuestProfileSummary: Identifiable, Equatable, Sendable {
    public let profile: GuestProfile
    public let totalAppearances: Int
    public let playedCount: Int
    public let unplayedTrackIDs: [UUID]
    public let allTrackIDs: [UUID]
    public let distinctShowNames: [String]
    public let totalDuration: TimeInterval

    public var id: UUID { profile.id }

    public init(
        profile: GuestProfile,
        totalAppearances: Int,
        playedCount: Int,
        unplayedTrackIDs: [UUID],
        allTrackIDs: [UUID],
        distinctShowNames: [String],
        totalDuration: TimeInterval
    ) {
        self.profile = profile
        self.totalAppearances = totalAppearances
        self.playedCount = playedCount
        self.unplayedTrackIDs = unplayedTrackIDs
        self.allTrackIDs = allTrackIDs
        self.distinctShowNames = distinctShowNames
        self.totalDuration = totalDuration
    }
}

public struct GuestDirectoryPreferences: Codable, Equatable, Sendable {
    public var profiles: [GuestProfile]
    public var sortOrder: GuestDirectorySortOrder
    public var favoritesOnly: Bool
    public var roleFilter: GuestRole?

    public init(
        profiles: [GuestProfile] = [],
        sortOrder: GuestDirectorySortOrder = .mostAppearances,
        favoritesOnly: Bool = false,
        roleFilter: GuestRole? = nil
    ) {
        self.profiles = profiles
        self.sortOrder = sortOrder
        self.favoritesOnly = favoritesOnly
        self.roleFilter = roleFilter
    }

    public static let standard = GuestDirectoryPreferences()

    private enum CodingKeys: String, CodingKey {
        case profiles
        case sortOrder
        case favoritesOnly
        case roleFilter
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        profiles = try container.decodeIfPresent([GuestProfile].self, forKey: .profiles) ?? []
        sortOrder = try container.decodeIfPresent(GuestDirectorySortOrder.self, forKey: .sortOrder) ?? .mostAppearances
        favoritesOnly = try container.decodeIfPresent(Bool.self, forKey: .favoritesOnly) ?? false
        roleFilter = try container.decodeIfPresent(GuestRole.self, forKey: .roleFilter)
    }
}

public enum GuestDirectoryError: Error, LocalizedError, Equatable, Sendable {
    case emptyPersonName
    case duplicatePersonName(String)
    case profileNotFound
    case duplicateAppearance
    case cannotMergeSameProfile
    case noUnplayedEpisodes(String)
    case noAppearancesToQueue(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPersonName:
            return "Enter a person's name before saving."
        case .duplicatePersonName(let name):
            return "\(name) is already in the guest directory."
        case .profileNotFound:
            return "The selected person could not be found."
        case .duplicateAppearance:
            return "That episode is already linked to this person."
        case .cannotMergeSameProfile:
            return "Choose two different people to merge."
        case .noUnplayedEpisodes(let name):
            return "All linked episodes featuring \(name) are already played."
        case .noAppearancesToQueue(let name):
            return "No matching episodes available to queue for \(name)."
        }
    }
}

public enum GuestDirectoryAnalyzer {
    public static func normalizedName(_ raw: String) -> String {
        raw.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func cleanedOptional(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = normalizedName(raw)
        return cleaned.isEmpty ? nil : cleaned
    }

    public static func createProfile(
        name: String,
        bio: String? = nil,
        existing: [GuestProfile],
        now: Date = Date()
    ) -> Result<GuestProfile, GuestDirectoryError> {
        let cleaned = normalizedName(name)
        guard !cleaned.isEmpty else {
            return .failure(.emptyPersonName)
        }
        if existing.contains(where: { $0.name.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            return .failure(.duplicatePersonName(cleaned))
        }
        return .success(GuestProfile(name: cleaned, bio: bio, createdAt: now, updatedAt: now))
    }

    public static func updateProfile(
        id: UUID,
        name: String,
        bio: String?,
        profiles: [GuestProfile],
        now: Date = Date()
    ) -> Result<[GuestProfile], GuestDirectoryError> {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else {
            return .failure(.profileNotFound)
        }
        let cleaned = normalizedName(name)
        guard !cleaned.isEmpty else {
            return .failure(.emptyPersonName)
        }
        if profiles.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            return .failure(.duplicatePersonName(cleaned))
        }
        var updated = profiles
        updated[index].name = cleaned
        updated[index].bio = cleanedOptional(bio)
        updated[index].updatedAt = now
        return .success(updated)
    }

    public static func addAppearance(
        profileID: UUID,
        trackID: UUID,
        role: GuestRole = .guest,
        topicNote: String? = nil,
        profiles: [GuestProfile],
        now: Date = Date()
    ) -> Result<[GuestProfile], GuestDirectoryError> {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else {
            return .failure(.profileNotFound)
        }
        if profiles[index].appearances.contains(where: { $0.trackID == trackID }) {
            return .failure(.duplicateAppearance)
        }
        var updated = profiles
        updated[index].appearances.append(
            GuestAppearance(trackID: trackID, role: role, topicNote: topicNote, addedAt: now)
        )
        updated[index].updatedAt = now
        return .success(updated)
    }

    public static func removeAppearance(
        profileID: UUID,
        trackID: UUID,
        profiles: [GuestProfile],
        now: Date = Date()
    ) -> Result<[GuestProfile], GuestDirectoryError> {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else {
            return .failure(.profileNotFound)
        }
        var updated = profiles
        updated[index].appearances.removeAll { $0.trackID == trackID }
        updated[index].updatedAt = now
        return .success(updated)
    }

    public static func mergeProfiles(
        sourceID: UUID,
        into targetID: UUID,
        profiles: [GuestProfile],
        now: Date = Date()
    ) -> Result<[GuestProfile], GuestDirectoryError> {
        guard sourceID != targetID else {
            return .failure(.cannotMergeSameProfile)
        }
        guard let source = profiles.first(where: { $0.id == sourceID }),
              let targetIndex = profiles.firstIndex(where: { $0.id == targetID }) else {
            return .failure(.profileNotFound)
        }
        var updated = profiles
        var target = updated[targetIndex]
        target.isFavorite = target.isFavorite || source.isFavorite
        if let sourceBio = source.bio, !sourceBio.isEmpty {
            if let existingBio = target.bio, !existingBio.isEmpty {
                if !existingBio.localizedCaseInsensitiveContains(sourceBio) {
                    target.bio = "\(existingBio) / \(sourceBio)"
                }
            } else {
                target.bio = sourceBio
            }
        }
        let existingTrackIDs = Set(target.appearances.map(\.trackID))
        for appearance in source.appearances where !existingTrackIDs.contains(appearance.trackID) {
            target.appearances.append(appearance)
        }
        target.updatedAt = now
        updated[targetIndex] = target
        updated.removeAll { $0.id == sourceID }
        return .success(updated)
    }

    public static func detectSuggestions(
        from items: [GuestDirectoryInputItem],
        existingProfiles: [GuestProfile]
    ) -> [GuestAutoSuggestion] {
        let existingNames = Set(existingProfiles.map { $0.name.lowercased() })
        let markers: [(prefix: String, role: GuestRole)] = [
            ("guest:", .guest),
            ("interview:", .guest),
            ("host:", .host),
            ("feat.", .guest),
            ("ft.", .guest),
            (" with ", .guest)
        ]

        var buckets: [String: (displayName: String, role: GuestRole, trackIDs: [UUID])] = [:]
        for item in items where !item.isHidden {
            let sources = [item.title, item.noteText ?? ""]
            for source in sources where !source.isEmpty {
                if let match = extractCandidateName(from: source, markers: markers) {
                    let key = match.name.lowercased()
                    guard !existingNames.contains(key) else { continue }
                    if var existing = buckets[key] {
                        if !existing.trackIDs.contains(item.trackID) {
                            existing.trackIDs.append(item.trackID)
                            buckets[key] = existing
                        }
                    } else {
                        buckets[key] = (match.name, match.role, [item.trackID])
                    }
                }
            }
        }

        return buckets.values
            .map { GuestAutoSuggestion(personName: $0.displayName, role: $0.role, trackIDs: $0.trackIDs) }
            .sorted {
                if $0.trackIDs.count != $1.trackIDs.count {
                    return $0.trackIDs.count > $1.trackIDs.count
                }
                return $0.personName.localizedCaseInsensitiveCompare($1.personName) == .orderedAscending
            }
    }

    private static func extractCandidateName(
        from text: String,
        markers: [(prefix: String, role: GuestRole)]
    ) -> (name: String, role: GuestRole)? {
        let lowered = text.lowercased()
        for marker in markers {
            guard let range = lowered.range(of: marker.prefix) else { continue }
            let tail = String(text[range.upperBound...])
            let trimmed = tail.trimmingCharacters(in: .whitespacesAndNewlines)
            let separators = CharacterSet(charactersIn: "-–—|:()[]\n,;")
            let rawSegment = trimmed.components(separatedBy: separators).first ?? ""
            let words = rawSegment
                .components(separatedBy: .whitespaces)
                .filter { !$0.isEmpty }
            guard words.count >= 2, words.count <= 4 else { continue }
            let validWords = words.allSatisfy { word in
                guard let first = word.first else { return false }
                return first.isLetter && first.isUppercase
            }
            if validWords {
                return (words.joined(separator: " "), marker.role)
            }
        }
        return nil
    }

    public static func summaries(
        profiles: [GuestProfile],
        items: [GuestDirectoryInputItem],
        searchText: String = "",
        favoritesOnly: Bool = false,
        roleFilter: GuestRole? = nil,
        sortOrder: GuestDirectorySortOrder = .mostAppearances
    ) -> [GuestProfileSummary] {
        let itemMap = Dictionary(uniqueKeysWithValues: items.map { ($0.trackID, $0) })
        let query = normalizedName(searchText).lowercased()

        let built: [GuestProfileSummary] = profiles.compactMap { profile in
            if favoritesOnly && !profile.isFavorite {
                return nil
            }
            let matchingAppearances = profile.appearances.filter { appearance in
                guard let item = itemMap[appearance.trackID], !item.isHidden else { return false }
                if let roleFilter, appearance.role != roleFilter {
                    return false
                }
                return true
            }
            if roleFilter != nil && matchingAppearances.isEmpty {
                return nil
            }
            var showSet: [String] = []
            var totalDuration: TimeInterval = 0
            var playedCount = 0
            var unplayedIDs: [UUID] = []
            var allIDs: [UUID] = []
            for appearance in matchingAppearances {
                guard let item = itemMap[appearance.trackID] else { continue }
                allIDs.append(item.trackID)
                totalDuration += item.duration
                if item.isPlayed {
                    playedCount += 1
                } else {
                    unplayedIDs.append(item.trackID)
                }
                if !showSet.contains(item.showName) {
                    showSet.append(item.showName)
                }
            }
            if !query.isEmpty {
                let nameMatch = profile.name.lowercased().contains(query)
                let bioMatch = profile.bio?.lowercased().contains(query) ?? false
                let showMatch = showSet.contains { $0.lowercased().contains(query) }
                if !nameMatch && !bioMatch && !showMatch {
                    return nil
                }
            }
            return GuestProfileSummary(
                profile: profile,
                totalAppearances: allIDs.count,
                playedCount: playedCount,
                unplayedTrackIDs: unplayedIDs,
                allTrackIDs: allIDs,
                distinctShowNames: showSet.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending },
                totalDuration: totalDuration
            )
        }

        return built.sorted { lhs, rhs in
            switch sortOrder {
            case .mostAppearances:
                if lhs.totalAppearances != rhs.totalAppearances {
                    return lhs.totalAppearances > rhs.totalAppearances
                }
                return lhs.profile.name.localizedCaseInsensitiveCompare(rhs.profile.name) == .orderedAscending
            case .alphabetical:
                return lhs.profile.name.localizedCaseInsensitiveCompare(rhs.profile.name) == .orderedAscending
            case .recentlyAdded:
                if lhs.profile.updatedAt != rhs.profile.updatedAt {
                    return lhs.profile.updatedAt > rhs.profile.updatedAt
                }
                return lhs.profile.name.localizedCaseInsensitiveCompare(rhs.profile.name) == .orderedAscending
            case .favoritesFirst:
                if lhs.profile.isFavorite != rhs.profile.isFavorite {
                    return lhs.profile.isFavorite && !rhs.profile.isFavorite
                }
                if lhs.totalAppearances != rhs.totalAppearances {
                    return lhs.totalAppearances > rhs.totalAppearances
                }
                return lhs.profile.name.localizedCaseInsensitiveCompare(rhs.profile.name) == .orderedAscending
            }
        }
    }

    public static func exportMarkdown(
        summaries: [GuestProfileSummary],
        trackTitles: [UUID: String]
    ) -> String {
        var lines = ["# Podcast Guest & Host Directory", ""]
        if summaries.isEmpty {
            lines.append("No people recorded.")
            return lines.joined(separator: "\n")
        }
        for summary in summaries {
            let star = summary.profile.isFavorite ? " ★" : ""
            lines.append("## \(summary.profile.name)\(star)")
            if let bio = summary.profile.bio {
                lines.append(bio)
            }
            lines.append("- Appearances: \(summary.totalAppearances) (\(summary.playedCount) played)")
            if !summary.distinctShowNames.isEmpty {
                lines.append("- Shows: \(summary.distinctShowNames.joined(separator: ", "))")
            }
            for appearance in summary.profile.appearances {
                let title = trackTitles[appearance.trackID] ?? appearance.trackID.uuidString
                let notePart = appearance.topicNote.map { " — \($0)" } ?? ""
                lines.append("  - [\(appearance.role.displayName)] \(title)\(notePart)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
