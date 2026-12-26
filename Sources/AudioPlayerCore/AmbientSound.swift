import AVFoundation
import Foundation

public enum AmbientSoundscape: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case rain
    case brownNoise
    case pinkNoise
    case whiteNoise
    case oceanWaves
    case fireplace

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .rain: return "Soft Rain"
        case .brownNoise: return "Brown Noise"
        case .pinkNoise: return "Pink Noise"
        case .whiteNoise: return "White Noise"
        case .oceanWaves: return "Ocean Waves"
        case .fireplace: return "Fireplace"
        }
    }

    public var symbolName: String {
        switch self {
        case .rain: return "cloud.rain.fill"
        case .brownNoise: return "waveform.path"
        case .pinkNoise: return "waveform"
        case .whiteNoise: return "sparkles"
        case .oceanWaves: return "water.waves"
        case .fireplace: return "flame.fill"
        }
    }

    public var subtitle: String {
        switch self {
        case .rain: return "Gentle steady rain for focus and relaxed listening"
        case .brownNoise: return "Deep warm low-frequency rumble that masks distractions"
        case .pinkNoise: return "Balanced natural noise softened across high frequencies"
        case .whiteNoise: return "Crisp even noise floor across all frequencies"
        case .oceanWaves: return "Slow rhythmic swells rolling in and out"
        case .fireplace: return "Warm low crackle and subtle hearth glow"
        }
    }
}

public struct AmbientSoundPreset: Codable, Equatable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var soundscape: AmbientSoundscape
    public var volume: Float
    public var playOnlyDuringPlayback: Bool
    public var fadeWithSleepTimer: Bool
    public var isBuiltIn: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        soundscape: AmbientSoundscape,
        volume: Float,
        playOnlyDuringPlayback: Bool = true,
        fadeWithSleepTimer: Bool = true,
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.soundscape = soundscape
        self.volume = AmbientSoundSettings.clampedVolume(volume)
        self.playOnlyDuringPlayback = playOnlyDuringPlayback
        self.fadeWithSleepTimer = fadeWithSleepTimer
        self.isBuiltIn = isBuiltIn
    }

    public static let builtInPresets: [AmbientSoundPreset] = [
        AmbientSoundPreset(
            id: "builtin-rainy-podcast",
            name: "Rainy Podcast",
            soundscape: .rain,
            volume: 0.18,
            playOnlyDuringPlayback: true,
            fadeWithSleepTimer: true,
            isBuiltIn: true
        ),
        AmbientSoundPreset(
            id: "builtin-deep-focus",
            name: "Deep Focus",
            soundscape: .brownNoise,
            volume: 0.22,
            playOnlyDuringPlayback: true,
            fadeWithSleepTimer: true,
            isBuiltIn: true
        ),
        AmbientSoundPreset(
            id: "builtin-bedtime-waves",
            name: "Bedtime Waves",
            soundscape: .oceanWaves,
            volume: 0.28,
            playOnlyDuringPlayback: false,
            fadeWithSleepTimer: true,
            isBuiltIn: true
        ),
        AmbientSoundPreset(
            id: "builtin-cozy-hearth",
            name: "Cozy Hearth",
            soundscape: .fireplace,
            volume: 0.24,
            playOnlyDuringPlayback: true,
            fadeWithSleepTimer: true,
            isBuiltIn: true
        )
    ]

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case soundscape
        case volume
        case playOnlyDuringPlayback
        case fadeWithSleepTimer
        case isBuiltIn
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? container.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        let name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? ""
        let soundscape = (try? container.decodeIfPresent(AmbientSoundscape.self, forKey: .soundscape)) ?? .rain
        let volume = (try? container.decodeIfPresent(Float.self, forKey: .volume)) ?? AmbientSoundSettings.defaultVolume
        let playOnlyDuringPlayback = (try? container.decodeIfPresent(Bool.self, forKey: .playOnlyDuringPlayback)) ?? true
        let fadeWithSleepTimer = (try? container.decodeIfPresent(Bool.self, forKey: .fadeWithSleepTimer)) ?? true
        let isBuiltIn = (try? container.decodeIfPresent(Bool.self, forKey: .isBuiltIn)) ?? false
        self.init(
            id: id,
            name: name,
            soundscape: soundscape,
            volume: volume,
            playOnlyDuringPlayback: playOnlyDuringPlayback,
            fadeWithSleepTimer: fadeWithSleepTimer,
            isBuiltIn: isBuiltIn
        )
    }
}

