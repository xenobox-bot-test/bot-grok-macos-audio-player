import AVFoundation
import Foundation

public enum WaveformError: Error, Equatable, Sendable {
    case missingFile
    case unreadableFile
    case emptyAudio
}

public enum WaveformZoom: String, Codable, CaseIterable, Sendable {
    case entireTrack
    case twoMinutes
    case thirtySeconds

    public var title: String {
        switch self {
        case .entireTrack:
            return "Entire Track"
        case .twoMinutes:
            return "2 Minutes"
        case .thirtySeconds:
            return "30 Seconds"
        }
    }

    public var windowDuration: TimeInterval? {
        switch self {
        case .entireTrack:
            return nil
        case .twoMinutes:
            return 120
        case .thirtySeconds:
            return 30
        }
    }
}

public struct WaveformVisibleRange: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval

    public init(start: TimeInterval, end: TimeInterval) {
        self.start = max(0, start.isFinite ? start : 0)
        self.end = max(self.start, end.isFinite ? end : self.start)
    }

    public var duration: TimeInterval { end - start }

    public func contains(_ time: TimeInterval) -> Bool {
        time >= start && time <= end
    }
}

public enum WaveformMarkerKind: String, Equatable, Sendable {
    case chapter
    case bookmark
}

public struct WaveformMarker: Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: WaveformMarkerKind
    public var time: TimeInterval
    public var title: String

    public init(id: String, kind: WaveformMarkerKind, time: TimeInterval, title: String) {
        self.id = id
        self.kind = kind
        self.time = time.isFinite ? max(0, time) : 0
        self.title = title
    }
}

public struct WaveformOverview: Equatable, Sendable {
    public var duration: TimeInterval
    public var peaks: [Float]

    public init(duration: TimeInterval, peaks: [Float]) {
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.peaks = peaks.map { peak in
            guard peak.isFinite else { return 0 }
            return min(1, max(0, peak))
        }
    }

    public var isSilent: Bool {
        peaks.allSatisfy { $0 <= 0.000_1 }
    }

    public var loudestPeak: Float {
        peaks.max() ?? 0
    }

    public func resampledPeaks(in range: WaveformVisibleRange, count: Int) -> [Float] {
        let displayCount = max(1, count)
        guard !peaks.isEmpty, duration > 0, range.duration > 0 else {
            return Array(repeating: 0, count: displayCount)
        }
        var result = Array(repeating: Float(0), count: displayCount)
        for index in 0..<displayCount {
            let sliceStart = range.start + range.duration * Double(index) / Double(displayCount)
            let sliceEnd = range.start + range.duration * Double(index + 1) / Double(displayCount)
            let first = bucketIndex(for: sliceStart, upperBound: false)
            let last = bucketIndex(for: sliceEnd, upperBound: true)
            var peak: Float = 0
            if first <= last {
                for bucket in first...last {
                    peak = max(peak, peaks[bucket])
                }
            }
            result[index] = peak
        }
        return result
    }

    private func bucketIndex(for time: TimeInterval, upperBound: Bool) -> Int {
        guard !peaks.isEmpty, duration > 0 else { return 0 }
        let clamped = min(max(0, time), duration)
        let raw = clamped / duration * Double(peaks.count)
        let index = upperBound ? Int(ceil(raw)) - 1 : Int(floor(raw))
        return min(peaks.count - 1, max(0, index))
    }
}

public enum WaveformLayout {
    public static func visibleRange(duration: TimeInterval, playhead: TimeInterval, zoom: WaveformZoom) -> WaveformVisibleRange {
        let duration = duration.isFinite ? max(0, duration) : 0
        guard let window = zoom.windowDuration, window < duration else {
            return WaveformVisibleRange(start: 0, end: duration)
        }
        let playhead = playhead.isFinite ? min(max(0, playhead), duration) : 0
        var start = playhead - window / 2
        var end = start + window
        if start < 0 {
            start = 0
            end = min(duration, window)
        }
        if end > duration {
            end = duration
            start = max(0, duration - window)
        }
        return WaveformVisibleRange(start: start, end: end)
    }

    public static func time(atFraction fraction: Double, in range: WaveformVisibleRange) -> TimeInterval {
        guard fraction.isFinite else { return range.start }
        let clamped = min(max(fraction, 0), 1)
        return range.start + clamped * range.duration
    }

    public static func fraction(of time: TimeInterval, in range: WaveformVisibleRange) -> Double? {
        guard range.duration > 0, time.isFinite, range.contains(time) else { return nil }
        return (time - range.start) / range.duration
    }

    public static func markers(
        chapters: [(title: String, time: TimeInterval, id: UUID)],
        bookmarks: [(title: String, time: TimeInterval, id: UUID)],
        in range: WaveformVisibleRange
    ) -> [WaveformMarker] {
        var markers: [WaveformMarker] = []
        for chapter in chapters where range.contains(chapter.time) {
            markers.append(WaveformMarker(id: "chapter-\(chapter.id.uuidString)", kind: .chapter, time: chapter.time, title: chapter.title))
        }
        for bookmark in bookmarks where range.contains(bookmark.time) {
            markers.append(WaveformMarker(id: "bookmark-\(bookmark.id.uuidString)", kind: .bookmark, time: bookmark.time, title: bookmark.title))
        }
        return markers.sorted { lhs, rhs in
            if lhs.time != rhs.time { return lhs.time < rhs.time }
            if lhs.kind != rhs.kind { return lhs.kind == .chapter }
            return lhs.id < rhs.id
        }
    }
}

