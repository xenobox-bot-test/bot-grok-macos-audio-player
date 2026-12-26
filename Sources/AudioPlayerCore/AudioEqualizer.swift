import Foundation

public enum AudioEQBandFrequency: Int, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case hz60 = 60
    case hz230 = 230
    case hz910 = 910
    case hz3600 = 3600
    case hz14000 = 14000

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .hz60: return "60 Hz"
        case .hz230: return "230 Hz"
        case .hz910: return "910 Hz"
        case .hz3600: return "3.6 kHz"
        case .hz14000: return "14 kHz"
        }
    }

    public var roleDescription: String {
        switch self {
        case .hz60: return "Sub-Bass"
        case .hz230: return "Warmth"
        case .hz910: return "Vocal Body"
        case .hz3600: return "Presence"
        case .hz14000: return "Air"
        }
    }
}

public struct AudioEQBandGain: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let frequency: AudioEQBandFrequency
    public var gainDB: Double

    public var id: Int { frequency.rawValue }

    public init(frequency: AudioEQBandFrequency, gainDB: Double) {
        self.frequency = frequency
        self.gainDB = AudioEQEngine.clampedGain(gainDB)
    }
}

public struct AudioEQPreset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var bands: [AudioEQBandGain]
    public var preampDB: Double
    public var voiceBoostEnabled: Bool
    public var monoDownmixEnabled: Bool
    public var loudnessNormalizationEnabled: Bool
    public let isBuiltIn: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        bands: [AudioEQBandGain],
        preampDB: Double = 0,
        voiceBoostEnabled: Bool = false,
        monoDownmixEnabled: Bool = false,
        loudnessNormalizationEnabled: Bool = false,
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = AudioEQEngine.normalizedName(name)
        self.bands = AudioEQEngine.canonicalBands(from: bands)
        self.preampDB = AudioEQEngine.clampedGain(preampDB)
        self.voiceBoostEnabled = voiceBoostEnabled
        self.monoDownmixEnabled = monoDownmixEnabled
        self.loudnessNormalizationEnabled = loudnessNormalizationEnabled
        self.isBuiltIn = isBuiltIn
    }

    public var acousticSummary: String {
        var tags: [String] = []
        if voiceBoostEnabled { tags.append("Voice Boost") }
        if loudnessNormalizationEnabled { tags.append("Loudness Norm") }
        if monoDownmixEnabled { tags.append("Mono") }
        if abs(preampDB) >= 0.05 {
            tags.append("Preamp \(AudioEQEngine.formatGain(preampDB))")
        }
        let maxAbsBand = bands.map { abs($0.gainDB) }.max() ?? 0
        if tags.isEmpty && maxAbsBand < 0.05 {
            return "Flat (0.0 dB)"
        }
        if maxAbsBand >= 0.05 {
            let peak = bands.max(by: { abs($0.gainDB) < abs($1.gainDB) })
            if let peak {
                tags.append("\(peak.frequency.label) \(AudioEQEngine.formatGain(peak.gainDB))")
            }
        }
        return tags.joined(separator: " • ")
    }

    public static let flat = AudioEQPreset(
        id: UUID(uuidString: "11111111-1111-4111-8111-111111111101")!,
        name: "Flat",
        bands: AudioEQBandFrequency.allCases.map { AudioEQBandGain(frequency: $0, gainDB: 0) },
        preampDB: 0,
        voiceBoostEnabled: false,
        monoDownmixEnabled: false,
        loudnessNormalizationEnabled: false,
        isBuiltIn: true
    )

    public static let voiceClarity = AudioEQPreset(
        id: UUID(uuidString: "11111111-1111-4111-8111-111111111102")!,
        name: "Voice Clarity",
        bands: [
            AudioEQBandGain(frequency: .hz60, gainDB: -3.0),
            AudioEQBandGain(frequency: .hz230, gainDB: -1.5),
            AudioEQBandGain(frequency: .hz910, gainDB: 2.5),
            AudioEQBandGain(frequency: .hz3600, gainDB: 4.5),
            AudioEQBandGain(frequency: .hz14000, gainDB: 1.5)
        ],
        preampDB: 1.0,
        voiceBoostEnabled: true,
        monoDownmixEnabled: false,
        loudnessNormalizationEnabled: true,
        isBuiltIn: true
    )

    public static let podcastDeMud = AudioEQPreset(
        id: UUID(uuidString: "11111111-1111-4111-8111-111111111103")!,
        name: "Podcast De-Mud",
        bands: [
            AudioEQBandGain(frequency: .hz60, gainDB: -4.5),
            AudioEQBandGain(frequency: .hz230, gainDB: -3.5),
            AudioEQBandGain(frequency: .hz910, gainDB: 1.5),
            AudioEQBandGain(frequency: .hz3600, gainDB: 3.0),
            AudioEQBandGain(frequency: .hz14000, gainDB: 1.0)
        ],
        preampDB: 0.5,
        voiceBoostEnabled: true,
        monoDownmixEnabled: false,
        loudnessNormalizationEnabled: true,
        isBuiltIn: true
    )

    public static let lateNight = AudioEQPreset(
        id: UUID(uuidString: "11111111-1111-4111-8111-111111111104")!,
        name: "Late Night",
        bands: [
            AudioEQBandGain(frequency: .hz60, gainDB: -3.0),
            AudioEQBandGain(frequency: .hz230, gainDB: 1.0),
            AudioEQBandGain(frequency: .hz910, gainDB: 2.0),
            AudioEQBandGain(frequency: .hz3600, gainDB: 1.5),
            AudioEQBandGain(frequency: .hz14000, gainDB: -2.5)
        ],
        preampDB: -1.5,
        voiceBoostEnabled: true,
        monoDownmixEnabled: false,
        loudnessNormalizationEnabled: true,
        isBuiltIn: true
    )

    public static let bassBoost = AudioEQPreset(
        id: UUID(uuidString: "11111111-1111-4111-8111-111111111105")!,
        name: "Bass Boost",
        bands: [
            AudioEQBandGain(frequency: .hz60, gainDB: 5.0),
            AudioEQBandGain(frequency: .hz230, gainDB: 3.0),
            AudioEQBandGain(frequency: .hz910, gainDB: 0.0),
            AudioEQBandGain(frequency: .hz3600, gainDB: -0.5),
            AudioEQBandGain(frequency: .hz14000, gainDB: 0.0)
        ],
        preampDB: -1.0,
        voiceBoostEnabled: false,
        monoDownmixEnabled: false,
        loudnessNormalizationEnabled: false,
        isBuiltIn: true
    )

    public static let trebleLift = AudioEQPreset(
        id: UUID(uuidString: "11111111-1111-4111-8111-111111111106")!,
        name: "Treble Lift",
        bands: [
            AudioEQBandGain(frequency: .hz60, gainDB: -1.0),
            AudioEQBandGain(frequency: .hz230, gainDB: 0.0),
            AudioEQBandGain(frequency: .hz910, gainDB: 1.0),
            AudioEQBandGain(frequency: .hz3600, gainDB: 3.5),
            AudioEQBandGain(frequency: .hz14000, gainDB: 5.0)
        ],
        preampDB: 0.0,
        voiceBoostEnabled: false,
        monoDownmixEnabled: false,
        loudnessNormalizationEnabled: false,
        isBuiltIn: true
    )

    public static let builtInPresets: [AudioEQPreset] = [
        .flat,
        .voiceClarity,
        .podcastDeMud,
        .lateNight,
        .bassBoost,
        .trebleLift
    ]
}