public struct AmbientSoundSettings: Codable, Equatable, Sendable {
    public static let standard = AmbientSoundSettings()
    public static let defaultVolume: Float = 0.20
    public static let volumeRange: ClosedRange<Float> = 0.0...1.0
    public static let maxCustomPresets = 12

    public var isEnabled: Bool
    public var selectedSoundscape: AmbientSoundscape
    public var volume: Float
    public var playOnlyDuringPlayback: Bool
    public var fadeWithSleepTimer: Bool
    public var customPresets: [AmbientSoundPreset]

    public init(
        isEnabled: Bool = false,
        selectedSoundscape: AmbientSoundscape = .rain,
        volume: Float = AmbientSoundSettings.defaultVolume,
        playOnlyDuringPlayback: Bool = true,
        fadeWithSleepTimer: Bool = true,
        customPresets: [AmbientSoundPreset] = []
    ) {
        self.isEnabled = isEnabled
        self.selectedSoundscape = selectedSoundscape
        self.volume = AmbientSoundSettings.clampedVolume(volume)
        self.playOnlyDuringPlayback = playOnlyDuringPlayback
        self.fadeWithSleepTimer = fadeWithSleepTimer
        self.customPresets = AmbientSoundSettings.normalizedCustomPresets(customPresets)
    }

    public static func clampedVolume(_ value: Float) -> Float {
        guard value.isFinite else { return defaultVolume }
        return min(max(value, volumeRange.lowerBound), volumeRange.upperBound)
    }

    public static func normalizedCustomPresets(_ presets: [AmbientSoundPreset]) -> [AmbientSoundPreset] {
        var seenNames: Set<String> = []
        var result: [AmbientSoundPreset] = []
        for preset in presets {
            let trimmed = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !preset.isBuiltIn else { continue }
            let key = trimmed.lowercased()
            guard !seenNames.contains(key) else { continue }
            seenNames.insert(key)
            result.append(
                AmbientSoundPreset(
                    id: preset.id.isEmpty ? UUID().uuidString : preset.id,
                    name: trimmed,
                    soundscape: preset.soundscape,
                    volume: preset.volume,
                    playOnlyDuringPlayback: preset.playOnlyDuringPlayback,
                    fadeWithSleepTimer: preset.fadeWithSleepTimer,
                    isBuiltIn: false
                )
            )
            if result.count == maxCustomPresets {
                break
            }
        }
        return result
    }

    public var volumePercent: Int {
        Int((volume * 100).rounded())
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case selectedSoundscape
        case volume
        case playOnlyDuringPlayback
        case fadeWithSleepTimer
        case customPresets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let selectedSoundscape = (try? container.decodeIfPresent(AmbientSoundscape.self, forKey: .selectedSoundscape)) ?? .rain
        let volume = (try? container.decodeIfPresent(Float.self, forKey: .volume)) ?? AmbientSoundSettings.defaultVolume
        let playOnlyDuringPlayback = (try? container.decodeIfPresent(Bool.self, forKey: .playOnlyDuringPlayback)) ?? true
        let fadeWithSleepTimer = (try? container.decodeIfPresent(Bool.self, forKey: .fadeWithSleepTimer)) ?? true
        let customPresets = (try? container.decodeIfPresent([AmbientSoundPreset].self, forKey: .customPresets)) ?? []
        self.init(
            isEnabled: isEnabled,
            selectedSoundscape: selectedSoundscape,
            volume: volume,
            playOnlyDuringPlayback: playOnlyDuringPlayback,
            fadeWithSleepTimer: fadeWithSleepTimer,
            customPresets: customPresets
        )
    }
}

