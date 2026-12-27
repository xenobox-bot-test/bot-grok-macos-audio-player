import Foundation

public enum ToolLauncherCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case listening
    case library
    case audio
    case learning
    case notebooks
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .listening: return "Listening"
        case .library: return "Library"
        case .audio: return "Audio"
        case .learning: return "Learning"
        case .notebooks: return "Notebooks"
        case .settings: return "Settings"
        }
    }
}

public enum ToolLauncherTool: String, CaseIterable, Codable, Identifiable, Sendable {
    case portableBundle
    case contentIntegrity
    case dictationPractice
    case dictationReview
    case weeklyStudyPlan
    case clipStitcher
    case podcastGlossary
    case podcastRecommendations
    case musicDiscoveries
    case podcastCookbook
    case travelPlanner
    case predictions
    case podcastQuizzes
    case podcastDebates
    case podcastTimelines
    case podcastPlaceAtlas
    case speakerMap
    case speakerSearch
    case podcastQA
    case speakerShadowing
    case podcastReadingList
    case podcastActions
    case weeklyActionReview
    case monthlyActionReview
    case reviewReplay
    case statistics
    case duplicates
    case journal
    case calendar
    case catchUp
    case binge
    case bookmarks
    case episodeSpeeds
    case followedShows
    case inbox
    case autoplay
    case priorities
    case fileHealth
    case recap
    case storage
    case retention
    case sessionMix
    case cadence
    case sponsorSkip
    case series
    case digest
    case equalizer
    case guests
    case mediaRecovery
    case highlights
    case opml
    case research
    case focus
    case bulk
    case playedThreshold
    case speedTrainer
    case quietHours
    case alarm
    case appearance
    case driving
    case miniPlayer
    case ambient
    case fadeIn
    case fadeOut
    case previousRestart
    case audioInfo
    case dockBadge
    case notifications
    case volumeStep
    case launchVolume
    case followCurrent
    case continuousPlay
    case speedPresets
    case launchPlayback
    case removedTracks
    case trackGap
    case keepAwake
    case queueSnapshots
    case commands
    case episodeNote
    case transcript
    case lyrics
    case shortcuts
    case showVolumes

    public var id: String { rawValue }

    public var entry: ToolLauncherEntry {
        ToolLauncher.entry(for: self)
    }
}

public struct ToolLauncherEntry: Identifiable, Equatable, Sendable {
    public let tool: ToolLauncherTool
    public let title: String
    public let category: ToolLauncherCategory
    public let systemImage: String
    public let keywords: String

    public var id: ToolLauncherTool { tool }

    public init(tool: ToolLauncherTool, title: String, category: ToolLauncherCategory, systemImage: String, keywords: String = "") {
        self.tool = tool
        self.title = title
        self.category = category
        self.systemImage = systemImage
        self.keywords = keywords
    }
}

public enum ToolLauncherError: Error, Equatable, LocalizedError {
    case invalidState

    public var errorDescription: String? {
        "Saved tool launcher preferences are invalid"
    }
}

public struct ToolLauncherState: StudyPersistedState {
    public static let recentLimit = 8
    public private(set) var pinned: [String] = []
    public private(set) var recent: [String] = []

    public init() {}

    public var pinnedTools: [ToolLauncherTool] {
        pinned.compactMap { ToolLauncherTool(rawValue: $0) }
    }

    public var recentTools: [ToolLauncherTool] {
        recent.compactMap { ToolLauncherTool(rawValue: $0) }
    }

    public func isPinned(_ tool: ToolLauncherTool) -> Bool {
        pinned.contains(tool.rawValue)
    }

    public mutating func togglePin(_ tool: ToolLauncherTool) {
        if let index = pinned.firstIndex(of: tool.rawValue) {
            pinned.remove(at: index)
        } else {
            pinned.append(tool.rawValue)
        }
    }

    public mutating func recordLaunch(_ tool: ToolLauncherTool) {
        recent.removeAll { $0 == tool.rawValue }
        recent.insert(tool.rawValue, at: 0)
        if recent.count > Self.recentLimit {
            recent = Array(recent.prefix(Self.recentLimit))
        }
    }

    public mutating func clearRecent() {
        recent = []
    }

    public func validate() throws {
        guard Set(pinned).count == pinned.count,
              Set(recent).count == recent.count,
              recent.count <= Self.recentLimit,
              !pinned.contains(""),
              !recent.contains("") else {
            throw ToolLauncherError.invalidState
        }
    }
}

