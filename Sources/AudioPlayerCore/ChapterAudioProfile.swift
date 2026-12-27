import AVFoundation
import Foundation

public struct ChapterAudioSettings: Codable, Equatable, Sendable {
    public var rate: Float = 1
    public var skipSilence = false
    public var silenceThreshold: Double = -40
    public var minimumSilence: Double = 0.5
    public var voiceBoost = false
    public var bass: Double = 0
    public var mid: Double = 0
    public var treble: Double = 0
    public var normalize = false
    public var targetLoudness: Double = -18
    public var gain: Double = 0

    public init() {}

    public func validate() throws {
        guard rate.isFinite, rate >= PlaybackRate.minimum, rate <= PlaybackRate.maximum else {
            throw ChapterPlaylistError.invalid("Choose a playback speed between 0.5x and 2x")
        }
        guard silenceThreshold.isFinite, (-70 ... -20).contains(silenceThreshold),
              minimumSilence.isFinite, (0.2...5).contains(minimumSilence) else {
            throw ChapterPlaylistError.invalid("Choose a silence threshold from -70 to -20 dB and a minimum silence from 0.2 to 5 seconds")
        }
        for value in [bass, mid, treble, gain] {
            guard value.isFinite, (-12...12).contains(value) else {
                throw ChapterPlaylistError.invalid("Equalizer and gain values must be between -12 and 12 dB")
            }
        }
        guard targetLoudness.isFinite, (-30 ... -10).contains(targetLoudness) else {
            throw ChapterPlaylistError.invalid("Choose a target loudness between -30 and -10 dB")
        }
    }

    public var processing: ChapterAudioProcessing {
        ChapterAudioProcessing(
            voiceBoost: voiceBoost,
            bass: bass,
            mid: mid,
            treble: treble,
            normalize: normalize,
            targetLoudness: targetLoudness,
            gain: gain
        )
    }
}

public struct ChapterAudioProcessing: Codable, Equatable, Sendable {
    public var voiceBoost: Bool
    public var bass: Double
    public var mid: Double
    public var treble: Double
    public var normalize: Bool
    public var targetLoudness: Double
    public var gain: Double

    public init(voiceBoost: Bool = false, bass: Double = 0, mid: Double = 0, treble: Double = 0, normalize: Bool = false, targetLoudness: Double = -18, gain: Double = 0) {
        self.voiceBoost = voiceBoost
        self.bass = bass
        self.mid = mid
        self.treble = treble
        self.normalize = normalize
        self.targetLoudness = targetLoudness
        self.gain = gain
    }

    public var isNeutral: Bool {
        !voiceBoost && bass == 0 && mid == 0 && treble == 0 && !normalize && gain == 0
    }

    public var bands: [Double] {
        [
            bass - (voiceBoost ? 3 : 0),
            bass - (voiceBoost ? 1 : 0),
            mid + (voiceBoost ? 2 : 0),
            mid + (voiceBoost ? 4 : 0),
            treble
        ].map { min(12, max(-12, $0)) }
    }

    public func outputGain(rms: Double, peak: Double) -> Double {
        var result = gain
        if normalize, rms.isFinite, rms > 0.000_01 {
            let measured = 20 * log10(rms)
            result += min(12, max(-12, targetLoudness - measured))
        }
        let boost = max(0, bands.max() ?? 0)
        if peak.isFinite, peak > 0 {
            let peakDB = 20 * log10(peak)
            let ceiling = -1 - peakDB - boost * 0.5
            if result > ceiling {
                result = min(result, max(-24, ceiling))
            }
        }
        return min(24, max(-24, result))
    }
}

public struct ChapterAudioLevel: Equatable, Sendable {
    public var rms: Double
    public var peak: Double

    public init(rms: Double, peak: Double) {
        self.rms = rms
        self.peak = peak
    }
}

