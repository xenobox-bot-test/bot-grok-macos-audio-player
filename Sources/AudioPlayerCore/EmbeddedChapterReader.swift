import AVFoundation
import Foundation

public struct EmbeddedChapterMarker: Equatable, Sendable {
    public var startTime: TimeInterval
    public var title: String?

    public init(startTime: TimeInterval, title: String?) {
        self.startTime = startTime
        self.title = title
    }
}

public enum EmbeddedChapterReader {
    public static func chapters(
        from markers: [EmbeddedChapterMarker],
        trackID: UUID,
        duration: TimeInterval
    ) -> [Chapter] {
        let ordered = markers
            .filter { $0.startTime.isFinite && $0.startTime >= 0 }
            .sorted { $0.startTime < $1.startTime }
        var result: [Chapter] = []
        var lastKey: Int?
        for marker in ordered {
            if duration.isFinite, duration > 0, marker.startTime >= duration { continue }
            let key = Int((marker.startTime * 1000).rounded())
            if lastKey == key { continue }
            lastKey = key
            let trimmed = marker.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = trimmed.isEmpty ? "Chapter \(result.count + 1)" : trimmed
            result.append(Chapter(trackID: trackID, title: title, startTime: marker.startTime))
        }
        return result
    }

    public static func loadMarkers(from url: URL) async -> [EmbeddedChapterMarker] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let asset = AVURLAsset(url: url)
        guard let locales = try? await asset.load(.availableChapterLocales), !locales.isEmpty else { return [] }
        let preferred = Locale.preferredLanguages.isEmpty ? locales.map(\.identifier) : Locale.preferredLanguages
        guard let groups = try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: preferred) else { return [] }
        var markers: [EmbeddedChapterMarker] = []
        for group in groups {
            let start = CMTimeGetSeconds(group.timeRange.start)
            guard start.isFinite else { continue }
            var title: String?
            let titled = AVMetadataItem.metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierTitle)
            for item in titled + group.items where title == nil {
                if let value = try? await item.load(.stringValue), !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    title = value
                }
            }
            markers.append(EmbeddedChapterMarker(startTime: max(0, start), title: title))
        }
        return markers
    }

    public static func loadChapters(from url: URL, trackID: UUID, duration: TimeInterval) async -> [Chapter] {
        var markers = await loadMarkers(from: url)
        if markers.isEmpty {
            markers = EmbeddedChapterFileParser.markers(at: url)
        }
        return chapters(from: markers, trackID: trackID, duration: duration)
    }
}
