import Foundation

public enum CommandPaletteCategory: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case workspace
    case playback
    case library
    case moments
    case organization
    case diagnostics

    public var displayName: String {
        switch self {
        case .workspace: return "Workspace"
        case .playback: return "Playback"
        case .library: return "Library"
        case .moments: return "Moments"
        case .organization: return "Organization"
        case .diagnostics: return "Diagnostics"
        }
    }

    public var symbolName: String {
        switch self {
        case .workspace: return "square.grid.2x2"
        case .playback: return "play.circle"
        case .library: return "music.note.list"
        case .moments: return "bookmark.fill"
        case .organization: return "folder"
        case .diagnostics: return "stethoscope"
        }
    }
}

public enum CommandPaletteActionID: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case togglePlayPause
    case skipForward
    case skipBackward
    case openShortcuts
    case openListeningCalendar
    case openCatchUpPlanner
    case openBingeBuilder
    case openAllBookmarks
    case openEpisodeSpeeds
    case openFollowedShows
    case openFollowedShowInbox
    case openShowAutoplay
    case openShowPriority
    case openLibraryFileHealth
    case openListeningRecap
    case openStorageUsage
    case openRetentionPolicy
    case openSessionMix
    case openShowCadence
    case openSponsorSkip
    case openSeriesTracker
    case openEpisodeDigest
    case openAudioEQ
    case openGuestDirectory
    case openMediaRecovery
    case openHighlightReelStudio
    case openOPMLCatalog
    case openEpisodeResearch
}

public struct CommandPaletteEntry: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let category: CommandPaletteCategory
    public let keywords: [String]
    public let symbolName: String
    public let shortcutHint: String?
    public let actionID: CommandPaletteActionID?
    public let trackID: UUID?
    public let timestampSeconds: TimeInterval?

    public init(
        id: String,
        title: String,
        subtitle: String,
        category: CommandPaletteCategory,
        keywords: [String] = [],
        symbolName: String,
        shortcutHint: String? = nil,
        actionID: CommandPaletteActionID? = nil,
        trackID: UUID? = nil,
        timestampSeconds: TimeInterval? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.keywords = keywords
        self.symbolName = symbolName
        self.shortcutHint = shortcutHint
        self.actionID = actionID
        self.trackID = trackID
        if let timestampSeconds, timestampSeconds.isFinite {
            self.timestampSeconds = max(0, timestampSeconds)
        } else {
            self.timestampSeconds = nil
        }
    }

    public var formattedTimestamp: String? {
        guard let timestampSeconds else { return nil }
        return CommandPaletteEngine.formatTimestamp(timestampSeconds)
    }
}

public struct CommandPaletteUsageRecord: Codable, Equatable, Sendable {
    public let entryID: String
    public var executionCount: Int
    public var lastExecutedAt: Date

    public init(entryID: String, executionCount: Int = 1, lastExecutedAt: Date = Date()) {
        self.entryID = entryID
        self.executionCount = max(1, executionCount)
        self.lastExecutedAt = lastExecutedAt
    }
}

public enum CommandPaletteAuditionEndBehavior: String, Codable, CaseIterable, Equatable, Sendable, Hashable {
    case autoReturn
    case autoPause
    case keepPlaying

    public var displayName: String {
        switch self {
        case .autoReturn: return "Auto Return"
        case .autoPause: return "Auto Pause"
        case .keepPlaying: return "Keep Playing"
        }
    }
}

public struct CommandPalettePreferences: Codable, Equatable, Sendable {
    public var pinnedEntryIDs: [String]
    public var usageHistory: [CommandPaletteUsageRecord]
    public var recentQueries: [String]
    public var selectedCategory: CommandPaletteCategory?
    public var showPinnedOnly: Bool
    public var includeLibraryTracks: Bool
    public var includeMoments: Bool
    public var maxRecentHistory: Int
    public var auditionEndBehavior: CommandPaletteAuditionEndBehavior

    public init(
        pinnedEntryIDs: [String] = [],
        usageHistory: [CommandPaletteUsageRecord] = [],
        recentQueries: [String] = [],
        selectedCategory: CommandPaletteCategory? = nil,
        showPinnedOnly: Bool = false,
        includeLibraryTracks: Bool = true,
        includeMoments: Bool = true,
        maxRecentHistory: Int = 12,
        auditionEndBehavior: CommandPaletteAuditionEndBehavior = .autoReturn
    ) {
        self.pinnedEntryIDs = pinnedEntryIDs
        self.usageHistory = usageHistory
        self.recentQueries = recentQueries
        self.selectedCategory = selectedCategory
        self.showPinnedOnly = showPinnedOnly
        self.includeLibraryTracks = includeLibraryTracks
        self.includeMoments = includeMoments
        self.maxRecentHistory = max(1, min(50, maxRecentHistory))
        self.auditionEndBehavior = auditionEndBehavior
    }

    private enum CodingKeys: String, CodingKey {
        case pinnedEntryIDs
        case usageHistory
        case recentQueries
        case selectedCategory
        case showPinnedOnly
        case includeLibraryTracks
        case includeMoments
        case maxRecentHistory
        case auditionEndBehavior
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            pinnedEntryIDs: try container.decodeIfPresent([String].self, forKey: .pinnedEntryIDs) ?? [],
            usageHistory: try container.decodeIfPresent([CommandPaletteUsageRecord].self, forKey: .usageHistory) ?? [],
            recentQueries: try container.decodeIfPresent([String].self, forKey: .recentQueries) ?? [],
            selectedCategory: try container.decodeIfPresent(CommandPaletteCategory.self, forKey: .selectedCategory),
            showPinnedOnly: try container.decodeIfPresent(Bool.self, forKey: .showPinnedOnly) ?? false,
            includeLibraryTracks: try container.decodeIfPresent(Bool.self, forKey: .includeLibraryTracks) ?? true,
            includeMoments: try container.decodeIfPresent(Bool.self, forKey: .includeMoments) ?? true,
            maxRecentHistory: try container.decodeIfPresent(Int.self, forKey: .maxRecentHistory) ?? 12,
            auditionEndBehavior: try container.decodeIfPresent(CommandPaletteAuditionEndBehavior.self, forKey: .auditionEndBehavior) ?? .autoReturn
        )
    }

    public static let standard = CommandPalettePreferences()
}

public struct CommandPaletteScoredMatch: Identifiable, Equatable, Sendable {
    public var id: String { entry.id }
    public let entry: CommandPaletteEntry
    public let score: Int
    public let isPinned: Bool
    public let executionCount: Int
    public let lastExecutedAt: Date?