public struct ShowEQAssignment: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let showKey: String
    public var showName: String
    public var presetID: UUID
    public var updatedAt: Date

    public var id: String { showKey }

    public init(showKey: String, showName: String, presetID: UUID, updatedAt: Date = Date()) {
        self.showKey = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedName = showName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.showName = cleanedName.isEmpty ? self.showKey : cleanedName
        self.presetID = presetID
        self.updatedAt = updatedAt
    }
}

public struct AudioEQPreferences: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var globalPresetID: UUID
    public var customPresets: [AudioEQPreset]
    public var showAssignments: [ShowEQAssignment]

    public init(
        isEnabled: Bool = true,
        globalPresetID: UUID = AudioEQPreset.flat.id,
        customPresets: [AudioEQPreset] = [],
        showAssignments: [ShowEQAssignment] = []
    ) {
        self.isEnabled = isEnabled
        self.globalPresetID = globalPresetID
        self.customPresets = customPresets
        self.showAssignments = showAssignments
    }

    public static let standard = AudioEQPreferences()

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case globalPresetID
        case customPresets
        case showAssignments
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        globalPresetID = try container.decodeIfPresent(UUID.self, forKey: .globalPresetID) ?? AudioEQPreset.flat.id
        customPresets = try container.decodeIfPresent([AudioEQPreset].self, forKey: .customPresets) ?? []
        showAssignments = try container.decodeIfPresent([ShowEQAssignment].self, forKey: .showAssignments) ?? []
    }
}