public struct AmbientSoundPlaybackPlan: Equatable, Sendable {
    public var shouldPlay: Bool
    public var soundscape: AmbientSoundscape
    public var effectiveVolume: Float
    public var isFadingForSleepTimer: Bool

    public init(
        shouldPlay: Bool,
        soundscape: AmbientSoundscape,
        effectiveVolume: Float,
        isFadingForSleepTimer: Bool
    ) {
        self.shouldPlay = shouldPlay
        self.soundscape = soundscape
        self.effectiveVolume = AmbientSoundSettings.clampedVolume(effectiveVolume)
        self.isFadingForSleepTimer = isFadingForSleepTimer
    }
}

public enum AmbientSoundPlaybackPlanner {
    public static let defaultSleepFadeWindow: TimeInterval = 30

    public static func effectiveState(
        settings: AmbientSoundSettings,
        isMainPlaybackPlaying: Bool,
        sleepTimerRemaining: TimeInterval? = nil,
        sleepFadeWindow: TimeInterval = defaultSleepFadeWindow
    ) -> AmbientSoundPlaybackPlan {
        guard settings.isEnabled else {
            return AmbientSoundPlaybackPlan(
                shouldPlay: false,
                soundscape: settings.selectedSoundscape,
                effectiveVolume: 0,
                isFadingForSleepTimer: false
            )
        }
        if settings.playOnlyDuringPlayback && !isMainPlaybackPlaying {
            return AmbientSoundPlaybackPlan(
                shouldPlay: false,
                soundscape: settings.selectedSoundscape,
                effectiveVolume: 0,
                isFadingForSleepTimer: false
            )
        }
        var multiplier: Float = 1.0
        var isFading = false
        if settings.fadeWithSleepTimer,
           let remaining = sleepTimerRemaining,
           remaining.isFinite,
           sleepFadeWindow.isFinite,
           sleepFadeWindow > 0,
           remaining <= sleepFadeWindow {
            let ratio = max(0, min(remaining / sleepFadeWindow, 1))
            multiplier = Float(ratio)
            isFading = true
        }
        let targetVolume = AmbientSoundSettings.clampedVolume(settings.volume * multiplier)
        return AmbientSoundPlaybackPlan(
            shouldPlay: targetVolume > 0 || !isFading,
            soundscape: settings.selectedSoundscape,
            effectiveVolume: targetVolume,
            isFadingForSleepTimer: isFading
        )
    }
}

public struct AmbientSoundSynthesisConfig: Equatable, Sendable {
    public static let standard = AmbientSoundSynthesisConfig()

    public var sampleRate: Int
    public var durationSeconds: Double
    public var seed: UInt64

    public init(
        sampleRate: Int = 22050,
        durationSeconds: Double = 4.0,
        seed: UInt64 = 0x5EED_A1B1_E470_1234
    ) {
        self.sampleRate = max(8000, min(sampleRate, 48000))
        let safeDuration = durationSeconds.isFinite ? durationSeconds : 4.0
        self.durationSeconds = max(0.25, min(safeDuration, 12.0))
        self.seed = seed == 0 ? 0x5EED_A1B1_E470_1234 : seed
    }

    public var sampleCount: Int {
        max(1, Int((Double(sampleRate) * durationSeconds).rounded()))
    }
}

private struct DeterministicNoiseGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func nextUInt64() -> UInt64 {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return state &* 2685821657736338717
    }

    mutating func nextUnitFloat() -> Float {
        let value = Double(nextUInt64() >> 11) / Double(1 << 53)
        return Float(value * 2.0 - 1.0)
    }

    mutating func nextZeroToOne() -> Float {
        let value = Double(nextUInt64() >> 11) / Double(1 << 53)
        return Float(value)
    }
}