    public init(
        entry: CommandPaletteEntry,
        score: Int,
        isPinned: Bool,
        executionCount: Int,
        lastExecutedAt: Date?
    ) {
        self.entry = entry
        self.score = score
        self.isPinned = isPinned
        self.executionCount = executionCount
        self.lastExecutedAt = lastExecutedAt
    }
}


public enum CommandPalettePreviewKind: String, Codable, Equatable, Hashable, Sendable {
    case tool
    case episode
    case bookmark
    case chapter
    case researchNote

    public var displayName: String {
        switch self {
        case .tool: return "Command"
        case .episode: return "Episode"
        case .bookmark: return "Bookmark"
        case .chapter: return "Chapter"
        case .researchNote: return "Research Note"
        }
    }
}

public struct CommandPaletteAuditionWindow: Equatable, Sendable, Hashable {
    public var trackID: UUID
    public var anchorSeconds: Double
    public var startSeconds: Double
    public var endSeconds: Double
    public var leadInSeconds: Double
    public var tailSeconds: Double

    public init(
        trackID: UUID,
        anchorSeconds: Double,
        startSeconds: Double,
        endSeconds: Double,
        leadInSeconds: Double,
        tailSeconds: Double
    ) {
        let safeAnchor = (anchorSeconds.isFinite && anchorSeconds >= 0) ? anchorSeconds : 0
        let safeStart = (startSeconds.isFinite && startSeconds >= 0) ? startSeconds : 0
        let safeEnd = (endSeconds.isFinite && endSeconds >= 0) ? endSeconds : 0
        let safeLeadIn = (leadInSeconds.isFinite && leadInSeconds >= 0) ? leadInSeconds : 0
        let safeTail = (tailSeconds.isFinite && tailSeconds >= 0) ? tailSeconds : 0
        self.trackID = trackID
        self.anchorSeconds = safeAnchor
        self.startSeconds = safeStart
        self.endSeconds = max(safeStart, safeEnd)
        self.leadInSeconds = safeLeadIn
        self.tailSeconds = safeTail
    }

    public var durationSeconds: Double {
        max(0, endSeconds - startSeconds)
    }

    public var formattedRange: String {
        "\(CommandPaletteEngine.formatTimestamp(startSeconds)) - \(CommandPaletteEngine.formatTimestamp(endSeconds))"
    }

    public func progress(at currentTime: Double) -> Double {
        guard currentTime.isFinite else { return 0 }
        guard durationSeconds > 0 else {
            return currentTime >= endSeconds ? 1 : 0
        }
        return min(1, max(0, (currentTime - startSeconds) / durationSeconds))
    }
}

public struct CommandPaletteAuditionReturnPoint: Equatable, Sendable, Hashable {
    public var trackID: UUID
    public var positionSeconds: Double
    public var wasPlaying: Bool

    public init(
        trackID: UUID,
        positionSeconds: Double,
        wasPlaying: Bool
    ) {
        self.trackID = trackID
        self.positionSeconds = max(0, positionSeconds.isFinite ? positionSeconds : 0)
        self.wasPlaying = wasPlaying
    }

    public var formattedPosition: String {
        CommandPaletteEngine.formatTimestamp(positionSeconds)
    }
}

public enum CommandPaletteAuditionBoundaryAction: Equatable, Sendable {
    case none
    case pauseAtEnd(endSeconds: Double)
    case returnToPrior(CommandPaletteAuditionReturnPoint)
    case clearAuditionKeepPlaying
}

public struct CommandPalettePreviewContext: Equatable, Sendable {
    public let entryID: String
    public let kind: CommandPalettePreviewKind
    public let title: String
    public let subtitle: String
    public let symbolName: String
    public let categoryName: String
    public let episodeTitle: String?
    public let episodeShowOrArtist: String?
    public let episodeDurationSeconds: TimeInterval?
    public let formattedDuration: String?
    public let timestampSeconds: TimeInterval?
    public let formattedTimestamp: String?
    public let formattedRemainingTime: String?
    public let progressRatio: Double?
    public let surroundingChapterTitle: String?
    public let detailText: String?
    public let tags: [String]
    public let shortcutHint: String?
    public let isPinned: Bool
    public let executionCount: Int
    public let primaryActionLabel: String

    public init(
        entryID: String,
        kind: CommandPalettePreviewKind,
        title: String,
        subtitle: String,
        symbolName: String,
        categoryName: String,
        episodeTitle: String? = nil,
        episodeShowOrArtist: String? = nil,
        episodeDurationSeconds: TimeInterval? = nil,
        formattedDuration: String? = nil,
        timestampSeconds: TimeInterval? = nil,
        formattedTimestamp: String? = nil,
        formattedRemainingTime: String? = nil,
        progressRatio: Double? = nil,
        surroundingChapterTitle: String? = nil,
        detailText: String? = nil,
        tags: [String] = [],
        shortcutHint: String? = nil,
        isPinned: Bool = false,
        executionCount: Int = 0,
        primaryActionLabel: String
    ) {
        self.entryID = entryID
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.categoryName = categoryName
        self.episodeTitle = episodeTitle
        self.episodeShowOrArtist = episodeShowOrArtist
        self.episodeDurationSeconds = episodeDurationSeconds
        self.formattedDuration = formattedDuration
        self.timestampSeconds = timestampSeconds
        self.formattedTimestamp = formattedTimestamp
        self.formattedRemainingTime = formattedRemainingTime
        if let progressRatio, progressRatio.isFinite {
            self.progressRatio = min(1, max(0, progressRatio))
        } else {
            self.progressRatio = nil
        }
        self.surroundingChapterTitle = surroundingChapterTitle
        self.detailText = detailText
        self.tags = tags
        self.shortcutHint = shortcutHint
        self.isPinned = isPinned
        self.executionCount = max(0, executionCount)
        self.primaryActionLabel = primaryActionLabel
    }
}

public enum CommandPaletteSelectionNavigator {
    public static func reconciledSelectionID(
        currentID: String?,
        in matches: [CommandPaletteScoredMatch]
    ) -> String? {
        guard !matches.isEmpty else { return nil }
        if let currentID, matches.contains(where: { $0.id == currentID }) {
            return currentID
        }
        return matches.first?.id
    }