public enum ChapterAudioAnalyzer {
    public static func measure(url: URL, start: TimeInterval, end: TimeInterval?) throws -> ChapterAudioLevel {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AudioEngineError.fileNotFound
        }
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let sampleRate = format.sampleRate
        guard sampleRate > 0, file.length > 0, format.channelCount > 0 else {
            throw AudioEngineError.cannotDecode
        }
        let safeStart = start.isFinite ? max(0, start) : 0
        func framePosition(_ time: TimeInterval) -> AVAudioFramePosition {
            let frame = time * sampleRate
            guard frame < Double(file.length) else { return file.length }
            return AVAudioFramePosition(frame)
        }
        let first = framePosition(safeStart)
        var last = file.length
        if let end, end.isFinite, end > safeStart {
            last = framePosition(end)
        }
        guard last > first else { throw AudioEngineError.cannotDecode }
        let window: AVAudioFrameCount = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: window) else {
            throw AudioEngineError.cannotDecode
        }
        let total = last - first
        let windows = Int(min(Int64(40), max(Int64(1), (total + Int64(window) - 1) / Int64(window))))
        var sum = 0.0
        var count = 0
        var peak = 0.0
        for index in 0..<windows {
            try Task.checkCancellation()
            let offset: Int64
            if windows == 1 {
                offset = 0
            } else {
                offset = (total - min(total, Int64(window))) * Int64(index) / Int64(windows - 1)
            }
            file.framePosition = first + offset
            let requested = AVAudioFrameCount(min(Int64(window), last - file.framePosition))
            try file.read(into: buffer, frameCount: requested)
            guard let data = buffer.floatChannelData else { throw AudioEngineError.cannotDecode }
            let channels = Int(format.channelCount)
            let interleaved = format.isInterleaved
            for frame in 0..<Int(buffer.frameLength) {
                for channel in 0..<channels {
                    let value = interleaved ? Double(data[0][frame * channels + channel]) : Double(data[channel][frame])
                    guard value.isFinite else { continue }
                    sum += value * value
                    count += 1
                    peak = max(peak, abs(value))
                }
            }
        }
        guard count > 0 else { throw AudioEngineError.cannotDecode }
        return ChapterAudioLevel(rms: sqrt(sum / Double(count)), peak: peak)
    }
}

public enum ChapterAudioScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case chapter
    case chapterTitle
    case episode
    case show
    case all

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .chapter: return "Specific Chapter"
        case .chapterTitle: return "Chapter Title Contains"
        case .episode: return "Episode"
        case .show: return "Show"
        case .all: return "All Episodes"
        }
    }

    public var specificity: Int {
        switch self {
        case .chapter: return 5
        case .chapterTitle: return 4
        case .episode: return 3
        case .show: return 2
        case .all: return 1
        }
    }
}

public struct ChapterAudioProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var settings: ChapterAudioSettings

    public init(id: UUID = UUID(), name: String, settings: ChapterAudioSettings = ChapterAudioSettings()) {
        self.id = id
        self.name = name
        self.settings = settings
    }
}