public enum AudioEQResolutionSource: Equatable, Sendable {
    case bypassed
    case globalDefault
    case showOverride(showName: String)

    public var label: String {
        switch self {
        case .bypassed:
            return "Bypassed"
        case .globalDefault:
            return "Global Default"
        case .showOverride(let showName):
            return "Show Override (\(showName))"
        }
    }
}

public struct AudioEQResolution: Equatable, Sendable {
    public let preset: AudioEQPreset
    public let source: AudioEQResolutionSource
    public let isActive: Bool

    public init(preset: AudioEQPreset, source: AudioEQResolutionSource, isActive: Bool) {
        self.preset = preset
        self.source = source
        self.isActive = isActive
    }
}

public enum AudioEQError: Error, LocalizedError, Equatable, Sendable {
    case emptyPresetName
    case duplicatePresetName(String)
    case builtInPresetImmutable
    case presetNotFound
    case invalidBandCount(Int)
    case gainOutOfRange(Double)
    case preampOutOfRange(Double)
    case emptyShowKey
    case noCustomPresetsToExport
    case importInvalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPresetName:
            return "Enter a preset name before saving."
        case .duplicatePresetName(let name):
            return "An EQ preset named \(name) already exists."
        case .builtInPresetImmutable:
            return "Built-in EQ presets cannot be modified or deleted. Duplicate it to customize."
        case .presetNotFound:
            return "The selected EQ preset could not be found."
        case .invalidBandCount(let count):
            return "EQ presets require all 5 frequency bands (received \(count))."
        case .gainOutOfRange(let value):
            return "Band gain \(String(format: "%.1f", value)) dB must be between -12.0 and +12.0 dB."
        case .preampOutOfRange(let value):
            return "Preamp gain \(String(format: "%.1f", value)) dB must be between -12.0 and +12.0 dB."
        case .emptyShowKey:
            return "Select a show before assigning an EQ preset."
        case .noCustomPresetsToExport:
            return "Create at least one custom EQ preset before exporting."
        case .importInvalidJSON(let detail):
            return "Could not import EQ presets: \(detail)"
        }
    }
}

public enum AudioEQEngine {
    public static let minGainDB: Double = -12.0
    public static let maxGainDB: Double = 12.0

    public static func clampedGain(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        let clamped = min(maxGainDB, max(minGainDB, value))
        return (clamped * 10).rounded() / 10
    }