public enum WaveformAnalyzer {
    public static let targetPeakInterval: TimeInterval = 0.25
    public static let minimumPeakCount = 64
    public static let maximumPeakCount = 14_400

    public static func peakCount(forDuration duration: TimeInterval) -> Int {
        guard duration.isFinite, duration > 0 else { return minimumPeakCount }
        let estimated = Int((duration / targetPeakInterval).rounded(.up))
        return min(maximumPeakCount, max(minimumPeakCount, estimated))
    }

    public static func peaks(samples: [Float], peakCount: Int) -> [Float] {
        let count = max(1, peakCount)
        guard !samples.isEmpty else { return Array(repeating: 0, count: count) }
        var peaks = Array(repeating: Float(0), count: count)
        for bucket in 0..<count {
            let start = bucket * samples.count / count
            var end = (bucket + 1) * samples.count / count
            if end <= start {
                end = min(samples.count, start + 1)
            }
            var peak: Float = 0
            if start < samples.count {
                for index in start..<end {
                    let sample = samples[index]
                    guard sample.isFinite else { continue }
                    peak = max(peak, min(1, abs(sample)))
                }
            }
            peaks[bucket] = peak
        }
        return peaks
    }

    public static func overview(samples: [Float], sampleRate: Double) -> WaveformOverview {
        let duration = sampleRate > 0 ? Double(samples.count) / sampleRate : 0
        return WaveformOverview(duration: duration, peaks: peaks(samples: samples, peakCount: peakCount(forDuration: duration)))
    }

    public static func overview(fromFileAt url: URL) throws -> WaveformOverview {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw WaveformError.missingFile
        }
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw WaveformError.unreadableFile
        }
        let format = file.processingFormat
        let totalFrames = Int(file.length)
        guard totalFrames > 0, format.channelCount > 0, format.sampleRate > 0 else {
            throw WaveformError.emptyAudio
        }
        let duration = Double(totalFrames) / format.sampleRate
        let bucketCount = peakCount(forDuration: duration)
        var peaks = Array(repeating: Float(0), count: bucketCount)
        let chunkSize: AVAudioFrameCount = 8_192
        var frameIndex = 0
        while frameIndex < totalFrames {
            let remaining = totalFrames - frameIndex
            let framesToRead = AVAudioFrameCount(min(Int(chunkSize), remaining))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: framesToRead) else {
                throw WaveformError.unreadableFile
            }
            do {
                try file.read(into: buffer, frameCount: framesToRead)
            } catch {
                throw WaveformError.unreadableFile
            }
            let frames = Int(buffer.frameLength)
            guard frames > 0 else { break }
            guard let channels = buffer.floatChannelData else {
                throw WaveformError.unreadableFile
            }
            let channelCount = Int(format.channelCount)
            for frame in 0..<frames {
                var mixed: Float = 0
                for channel in 0..<channelCount {
                    mixed += channels[channel][frame]
                }
                mixed /= Float(channelCount)
                guard mixed.isFinite else { continue }
                let globalFrame = frameIndex + frame
                let bucket = min(bucketCount - 1, globalFrame * bucketCount / totalFrames)
                peaks[bucket] = max(peaks[bucket], min(1, abs(mixed)))
            }
            frameIndex += frames
        }
        guard frameIndex > 0 else { throw WaveformError.emptyAudio }
        return WaveformOverview(duration: duration, peaks: peaks)
    }
}

public protocol WaveformReading: Sendable {
    func overview(for url: URL) async throws -> WaveformOverview
}

public struct FileWaveformReader: WaveformReading {
    public init() {}

    public func overview(for url: URL) async throws -> WaveformOverview {
        try await Task.detached(priority: .utility) {
            try WaveformAnalyzer.overview(fromFileAt: url)
        }.value
    }
}

public struct WaveformPreferences: Codable, Equatable, Sendable {
    public var showsWaveform: Bool
    public var zoom: WaveformZoom
    public var showsMarkers: Bool

    public init(showsWaveform: Bool = true, zoom: WaveformZoom = .entireTrack, showsMarkers: Bool = true) {
        self.showsWaveform = showsWaveform
        self.zoom = zoom
        self.showsMarkers = showsMarkers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showsWaveform = (try? container.decodeIfPresent(Bool.self, forKey: .showsWaveform)) ?? true
        zoom = (try? container.decodeIfPresent(WaveformZoom.self, forKey: .zoom)) ?? .entireTrack
        showsMarkers = (try? container.decodeIfPresent(Bool.self, forKey: .showsMarkers)) ?? true
    }
}

@MainActor
public protocol WaveformPreferencesStore: AnyObject {
    func loadWaveformPreferences() -> WaveformPreferences
    func saveWaveformPreferences(_ preferences: WaveformPreferences)
}

@MainActor
public final class InMemoryWaveformPreferencesStore: WaveformPreferencesStore {
    private var preferences: WaveformPreferences
    public private(set) var saveCount = 0

    public init(preferences: WaveformPreferences = WaveformPreferences()) {
        self.preferences = preferences
    }

    public func loadWaveformPreferences() -> WaveformPreferences {
        preferences
    }

    public func saveWaveformPreferences(_ preferences: WaveformPreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

@MainActor
public final class FileWaveformPreferencesStore: WaveformPreferencesStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadWaveformPreferences() -> WaveformPreferences {
        guard let data = try? Data(contentsOf: fileURL) else { return WaveformPreferences() }
        return (try? JSONDecoder().decode(WaveformPreferences.self, from: data)) ?? WaveformPreferences()
    }

    public func saveWaveformPreferences(_ preferences: WaveformPreferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
