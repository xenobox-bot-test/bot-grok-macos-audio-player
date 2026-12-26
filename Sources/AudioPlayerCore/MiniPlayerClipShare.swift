import Foundation

public enum MiniPlayerClipShareStyle: String, CaseIterable, Identifiable, Sendable {
    case plain
    case markdown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .plain: return "Plain Text"
        case .markdown: return "Markdown"
        }
    }
}

public enum MiniPlayerClipWindow: String, CaseIterable, Identifiable, Sendable {
    case last30Seconds
    case around15Seconds
    case segmentLoop
    case currentChapter

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .last30Seconds: return "Last 30 Seconds"
        case .around15Seconds: return "15 Seconds Around Now"
        case .segmentLoop: return "A-B Loop"
        case .currentChapter: return "Current Chapter"
        }
    }

    public var shortTitle: String {
        switch self {
        case .last30Seconds: return "Last 30s"
        case .around15Seconds: return "Around Now"
        case .segmentLoop: return "A-B Loop"
        case .currentChapter: return "Chapter"
        }
    }
}

public struct MiniPlayerClipRange: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public var label: String?

    public init(start: TimeInterval, end: TimeInterval, label: String? = nil) {
        self.start = start
        self.end = end
        self.label = label
    }

    public var duration: TimeInterval {
        max(0, end - start)
    }
}

public enum MiniPlayerClipShare {
    public static let minimumLength: TimeInterval = AudioClipLog.minimumLength
    public static let lastSeconds: TimeInterval = 30
    public static let aroundSeconds: TimeInterval = 15

    public static func clock(_ time: TimeInterval) -> String {
        MiniPlayerTimeText.clock(time)
    }

    public static func rangeText(_ range: MiniPlayerClipRange) -> String {
        "\(clock(range.start))–\(clock(range.end))"
    }

    public static func showName(album: String?, artist: String?) -> String? {
        let albumName = album?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !albumName.isEmpty { return albumName }
        let artistName = artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return artistName.isEmpty ? nil : artistName
    }

    public static func citationTitle(show: String?, episode: String) -> String {
        let episodeName = episode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let show, !show.isEmpty, show != episodeName else { return episodeName }
        return episodeName.isEmpty ? show : "\(show) — \(episodeName)"
    }

    public static func timestampCitation(
        show: String?,
        episode: String,
        time: TimeInterval,
        chapterTitle: String?,
        style: MiniPlayerClipShareStyle
    ) -> String {
        let title = citationTitle(show: show, episode: episode)
        let stamp = clock(time)
        let chapter = chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let suffix = chapter.isEmpty ? "" : " (\(chapter))"
        switch style {
        case .plain:
            return "\(title) @ \(stamp)\(suffix)"
        case .markdown:
            return "**\(title)** @ `\(stamp)`\(suffix)"
        }
    }

    public static func clipCitation(
        show: String?,
        episode: String,
        range: MiniPlayerClipRange,
        style: MiniPlayerClipShareStyle
    ) -> String {
        let title = citationTitle(show: show, episode: episode)
        let span = rangeText(range)
        switch style {
        case .plain:
            return "\(title) \(span)"
        case .markdown:
            return "**\(title)** `\(span)`"
        }
    }

    public static func lastSecondsRange(currentTime: TimeInterval, seconds: TimeInterval, duration: TimeInterval) -> MiniPlayerClipRange? {
        guard currentTime.isFinite, seconds.isFinite, seconds > 0, duration.isFinite, duration > 0 else { return nil }
        let end = min(max(currentTime, 0), duration)
        let start = max(0, end - seconds)
        guard end - start >= minimumLength - 0.000_1 else { return nil }
        return MiniPlayerClipRange(start: start, end: end)
    }

    public static func aroundRange(currentTime: TimeInterval, seconds: TimeInterval, duration: TimeInterval) -> MiniPlayerClipRange? {
        guard currentTime.isFinite, seconds.isFinite, seconds > 0, duration.isFinite, duration > 0 else { return nil }
        let now = min(max(currentTime, 0), duration)
        var start = max(0, now - seconds)
        var end = min(duration, now + seconds)
        if end - start < minimumLength - 0.000_1 {
            if start <= 0 {
                end = min(duration, start + minimumLength)
            } else {
                start = max(0, end - minimumLength)
            }
        }
        guard end - start >= minimumLength - 0.000_1 else { return nil }
        return MiniPlayerClipRange(start: start, end: end)
    }