public struct ChapterAudioAssignment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var profileID: UUID
    public var scope: ChapterAudioScope
    public var trackID: UUID?
    public var chapterID: UUID?
    public var showKey: String?
    public var text: String
    public var label: String
    public var priority: Int
    public var enabled: Bool

    public init(id: UUID = UUID(), profileID: UUID, scope: ChapterAudioScope, trackID: UUID? = nil, chapterID: UUID? = nil, showKey: String? = nil, text: String = "", label: String = "", priority: Int = 0, enabled: Bool = true) {
        self.id = id
        self.profileID = profileID
        self.scope = scope
        self.trackID = trackID
        self.chapterID = chapterID
        self.showKey = showKey
        self.text = text
        self.label = label
        self.priority = priority
        self.enabled = enabled
    }

    public func matches(track: AudioTrack, chapter: Chapter?) -> Bool {
        guard enabled else { return false }
        switch scope {
        case .chapter:
            return trackID == track.id && chapter != nil && chapterID == chapter?.id
        case .chapterTitle:
            guard let chapter else { return false }
            if let showKey, showKey != ShowIdentity.key(for: track) { return false }
            return SmartChapterPlaylist.contains(chapter.title, text)
        case .episode:
            return trackID == track.id
        case .show:
            return showKey != nil && showKey == ShowIdentity.key(for: track)
        case .all:
            return true
        }
    }

    public func validate() throws {
        guard (-10...10).contains(priority) else {
            throw ChapterPlaylistError.invalid("Choose a priority between -10 and 10")
        }
        switch scope {
        case .chapter:
            guard trackID != nil, chapterID != nil else {
                throw ChapterPlaylistError.invalid("Choose a chapter for this assignment")
            }
        case .episode:
            guard trackID != nil else {
                throw ChapterPlaylistError.invalid("Choose an episode for this assignment")
            }
        case .show:
            guard let showKey, !showKey.isEmpty else {
                throw ChapterPlaylistError.invalid("Choose a show for this assignment")
            }
        case .chapterTitle:
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.count <= 120 else {
                throw ChapterPlaylistError.invalid("Enter a chapter title keyword of 1 to 120 characters")
            }
        case .all:
            break
        }
    }
}

public struct ChapterAudioResolution: Equatable, Sendable {
    public var profile: ChapterAudioProfile
    public var assignment: ChapterAudioAssignment?
    public var alternatives: [ChapterAudioAssignment]

    public init(profile: ChapterAudioProfile, assignment: ChapterAudioAssignment?, alternatives: [ChapterAudioAssignment]) {
        self.profile = profile
        self.assignment = assignment
        self.alternatives = alternatives
    }

    public var sourceTitle: String {
        guard let assignment else { return "Temporary Override" }
        return assignment.label.isEmpty ? assignment.scope.title : assignment.scope.title + ": " + assignment.label
    }
}

public struct ChapterAudioProfileState: StudyPersistedState {
    public var profiles: [ChapterAudioProfile] = []
    public var assignments: [ChapterAudioAssignment] = []
    public var automatic = true
    public var respectPlaylistSpeed = true

    public init() {}

    public func validate() throws {
        guard profiles.count <= 100, assignments.count <= 500 else {
            throw ChapterPlaylistError.invalid("Save up to 100 audio profiles and 500 assignments")
        }
        var ids = Set<UUID>()
        var names = Set<String>()
        for profile in profiles {
            let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 120 else {
                throw ChapterPlaylistError.invalid("Enter an audio profile name of 1 to 120 characters")
            }
            guard ids.insert(profile.id).inserted,
                  names.insert(SmartChapterPlaylist.fold(name)).inserted else {
                throw ChapterPlaylistError.invalid("Each audio profile needs a unique name")
            }
            try profile.settings.validate()
        }
        var assignmentIDs = Set<UUID>()
        for assignment in assignments {
            try assignment.validate()
            guard assignmentIDs.insert(assignment.id).inserted, ids.contains(assignment.profileID) else {
                throw ChapterPlaylistError.invalid("An audio profile assignment refers to a missing profile or is duplicated")
            }
        }
    }

    public func resolve(track: AudioTrack, chapter: Chapter?) -> ChapterAudioResolution? {
        let matching = assignments.enumerated().filter { $0.element.matches(track: track, chapter: chapter) }
        let sorted = matching.sorted { lhs, rhs in
            if lhs.element.scope.specificity != rhs.element.scope.specificity {
                return lhs.element.scope.specificity > rhs.element.scope.specificity
            }
            if lhs.element.priority != rhs.element.priority {
                return lhs.element.priority > rhs.element.priority
            }
            return lhs.offset < rhs.offset
        }.map { $0.element }
        guard let winner = sorted.first,
              let profile = profiles.first(where: { $0.id == winner.profileID }) else { return nil }
        return ChapterAudioResolution(profile: profile, assignment: winner, alternatives: Array(sorted.dropFirst()))
    }
}