public enum ToolLauncher {
    public static let entries: [ToolLauncherEntry] = [
        ToolLauncherEntry(tool: .portableBundle, title: "Portable Audio Bundle", category: .library, systemImage: "shippingbox", keywords: "export import backup transfer"),
        ToolLauncherEntry(tool: .contentIntegrity, title: "Content Integrity", category: .library, systemImage: "checkmark.shield", keywords: "verify checksum restore"),
        ToolLauncherEntry(tool: .dictationPractice, title: "Dictation Practice", category: .learning, systemImage: "ear", keywords: "language listening exercise"),
        ToolLauncherEntry(tool: .dictationReview, title: "Dictation Mistake Review", category: .learning, systemImage: "text.badge.checkmark", keywords: "spaced repetition mistakes"),
        ToolLauncherEntry(tool: .weeklyStudyPlan, title: "Weekly Study Plan", category: .learning, systemImage: "calendar.badge.checkmark", keywords: "goals schedule"),
        ToolLauncherEntry(tool: .clipStitcher, title: "Clip Stitcher", category: .audio, systemImage: "waveform.badge.plus", keywords: "combine clips crossfade export"),
        ToolLauncherEntry(tool: .podcastGlossary, title: "Pronunciation & Glossary", category: .learning, systemImage: "character.book.closed", keywords: "vocabulary words terms"),
        ToolLauncherEntry(tool: .podcastRecommendations, title: "Podcast Recommendations", category: .notebooks, systemImage: "person.2", keywords: "suggest feedback"),
        ToolLauncherEntry(tool: .musicDiscoveries, title: "Music Discoveries", category: .notebooks, systemImage: "music.note.list", keywords: "songs artists"),
        ToolLauncherEntry(tool: .podcastCookbook, title: "Podcast Cookbook", category: .notebooks, systemImage: "fork.knife", keywords: "recipes meals shopping cooking"),
        ToolLauncherEntry(tool: .travelPlanner, title: "Travel Planner", category: .notebooks, systemImage: "map", keywords: "trips itinerary budget"),
        ToolLauncherEntry(tool: .predictions, title: "Predictions", category: .notebooks, systemImage: "sparkles", keywords: "forecast speakers"),
        ToolLauncherEntry(tool: .podcastQuizzes, title: "Podcast Quizzes", category: .learning, systemImage: "questionmark.circle", keywords: "quiz test memory comprehension multiple choice score"),
        ToolLauncherEntry(tool: .podcastDebates, title: "Podcast Debate Board", category: .learning, systemImage: "scale.3d", keywords: "debate pros cons arguments rebuttal conclusion"),
        ToolLauncherEntry(tool: .podcastTimelines, title: "Podcast Timeline", category: .learning, systemImage: "clock.arrow.circlepath", keywords: "timeline history chronology events people dates eras conflicts"),
        ToolLauncherEntry(tool: .podcastPlaceAtlas, title: "Podcast Place Atlas", category: .notebooks, systemImage: "globe.asia.australia", keywords: "places atlas map cities countries regions travel visited wishlist"),
        ToolLauncherEntry(tool: .speakerMap, title: "Speaker Map", category: .listening, systemImage: "person.wave.2", keywords: "speakers voices talk time conversation transcript turns"),
        ToolLauncherEntry(tool: .speakerSearch, title: "Speaker Search Across Episodes", category: .listening, systemImage: "person.2.wave.2", keywords: "speakers search episodes aliases continuous playback saved searches"),
        ToolLauncherEntry(tool: .podcastQA, title: "Podcast Questions and Answers", category: .learning, systemImage: "questionmark.bubble", keywords: "questions answers interview follow up notebook tags"),
        ToolLauncherEntry(tool: .speakerShadowing, title: "Speaker Shadowing Practice", category: .learning, systemImage: "mic", keywords: "shadowing speaking practice repeat pronunciation language repetition"),
        ToolLauncherEntry(tool: .podcastReadingList, title: "Podcast Reading List", category: .notebooks, systemImage: "books.vertical", keywords: "reading list books papers articles authors quotes recommendations progress rating takeaways"),
        ToolLauncherEntry(tool: .podcastActions, title: "Podcast Action Items", category: .notebooks, systemImage: "checklist", keywords: "action items tasks todo follow up due dates priority deadlines recurring"),
        ToolLauncherEntry(tool: .weeklyActionReview, title: "Weekly Action Review", category: .notebooks, systemImage: "calendar.badge.checkmark", keywords: "weekly review retrospective reflection outcomes impact carry over streak trends goals"),
        ToolLauncherEntry(tool: .monthlyActionReview, title: "Monthly Action Review", category: .notebooks, systemImage: "calendar", keywords: "monthly review retrospective month impact blockers themes trends goals focus"),
        ToolLauncherEntry(tool: .reviewReplay, title: "Review Replay Playlist", category: .listening, systemImage: "play.square.stack", keywords: "review replay playlist clips continuous playback monthly weekly impact listen again speed spaced repetition recall due"),
        ToolLauncherEntry(tool: .statistics, title: "Listening Statistics", category: .listening, systemImage: "chart.bar.xaxis", keywords: "stats time history"),
        ToolLauncherEntry(tool: .duplicates, title: "Duplicate Tracks", category: .library, systemImage: "doc.on.doc", keywords: "copies cleanup"),
        ToolLauncherEntry(tool: .journal, title: "Listening Journal", category: .notebooks, systemImage: "book", keywords: "diary notes quotes"),
        ToolLauncherEntry(tool: .calendar, title: "Listening Calendar", category: .listening, systemImage: "calendar", keywords: "history days"),
        ToolLauncherEntry(tool: .catchUp, title: "Catch-Up Planner", category: .listening, systemImage: "calendar.badge.clock", keywords: "backlog unheard"),
        ToolLauncherEntry(tool: .binge, title: "Show Binge Builder", category: .listening, systemImage: "play.rectangle.on.rectangle", keywords: "marathon queue"),
        ToolLauncherEntry(tool: .bookmarks, title: "All Bookmarks", category: .notebooks, systemImage: "bookmark.square", keywords: "saved moments"),
        ToolLauncherEntry(tool: .episodeSpeeds, title: "Episode Speeds", category: .audio, systemImage: "speedometer", keywords: "playback rate overrides"),
        ToolLauncherEntry(tool: .followedShows, title: "Followed Shows", category: .library, systemImage: "heart", keywords: "subscriptions favorites"),
        ToolLauncherEntry(tool: .inbox, title: "New Episodes Inbox", category: .library, systemImage: "tray.and.arrow.down", keywords: "followed shows feed"),
        ToolLauncherEntry(tool: .autoplay, title: "Show Autoplay", category: .listening, systemImage: "play.circle", keywords: "automatic next"),
        ToolLauncherEntry(tool: .priorities, title: "Show Priorities", category: .listening, systemImage: "line.3.horizontal.decrease.circle", keywords: "queue order"),
        ToolLauncherEntry(tool: .fileHealth, title: "Library File Health", category: .library, systemImage: "stethoscope", keywords: "missing files scan"),
        ToolLauncherEntry(tool: .recap, title: "Listening Recap", category: .listening, systemImage: "chart.bar.doc.horizontal", keywords: "summary history"),
        ToolLauncherEntry(tool: .storage, title: "Library Storage", category: .library, systemImage: "internaldrive", keywords: "disk space"),
        ToolLauncherEntry(tool: .retention, title: "Episode Retention Policy", category: .library, systemImage: "archivebox", keywords: "delete cleanup"),
        ToolLauncherEntry(tool: .sessionMix, title: "Session Mix Generator", category: .listening, systemImage: "shuffle.circle", keywords: "playlist shuffle"),
        ToolLauncherEntry(tool: .cadence, title: "Show Cadence & Backlog Forecast", category: .library, systemImage: "waveform.path.ecg", keywords: "release schedule"),
        ToolLauncherEntry(tool: .sponsorSkip, title: "Sponsor & Ad Auto-Skipper", category: .audio, systemImage: "scissors", keywords: "advertisements skip"),
        ToolLauncherEntry(tool: .series, title: "Episode Series & Arc Tracker", category: .library, systemImage: "books.vertical", keywords: "seasons parts"),
        ToolLauncherEntry(tool: .digest, title: "Episode Show Notes & Digest Builder", category: .notebooks, systemImage: "doc.richtext", keywords: "summary"),
        ToolLauncherEntry(tool: .equalizer, title: "Voice & Audio Equalizer", category: .audio, systemImage: "slider.vertical.3", keywords: "eq bass treble sound"),
        ToolLauncherEntry(tool: .guests, title: "Podcast Guest & Host Directory", category: .notebooks, systemImage: "person.2.wave.2", keywords: "people speakers interviews"),
        ToolLauncherEntry(tool: .mediaRecovery, title: "Corrupt Media Recovery", category: .library, systemImage: "wrench.and.screwdriver", keywords: "quarantine broken damaged"),
        ToolLauncherEntry(tool: .highlights, title: "Highlight Reel Studio", category: .audio, systemImage: "scissors", keywords: "clips best moments"),
        ToolLauncherEntry(tool: .opml, title: "OPML & Podcast Subscription Catalog", category: .library, systemImage: "dot.radiowaves.left.and.right", keywords: "rss feeds import export"),
        ToolLauncherEntry(tool: .research, title: "Episode Research & Fact-Check", category: .learning, systemImage: "doc.text.magnifyingglass", keywords: "sources facts"),
        ToolLauncherEntry(tool: .focus, title: "Focus Listening Sessions", category: .listening, systemImage: "timer", keywords: "pomodoro concentration"),
        ToolLauncherEntry(tool: .bulk, title: "Library Bulk Selection", category: .library, systemImage: "checklist", keywords: "multiple batch edit"),
        ToolLauncherEntry(tool: .playedThreshold, title: "Auto-Mark Played Threshold", category: .settings, systemImage: "checkmark.circle", keywords: "finished completed"),
        ToolLauncherEntry(tool: .speedTrainer, title: "Gradual Speed Trainer", category: .audio, systemImage: "gauge.with.dots.needle.67percent", keywords: "playback rate"),
        ToolLauncherEntry(tool: .quietHours, title: "Quiet Hours Schedule", category: .settings, systemImage: "moon.zzz", keywords: "night silence"),
        ToolLauncherEntry(tool: .alarm, title: "Wake-Up Alarm", category: .settings, systemImage: "alarm", keywords: "morning clock"),
        ToolLauncherEntry(tool: .appearance, title: "Player Appearance", category: .settings, systemImage: "paintpalette", keywords: "theme dark light font"),
        ToolLauncherEntry(tool: .driving, title: "Driving Mode", category: .settings, systemImage: "car.fill", keywords: "car commute"),
        ToolLauncherEntry(tool: .miniPlayer, title: "Mini Player", category: .listening, systemImage: "pip", keywords: "small floating window"),
        ToolLauncherEntry(tool: .ambient, title: "Ambient Soundscapes", category: .audio, systemImage: "speaker.wave.2", keywords: "background noise rain"),
        ToolLauncherEntry(tool: .fadeIn, title: "Playback Fade-In", category: .audio, systemImage: "speaker.wave.1", keywords: "volume"),
        ToolLauncherEntry(tool: .fadeOut, title: "Playback Fade-Out", category: .audio, systemImage: "speaker.wave.3", keywords: "volume pause"),
        ToolLauncherEntry(tool: .previousRestart, title: "Previous Restart", category: .settings, systemImage: "backward.end.circle", keywords: "previous track button"),
        ToolLauncherEntry(tool: .audioInfo, title: "Current Track Audio Info", category: .audio, systemImage: "info.circle", keywords: "format sample rate bitrate"),
        ToolLauncherEntry(tool: .dockBadge, title: "Dock Badge", category: .settings, systemImage: "app.badge", keywords: "icon count"),
        ToolLauncherEntry(tool: .notifications, title: "Finish Notifications", category: .settings, systemImage: "bell", keywords: "alerts completed"),
        ToolLauncherEntry(tool: .volumeStep, title: "Volume Step", category: .audio, systemImage: "speaker.plus", keywords: "sound level"),
        ToolLauncherEntry(tool: .launchVolume, title: "Launch Volume", category: .audio, systemImage: "speaker.wave.1", keywords: "startup sound"),
        ToolLauncherEntry(tool: .followCurrent, title: "Follow Current Track", category: .listening, systemImage: "scope", keywords: "locate now playing"),
        ToolLauncherEntry(tool: .continuousPlay, title: "Continuous Play", category: .listening, systemImage: "infinity", keywords: "auto next"),
        ToolLauncherEntry(tool: .speedPresets, title: "Speed Presets", category: .audio, systemImage: "speedometer", keywords: "playback rate fast slow"),
        ToolLauncherEntry(tool: .launchPlayback, title: "Launch Playback", category: .settings, systemImage: "arrow.counterclockwise.circle", keywords: "startup resume"),
        ToolLauncherEntry(tool: .removedTracks, title: "Removed Tracks", category: .library, systemImage: "arrow.uturn.backward.circle", keywords: "restore deleted undo"),
        ToolLauncherEntry(tool: .trackGap, title: "Track Gap", category: .audio, systemImage: "pause.rectangle", keywords: "silence between episodes"),
        ToolLauncherEntry(tool: .keepAwake, title: "Keep Awake", category: .settings, systemImage: "sun.max", keywords: "prevent sleep display"),
        ToolLauncherEntry(tool: .queueSnapshots, title: "Queue Snapshots", category: .listening, systemImage: "tray.2", keywords: "save restore playlist"),
        ToolLauncherEntry(tool: .commands, title: "Workspace Command Palette", category: .settings, systemImage: "command", keywords: "commands search episodes"),
        ToolLauncherEntry(tool: .episodeNote, title: "Current Episode Note", category: .notebooks, systemImage: "note.text", keywords: "write annotation"),
        ToolLauncherEntry(tool: .transcript, title: "Transcript", category: .learning, systemImage: "text.quote", keywords: "text captions"),
        ToolLauncherEntry(tool: .lyrics, title: "Lyrics", category: .learning, systemImage: "music.mic", keywords: "song words"),
        ToolLauncherEntry(tool: .shortcuts, title: "Keyboard Shortcuts", category: .settings, systemImage: "keyboard", keywords: "hotkeys help"),
        ToolLauncherEntry(tool: .showVolumes, title: "Remembered Show Volumes", category: .audio, systemImage: "speaker.wave.2", keywords: "loudness per podcast")
    ]

