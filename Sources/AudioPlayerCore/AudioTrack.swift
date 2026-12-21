import Foundation

public struct AudioTrack: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let title: String
    public let artist: String?
    public let album: String?
    public let duration: TimeInterval

    public init(
        id: UUID = UUID(),
        url: URL,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        duration: TimeInterval = 0
    ) {
        self.id = id
        self.url = url
        self.title = AudioTrack.resolvedTitle(title, url: url)
        self.artist = AudioTrack.cleaned(artist)
        self.album = AudioTrack.cleaned(album)
        self.duration = duration.isFinite ? max(0, duration) : 0
    }

    public var displayArtist: String {
        artist ?? "Unknown Artist"
    }

    public static func resolvedTitle(_ title: String?, url: URL) -> String {
        if let cleaned = cleaned(title) {
            return cleaned
        }
        let base = url.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return base.isEmpty ? "Untitled" : base
    }

    static func cleaned(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