public enum AmbientSoundSynthesizer {
    public static func generateSamples(
        for soundscape: AmbientSoundscape,
        config: AmbientSoundSynthesisConfig = .standard
    ) -> [Float] {
        let count = config.sampleCount
        let salt: UInt64
        switch soundscape {
        case .rain: salt = 0x1111_2222_3333_4444
        case .brownNoise: salt = 0x2222_3333_4444_5555
        case .pinkNoise: salt = 0x3333_4444_5555_6666
        case .whiteNoise: salt = 0x4444_5555_6666_7777
        case .oceanWaves: salt = 0x5555_6666_7777_8888
        case .fireplace: salt = 0x6666_7777_8888_9999
        }
        var rng = DeterministicNoiseGenerator(seed: config.seed ^ salt)
        var samples = [Float](repeating: 0, count: count)

        var b0: Float = 0
        var b1: Float = 0
        var b2: Float = 0
        var b3: Float = 0
        var b4: Float = 0
        var b5: Float = 0
        var b6: Float = 0
        var brown: Float = 0
        var dropletEnv: Float = 0
        var crackleEnv: Float = 0

        let waveCycles = max(1.0, (config.durationSeconds / 4.0).rounded())

        for index in 0..<count {
            let white = rng.nextUnitFloat()
            b0 = 0.99886 * b0 + white * 0.0555179
            b1 = 0.99332 * b1 + white * 0.0750759
            b2 = 0.96900 * b2 + white * 0.1538520
            b3 = 0.86650 * b3 + white * 0.3104856
            b4 = 0.55000 * b4 + white * 0.5329522
            b5 = -0.7616 * b5 - white * 0.0168980
            let pink = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.09
            b6 = white * 0.115926

            brown = (brown + white * 0.035) * 0.985

            let raw: Float
            switch soundscape {
            case .whiteNoise:
                raw = white * 0.22
            case .pinkNoise:
                raw = pink * 0.85
            case .brownNoise:
                raw = brown * 1.45
            case .rain:
                if rng.nextZeroToOne() < 0.0018 {
                    dropletEnv = 0.35 + rng.nextZeroToOne() * 0.25
                }
                dropletEnv *= 0.965
                raw = pink * 0.65 + white * dropletEnv * 0.45
            case .oceanWaves:
                let phase = (Double(index) / Double(count)) * waveCycles * 2.0 * Double.pi
                let swell = Float(0.45 + 0.55 * (0.5 - 0.5 * cos(phase)))
                raw = (pink * 0.55 + brown * 0.85) * swell
            case .fireplace:
                if rng.nextZeroToOne() < 0.0009 {
                    crackleEnv = 0.55 + rng.nextZeroToOne() * 0.45
                }
                crackleEnv *= 0.93
                raw = brown * 1.15 + white * crackleEnv * 0.55
            }
            samples[index] = max(-0.98, min(0.98, raw))
        }

        let crossfade = min(count / 16, max(32, config.sampleRate / 25))
        if crossfade > 1 && crossfade * 2 < count {
            for offset in 0..<crossfade {
                let t = Float(offset) / Float(crossfade - 1)
                let startSample = samples[offset]
                let endSample = samples[count - crossfade + offset]
                samples[offset] = startSample * t + endSample * (1 - t)
            }
        }

        return samples
    }

    public static func makeWAVData(
        for soundscape: AmbientSoundscape,
        config: AmbientSoundSynthesisConfig = .standard
    ) -> Data {
        let samples = generateSamples(for: soundscape, config: config)
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let sampleRate = UInt32(config.sampleRate)
        let byteRate = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = UInt32(samples.count * 2)
        let riffSize = 36 + dataSize

        var data = Data(capacity: 44 + Int(dataSize))
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46])
        appendLittleEndian(riffSize, to: &data)
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45])
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20])
        appendLittleEndian(UInt32(16), to: &data)
        appendLittleEndian(UInt16(1), to: &data)
        appendLittleEndian(numChannels, to: &data)
        appendLittleEndian(sampleRate, to: &data)
        appendLittleEndian(byteRate, to: &data)
        appendLittleEndian(blockAlign, to: &data)
        appendLittleEndian(bitsPerSample, to: &data)
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61])
        appendLittleEndian(dataSize, to: &data)

        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            let intSample = Int16((clamped * Float(Int16.max)).rounded())
            appendLittleEndian(intSample, to: &data)
        }
        return data
    }

    private static func appendLittleEndian<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { buffer in
            data.append(contentsOf: buffer)
        }
    }
}

