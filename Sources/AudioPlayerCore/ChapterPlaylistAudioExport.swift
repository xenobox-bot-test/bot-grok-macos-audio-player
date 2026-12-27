import AVFoundation
import Foundation

public enum ChapterPlaylistAudioFormat: String, CaseIterable, Identifiable, Sendable {
    case m4a
    case wav

    public var id: String { rawValue }
    public var fileExtension: String { rawValue }
    public var title: String {
        switch self {
        case .m4a: return "M4A (smaller file)"
        case .wav: return "WAV (lossless)"
        }
    }
}

public enum ChapterPlaylistAudioLayout: String, CaseIterable, Identifiable, Sendable {
    case combined
    case separate

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .combined: return "One audio file"
        case .separate: return "Separate file for each chapter"
        }
    }
}

public struct ChapterPlaylistAudioOptions: Equatable, Sendable {
    public var format: ChapterPlaylistAudioFormat = .wav
    public var layout: ChapterPlaylistAudioLayout = .combined
    public var remainingOnly = false
    public var applyChapterSpeeds = true
    public var balanceVolume = false
    public var skipUnavailable = false
    public var pauseSeconds: Double = 0
    public var fadeSeconds: Double = 0
    public var excludedEntryIDs: Set<UUID> = []

    public init() {}
}

public struct ChapterPlaylistAudioIssue: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let reason: String
}

public struct ChapterPlaylistAudioSegment: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let episodeTitle: String
    public let source: URL
    public let sourceStart: TimeInterval
    public let sourceEnd: TimeInterval
    public let rate: Double
    public let outputStartFrame: Int64
    public let frameCount: Int64
    public let pauseAfterFrames: Int64

    public var outputStart: TimeInterval {
        Double(outputStartFrame) / Double(ChapterPlaylistAudioPlan.sampleRate)
    }

    public var duration: TimeInterval {
        Double(frameCount) / Double(ChapterPlaylistAudioPlan.sampleRate)
    }
}

public struct ChapterPlaylistAudioPlan: Equatable, Sendable {
    public static let sampleRate = 44_100

    public let playlistID: UUID
    public let name: String
    public let options: ChapterPlaylistAudioOptions
    public let segments: [ChapterPlaylistAudioSegment]
    public let issues: [ChapterPlaylistAudioIssue]
    public let totalFrames: Int64

    public var duration: TimeInterval {
        Double(totalFrames) / Double(Self.sampleRate)
    }

    public var canExport: Bool {
        !segments.isEmpty && (issues.isEmpty || options.skipUnavailable)
    }

    public var estimatedBytes: Int64 {
        switch options.format {
        case .wav:
            return totalFrames * 4 + Int64(options.layout == .separate ? max(1, segments.count) : 1) * 44
        case .m4a:
            return Int64(duration * 16_000)
        }
    }