    public static func movedSelectionID(
        currentID: String?,
        delta: Int,
        in matches: [CommandPaletteScoredMatch]
    ) -> String? {
        guard !matches.isEmpty else { return nil }
        guard delta != 0 else {
            return reconciledSelectionID(currentID: currentID, in: matches)
        }
        guard let currentID, let currentIndex = matches.firstIndex(where: { $0.id == currentID }) else {
            return delta > 0 ? matches.first?.id : matches.last?.id
        }
        let count = matches.count
        let wrappedIndex = ((currentIndex + delta) % count + count) % count
        return matches[wrappedIndex].id
    }

    public static func firstSelectionID(in matches: [CommandPaletteScoredMatch]) -> String? {
        matches.first?.id
    }

    public static func lastSelectionID(in matches: [CommandPaletteScoredMatch]) -> String? {
        matches.last?.id
    }
}

public struct CommandPaletteStats: Equatable, Sendable {
    public let totalCommands: Int
    public let pinnedCount: Int
    public let totalExecutions: Int
    public let recentQueryCount: Int
    public let topEntryTitle: String?

    public init(
        totalCommands: Int,
        pinnedCount: Int,
        totalExecutions: Int,
        recentQueryCount: Int,
        topEntryTitle: String?
    ) {
        self.totalCommands = totalCommands
        self.pinnedCount = pinnedCount
        self.totalExecutions = totalExecutions
        self.recentQueryCount = recentQueryCount
        self.topEntryTitle = topEntryTitle
    }
}

public enum CommandPaletteError: LocalizedError, Equatable, Sendable {
    case entryNotFound
    case pinLimitExceeded(Int)
    case invalidImportData

    public var errorDescription: String? {
        switch self {
        case .entryNotFound:
            return "Command entry could not be found."
        case .pinLimitExceeded(let limit):
            return "You can pin at most \(limit) commands."
        case .invalidImportData:
            return "Command palette preferences JSON is invalid."
        }
    }
}

public enum CommandPaletteEngine {
    public static let maxPinnedEntries = 10

