import Foundation

public struct MenuBarPlayerPreferences: Codable, Equatable, Sendable {
    public var showsMenuBarPlayer: Bool
    public var showsTitleInMenuBar: Bool
    public var showsUpNext: Bool

    public init(showsMenuBarPlayer: Bool = true, showsTitleInMenuBar: Bool = false, showsUpNext: Bool = true) {
        self.showsMenuBarPlayer = showsMenuBarPlayer
        self.showsTitleInMenuBar = showsTitleInMenuBar
        self.showsUpNext = showsUpNext
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showsMenuBarPlayer = (try? container.decodeIfPresent(Bool.self, forKey: .showsMenuBarPlayer)) ?? true
        showsTitleInMenuBar = (try? container.decodeIfPresent(Bool.self, forKey: .showsTitleInMenuBar)) ?? false
        showsUpNext = (try? container.decodeIfPresent(Bool.self, forKey: .showsUpNext)) ?? true
    }
}

@MainActor
public protocol MenuBarPlayerPreferencesStore: AnyObject {
    func loadMenuBarPlayerPreferences() -> MenuBarPlayerPreferences
    func saveMenuBarPlayerPreferences(_ preferences: MenuBarPlayerPreferences)
}

@MainActor
public final class InMemoryMenuBarPlayerPreferencesStore: MenuBarPlayerPreferencesStore {
    private var preferences: MenuBarPlayerPreferences
    public private(set) var saveCount = 0

    public init(preferences: MenuBarPlayerPreferences = MenuBarPlayerPreferences()) {
        self.preferences = preferences
    }

    public func loadMenuBarPlayerPreferences() -> MenuBarPlayerPreferences {
        preferences
    }

    public func saveMenuBarPlayerPreferences(_ preferences: MenuBarPlayerPreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

@MainActor
public final class FileMenuBarPlayerPreferencesStore: MenuBarPlayerPreferencesStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadMenuBarPlayerPreferences() -> MenuBarPlayerPreferences {
        guard let data = try? Data(contentsOf: fileURL) else { return MenuBarPlayerPreferences() }
        return (try? JSONDecoder().decode(MenuBarPlayerPreferences.self, from: data)) ?? MenuBarPlayerPreferences()
    }

    public func saveMenuBarPlayerPreferences(_ preferences: MenuBarPlayerPreferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

public enum MenuBarPlayerText {
    public static let maximumMenuBarTitleLength = 24
    public static let maximumUpNextRows = 5

    public static func shortened(_ title: String, limit: Int = maximumMenuBarTitleLength) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard limit > 1, trimmed.count > limit else { return trimmed }
        let kept = trimmed.prefix(limit - 1)
        let withoutTrailingSpace = String(kept).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        return withoutTrailingSpace + "…"
    }

    public static func menuBarTitle(trackTitle: String?, showsTitle: Bool) -> String? {
        guard showsTitle, let trackTitle else { return nil }
        let shortened = shortened(trackTitle)
        return shortened.isEmpty ? nil : shortened
    }

    public static func symbolName(hasTrack: Bool, isPlaying: Bool) -> String {
        guard hasTrack else { return "waveform" }
        return isPlaying ? "play.circle.fill" : "pause.circle"
    }

    public static func progress(currentTime: TimeInterval, duration: TimeInterval) -> Double {
        guard duration.isFinite, duration > 0, currentTime.isFinite else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    public static func remaining(currentTime: TimeInterval, duration: TimeInterval, rate: Float) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        let left = max(duration - max(currentTime, 0), 0)
        let speed = rate.isFinite && rate > 0 ? Double(rate) : 1
        return left / speed
    }

    public static func clock(_ time: TimeInterval) -> String {
        guard time.isFinite, time > 0 else { return "0:00" }
        let total = Int(time.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public static func timeSummary(currentTime: TimeInterval, duration: TimeInterval, rate: Float) -> String {
        let elapsed = clock(currentTime)
        let left = clock(remaining(currentTime: currentTime, duration: duration, rate: rate).rounded(.up))
        return "\(elapsed) · -\(left)"
    }

    public static func upNextHeader(count: Int) -> String {
        switch count {
        case 0: return "Nothing up next"
        case 1: return "Up Next · 1 track"
        default: return "Up Next · \(count) tracks"
        }
    }

    public static func hiddenUpNextText(count: Int, shown: Int) -> String? {
        let hidden = count - shown
        guard hidden > 0 else { return nil }
        return hidden == 1 ? "1 more in the queue" : "\(hidden) more in the queue"
    }
}