    public static func make(
        playlist: ChapterPlaylist,
        tracks: [AudioTrack],
        options: ChapterPlaylistAudioOptions,
        isCancelled: () -> Bool = { false }
    ) throws -> ChapterPlaylistAudioPlan {
        var state = ChapterPlaylistState()
        state.playlists = [playlist]
        try state.validate()
        guard options.pauseSeconds.isFinite, (0...10).contains(options.pauseSeconds),
              options.fadeSeconds.isFinite, (0...3).contains(options.fadeSeconds) else {
            throw ChapterPlaylistError.invalid("Choose a pause of up to 10 seconds and a fade of up to 3 seconds")
        }

        var entries = playlist.entries
        if options.remainingOnly {
            guard let checkpoint = playlist.checkpoint,
                  let index = entries.firstIndex(where: { $0.id == checkpoint.entryID }) else {
                throw ChapterPlaylistError.invalid("This playlist has no saved listening position")
            }
            entries = Array(entries[index...])
        }
        entries.removeAll { options.excludedEntryIDs.contains($0.id) }

        var trackMap: [UUID: AudioTrack] = [:]
        for track in tracks where trackMap[track.id] == nil {
            trackMap[track.id] = track
        }

        struct SourceInfo {
            let url: URL
            let duration: TimeInterval
            let error: String?
        }
        var inspected: [UUID: SourceInfo] = [:]
        var issues: [ChapterPlaylistAudioIssue] = []
        struct Prepared {
            let entry: ChapterPlaylistEntry
            let url: URL
            let start: TimeInterval
            let end: TimeInterval
            let rate: Double
            let frames: Int64
        }
        var prepared: [Prepared] = []

        for entry in entries {
            if isCancelled() { throw CancellationError() }
            let track = trackMap[entry.trackID]
            if let reason = entry.unavailableReason(track: track) {
                issues.append(ChapterPlaylistAudioIssue(id: entry.id, title: entry.title, reason: reason))
                continue
            }
            guard let track else { continue }
            let info: SourceInfo
            if let cached = inspected[track.id] {
                info = cached
            } else {
                do {
                    guard track.url.isFileURL else {
                        throw ChapterPlaylistError.invalid("The episode is not a local audio file")
                    }
                    guard FileManager.default.fileExists(atPath: track.url.path) else {
                        throw ChapterPlaylistError.invalid("The audio file could not be found")
                    }
                    let file = try AVAudioFile(forReading: track.url)
                    let rate = file.processingFormat.sampleRate
                    guard rate.isFinite, rate > 0, file.processingFormat.channelCount > 0, file.length > 0 else {
                        throw ChapterPlaylistError.invalid("The audio file contains no readable audio")
                    }
                    info = SourceInfo(url: track.url, duration: Double(file.length) / rate, error: nil)
                } catch {
                    let reason: String
                    if let known = error as? ChapterPlaylistError {
                        reason = known.localizedDescription
                    } else {
                        reason = "Could not read the audio file: \(error.localizedDescription)"
                    }
                    info = SourceInfo(url: track.url, duration: 0, error: reason)
                }
                inspected[track.id] = info
            }
            if let error = info.error {
                issues.append(ChapterPlaylistAudioIssue(id: entry.id, title: entry.title, reason: error))
                continue
            }

            var start = entry.startTime
            if options.remainingOnly, let checkpoint = playlist.checkpoint, checkpoint.entryID == entry.id {
                start = max(start, min(checkpoint.position, entry.endTime))
            }
            if entry.endTime > info.duration + 0.1 || start >= info.duration {
                issues.append(ChapterPlaylistAudioIssue(
                    id: entry.id,
                    title: entry.title,
                    reason: "The saved chapter extends beyond the audio file"
                ))
                continue
            }
            let end = min(entry.endTime, info.duration)
            let rate = options.applyChapterSpeeds ? Double(entry.playbackRate ?? 1) : 1
            let framesValue = ((end - start) / rate * Double(sampleRate)).rounded()
            guard framesValue.isFinite, framesValue >= 0,
                  framesValue <= Double(UInt32.max / 4) else {
                throw ChapterPlaylistError.invalid("This export is too long. Exclude some chapters or export separate files")
            }
            let frames = Int64(framesValue)
            if frames > 0 {
                prepared.append(Prepared(entry: entry, url: info.url, start: start, end: end, rate: rate, frames: frames))
            }
        }

        var segments: [ChapterPlaylistAudioSegment] = []
        var cursor: Int64 = 0
        let pause = options.layout == .combined ? Int64((options.pauseSeconds * Double(sampleRate)).rounded()) : 0
        for (index, item) in prepared.enumerated() {
            let after = index == prepared.count - 1 ? 0 : pause
            segments.append(ChapterPlaylistAudioSegment(
                id: item.entry.id,
                title: item.entry.title,
                episodeTitle: item.entry.episodeTitle,
                source: item.url,
                sourceStart: item.start,
                sourceEnd: item.end,
                rate: item.rate,
                outputStartFrame: options.layout == .combined ? cursor : 0,
                frameCount: item.frames,
                pauseAfterFrames: after
            ))
            cursor += item.frames + after
        }
        if options.layout == .combined, cursor * 4 > Int64(UInt32.max) - 36 {
            throw ChapterPlaylistError.invalid("This export is too long for one file. Exclude some chapters or export separate files")
        }
        return ChapterPlaylistAudioPlan(
            playlistID: playlist.id,
            name: playlist.name,
            options: options,
            segments: segments,
            issues: issues,
            totalFrames: cursor
        )
    }

    public var suggestedFileName: String {
        let base = Self.safeFileName(name)
        return options.layout == .combined ? "\(base).\(options.format.fileExtension)" : base
    }

    public static func safeFileName(_ text: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        let parts = text.components(separatedBy: forbidden)
        var result = parts.joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        while result.hasPrefix(".") { result.removeFirst() }
        result = String(result.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? "Chapter Playlist" : result
    }

    public func fileName(forChapter index: Int) -> String {
        let number = String(format: "%02d", index + 1)
        return "\(number) \(Self.safeFileName(segments[index].title)).\(options.format.fileExtension)"
    }

    public var chapterListText: String {
        var lines = [name, ""]
        for (index, segment) in segments.enumerated() {
            let title = segment.title.components(separatedBy: .newlines).joined(separator: " ")
            let episode = segment.episodeTitle.components(separatedBy: .newlines).joined(separator: " ")
            let location = options.layout == .combined
                ? ClipStitchPlanner.timestamp(segment.outputStart)
                : fileName(forChapter: index)
            lines.append("\(location)  \(title) (\(episode))")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public struct ChapterPlaylistExportedAudio: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let url: URL
    public let title: String
    public let duration: TimeInterval
    public let chapters: [ChapterPlaylistAudioSegment]

    public init(url: URL, title: String, duration: TimeInterval, chapters: [ChapterPlaylistAudioSegment]) {
        self.id = UUID()
        self.url = url
        self.title = title
        self.duration = duration
        self.chapters = chapters
    }
}

public struct ChapterPlaylistAudioResult: Equatable, Sendable {
    public let destination: URL
    public let audio: [ChapterPlaylistExportedAudio]
    public let skipped: [ChapterPlaylistAudioIssue]
}