    public static let builtInEntries: [CommandPaletteEntry] = [
        CommandPaletteEntry(
            id: "action.togglePlayPause",
            title: "Play or Pause",
            subtitle: "Toggle playback for the active episode",
            category: .playback,
            keywords: ["play", "pause", "resume", "stop", "transport"],
            symbolName: "playpause.fill",
            shortcutHint: "Space",
            actionID: .togglePlayPause
        ),
        CommandPaletteEntry(
            id: "action.skipForward",
            title: "Skip Forward",
            subtitle: "Jump ahead by the configured skip interval",
            category: .playback,
            keywords: ["forward", "seek", "jump", "ahead"],
            symbolName: "goforward",
            shortcutHint: "→",
            actionID: .skipForward
        ),
        CommandPaletteEntry(
            id: "action.skipBackward",
            title: "Skip Backward",
            subtitle: "Rewind by the configured skip interval",
            category: .playback,
            keywords: ["back", "rewind", "seek", "previous"],
            symbolName: "gobackward",
            shortcutHint: "←",
            actionID: .skipBackward
        ),
        CommandPaletteEntry(
            id: "action.openShortcuts",
            title: "Keyboard Shortcuts",
            subtitle: "Inspect playback and navigation key bindings",
            category: .workspace,
            keywords: ["keys", "hotkeys", "bindings", "help"],
            symbolName: "keyboard",
            actionID: .openShortcuts
        ),
        CommandPaletteEntry(
            id: "action.openListeningCalendar",
            title: "Listening Calendar",
            subtitle: "Browse daily listening streaks and history",
            category: .workspace,
            keywords: ["calendar", "history", "streak", "days"],
            symbolName: "calendar",
            actionID: .openListeningCalendar
        ),
        CommandPaletteEntry(
            id: "action.openCatchUpPlanner",
            title: "Catch-Up Planner",
            subtitle: "Schedule backlog episodes across your week",
            category: .organization,
            keywords: ["backlog", "plan", "catchup", "schedule"],
            symbolName: "calendar.badge.clock",
            actionID: .openCatchUpPlanner
        ),
        CommandPaletteEntry(
            id: "action.openBingeBuilder",
            title: "Show Binge Builder",
            subtitle: "Build sequential queues for a show marathon",
            category: .organization,
            keywords: ["binge", "queue", "marathon", "series"],
            symbolName: "play.rectangle.on.rectangle",
            actionID: .openBingeBuilder
        ),
        CommandPaletteEntry(
            id: "action.openAllBookmarks",
            title: "All Bookmarks",
            subtitle: "Search and jump to saved timestamps across shows",
            category: .library,
            keywords: ["bookmarks", "timestamps", "markers", "clips"],
            symbolName: "bookmark.square",
            actionID: .openAllBookmarks
        ),
        CommandPaletteEntry(
            id: "action.openEpisodeSpeeds",
            title: "Episode Speed Overrides",
            subtitle: "Manage custom playback rates per episode",
            category: .playback,
            keywords: ["speed", "rate", "tempo", "override"],
            symbolName: "speedometer",
            actionID: .openEpisodeSpeeds
        ),
        CommandPaletteEntry(
            id: "action.openFollowedShows",
            title: "Followed Shows",
            subtitle: "Review and manage your followed podcast shows",
            category: .organization,
            keywords: ["follow", "subscriptions", "favorite", "shows"],
            symbolName: "heart",
            actionID: .openFollowedShows
        ),
        CommandPaletteEntry(
            id: "action.openFollowedShowInbox",
            title: "Followed Show Inbox",
            subtitle: "Triage new unplayed episodes from followed shows",
            category: .organization,
            keywords: ["inbox", "new", "unplayed", "triage"],
            symbolName: "tray.and.arrow.down",
            actionID: .openFollowedShowInbox
        ),
        CommandPaletteEntry(
            id: "action.openShowAutoplay",
            title: "Show Autoplay",
            subtitle: "Configure automatic next-episode queuing per show",
            category: .playback,
            keywords: ["autoplay", "continuous", "next", "queue"],
            symbolName: "play.circle",
            actionID: .openShowAutoplay
        ),
        CommandPaletteEntry(
            id: "action.openShowPriority",
            title: "Show Priorities",
            subtitle: "Rank shows to prioritize queue ordering",
            category: .organization,
            keywords: ["priority", "rank", "order", "tier"],
            symbolName: "line.3.horizontal.decrease.circle",
            actionID: .openShowPriority
        ),
        CommandPaletteEntry(
            id: "action.openLibraryFileHealth",
            title: "Library File Health",
            subtitle: "Scan for missing, moved, or unreadable audio files",
            category: .diagnostics,
            keywords: ["health", "missing", "broken", "scan", "repair"],
            symbolName: "stethoscope",
            actionID: .openLibraryFileHealth
        ),
        CommandPaletteEntry(
            id: "action.openListeningRecap",
            title: "Listening Recap",
            subtitle: "Review top shows and listening time summaries",
            category: .workspace,
            keywords: ["recap", "stats", "summary", "report"],
            symbolName: "chart.bar.doc.horizontal",
            actionID: .openListeningRecap
        ),
        CommandPaletteEntry(
            id: "action.openStorageUsage",
            title: "Library Storage Usage",
            subtitle: "Inspect disk usage by show and episode",
            category: .diagnostics,
            keywords: ["storage", "disk", "space", "size", "gb"],
            symbolName: "internaldrive",
            actionID: .openStorageUsage
        ),
        CommandPaletteEntry(
            id: "action.openRetentionPolicy",
            title: "Episode Retention Policy",
            subtitle: "Configure automatic cleanup rules for finished episodes",
            category: .organization,
            keywords: ["retention", "cleanup", "archive", "expire"],
            symbolName: "archivebox",
            actionID: .openRetentionPolicy
        ),
        CommandPaletteEntry(
            id: "action.openSessionMix",
            title: "Session Mix Generator",
            subtitle: "Create a time-budgeted listening session mix",
            category: .playback,
            keywords: ["mix", "session", "commute", "generator"],
            symbolName: "shuffle.circle",
            actionID: .openSessionMix
        ),
        CommandPaletteEntry(
            id: "action.openShowCadence",
            title: "Show Cadence & Backlog Forecast",
            subtitle: "Forecast release intervals and catch-up dates",
            category: .workspace,
            keywords: ["cadence", "forecast", "frequency", "backlog"],
            symbolName: "waveform.path.ecg",
            actionID: .openShowCadence
        ),
        CommandPaletteEntry(
            id: "action.openSponsorSkip",
            title: "Sponsor & Ad Auto-Skipper",
            subtitle: "Define sponsor and ad time ranges to skip automatically",
            category: .playback,
            keywords: ["sponsor", "ads", "skip", "segments"],
            symbolName: "scissors",
            actionID: .openSponsorSkip
        ),
        CommandPaletteEntry(
            id: "action.openSeriesTracker",
            title: "Episode Series & Arc Tracker",
            subtitle: "Track multi-part podcast arcs and story progress",
            category: .organization,
            keywords: ["series", "arc", "multipart", "progress"],
            symbolName: "books.vertical",
            actionID: .openSeriesTracker
        ),
        CommandPaletteEntry(
            id: "action.openEpisodeDigest",
            title: "Episode Show Notes & Digest",
            subtitle: "Assemble structured show notes and markdown digests",
            category: .workspace,
            keywords: ["notes", "digest", "markdown", "summary"],
            symbolName: "doc.richtext",
            actionID: .openEpisodeDigest
        ),
        CommandPaletteEntry(
            id: "action.openAudioEQ",
            title: "Voice & Audio Equalizer",
            subtitle: "Tune vocal clarity, bass, and per-show EQ presets",
            category: .playback,
            keywords: ["eq", "equalizer", "voice", "audio", "preset"],
            symbolName: "slider.vertical.3",
            actionID: .openAudioEQ
        ),
        CommandPaletteEntry(
            id: "action.openGuestDirectory",
            title: "Guest & Host Directory",
            subtitle: "Browse appearances by podcast guests and hosts",
            category: .library,
            keywords: ["guest", "host", "people", "appearances"],
            symbolName: "person.2.wave.2",
            actionID: .openGuestDirectory
        ),
        CommandPaletteEntry(
            id: "action.openMediaRecovery",
            title: "Corrupt Media Quarantine Vault",
            subtitle: "Inspect quarantined files and attempt header recovery",
            category: .diagnostics,
            keywords: ["corrupt", "quarantine", "recovery", "header", "vault"],
            symbolName: "wrench.and.screwdriver",
            actionID: .openMediaRecovery
        ),
        CommandPaletteEntry(
            id: "action.openHighlightReelStudio",
            title: "Highlight Reel Studio",
            subtitle: "Curate and export podcast highlight clip reels",
            category: .workspace,
            keywords: ["highlight", "reel", "clips", "studio", "export"],
            symbolName: "film",
            actionID: .openHighlightReelStudio
        ),
        CommandPaletteEntry(
            id: "action.openOPMLCatalog",
            title: "OPML Subscription Catalog",
            subtitle: "Import, organize, and export OPML podcast feeds",
            category: .organization,
            keywords: ["opml", "rss", "feeds", "catalog", "import"],
            symbolName: "dot.radiowaves.left.and.right",
            actionID: .openOPMLCatalog
        ),
        CommandPaletteEntry(
            id: "action.openEpisodeResearch",
            title: "Episode Research & Fact-Check",
            subtitle: "Capture claims, references, and fact-check notes",
            category: .workspace,
            keywords: ["research", "fact", "check", "claims", "citations"],
            symbolName: "doc.text.magnifyingglass",
            actionID: .openEpisodeResearch
        )
    ]

    public static let trackEntryPrefix = "track."
    public static let bookmarkEntryPrefix = "bookmark."
    public static let chapterEntryPrefix = "chapter."
    public static let researchNoteEntryPrefix = "note."

    public static func trackEntryID(for trackID: UUID) -> String {
        "\(trackEntryPrefix)\(trackID.uuidString)"
    }

    public static func bookmarkEntryID(trackID: UUID, bookmarkID: UUID) -> String {
        "\(bookmarkEntryPrefix)\(trackID.uuidString).\(bookmarkID.uuidString)"
    }

    public static func chapterEntryID(trackID: UUID, chapterID: UUID) -> String {
        "\(chapterEntryPrefix)\(trackID.uuidString).\(chapterID.uuidString)"
    }

    public static func researchNoteEntryID(trackID: UUID, noteID: UUID) -> String {
        "\(researchNoteEntryPrefix)\(trackID.uuidString).\(noteID.uuidString)"
    }