    public static func normalizedName(_ raw: String) -> String {
        raw.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func canonicalBands(from input: [AudioEQBandGain]) -> [AudioEQBandGain] {
        var lookup: [AudioEQBandFrequency: Double] = [:]
        for band in input {
            lookup[band.frequency] = clampedGain(band.gainDB)
        }
        return AudioEQBandFrequency.allCases.map { freq in
            AudioEQBandGain(frequency: freq, gainDB: lookup[freq] ?? 0)
        }
    }

    public static func formatGain(_ db: Double) -> String {
        let rounded = clampedGain(db)
        if abs(rounded) < 0.05 {
            return "0.0 dB"
        }
        return String(format: "%+.1f dB", rounded)
    }

    public static func allPresets(in preferences: AudioEQPreferences) -> [AudioEQPreset] {
        AudioEQPreset.builtInPresets + preferences.customPresets
    }

    public static func preset(id: UUID, in preferences: AudioEQPreferences) -> AudioEQPreset? {
        allPresets(in: preferences).first(where: { $0.id == id })
    }

    public static func resolveEffectiveEQ(
        forShowKey showKey: String?,
        showName: String?,
        preferences: AudioEQPreferences
    ) -> AudioEQResolution {
        guard preferences.isEnabled else {
            return AudioEQResolution(preset: .flat, source: .bypassed, isActive: false)
        }
        if let key = showKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           !key.isEmpty,
           let assignment = preferences.showAssignments.first(where: { $0.showKey == key }),
           let matched = preset(id: assignment.presetID, in: preferences) {
            let resolvedShowName = showName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (resolvedShowName?.isEmpty == false ? resolvedShowName! : assignment.showName)
            return AudioEQResolution(preset: matched, source: .showOverride(showName: displayName), isActive: true)
        }
        let global = preset(id: preferences.globalPresetID, in: preferences) ?? .flat
        return AudioEQResolution(preset: global, source: .globalDefault, isActive: true)
    }

    public static func validateBands(_ bands: [AudioEQBandGain]) -> Result<[AudioEQBandGain], AudioEQError> {
        let uniqueFrequencies = Set(bands.map(\.frequency))
        guard uniqueFrequencies.count == AudioEQBandFrequency.allCases.count,
              bands.count == AudioEQBandFrequency.allCases.count else {
            return .failure(.invalidBandCount(bands.count))
        }
        for band in bands {
            guard band.gainDB.isFinite, band.gainDB >= minGainDB, band.gainDB <= maxGainDB else {
                return .failure(.gainOutOfRange(band.gainDB))
            }
        }
        return .success(canonicalBands(from: bands))
    }

    public static func validatePreamp(_ preampDB: Double) -> Result<Double, AudioEQError> {
        guard preampDB.isFinite, preampDB >= minGainDB, preampDB <= maxGainDB else {
            return .failure(.preampOutOfRange(preampDB))
        }
        return .success(clampedGain(preampDB))
    }

    public static func createCustomPreset(
        name: String,
        bands: [AudioEQBandGain],
        preampDB: Double = 0,
        voiceBoostEnabled: Bool = false,
        monoDownmixEnabled: Bool = false,
        loudnessNormalizationEnabled: Bool = false,
        existing: AudioEQPreferences
    ) -> Result<AudioEQPreset, AudioEQError> {
        let cleaned = normalizedName(name)
        guard !cleaned.isEmpty else {
            return .failure(.emptyPresetName)
        }
        if allPresets(in: existing).contains(where: { $0.name.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            return .failure(.duplicatePresetName(cleaned))
        }
        let validatedBands: [AudioEQBandGain]
        switch validateBands(bands) {
        case .failure(let err): return .failure(err)
        case .success(let b): validatedBands = b
        }
        let validatedPreamp: Double
        switch validatePreamp(preampDB) {
        case .failure(let err): return .failure(err)
        case .success(let p): validatedPreamp = p
        }
        let preset = AudioEQPreset(
            id: UUID(),
            name: cleaned,
            bands: validatedBands,
            preampDB: validatedPreamp,
            voiceBoostEnabled: voiceBoostEnabled,
            monoDownmixEnabled: monoDownmixEnabled,
            loudnessNormalizationEnabled: loudnessNormalizationEnabled,
            isBuiltIn: false
        )
        return .success(preset)
    }

    public static func updateCustomPreset(
        id: UUID,
        name: String,
        bands: [AudioEQBandGain],
        preampDB: Double,
        voiceBoostEnabled: Bool,
        monoDownmixEnabled: Bool,
        loudnessNormalizationEnabled: Bool,
        existing: AudioEQPreferences
    ) -> Result<AudioEQPreset, AudioEQError> {
        if AudioEQPreset.builtInPresets.contains(where: { $0.id == id }) {
            return .failure(.builtInPresetImmutable)
        }
        guard existing.customPresets.contains(where: { $0.id == id }) else {
            return .failure(.presetNotFound)
        }
        let cleaned = normalizedName(name)
        guard !cleaned.isEmpty else {
            return .failure(.emptyPresetName)
        }
        if allPresets(in: existing).contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            return .failure(.duplicatePresetName(cleaned))
        }
        let validatedBands: [AudioEQBandGain]
        switch validateBands(bands) {
        case .failure(let err): return .failure(err)
        case .success(let b): validatedBands = b
        }
        let validatedPreamp: Double
        switch validatePreamp(preampDB) {
        case .failure(let err): return .failure(err)
        case .success(let p): validatedPreamp = p
        }
        return .success(
            AudioEQPreset(
                id: id,
                name: cleaned,
                bands: validatedBands,
                preampDB: validatedPreamp,
                voiceBoostEnabled: voiceBoostEnabled,
                monoDownmixEnabled: monoDownmixEnabled,
                loudnessNormalizationEnabled: loudnessNormalizationEnabled,
                isBuiltIn: false
            )
        )
    }

    public static func duplicatePreset(
        id: UUID,
        newName: String,
        existing: AudioEQPreferences
    ) -> Result<AudioEQPreset, AudioEQError> {
        guard let source = preset(id: id, in: existing) else {
            return .failure(.presetNotFound)
        }
        return createCustomPreset(
            name: newName,
            bands: source.bands,
            preampDB: source.preampDB,
            voiceBoostEnabled: source.voiceBoostEnabled,
            monoDownmixEnabled: source.monoDownmixEnabled,
            loudnessNormalizationEnabled: source.loudnessNormalizationEnabled,
            existing: existing
        )
    }

    public static func deleteCustomPreset(
        id: UUID,
        in preferences: AudioEQPreferences
    ) -> Result<AudioEQPreferences, AudioEQError> {
        if AudioEQPreset.builtInPresets.contains(where: { $0.id == id }) {
            return .failure(.builtInPresetImmutable)
        }
        guard preferences.customPresets.contains(where: { $0.id == id }) else {
            return .failure(.presetNotFound)
        }
        var updated = preferences
        updated.customPresets.removeAll { $0.id == id }
        updated.showAssignments.removeAll { $0.presetID == id }
        if updated.globalPresetID == id {
            updated.globalPresetID = AudioEQPreset.flat.id
        }
        return .success(updated)
    }

    public static func assignShowPreset(
        showKey: String,
        showName: String,
        presetID: UUID,
        in preferences: AudioEQPreferences,
        now: Date = Date()
    ) -> Result<AudioEQPreferences, AudioEQError> {
        let cleanedKey = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedKey.isEmpty else {
            return .failure(.emptyShowKey)
        }
        guard preset(id: presetID, in: preferences) != nil else {
            return .failure(.presetNotFound)
        }
        var updated = preferences
        let assignment = ShowEQAssignment(showKey: cleanedKey, showName: showName, presetID: presetID, updatedAt: now)
        if let index = updated.showAssignments.firstIndex(where: { $0.showKey == cleanedKey }) {
            updated.showAssignments[index] = assignment
        } else {
            updated.showAssignments.append(assignment)
        }
        updated.showAssignments.sort { $0.showName.localizedCaseInsensitiveCompare($1.showName) == .orderedAscending }
        return .success(updated)
    }

    public static func clearShowPreset(
        showKey: String,
        in preferences: AudioEQPreferences
    ) -> AudioEQPreferences {
        var updated = preferences
        updated.showAssignments.removeAll { $0.showKey == showKey }
        return updated
    }

    public static func exportCustomPresetsJSON(from preferences: AudioEQPreferences) -> Result<String, AudioEQError> {
        guard !preferences.customPresets.isEmpty else {
            return .failure(.noCustomPresetsToExport)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(preferences.customPresets)
            guard let text = String(data: data, encoding: .utf8) else {
                return .failure(.importInvalidJSON("UTF-8 encoding failed"))
            }
            return .success(text)
        } catch {
            return .failure(.importInvalidJSON(error.localizedDescription))
        }
    }

    public static func importCustomPresetsJSON(
        _ json: String,
        into preferences: AudioEQPreferences
    ) -> Result<(preferences: AudioEQPreferences, importedCount: Int), AudioEQError> {
        guard let data = json.data(using: .utf8) else {
            return .failure(.importInvalidJSON("Input is not valid UTF-8."))
        }
        let decoded: [AudioEQPreset]
        do {
            decoded = try JSONDecoder().decode([AudioEQPreset].self, from: data)
        } catch {
            return .failure(.importInvalidJSON(error.localizedDescription))
        }
        guard !decoded.isEmpty else {
            return .failure(.importInvalidJSON("JSON array contained no presets."))
        }
        var updated = preferences
        var imported = 0
        for candidate in decoded {
            let baseName = normalizedName(candidate.name)
            guard !baseName.isEmpty else { continue }
            var finalName = baseName
            var suffix = 2
            while allPresets(in: updated).contains(where: { $0.name.caseInsensitiveCompare(finalName) == .orderedSame }) {
                finalName = "\(baseName) (\(suffix))"
                suffix += 1
            }
            let sanitized = AudioEQPreset(
                id: UUID(),
                name: finalName,
                bands: candidate.bands,
                preampDB: candidate.preampDB,
                voiceBoostEnabled: candidate.voiceBoostEnabled,
                monoDownmixEnabled: candidate.monoDownmixEnabled,
                loudnessNormalizationEnabled: candidate.loudnessNormalizationEnabled,
                isBuiltIn: false
            )
            updated.customPresets.append(sanitized)
            imported += 1
        }
        guard imported > 0 else {
            return .failure(.importInvalidJSON("No valid presets were found."))
        }
        return .success((updated, imported))
    }
}
