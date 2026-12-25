import Foundation

public struct TrackTagAssignment: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var name: String

    public var id: String { trackID.uuidString + "\u{1F}" + TrackTagLog.key(name) }

    public init(trackID: UUID, name: String) {
        self.trackID = trackID
        self.name = name
    }
}

public struct TrackTagSummary: Equatable, Hashable, Sendable, Identifiable {
    public var key: String
    public var name: String
    public var trackCount: Int

    public var id: String { key }

    public init(key: String, name: String, trackCount: Int) {
        self.key = key
        self.name = name
        self.trackCount = trackCount
    }

    public var sidebarTitle: String {
        "\(name) (\(trackCount))"
    }
}

public enum TrackTagLog {
    public static let maximumNameLength = 32
    public static let maximumTagsPerTrack = 12

    public static func normalizedName(_ raw: String) -> String? {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty, collapsed.count <= maximumNameLength else { return nil }
        return collapsed
    }

    public static func key(_ name: String) -> String {
        (normalizedName(name) ?? name.trimmingCharacters(in: .whitespacesAndNewlines)).lowercased()
    }

    public static func normalized(_ assignments: [TrackTagAssignment]) -> [TrackTagAssignment] {
        var seen = Set<String>()
        var counts: [UUID: Int] = [:]
        var displayNames: [String: String] = [:]
        var result: [TrackTagAssignment] = []
        for assignment in assignments {
            guard let name = normalizedName(assignment.name) else { continue }
            let tagKey = name.lowercased()
            guard seen.insert(assignment.trackID.uuidString + "\u{1F}" + tagKey).inserted else { continue }
            let count = counts[assignment.trackID, default: 0]
            guard count < maximumTagsPerTrack else { continue }
            counts[assignment.trackID] = count + 1
            let display = displayNames[tagKey] ?? name
            displayNames[tagKey] = display
            result.append(TrackTagAssignment(trackID: assignment.trackID, name: display))
        }
        return result
    }

    public static func tags(for trackID: UUID, in assignments: [TrackTagAssignment]) -> [String] {
        normalized(assignments).filter { $0.trackID == trackID }.map(\.name)
    }

    public static func contains(_ name: String, trackID: UUID, in assignments: [TrackTagAssignment]) -> Bool {
        let tagKey = key(name)
        return assignments.contains { $0.trackID == trackID && key($0.name) == tagKey }
    }

    public static func adding(_ name: String, to trackID: UUID, in assignments: [TrackTagAssignment]) -> [TrackTagAssignment] {
        guard let normalizedTag = normalizedName(name) else { return normalized(assignments) }
        let current = normalized(assignments)
        guard !contains(normalizedTag, trackID: trackID, in: current) else { return current }
        guard current.filter({ $0.trackID == trackID }).count < maximumTagsPerTrack else { return current }
        return normalized(current + [TrackTagAssignment(trackID: trackID, name: normalizedTag)])
    }

    public static func removing(_ name: String, from trackID: UUID, in assignments: [TrackTagAssignment]) -> [TrackTagAssignment] {
        let tagKey = key(name)
        return normalized(assignments).filter { !($0.trackID == trackID && key($0.name) == tagKey) }
    }

    public static func removingAll(from trackID: UUID, in assignments: [TrackTagAssignment]) -> [TrackTagAssignment] {
        normalized(assignments).filter { $0.trackID != trackID }
    }

    public static func renaming(_ oldName: String, to newName: String, in assignments: [TrackTagAssignment]) -> [TrackTagAssignment] {
        guard let normalizedNew = normalizedName(newName) else { return normalized(assignments) }
        let oldKey = key(oldName)
        let newKey = normalizedNew.lowercased()
        let current = normalized(assignments)
        let existingDisplay = current.first { key($0.name) == newKey && key($0.name) != oldKey }?.name
        let displayName = existingDisplay ?? normalizedNew
        let renamed = current.map { assignment -> TrackTagAssignment in
            guard key(assignment.name) == oldKey else { return assignment }
            return TrackTagAssignment(trackID: assignment.trackID, name: displayName)
        }
        var seen = Set<String>()
        var result: [TrackTagAssignment] = []
        for assignment in renamed {
            guard seen.insert(assignment.trackID.uuidString + "\u{1F}" + key(assignment.name)).inserted else { continue }
            result.append(assignment)
        }
        return result
    }

    public static func deleting(_ name: String, in assignments: [TrackTagAssignment]) -> [TrackTagAssignment] {
        let tagKey = key(name)
        return normalized(assignments).filter { key($0.name) != tagKey }
    }

    public static func keeping(trackIDs present: Set<UUID>, in assignments: [TrackTagAssignment]) -> [TrackTagAssignment] {
        normalized(assignments).filter { present.contains($0.trackID) }
    }

    public static func trackIDs(tagged name: String, in assignments: [TrackTagAssignment]) -> Set<UUID> {
        let tagKey = key(name)
        return Set(normalized(assignments).filter { key($0.name) == tagKey }.map(\.trackID))
    }

    public static func summaries(_ assignments: [TrackTagAssignment], present: Set<UUID>? = nil) -> [TrackTagSummary] {
        var order: [String] = []
        var names: [String: String] = [:]
        var tracks: [String: Set<UUID>] = [:]
        for assignment in normalized(assignments) {
            if let present, !present.contains(assignment.trackID) { continue }
            let tagKey = key(assignment.name)
            if names[tagKey] == nil {
                order.append(tagKey)
                names[tagKey] = assignment.name
            }
            tracks[tagKey, default: []].insert(assignment.trackID)
        }
        return order
            .map { TrackTagSummary(key: $0, name: names[$0] ?? $0, trackCount: tracks[$0]?.count ?? 0) }
            .sorted { lhs, rhs in
                let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                if order != .orderedSame { return order == .orderedAscending }
                return lhs.key < rhs.key
            }
    }

    public static func displayName(for key: String, in assignments: [TrackTagAssignment]) -> String? {
        normalized(assignments).first { self.key($0.name) == key }?.name
    }

    public static func matchesSearch(_ search: String, trackID: UUID, in assignments: [TrackTagAssignment]) -> Bool {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return false }
        return tags(for: trackID, in: assignments).contains { $0.lowercased().contains(needle) }
    }

    public static func badgeText(for tags: [String], visibleLimit: Int = 2) -> String? {
        guard !tags.isEmpty else { return nil }
        let shown = tags.prefix(visibleLimit).map { "#" + $0 }
        let hidden = tags.count - shown.count
        let text = shown.joined(separator: " ")
        return hidden > 0 ? text + " +\(hidden)" : text
    }

    public static func helpText(for tags: [String]) -> String? {
        guard !tags.isEmpty else { return nil }
        return "Tags: " + tags.joined(separator: ", ")
    }
}

struct SkippedTrackTagEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedTrackTagEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedTrackTagEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}