    public static func formatTimestamp(_ seconds: TimeInterval) -> String {
        let totalSeconds = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let remainingSeconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        }
        return String(format: "%02d:%02d", minutes, remainingSeconds)
    }

    public static func trackEntries(from tracks: [AudioTrack]) -> [CommandPaletteEntry] {
        tracks.map { track in
            let showName = ShowIdentity.name(for: track) ?? track.displayArtist
            let minutes = Int(track.duration / 60)
            let subtitle = minutes > 0 ? "\(showName) — \(minutes)m" : showName
            var keywords: [String] = [showName, track.displayArtist, track.kind.rawValue]
            if let album = track.album {
                keywords.append(album)
            }
            return CommandPaletteEntry(
                id: trackEntryID(for: track.id),
                title: track.title,
                subtitle: subtitle,
                category: .library,
                keywords: keywords,
                symbolName: track.kind == .podcast ? "mic.fill" : "music.note",
                trackID: track.id
            )
        }
    }

    public static func bookmarkEntries(
        from bookmarks: [Bookmark],
        tracks: [AudioTrack]
    ) -> [CommandPaletteEntry] {
        let tracksByID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return bookmarks.map { bookmark in
            let track = tracksByID[bookmark.trackID]
            let trackTitle = track?.title ?? "Unknown Episode"
            let showName = track.flatMap { ShowIdentity.name(for: $0) ?? $0.artist }
            let timestampText = formatTimestamp(bookmark.time)
            let subtitle: String
            if let note = bookmark.note, !note.isEmpty {
                subtitle = "Bookmark • \(trackTitle) — \(note)"
            } else {
                subtitle = "Bookmark • \(trackTitle)"
            }
            var keywords = ["bookmark", "moment", "timestamp", timestampText, trackTitle]
            if let showName, !showName.isEmpty {
                keywords.append(showName)
            }
            if let note = bookmark.note, !note.isEmpty {
                keywords.append(note)
            }
            return CommandPaletteEntry(
                id: bookmarkEntryID(trackID: bookmark.trackID, bookmarkID: bookmark.id),
                title: bookmark.title,
                subtitle: subtitle,
                category: .moments,
                keywords: keywords,
                symbolName: "bookmark.fill",
                trackID: bookmark.trackID,
                timestampSeconds: bookmark.time
            )
        }
    }

    public static func chapterEntries(
        from chapters: [Chapter],
        tracks: [AudioTrack]
    ) -> [CommandPaletteEntry] {
        let tracksByID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seenIDs: Set<UUID> = []
        let uniqueChapters = chapters.filter { seenIDs.insert($0.id).inserted }
        let sorted = uniqueChapters.sorted { lhs, rhs in
            if lhs.trackID != rhs.trackID {
                return lhs.trackID.uuidString < rhs.trackID.uuidString
            }
            if lhs.startTime != rhs.startTime {
                return lhs.startTime < rhs.startTime
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return sorted.map { chapter in
            let track = tracksByID[chapter.trackID]
            let trackTitle = track?.title ?? "Unknown Episode"
            let showName = track.flatMap { ShowIdentity.name(for: $0) ?? $0.artist }
            let timestampText = formatTimestamp(chapter.startTime)
            var keywords = ["chapter", "section", "moment", "timestamp", timestampText, trackTitle]
            if let showName, !showName.isEmpty {
                keywords.append(showName)
            }
            return CommandPaletteEntry(
                id: chapterEntryID(trackID: chapter.trackID, chapterID: chapter.id),
                title: chapter.title,
                subtitle: "Chapter • \(trackTitle)",
                category: .moments,
                keywords: keywords,
                symbolName: "list.bullet.indent",
                trackID: chapter.trackID,
                timestampSeconds: chapter.startTime
            )
        }
    }

    public static func researchNoteEntries(
        from items: [ResearchNoteItem],
        tracks: [AudioTrack]
    ) -> [CommandPaletteEntry] {
        let tracksByID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return items.map { item in
            let track = tracksByID[item.trackID]
            let trackTitle = track?.title ?? item.trackTitle
            let timestampText = formatTimestamp(item.timestampSeconds)
            let subtitle: String
            if !item.detail.isEmpty {
                subtitle = "\(item.kind.displayName) • \(trackTitle) — \(item.detail)"
            } else {
                subtitle = "\(item.kind.displayName) • \(trackTitle)"
            }
            var keywords = [
                "note",
                "research",
                "fact",
                "moment",
                item.kind.displayName,
                item.status.displayName,
                item.priority.displayName,
                timestampText,
                trackTitle
            ]
            if !item.showName.isEmpty {
                keywords.append(item.showName)
            }
            if !item.detail.isEmpty {
                keywords.append(item.detail)
            }
            keywords.append(contentsOf: item.tags)
            return CommandPaletteEntry(
                id: researchNoteEntryID(trackID: item.trackID, noteID: item.id),
                title: item.headline,
                subtitle: subtitle,
                category: .moments,
                keywords: keywords,
                symbolName: item.kind.symbolName,
                trackID: item.trackID,
                timestampSeconds: item.timestampSeconds
            )
        }
    }

    public static func momentEntries(
        bookmarks: [Bookmark],
        chapters: [Chapter],
        researchNotes: [ResearchNoteItem],
        tracks: [AudioTrack]
    ) -> [CommandPaletteEntry] {
        bookmarkEntries(from: bookmarks, tracks: tracks)
            + chapterEntries(from: chapters, tracks: tracks)
            + researchNoteEntries(from: researchNotes, tracks: tracks)
    }

    public static func sanitized(_ preferences: CommandPalettePreferences) -> CommandPalettePreferences {
        let clampedMaxHistory = max(1, min(50, preferences.maxRecentHistory))

        var seenPins: Set<String> = []
        var cleanPins: [String] = []
        for rawID in preferences.pinnedEntryIDs {
            let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seenPins.contains(trimmed) else { continue }
            seenPins.insert(trimmed)
            cleanPins.append(trimmed)
            if cleanPins.count >= maxPinnedEntries {
                break
            }
        }

        var mergedUsage: [String: CommandPaletteUsageRecord] = [:]
        for record in preferences.usageHistory {
            let trimmed = record.entryID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let safeCount = max(1, record.executionCount)
            if var existing = mergedUsage[trimmed] {
                existing.executionCount += safeCount
                if record.lastExecutedAt > existing.lastExecutedAt {
                    existing.lastExecutedAt = record.lastExecutedAt
                }
                mergedUsage[trimmed] = existing
            } else {
                mergedUsage[trimmed] = CommandPaletteUsageRecord(
                    entryID: trimmed,
                    executionCount: safeCount,
                    lastExecutedAt: record.lastExecutedAt
                )
            }
        }
        let sortedUsage = mergedUsage.values.sorted { lhs, rhs in
            if lhs.lastExecutedAt != rhs.lastExecutedAt {
                return lhs.lastExecutedAt > rhs.lastExecutedAt
            }
            return lhs.entryID < rhs.entryID
        }
        let cleanUsage = Array(sortedUsage.prefix(clampedMaxHistory * 4))

        var cleanQueries: [String] = []
        for rawQuery in preferences.recentQueries {
            let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if cleanQueries.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                continue
            }
            cleanQueries.append(trimmed)
            if cleanQueries.count >= clampedMaxHistory {
                break
            }
        }

        return CommandPalettePreferences(
            pinnedEntryIDs: cleanPins,
            usageHistory: cleanUsage,
            recentQueries: cleanQueries,
            selectedCategory: preferences.selectedCategory,
            showPinnedOnly: preferences.showPinnedOnly,
            includeLibraryTracks: preferences.includeLibraryTracks,
            includeMoments: preferences.includeMoments,
            maxRecentHistory: clampedMaxHistory,
            auditionEndBehavior: preferences.auditionEndBehavior
        )
    }

    public static func pruningOrphanedTrackEntries(
        in preferences: CommandPalettePreferences,
        validTrackIDs: Set<UUID>
    ) -> CommandPalettePreferences {
        var updated = preferences
        updated.pinnedEntryIDs = updated.pinnedEntryIDs.filter {
            isEntryIDValid($0, validTrackIDs: validTrackIDs)
        }
        updated.usageHistory = updated.usageHistory.filter {
            isEntryIDValid($0.entryID, validTrackIDs: validTrackIDs)
        }
        return updated
    }

    private static func isEntryIDValid(_ entryID: String, validTrackIDs: Set<UUID>) -> Bool {
        if entryID.hasPrefix(trackEntryPrefix) {
            let rawUUID = String(entryID.dropFirst(trackEntryPrefix.count))
            guard let trackID = UUID(uuidString: rawUUID) else { return false }
            return validTrackIDs.contains(trackID)
        }
        let momentPrefixes = [bookmarkEntryPrefix, chapterEntryPrefix, researchNoteEntryPrefix]
        for prefix in momentPrefixes where entryID.hasPrefix(prefix) {
            let remainder = String(entryID.dropFirst(prefix.count))
            let parts = remainder.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let trackID = UUID(uuidString: String(parts[0])),
                  UUID(uuidString: String(parts[1])) != nil else {
                return false
            }
            return validTrackIDs.contains(trackID)
        }
        return true
    }

    private static func aggregatedUsageMap(from history: [CommandPaletteUsageRecord]) -> [String: CommandPaletteUsageRecord] {
        var usageByID: [String: CommandPaletteUsageRecord] = [:]
        for record in history {
            let trimmed = record.entryID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let safeCount = max(1, record.executionCount)
            if var existing = usageByID[trimmed] {
                existing.executionCount += safeCount
                if record.lastExecutedAt > existing.lastExecutedAt {
                    existing.lastExecutedAt = record.lastExecutedAt
                }
                usageByID[trimmed] = existing
            } else {
                usageByID[trimmed] = CommandPaletteUsageRecord(
                    entryID: trimmed,
                    executionCount: safeCount,
                    lastExecutedAt: record.lastExecutedAt
                )
            }
        }
        return usageByID
    }

    public static func fuzzyScore(query: String, target: String) -> Int? {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedQuery.isEmpty else { return 0 }
        let normalizedTarget = target.lowercased()
        guard !normalizedTarget.isEmpty else { return nil }

        if normalizedTarget == normalizedQuery {
            return 1000
        }
        if normalizedTarget.hasPrefix(normalizedQuery) {
            return 850 - min(100, normalizedTarget.count - normalizedQuery.count)
        }

        let words = normalizedTarget.split { !$0.isLetter && !$0.isNumber }
        if words.contains(where: { $0.hasPrefix(normalizedQuery) }) {
            return 720
        }
        if let range = normalizedTarget.range(of: normalizedQuery) {
            let offset = normalizedTarget.distance(from: normalizedTarget.startIndex, to: range.lowerBound)
            return max(500, 650 - offset * 2)
        }

        var searchIndex = normalizedTarget.startIndex
        var consecutiveBonus = 0
        var lastMatchIndex: String.Index?
        var firstMatchOffset = 0
        var matchedFirst = false

        for ch in normalizedQuery {
            guard let found = normalizedTarget[searchIndex...].firstIndex(of: ch) else {
                return nil
            }
            if !matchedFirst {
                firstMatchOffset = normalizedTarget.distance(from: normalizedTarget.startIndex, to: found)
                matchedFirst = true
            }
            if let prev = lastMatchIndex, normalizedTarget.index(after: prev) == found {
                consecutiveBonus += 15
            }
            lastMatchIndex = found
            searchIndex = normalizedTarget.index(after: found)
        }

        return max(100, 320 + consecutiveBonus - firstMatchOffset * 2)
    }

    public static func search(
        query: String,
        builtInEntries: [CommandPaletteEntry] = CommandPaletteEngine.builtInEntries,
        trackEntries: [CommandPaletteEntry] = [],
        momentEntries: [CommandPaletteEntry] = [],
        preferences: CommandPalettePreferences
    ) -> [CommandPaletteScoredMatch] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let pinnedSet = Set(preferences.pinnedEntryIDs)
        let usageByID = aggregatedUsageMap(from: preferences.usageHistory)

        var candidates = builtInEntries
        if preferences.includeLibraryTracks {
            candidates.append(contentsOf: trackEntries)
        }
        if preferences.includeMoments {
            candidates.append(contentsOf: momentEntries)
        }

        var results: [CommandPaletteScoredMatch] = []
        for entry in candidates {
            if let category = preferences.selectedCategory, entry.category != category {
                continue
            }
            let isPinned = pinnedSet.contains(entry.id)
            if preferences.showPinnedOnly && !isPinned {
                continue
            }

            let usage = usageByID[entry.id]
            let executionCount = usage?.executionCount ?? 0
            let pinBoost = isPinned ? 120 : 0
            let usageBoost = min(80, executionCount * 12)

            if trimmedQuery.isEmpty {
                let baseScore: Int
                if entry.trackID == nil {
                    baseScore = 200
                } else if entry.timestampSeconds != nil {
                    baseScore = 75
                } else {
                    baseScore = 50
                }
                results.append(CommandPaletteScoredMatch(
                    entry: entry,
                    score: baseScore + pinBoost + usageBoost,
                    isPinned: isPinned,
                    executionCount: executionCount,
                    lastExecutedAt: usage?.lastExecutedAt
                ))
                continue
            }

            let titleScore = fuzzyScore(query: trimmedQuery, target: entry.title)
            let subtitleScore = fuzzyScore(query: trimmedQuery, target: entry.subtitle).map { $0 / 2 }
            let keywordScore = entry.keywords
                .compactMap { fuzzyScore(query: trimmedQuery, target: $0) }
                .max()
                .map { ($0 * 3) / 4 }

            guard let bestMatch = [titleScore, subtitleScore, keywordScore].compactMap({ $0 }).max() else {
                continue
            }

            results.append(CommandPaletteScoredMatch(
                entry: entry,
                score: bestMatch + pinBoost + usageBoost,
                isPinned: isPinned,
                executionCount: executionCount,
                lastExecutedAt: usage?.lastExecutedAt
            ))
        }

        return results.sorted { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.entry.title.localizedCaseInsensitiveCompare(rhs.entry.title) == .orderedAscending
        }
    }

    public static func togglePin(
        entryID: String,
        in preferences: CommandPalettePreferences
    ) -> Result<CommandPalettePreferences, CommandPaletteError> {
        let trimmed = entryID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.entryNotFound)
        }
        var updated = preferences
        if let index = updated.pinnedEntryIDs.firstIndex(of: trimmed) {
            updated.pinnedEntryIDs.remove(at: index)
            return .success(updated)
        }
        if updated.pinnedEntryIDs.count >= maxPinnedEntries {
            return .failure(.pinLimitExceeded(maxPinnedEntries))
        }
        updated.pinnedEntryIDs.append(trimmed)
        return .success(updated)
    }

    public static func recordExecution(
        entryID: String,
        query: String,
        in preferences: CommandPalettePreferences,
        now: Date = Date()
    ) -> CommandPalettePreferences {
        var updated = sanitized(preferences)
        let maxHistory = updated.maxRecentHistory
        if let index = updated.usageHistory.firstIndex(where: { $0.entryID == entryID }) {
            updated.usageHistory[index].executionCount += 1
            updated.usageHistory[index].lastExecutedAt = now
        } else {
            updated.usageHistory.append(CommandPaletteUsageRecord(
                entryID: entryID,
                executionCount: 1,
                lastExecutedAt: now
            ))
        }
        updated.usageHistory.sort { $0.lastExecutedAt > $1.lastExecutedAt }
        if updated.usageHistory.count > maxHistory * 4 {
            updated.usageHistory = Array(updated.usageHistory.prefix(maxHistory * 4))
        }

        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            updated.recentQueries.removeAll { $0.caseInsensitiveCompare(trimmedQuery) == .orderedSame }
            updated.recentQueries.insert(trimmedQuery, at: 0)
            if updated.recentQueries.count > maxHistory {
                updated.recentQueries = Array(updated.recentQueries.prefix(maxHistory))
            }
        }
        return updated
    }

    public static func clearHistory(in preferences: CommandPalettePreferences) -> CommandPalettePreferences {
        var updated = preferences
        updated.usageHistory = []
        updated.recentQueries = []
        return updated
    }

    public static func stats(
        for preferences: CommandPalettePreferences,
        allEntries: [CommandPaletteEntry] = CommandPaletteEngine.builtInEntries
    ) -> CommandPaletteStats {
        let usageByID = aggregatedUsageMap(from: preferences.usageHistory)
        let totalExecutions = usageByID.values.reduce(0) { $0 + $1.executionCount }
        let titleMap = Dictionary(
            allEntries.map { ($0.id, $0.title) },
            uniquingKeysWith: { first, _ in first }
        )
        let topRecord = usageByID.values
            .filter { titleMap[$0.entryID] != nil }
            .max { lhs, rhs in
                if lhs.executionCount != rhs.executionCount {
                    return lhs.executionCount < rhs.executionCount
                }
                return lhs.lastExecutedAt < rhs.lastExecutedAt
            }
        let topTitle = topRecord.flatMap { titleMap[$0.entryID] }
        return CommandPaletteStats(
            totalCommands: titleMap.count,
            pinnedCount: preferences.pinnedEntryIDs.count,
            totalExecutions: totalExecutions,
            recentQueryCount: preferences.recentQueries.count,
            topEntryTitle: topTitle
        )
    }

    public static func exportJSON(_ preferences: CommandPalettePreferences) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(preferences)
    }


    public static func previewContext(
        for entry: CommandPaletteEntry,
        tracks: [AudioTrack],
        bookmarks: [Bookmark] = [],
        chapters: [Chapter] = [],
        researchNotes: [ResearchNoteItem] = [],
        preferences: CommandPalettePreferences = .standard
    ) -> CommandPalettePreviewContext {
        let kind: CommandPalettePreviewKind
        if entry.id.hasPrefix(bookmarkEntryPrefix) {
            kind = .bookmark
        } else if entry.id.hasPrefix(chapterEntryPrefix) {
            kind = .chapter
        } else if entry.id.hasPrefix(researchNoteEntryPrefix) {
            kind = .researchNote
        } else if entry.id.hasPrefix(trackEntryPrefix) {
            kind = .episode
        } else if entry.trackID != nil && entry.timestampSeconds != nil {
            kind = .bookmark
        } else if entry.trackID != nil {
            kind = .episode
        } else {
            kind = .tool
        }

        let matchedTrack = entry.trackID.flatMap { targetID in
            tracks.first(where: { $0.id == targetID })
        }
        let matchedBookmark = bookmarks.first {
            bookmarkEntryID(trackID: $0.trackID, bookmarkID: $0.id) == entry.id
        }
        let matchedChapter = chapters.first {
            chapterEntryID(trackID: $0.trackID, chapterID: $0.id) == entry.id
        }
        let matchedResearchNote = researchNotes.first {
            researchNoteEntryID(trackID: $0.trackID, noteID: $0.id) == entry.id
        }

        let episodeTitle: String?
        if let matchedTrack {
            episodeTitle = matchedTrack.title
        } else if let matchedResearchNote, !matchedResearchNote.trackTitle.isEmpty {
            episodeTitle = matchedResearchNote.trackTitle
        } else {
            episodeTitle = nil
        }

        let episodeShowOrArtist: String?
        if let matchedTrack {
            let show = ShowIdentity.name(for: matchedTrack) ?? matchedTrack.displayArtist
            episodeShowOrArtist = show.isEmpty ? nil : show
        } else if let matchedResearchNote, !matchedResearchNote.showName.isEmpty {
            episodeShowOrArtist = matchedResearchNote.showName
        } else {
            episodeShowOrArtist = nil
        }

        let durationSeconds: TimeInterval?
        if let matchedTrack, matchedTrack.duration.isFinite, matchedTrack.duration > 0 {
            durationSeconds = matchedTrack.duration
        } else {
            durationSeconds = nil
        }
        let formattedDuration = durationSeconds.map { formatTimestamp($0) }

        let clampedTimestamp: TimeInterval?
        if let rawTimestamp = entry.timestampSeconds, rawTimestamp.isFinite {
            if let durationSeconds {
                clampedTimestamp = min(max(0, rawTimestamp), durationSeconds)
            } else {
                clampedTimestamp = max(0, rawTimestamp)
            }
        } else {
            clampedTimestamp = nil
        }

        let formattedTimestamp = clampedTimestamp.map { formatTimestamp($0) }
        let formattedRemainingTime: String?
        let progressRatio: Double?
        if let clampedTimestamp, let durationSeconds, durationSeconds > 0 {
            formattedRemainingTime = formatTimestamp(max(0, durationSeconds - clampedTimestamp))
            progressRatio = min(1, max(0, clampedTimestamp / durationSeconds))
        } else {
            formattedRemainingTime = nil
            progressRatio = nil
        }

        let trackChapters: [Chapter]
        if let trackID = entry.trackID {
            trackChapters = chapters
                .filter { $0.trackID == trackID }
                .sorted { lhs, rhs in
                    if lhs.startTime != rhs.startTime {
                        return lhs.startTime < rhs.startTime
                    }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
        } else {
            trackChapters = []
        }

        let surroundingChapterTitle: String?
        if kind != .chapter, let clampedTimestamp, !trackChapters.isEmpty {
            surroundingChapterTitle = trackChapters.last(where: { $0.startTime <= clampedTimestamp })?.title
        } else {
            surroundingChapterTitle = nil
        }

        let detailText: String?
        let tags: [String]
        switch kind {
        case .bookmark:
            detailText = matchedBookmark?.note
            tags = []
        case .researchNote:
            if let matchedResearchNote {
                detailText = matchedResearchNote.detail.isEmpty ? nil : matchedResearchNote.detail
                tags = matchedResearchNote.tags
            } else {
                detailText = nil
                tags = []
            }
        case .chapter:
            if let currentTime = matchedChapter?.startTime ?? clampedTimestamp,
               let nextChapter = trackChapters.first(where: { $0.startTime > currentTime }) {
                detailText = "Next chapter: \(nextChapter.title) at \(formatTimestamp(nextChapter.startTime))"
            } else {
                detailText = nil
            }
            tags = []
        case .episode:
            if let album = matchedTrack?.album, !album.isEmpty {
                detailText = album
            } else if let artist = matchedTrack?.artist, !artist.isEmpty {
                detailText = artist
            } else {
                detailText = nil
            }
            tags = []
        case .tool:
            detailText = entry.subtitle.isEmpty ? nil : entry.subtitle
            tags = []
        }

        let isPinned = preferences.pinnedEntryIDs.contains(entry.id)
        let usageMap = aggregatedUsageMap(from: preferences.usageHistory)
        let executionCount = usageMap[entry.id]?.executionCount ?? 0

        let primaryActionLabel: String
        if let formattedTimestamp {
            primaryActionLabel = "Jump to \(formattedTimestamp)"
        } else if kind == .episode {
            primaryActionLabel = "Play Episode"
        } else {
            primaryActionLabel = "Run Command"
        }

        return CommandPalettePreviewContext(
            entryID: entry.id,
            kind: kind,
            title: entry.title,
            subtitle: entry.subtitle,
            symbolName: entry.symbolName,
            categoryName: entry.category.displayName,
            episodeTitle: episodeTitle,
            episodeShowOrArtist: episodeShowOrArtist,
            episodeDurationSeconds: durationSeconds,
            formattedDuration: formattedDuration,
            timestampSeconds: clampedTimestamp,
            formattedTimestamp: formattedTimestamp,
            formattedRemainingTime: formattedRemainingTime,
            progressRatio: progressRatio,
            surroundingChapterTitle: surroundingChapterTitle,
            detailText: detailText,
            tags: tags,
            shortcutHint: entry.shortcutHint,
            isPinned: isPinned,
            executionCount: executionCount,
            primaryActionLabel: primaryActionLabel
        )
    }

    public static func resolvableTrackID(for entry: CommandPaletteEntry) -> UUID? {
        entry.trackID
    }

    public static func auditionWindow(
        for entry: CommandPaletteEntry,
        tracks: [AudioTrack],
        leadInSeconds: Double = 15,
        tailSeconds: Double = 15
    ) -> CommandPaletteAuditionWindow? {
        guard let trackID = resolvableTrackID(for: entry),
              let track = tracks.first(where: { $0.id == trackID }) else {
            return nil
        }
        let maxDuration = (track.duration.isFinite && track.duration > 0) ? track.duration : 0
        guard maxDuration > 0 else { return nil }
        let safeLeadIn = (leadInSeconds.isFinite && leadInSeconds >= 0) ? leadInSeconds : 0
        let safeTail = (tailSeconds.isFinite && tailSeconds >= 0) ? tailSeconds : 0
        let rawAnchor = entry.timestampSeconds ?? 0
        let finiteAnchor = rawAnchor.isFinite ? rawAnchor : 0
        let anchor = min(max(0, finiteAnchor), maxDuration)
        let start = max(0, anchor - safeLeadIn)
        let end = min(maxDuration, anchor + safeTail)
        return CommandPaletteAuditionWindow(
            trackID: trackID,
            anchorSeconds: anchor,
            startSeconds: start,
            endSeconds: end,
            leadInSeconds: safeLeadIn,
            tailSeconds: safeTail
        )
    }

    public static func auditionBoundaryAction(
        currentTrackID: UUID?,
        currentTime: Double,
        activeWindow: CommandPaletteAuditionWindow?,
        returnPoint: CommandPaletteAuditionReturnPoint?,
        behavior: CommandPaletteAuditionEndBehavior
    ) -> CommandPaletteAuditionBoundaryAction {
        guard let activeWindow,
              currentTrackID == activeWindow.trackID,
              currentTime.isFinite,
              currentTime >= activeWindow.endSeconds else {
            return .none
        }
        switch behavior {
        case .autoReturn:
            if let returnPoint {
                return .returnToPrior(returnPoint)
            }
            return .pauseAtEnd(endSeconds: activeWindow.endSeconds)
        case .autoPause:
            return .pauseAtEnd(endSeconds: activeWindow.endSeconds)
        case .keepPlaying:
            return .clearAuditionKeepPlaying
        }
    }

    public static func importJSON(_ data: Data) -> Result<CommandPalettePreferences, CommandPaletteError> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(CommandPalettePreferences.self, from: data) else {
            return .failure(.invalidImportData)
        }
        return .success(sanitized(decoded))
    }
}