public protocol AmbientSoundAudioDriver: AnyObject {
    var isPlaying: Bool { get }
    var activeSoundscape: AmbientSoundscape? { get }
    var currentVolume: Float { get }
    @discardableResult
    func start(soundscape: AmbientSoundscape, volume: Float) -> Bool
    func updateVolume(_ volume: Float)
    func stop()
}

public final class AVFoundationAmbientSoundDriver: AmbientSoundAudioDriver {
    private var player: AVAudioPlayer?
    private var cachedWAVData: [AmbientSoundscape: Data] = [:]
    public private(set) var activeSoundscape: AmbientSoundscape?
    public private(set) var currentVolume: Float = 0

    public var isPlaying: Bool {
        player?.isPlaying ?? false
    }

    public init() {}

    @discardableResult
    public func start(soundscape: AmbientSoundscape, volume: Float) -> Bool {
        let clamped = AmbientSoundSettings.clampedVolume(volume)
        if activeSoundscape == soundscape, let existing = player {
            existing.volume = clamped
            currentVolume = clamped
            if !existing.isPlaying {
                return existing.play()
            }
            return true
        }
        stop()
        let wavData = cachedWAVData[soundscape] ?? {
            let generated = AmbientSoundSynthesizer.makeWAVData(for: soundscape)
            cachedWAVData[soundscape] = generated
            return generated
        }()
        guard let newPlayer = try? AVAudioPlayer(data: wavData) else {
            return false
        }
        newPlayer.numberOfLoops = -1
        newPlayer.volume = clamped
        newPlayer.prepareToPlay()
        let started = newPlayer.play()
        if started {
            player = newPlayer
            activeSoundscape = soundscape
            currentVolume = clamped
        }
        return started
    }

    public func updateVolume(_ volume: Float) {
        let clamped = AmbientSoundSettings.clampedVolume(volume)
        currentVolume = clamped
        player?.volume = clamped
    }

    public func stop() {
        player?.stop()
        player = nil
        activeSoundscape = nil
        currentVolume = 0
    }
}

public struct AmbientSoundStoreLoadResult: Equatable, Sendable {
    public var settings: AmbientSoundSettings
    public var recoveryWarning: String?

    public init(settings: AmbientSoundSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol AmbientSoundStore: AnyObject {
    func loadAmbientSoundSettingsWithRecovery() -> AmbientSoundStoreLoadResult
    func saveAmbientSoundSettings(_ settings: AmbientSoundSettings)
}

public final class InMemoryAmbientSoundStore: AmbientSoundStore {
    private var settings: AmbientSoundSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: AmbientSoundSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadAmbientSoundSettingsWithRecovery() -> AmbientSoundStoreLoadResult {
        AmbientSoundStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveAmbientSoundSettings(_ settings: AmbientSoundSettings) {
        self.settings = settings
        saveCount += 1
    }

    public var savedSettings: AmbientSoundSettings { settings }
}

public final class FileAmbientSoundStore: AmbientSoundStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadAmbientSoundSettingsWithRecovery() -> AmbientSoundStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return AmbientSoundStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return AmbientSoundStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Ambient Soundscapes settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(AmbientSoundSettings.self, from: data) {
            return AmbientSoundStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Ambient Soundscapes settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Ambient Soundscapes settings were corrupted and reset."
        }
        return AmbientSoundStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveAmbientSoundSettings(_ settings: AmbientSoundSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