    private static let byTool: [ToolLauncherTool: ToolLauncherEntry] = Dictionary(
        uniqueKeysWithValues: entries.map { ($0.tool, $0) }
    )

    public static func entry(for tool: ToolLauncherTool) -> ToolLauncherEntry {
        byTool[tool] ?? ToolLauncherEntry(tool: tool, title: tool.rawValue, category: .settings, systemImage: "wrench")
    }

    public static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func search(
        query: String,
        category: ToolLauncherCategory? = nil,
        pinnedOnly: Bool = false,
        state: ToolLauncherState = ToolLauncherState()
    ) -> [ToolLauncherEntry] {
        let normalized = normalize(query)
        let tokens = normalized.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var matches: [(entry: ToolLauncherEntry, score: Int, index: Int)] = []
        for (index, entry) in entries.enumerated() {
            if let category, entry.category != category { continue }
            if pinnedOnly && !state.isPinned(entry.tool) { continue }
            if tokens.isEmpty {
                matches.append((entry, 0, index))
                continue
            }
            var total = 0
            var matched = true
            for token in tokens {
                guard let score = score(token: token, entry: entry) else {
                    matched = false
                    break
                }
                total += score
            }
            if matched {
                if normalize(entry.title) == tokens.joined(separator: " ") {
                    total += 2_000
                }
                matches.append((entry, total, index))
            }
        }

        func preference(_ tool: ToolLauncherTool) -> Int {
            if let index = state.pinned.firstIndex(of: tool.rawValue) { return index }
            if let index = state.recent.firstIndex(of: tool.rawValue) { return 1_000 + index }
            return 2_000
        }

        return matches.sorted { left, right in
            if left.score != right.score { return left.score > right.score }
            let lp = preference(left.entry.tool)
            let rp = preference(right.entry.tool)
            if lp != rp { return lp < rp }
            return left.index < right.index
        }.map { $0.entry }
    }

