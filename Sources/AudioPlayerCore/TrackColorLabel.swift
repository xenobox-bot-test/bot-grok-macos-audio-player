import Foundation

public enum TrackColorLabel: String, Codable, CaseIterable, Identifiable, Sendable {
    case red
    case orange
    case yellow
    case green
    case blue
    case purple
    case gray

    public var id: String { rawValue }

    public var defaultName: String {
        switch self {
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .blue: return "Blue"
        case .purple: return "Purple"
        case .gray: return "Gray"
        }
    }
}

public enum TrackColorLabelFilter: Codable, Equatable, Hashable, Sendable, Identifiable {
    case anyLabel
    case unlabeled
    case color(TrackColorLabel)

    public var id: String { storageValue }

    public var storageValue: String {
        switch self {
        case .anyLabel: return "any"
        case .unlabeled: return "unlabeled"
        case .color(let color): return color.rawValue
        }
    }

    public static let choices: [TrackColorLabelFilter] = [.anyLabel, .unlabeled] + TrackColorLabel.allCases.map { .color($0) }

    public static func stored(_ rawValue: String?) -> TrackColorLabelFilter {
        guard let rawValue else { return .anyLabel }
        if rawValue == "unlabeled" { return .unlabeled }
        if let color = TrackColorLabel(rawValue: rawValue) { return .color(color) }
        return .anyLabel
    }

    public var isActive: Bool { self != .anyLabel }

    public func includes(_ label: TrackColorLabel?) -> Bool {
        switch self {
        case .anyLabel: return true
        case .unlabeled: return label == nil
        case .color(let color): return label == color
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = TrackColorLabelFilter.stored(try? container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(storageValue)
    }
}

public struct TrackColorLabelAssignment: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var color: TrackColorLabel

    public var id: UUID { trackID }

    public init(trackID: UUID, color: TrackColorLabel) {
        self.trackID = trackID
        self.color = color
    }
}

public struct TrackColorLabelSettings: Codable, Equatable, Sendable {
    public static let standard = TrackColorLabelSettings()
    public static let maximumNameLength = 24

    public var assignments: [TrackColorLabelAssignment]
    public var customNames: [String: String]
    public var filter: TrackColorLabelFilter

    public init(
        assignments: [TrackColorLabelAssignment] = [],
        customNames: [String: String] = [:],
        filter: TrackColorLabelFilter = .anyLabel
    ) {
        self.assignments = TrackColorLabelLog.normalized(assignments)
        self.customNames = TrackColorLabelLog.normalizedNames(customNames)
        self.filter = filter
    }

    private enum CodingKeys: String, CodingKey {
        case assignments
        case customNames
        case filter
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let assignments = ((try? container.decodeIfPresent([TrackColorLabelAssignment].self, forKey: .assignments)) ?? nil) ?? []
        let names = ((try? container.decodeIfPresent([String: String].self, forKey: .customNames)) ?? nil) ?? [:]
        let filter = ((try? container.decodeIfPresent(TrackColorLabelFilter.self, forKey: .filter)) ?? nil) ?? .anyLabel
        self.init(assignments: assignments, customNames: names, filter: filter)
    }
}

public enum TrackColorLabelLog {
    public static func normalized(_ assignments: [TrackColorLabelAssignment]) -> [TrackColorLabelAssignment] {
        var latest: [UUID: TrackColorLabel] = [:]
        var order: [UUID] = []
        for assignment in assignments {
            if latest[assignment.trackID] == nil {
                order.append(assignment.trackID)
            }
            latest[assignment.trackID] = assignment.color
        }
        return order.compactMap { id in latest[id].map { TrackColorLabelAssignment(trackID: id, color: $0) } }
    }

    public static func normalizedName(_ raw: String) -> String? {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return String(collapsed.prefix(TrackColorLabelSettings.maximumNameLength))
    }

    public static func normalizedNames(_ names: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in names {
            guard let color = TrackColorLabel(rawValue: key), let name = normalizedName(value), name != color.defaultName else { continue }
            result[color.rawValue] = name
        }
        return result
    }

    public static func color(for trackID: UUID, in assignments: [TrackColorLabelAssignment]) -> TrackColorLabel? {
        assignments.last { $0.trackID == trackID }?.color
    }

    public static func setting(_ color: TrackColorLabel, for trackID: UUID, in assignments: [TrackColorLabelAssignment]) -> [TrackColorLabelAssignment] {
        normalized(assignments.filter { $0.trackID != trackID } + [TrackColorLabelAssignment(trackID: trackID, color: color)])
    }

    public static func clearing(_ trackID: UUID, in assignments: [TrackColorLabelAssignment]) -> [TrackColorLabelAssignment] {
        assignments.filter { $0.trackID != trackID }
    }

    public static func name(for color: TrackColorLabel, in names: [String: String]) -> String {
        names[color.rawValue] ?? color.defaultName
    }

    public static func renaming(_ color: TrackColorLabel, to raw: String, in names: [String: String]) -> [String: String] {
        var updated = names
        if let name = normalizedName(raw), name != color.defaultName {
            updated[color.rawValue] = name
        } else {
            updated.removeValue(forKey: color.rawValue)
        }
        return updated
    }

    public static func count(of color: TrackColorLabel, in assignments: [TrackColorLabelAssignment], among trackIDs: Set<UUID>) -> Int {
        assignments.filter { $0.color == color && trackIDs.contains($0.trackID) }.count
    }

    public static func filtered(_ tracks: [AudioTrack], by filter: TrackColorLabelFilter, assignments: [TrackColorLabelAssignment]) -> [AudioTrack] {
        guard filter.isActive else { return tracks }
        return tracks.filter { filter.includes(color(for: $0.id, in: assignments)) }
    }
}

public struct TrackColorLabelStoreLoadResult: Equatable, Sendable {
    public var settings: TrackColorLabelSettings
    public var recoveryWarning: String?

    public init(settings: TrackColorLabelSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol TrackColorLabelStore: AnyObject {
    func loadTrackColorLabelSettingsWithRecovery() -> TrackColorLabelStoreLoadResult
    func saveTrackColorLabelSettings(_ settings: TrackColorLabelSettings)
}

public final class InMemoryTrackColorLabelStore: TrackColorLabelStore {
    private var settings: TrackColorLabelSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: TrackColorLabelSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedSettings: TrackColorLabelSettings { settings }

    public func loadTrackColorLabelSettingsWithRecovery() -> TrackColorLabelStoreLoadResult {
        TrackColorLabelStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveTrackColorLabelSettings(_ settings: TrackColorLabelSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FileTrackColorLabelStore: TrackColorLabelStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadTrackColorLabelSettingsWithRecovery() -> TrackColorLabelStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return TrackColorLabelStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return TrackColorLabelStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read color label settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(TrackColorLabelSettings.self, from: data) {
            return TrackColorLabelStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Color label settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Color label settings were corrupted and reset."
        }
        return TrackColorLabelStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveTrackColorLabelSettings(_ settings: TrackColorLabelSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
