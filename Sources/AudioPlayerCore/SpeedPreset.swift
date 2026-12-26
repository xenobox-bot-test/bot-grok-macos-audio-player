import Foundation

public struct SpeedPreset: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var rate: Float

    public init(id: UUID = UUID(), name: String, rate: Float) {
        self.id = id
        self.name = SpeedPresetLibrary.cleanedName(name)
        self.rate = PlaybackRate(rate).value
    }

    public var rateLabel: String {
        SpeedPresetLibrary.rateLabel(rate)
    }

    public var displayName: String {
        name.isEmpty ? rateLabel : name
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case rate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawRate = try container.decode(Float.self, forKey: .rate)
        guard rawRate.isFinite, rawRate >= PlaybackRate.minimum, rawRate <= PlaybackRate.maximum else {
            throw DecodingError.dataCorruptedError(forKey: .rate, in: container, debugDescription: "Invalid speed preset rate")
        }
        let id = ((try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? nil) ?? UUID()
        let name = ((try? container.decodeIfPresent(String.self, forKey: .name)) ?? nil) ?? ""
        self.init(id: id, name: name, rate: rawRate)
    }
}

private struct SpeedPresetAnyKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

private struct SpeedPresetSkippedEntry: Decodable {
    init(from decoder: Decoder) throws {
        if var array = try? decoder.unkeyedContainer() {
            while !array.isAtEnd {
                _ = try array.decode(SpeedPresetSkippedEntry.self)
            }
            return
        }
        if let object = try? decoder.container(keyedBy: SpeedPresetAnyKey.self) {
            for key in object.allKeys {
                _ = try object.decode(SpeedPresetSkippedEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

public struct SpeedPresetLibrary: Codable, Equatable, Sendable {
    public static let standard = SpeedPresetLibrary()
    public static let maximumPresetCount = 12
    public static let maximumNameLength = 40
    public static let builtInRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    public var presets: [SpeedPreset]
    public var showsPresetsInSpeedMenu: Bool
    public var usesPresetsForSpeedShortcuts: Bool

    public init(
        presets: [SpeedPreset] = [],
        showsPresetsInSpeedMenu: Bool = true,
        usesPresetsForSpeedShortcuts: Bool = false
    ) {
        self.presets = SpeedPresetLibrary.normalized(presets)
        self.showsPresetsInSpeedMenu = showsPresetsInSpeedMenu
        self.usesPresetsForSpeedShortcuts = usesPresetsForSpeedShortcuts
    }

    public var isCustomized: Bool { self != .standard }

    public var summary: String {
        guard !presets.isEmpty else { return "No saved speeds" }
        var parts = [presets.count == 1 ? "1 saved speed" : "\(presets.count) saved speeds"]
        parts.append(showsPresetsInSpeedMenu ? "In speed menu" : "Not in speed menu")
        if usesPresetsForSpeedShortcuts { parts.append("Used by speed shortcuts") }
        return parts.joined(separator: ", ")
    }

    public static func cleanedName(_ name: String) -> String {
        let collapsed = name.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return String(collapsed.prefix(maximumNameLength))
    }

    public static func normalized(_ presets: [SpeedPreset]) -> [SpeedPreset] {
        var seenIDs = Set<UUID>()
        var seenRates: [Float] = []
        var seenNames = Set<String>()
        var result: [SpeedPreset] = []
        for preset in presets {
            guard preset.rate.isFinite, preset.rate >= PlaybackRate.minimum, preset.rate <= PlaybackRate.maximum else { continue }
            guard !seenIDs.contains(preset.id) else { continue }
            guard !seenRates.contains(where: { sameRate($0, preset.rate) }) else { continue }
            let key = preset.name.lowercased()
            guard preset.name.isEmpty || !seenNames.contains(key) else { continue }
            seenIDs.insert(preset.id)
            seenRates.append(preset.rate)
            if !preset.name.isEmpty { seenNames.insert(key) }
            result.append(preset)
            if result.count == maximumPresetCount { break }
        }
        return result
    }

    public static func sameRate(_ lhs: Float, _ rhs: Float) -> Bool {
        abs(lhs - rhs) < 0.001
    }

    public static func rateLabel(_ rate: Float) -> String {
        let value = PlaybackRate(rate).value
        if value == value.rounded() {
            return String(format: "%.1fx", value)
        }
        return String(format: "%gx", value)
    }

    public static func parseRate(_ text: String) -> Float? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasSuffix("x") || trimmed.hasSuffix("×") {
            trimmed.removeLast()
        }
        trimmed = trimmed.trimmingCharacters(in: .whitespaces)
        trimmed = trimmed.replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty, let value = Float(trimmed), value.isFinite else { return nil }
        let rounded = (value * 100).rounded() / 100
        guard rounded >= PlaybackRate.minimum, rounded <= PlaybackRate.maximum else { return nil }
        return rounded
    }

    public func preset(id: UUID) -> SpeedPreset? {
        presets.first { $0.id == id }
    }

    public func preset(matching rate: Float) -> SpeedPreset? {
        presets.first { SpeedPresetLibrary.sameRate($0.rate, rate) }
    }

    public func nameConflict(for name: String, excluding id: UUID? = nil) -> Bool {
        let key = SpeedPresetLibrary.cleanedName(name).lowercased()
        guard !key.isEmpty else { return false }
        return presets.contains { $0.id != id && $0.name.lowercased() == key }
    }

    public var sortedByRate: [SpeedPreset] {
        presets.sorted { $0.rate < $1.rate }
    }

    public func speedMenuRates(including current: Float) -> [Float] {
        var rates = SpeedPresetLibrary.builtInRates
        if showsPresetsInSpeedMenu {
            for preset in presets where !rates.contains(where: { SpeedPresetLibrary.sameRate($0, preset.rate) }) {
                rates.append(preset.rate)
            }
        }
        if current.isFinite, !rates.contains(where: { SpeedPresetLibrary.sameRate($0, current) }) {
            rates.append(current)
        }
        return rates.sorted()
    }

    public func shortcutSteps(fallback: [Float]) -> [Float] {
        guard usesPresetsForSpeedShortcuts, !presets.isEmpty else { return fallback }
        var steps = sortedByRate.map(\.rate)
        if !steps.contains(where: { SpeedPresetLibrary.sameRate($0, 1.0) }) {
            steps.append(1.0)
            steps.sort()
        }
        return steps
    }

    public func nextShortcutRate(from current: Float, faster: Bool, fallback: [Float]) -> Float? {
        let steps = shortcutSteps(fallback: fallback)
        if faster {
            return steps.first { $0 > current + 0.001 }
        }
        return steps.last { $0 < current - 0.001 }
    }

    private enum CodingKeys: String, CodingKey {
        case presets
        case showsPresetsInSpeedMenu
        case usesPresetsForSpeedShortcuts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var presets: [SpeedPreset] = []
        if var array = try? container.nestedUnkeyedContainer(forKey: .presets) {
            while !array.isAtEnd {
                if let preset = try? array.decode(SpeedPreset.self) {
                    presets.append(preset)
                } else if (try? array.decode(SpeedPresetSkippedEntry.self)) == nil {
                    break
                }
            }
        }
        let shows = (try? container.decodeIfPresent(Bool.self, forKey: .showsPresetsInSpeedMenu)) ?? true
        let shortcuts = (try? container.decodeIfPresent(Bool.self, forKey: .usesPresetsForSpeedShortcuts)) ?? false
        self.init(presets: presets, showsPresetsInSpeedMenu: shows, usesPresetsForSpeedShortcuts: shortcuts)
    }
}

public enum SpeedPresetChangeResult: Equatable, Sendable {
    case saved(SpeedPreset)
    case updated(SpeedPreset)
    case removed(SpeedPreset)
    case unchanged
    case invalidRate
    case duplicateRate(SpeedPreset)
    case duplicateName
    case limitReached
    case notFound
}

public enum SpeedPresetEditor {
    public static func adding(rate: Float?, name: String, to library: SpeedPresetLibrary) -> (SpeedPresetLibrary, SpeedPresetChangeResult) {
        guard let rate, rate.isFinite, rate >= PlaybackRate.minimum, rate <= PlaybackRate.maximum else {
            return (library, .invalidRate)
        }
        let rounded = (rate * 100).rounded() / 100
        if let existing = library.preset(matching: rounded) {
            return (library, .duplicateRate(existing))
        }
        guard library.presets.count < SpeedPresetLibrary.maximumPresetCount else {
            return (library, .limitReached)
        }
        guard !library.nameConflict(for: name) else {
            return (library, .duplicateName)
        }
        let preset = SpeedPreset(name: name, rate: rounded)
        var updated = library
        updated.presets.append(preset)
        return (updated, .saved(preset))
    }

    public static func updating(id: UUID, rate: Float?, name: String, in library: SpeedPresetLibrary) -> (SpeedPresetLibrary, SpeedPresetChangeResult) {
        guard let index = library.presets.firstIndex(where: { $0.id == id }) else {
            return (library, .notFound)
        }
        guard let rate, rate.isFinite, rate >= PlaybackRate.minimum, rate <= PlaybackRate.maximum else {
            return (library, .invalidRate)
        }
        let rounded = (rate * 100).rounded() / 100
        if let existing = library.preset(matching: rounded), existing.id != id {
            return (library, .duplicateRate(existing))
        }
        guard !library.nameConflict(for: name, excluding: id) else {
            return (library, .duplicateName)
        }
        let preset = SpeedPreset(id: id, name: name, rate: rounded)
        guard preset != library.presets[index] else { return (library, .unchanged) }
        var updated = library
        updated.presets[index] = preset
        return (updated, .updated(preset))
    }

    public static func removing(id: UUID, from library: SpeedPresetLibrary) -> (SpeedPresetLibrary, SpeedPresetChangeResult) {
        guard let index = library.presets.firstIndex(where: { $0.id == id }) else {
            return (library, .notFound)
        }
        var updated = library
        let removed = updated.presets.remove(at: index)
        return (updated, .removed(removed))
    }

    public static func moving(id: UUID, by offset: Int, in library: SpeedPresetLibrary) -> (SpeedPresetLibrary, SpeedPresetChangeResult) {
        guard let index = library.presets.firstIndex(where: { $0.id == id }) else {
            return (library, .notFound)
        }
        let target = index + offset
        guard offset != 0, library.presets.indices.contains(target) else {
            return (library, .unchanged)
        }
        var updated = library
        let preset = updated.presets.remove(at: index)
        updated.presets.insert(preset, at: target)
        return (updated, .updated(preset))
    }

    public static func sortingByRate(_ library: SpeedPresetLibrary) -> (SpeedPresetLibrary, SpeedPresetChangeResult) {
        let sorted = library.sortedByRate
        guard sorted != library.presets else { return (library, .unchanged) }
        var updated = library
        updated.presets = sorted
        return (updated, .updated(sorted[0]))
    }
}

public struct SpeedPresetStoreLoadResult: Equatable, Sendable {
    public var library: SpeedPresetLibrary
    public var recoveryWarning: String?

    public init(library: SpeedPresetLibrary, recoveryWarning: String? = nil) {
        self.library = library
        self.recoveryWarning = recoveryWarning
    }
}

public protocol SpeedPresetStore: AnyObject {
    func loadSpeedPresetLibraryWithRecovery() -> SpeedPresetStoreLoadResult
    func saveSpeedPresetLibrary(_ library: SpeedPresetLibrary)
}

public final class InMemorySpeedPresetStore: SpeedPresetStore {
    private var library: SpeedPresetLibrary
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(library: SpeedPresetLibrary = .standard, simulatedRecoveryWarning: String? = nil) {
        self.library = library
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedLibrary: SpeedPresetLibrary { library }

    public func loadSpeedPresetLibraryWithRecovery() -> SpeedPresetStoreLoadResult {
        SpeedPresetStoreLoadResult(library: library, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveSpeedPresetLibrary(_ library: SpeedPresetLibrary) {
        self.library = library
        saveCount += 1
    }
}

public final class FileSpeedPresetStore: SpeedPresetStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadSpeedPresetLibraryWithRecovery() -> SpeedPresetStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return SpeedPresetStoreLoadResult(library: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return SpeedPresetStoreLoadResult(
                library: .standard,
                recoveryWarning: "Could not read Speed Presets. Using no saved speeds."
            )
        }
        if let decoded = try? JSONDecoder().decode(SpeedPresetLibrary.self, from: data) {
            return SpeedPresetStoreLoadResult(library: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Speed Presets were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Speed Presets were corrupted and reset."
        }
        return SpeedPresetStoreLoadResult(library: .standard, recoveryWarning: warning)
    }

    public func saveSpeedPresetLibrary(_ library: SpeedPresetLibrary) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(library) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