    private static func score(token: String, entry: ToolLauncherEntry) -> Int? {
        let title = normalize(entry.title)
        let keywords = normalize(entry.keywords)
        let category = normalize(entry.category.title)
        if title == token { return 1_000 }
        if title.hasPrefix(token) { return 800 }
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.contains(where: { $0.hasPrefix(token) }) { return 700 }
        if title.contains(token) { return 600 }
        if keywords.contains(token) { return 450 }
        if category.contains(token) { return 400 }
        if let distance = fuzzyDistance(token: token, text: title) {
            return 300 - min(distance, 100)
        }
        if token.count >= 3, let distance = fuzzyDistance(token: token, text: keywords) {
            return 150 - min(distance, 100)
        }
        return nil
    }

    private static func fuzzyDistance(token: String, text: String) -> Int? {
        let needle = Array(token)
        let haystack = Array(text)
        guard !needle.isEmpty else { return 0 }
        var best: Int?
        for start in haystack.indices where haystack[start] == needle[0] {
            var matched = 1
            var position = start + 1
            while matched < needle.count && position < haystack.count {
                if haystack[position] == needle[matched] {
                    matched += 1
                }
                position += 1
            }
            if matched == needle.count {
                let distance = position - start - needle.count
                best = min(best ?? distance, distance)
            }
        }
        return best
    }
}