    public static func loopRange(
        start: TimeInterval?,
        end: TimeInterval?,
        loopTrackID: UUID?,
        currentTrackID: UUID?,
        duration: TimeInterval
    ) -> MiniPlayerClipRange? {
        guard let start, let end, let loopTrackID, let currentTrackID, loopTrackID == currentTrackID else { return nil }
        guard start.isFinite, end.isFinite, duration.isFinite, duration > 0 else { return nil }
        let clippedStart = max(0, start)
        let clippedEnd = min(duration, end)
        guard clippedEnd - clippedStart >= minimumLength - 0.000_1 else { return nil }
        return MiniPlayerClipRange(start: clippedStart, end: clippedEnd)
    }

    public static func chapterRange(
        chapters: [Chapter],
        trackID: UUID,
        at time: TimeInterval,
        duration: TimeInterval
    ) -> MiniPlayerClipRange? {
        let ordered = ChapterIndex.chapters(chapters, for: trackID)
        guard !ordered.isEmpty, duration.isFinite, duration > 0, time.isFinite else { return nil }
        let active = ChapterIndex.activeChapter(in: ordered, trackID: trackID, at: time)
        let start = active?.startTime ?? 0
        let next = ordered.first { $0.startTime > start + 0.000_1 }?.startTime ?? duration
        let end = min(next, duration)
        guard end - start >= minimumLength - 0.000_1 else { return nil }
        return MiniPlayerClipRange(start: start, end: end, label: active?.title)
    }

    public static func previewText(_ range: MiniPlayerClipRange?) -> String {
        guard let range else { return MiniPlayerClipShareText.noWindow }
        return "\(rangeText(range)), \(AudioClipLog.durationText(range.duration))"
    }

    public static func badgeText(savedCount: Int, range: MiniPlayerClipRange?) -> String {
        if let range { return rangeText(range) }
        if savedCount > 0 { return savedCount == 1 ? "1 Clip" : "\(savedCount) Clips" }
        return MiniPlayerClipShareText.idleBadge
    }

    public static func signature(
        trackID: UUID?,
        window: MiniPlayerClipWindow,
        style: MiniPlayerClipShareStyle,
        clipIDs: [UUID],
        loopStart: TimeInterval?,
        loopEnd: TimeInterval?
    ) -> String {
        [
            trackID?.uuidString ?? "-",
            window.rawValue,
            style.rawValue,
            clipIDs.map(\.uuidString).sorted().joined(separator: ","),
            loopStart.map { String(format: "%.2f", $0) } ?? "-",
            loopEnd.map { String(format: "%.2f", $0) } ?? "-"
        ].joined(separator: "|")
    }
}

public enum MiniPlayerClipShareText {
    public static let title = "Clip and Share"
    public static let idleBadge = "Clip"
    public static let noWindow = "No clip window"
    public static let needsTrack = "Play a track to copy a timestamp or save a clip"
    public static let noLoop = "Set A and B in the A-B loop to use that range"
    public static let noChapters = "This track has no chapters"
    public static let tooShort = "Less than a second has played, so there is no clip yet"
    public static let copyTimestampTitle = "Copy Timestamp"
    public static let copyClipTitle = "Copy Clip Range"
    public static let saveClipTitle = "Save Clip"
    public static let previewTitle = "Preview from Start"
    public static let savedClipsTitle = "Saved Clips"

    public static func copiedTimestamp(_ citation: String, style: MiniPlayerClipShareStyle) -> String {
        style == .markdown ? "Copied \(citation) as Markdown" : "Copied \(citation)"
    }

    public static func copiedClip(_ citation: String, style: MiniPlayerClipShareStyle) -> String {
        style == .markdown ? "Copied clip \(citation) as Markdown" : "Copied clip \(citation)"
    }

    public static func savedClip(_ range: MiniPlayerClipRange) -> String {
        if let label = range.label, !label.isEmpty {
            return "Saved clip \(label), \(MiniPlayerClipShare.rangeText(range))"
        }
        return "Saved clip \(MiniPlayerClipShare.rangeText(range))"
    }

    public static func duplicateClip(_ title: String) -> String {
        "This track already has a clip for that range named \(title)"
    }

    public static func previewing(_ range: MiniPlayerClipRange) -> String {
        "Previewing the clip from \(MiniPlayerClipShare.clock(range.start))"
    }

    public static func unavailable(_ window: MiniPlayerClipWindow, hasTrack: Bool, hasLoop: Bool, hasChapters: Bool) -> String {
        guard hasTrack else { return needsTrack }
        switch window {
        case .segmentLoop:
            return hasLoop ? tooShort : noLoop
        case .currentChapter:
            return hasChapters ? tooShort : noChapters
        case .last30Seconds, .around15Seconds:
            return tooShort
        }
    }
}
