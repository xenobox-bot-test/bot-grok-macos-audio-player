import Foundation

public enum LibraryStorageBudgetPreset: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case unlimited
    case mb500
    case gb1
    case gb2
    case gb5
    case gb10

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unlimited: return "No Limit"
        case .mb500: return "500 MB"
        case .gb1: return "1 GB"
        case .gb2: return "2 GB"
        case .gb5: return "5 GB"
        case .gb10: return "10 GB"
        }
    }

    public var budgetBytes: Int64? {
        switch self {
        case .unlimited: return nil
        case .mb500: return 500 * 1_048_576
        case .gb1: return 1_024 * 1_048_576
        case .gb2: return 2_048 * 1_048_576
        case .gb5: return 5_120 * 1_048_576
        case .gb10: return 10_240 * 1_048_576
        }
    }
}

public enum LibraryStorageSection: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case byShow
    case reclaimablePlayed
    case largestEpisodes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .byShow: return "By Show"
        case .reclaimablePlayed: return "Reclaimable Played"
        case .largestEpisodes: return "Largest Episodes"
        }
    }
}

public enum LibraryStorageSortOrder: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case sizeDescending
    case episodeCountDescending
    case nameAscending

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sizeDescending: return "Largest First"
        case .episodeCountDescending: return "Most Episodes"
        case .nameAscending: return "Name A-Z"
        }
    }
}

public struct LibraryStoragePreferences: Codable, Equatable, Sendable {
    public var budgetPreset: LibraryStorageBudgetPreset
    public var largeEpisodeThresholdMB: Int
    public var keepPinnedEpisodes: Bool
    public var keepBookmarkedEpisodes: Bool
    public var sortOrder: LibraryStorageSortOrder

    public static let standard = LibraryStoragePreferences()

    public init(
        budgetPreset: LibraryStorageBudgetPreset = .unlimited,
        largeEpisodeThresholdMB: Int = 50,
        keepPinnedEpisodes: Bool = true,
        keepBookmarkedEpisodes: Bool = true,
        sortOrder: LibraryStorageSortOrder = .sizeDescending
    ) {
        self.budgetPreset = budgetPreset
        self.largeEpisodeThresholdMB = LibraryStorageAnalyzer.clampedThresholdMB(largeEpisodeThresholdMB)
        self.keepPinnedEpisodes = keepPinnedEpisodes
        self.keepBookmarkedEpisodes = keepBookmarkedEpisodes
        self.sortOrder = sortOrder
    }

    private enum CodingKeys: String, CodingKey {
        case budgetPreset
        case largeEpisodeThresholdMB
        case keepPinnedEpisodes
        case keepBookmarkedEpisodes
        case sortOrder
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawBudget = ((try? container.decodeIfPresent(String.self, forKey: .budgetPreset)) ?? nil) ?? LibraryStorageBudgetPreset.unlimited.rawValue
        budgetPreset = LibraryStorageBudgetPreset(rawValue: rawBudget) ?? .unlimited
        let rawThreshold = ((try? container.decodeIfPresent(Int.self, forKey: .largeEpisodeThresholdMB)) ?? nil) ?? 50
        largeEpisodeThresholdMB = LibraryStorageAnalyzer.clampedThresholdMB(rawThreshold)
        keepPinnedEpisodes = ((try? container.decodeIfPresent(Bool.self, forKey: .keepPinnedEpisodes)) ?? nil) ?? true
        keepBookmarkedEpisodes = ((try? container.decodeIfPresent(Bool.self, forKey: .keepBookmarkedEpisodes)) ?? nil) ?? true
        let rawSort = ((try? container.decodeIfPresent(String.self, forKey: .sortOrder)) ?? nil) ?? LibraryStorageSortOrder.sizeDescending.rawValue
        sortOrder = LibraryStorageSortOrder(rawValue: rawSort) ?? .sizeDescending
    }
}

public struct LibraryStorageTrackInput: Equatable, Sendable {
    public var trackID: UUID
    public var title: String
    public var showKey: String
    public var showName: String
    public var url: URL
    public var duration: TimeInterval
    public var status: ListeningStatus
    public var isPinned: Bool
    public var bookmarkCount: Int
    public var isCurrentlyPlaying: Bool

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        url: URL,
        duration: TimeInterval,
        status: ListeningStatus,
        isPinned: Bool = false,
        bookmarkCount: Int = 0,
        isCurrentlyPlaying: Bool = false
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.url = url
        self.duration = duration
        self.status = status
        self.isPinned = isPinned
        self.bookmarkCount = max(0, bookmarkCount)
        self.isCurrentlyPlaying = isCurrentlyPlaying
    }
}

public struct LibraryStorageTrackEntry: Equatable, Sendable, Identifiable {
    public var id: UUID { trackID }
    public var trackID: UUID
    public var title: String
    public var showKey: String
    public var showName: String
    public var url: URL
    public var duration: TimeInterval
    public var fileSizeBytes: Int64
    public var isFileAvailable: Bool
    public var status: ListeningStatus
    public var isPinned: Bool
    public var bookmarkCount: Int
    public var isCurrentlyPlaying: Bool
    public var isLargeEpisode: Bool
    public var isReclaimable: Bool
    public var protectionReason: String?

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        url: URL,
        duration: TimeInterval,
        fileSizeBytes: Int64,
        isFileAvailable: Bool,
        status: ListeningStatus,
        isPinned: Bool,
        bookmarkCount: Int,
        isCurrentlyPlaying: Bool,
        isLargeEpisode: Bool,
        isReclaimable: Bool,
        protectionReason: String?
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.url = url
        self.duration = duration
        self.fileSizeBytes = fileSizeBytes
        self.isFileAvailable = isFileAvailable
        self.status = status
        self.isPinned = isPinned
        self.bookmarkCount = bookmarkCount
        self.isCurrentlyPlaying = isCurrentlyPlaying
        self.isLargeEpisode = isLargeEpisode
        self.isReclaimable = isReclaimable
        self.protectionReason = protectionReason
    }
}

public struct LibraryStorageShowSummary: Equatable, Sendable, Identifiable {
    public var id: String { showKey }
    public var showKey: String
    public var showName: String
    public var episodeCount: Int
    public var playedCount: Int
    public var inProgressCount: Int
    public var unplayedCount: Int
    public var totalBytes: Int64
    public var reclaimableBytes: Int64
    public var reclaimableTrackIDs: [UUID]
    public var shareOfTotal: Double

    public init(
        showKey: String,
        showName: String,
        episodeCount: Int,
        playedCount: Int,
        inProgressCount: Int,
        unplayedCount: Int,
        totalBytes: Int64,
        reclaimableBytes: Int64,
        reclaimableTrackIDs: [UUID],
        shareOfTotal: Double
    ) {
        self.showKey = showKey
        self.showName = showName
        self.episodeCount = episodeCount
        self.playedCount = playedCount
        self.inProgressCount = inProgressCount
        self.unplayedCount = unplayedCount
        self.totalBytes = totalBytes
        self.reclaimableBytes = reclaimableBytes
        self.reclaimableTrackIDs = reclaimableTrackIDs
        self.shareOfTotal = shareOfTotal
    }
}

public struct LibraryStorageReport: Equatable, Sendable {
    public var scannedAt: Date
    public var totalTracks: Int
    public var availableFileCount: Int
    public var missingFileCount: Int
    public var totalBytes: Int64
    public var playedBytes: Int64
    public var inProgressBytes: Int64
    public var unplayedBytes: Int64
    public var reclaimableBytes: Int64
    public var reclaimableTrackIDs: [UUID]
    public var largeEpisodeCount: Int
    public var budgetBytes: Int64?
    public var isOverBudget: Bool
    public var overBudgetBytes: Int64
    public var shows: [LibraryStorageShowSummary]
    public var tracks: [LibraryStorageTrackEntry]

    public static let empty = LibraryStorageReport(
        scannedAt: Date(timeIntervalSince1970: 0),
        totalTracks: 0,
        availableFileCount: 0,
        missingFileCount: 0,
        totalBytes: 0,
        playedBytes: 0,
        inProgressBytes: 0,
        unplayedBytes: 0,
        reclaimableBytes: 0,
        reclaimableTrackIDs: [],
        largeEpisodeCount: 0,
        budgetBytes: nil,
        isOverBudget: false,
        overBudgetBytes: 0,
        shows: [],
        tracks: []
    )

    public init(
        scannedAt: Date,
        totalTracks: Int,
        availableFileCount: Int,
        missingFileCount: Int,
        totalBytes: Int64,
        playedBytes: Int64,
        inProgressBytes: Int64,
        unplayedBytes: Int64,
        reclaimableBytes: Int64,
        reclaimableTrackIDs: [UUID],
        largeEpisodeCount: Int,
        budgetBytes: Int64?,
        isOverBudget: Bool,
        overBudgetBytes: Int64,
        shows: [LibraryStorageShowSummary],
        tracks: [LibraryStorageTrackEntry]
    ) {
        self.scannedAt = scannedAt
        self.totalTracks = totalTracks
        self.availableFileCount = availableFileCount
        self.missingFileCount = missingFileCount
        self.totalBytes = totalBytes
        self.playedBytes = playedBytes
        self.inProgressBytes = inProgressBytes
        self.unplayedBytes = unplayedBytes
        self.reclaimableBytes = reclaimableBytes
        self.reclaimableTrackIDs = reclaimableTrackIDs
        self.largeEpisodeCount = largeEpisodeCount
        self.budgetBytes = budgetBytes
        self.isOverBudget = isOverBudget
        self.overBudgetBytes = overBudgetBytes
        self.shows = shows
        self.tracks = tracks
    }
}

public enum LibraryStorageAnalyzer {
    public static let minimumLargeEpisodeThresholdMB = 10
    public static let maximumLargeEpisodeThresholdMB = 2000

    public static func clampedThresholdMB(_ value: Int) -> Int {
        min(max(value, minimumLargeEpisodeThresholdMB), maximumLargeEpisodeThresholdMB)
    }

    public static func scan(
        inputs: [LibraryStorageTrackInput],
        preferences: LibraryStoragePreferences = .standard,
        fileManager: FileManager = .default,
        now: Date = Date()
    ) -> LibraryStorageReport {
        let thresholdBytes = Int64(clampedThresholdMB(preferences.largeEpisodeThresholdMB)) * 1_048_576
        var entries: [LibraryStorageTrackEntry] = []
        var availableFileCount = 0
        var missingFileCount = 0
        var totalBytes: Int64 = 0
        var playedBytes: Int64 = 0
        var inProgressBytes: Int64 = 0
        var unplayedBytes: Int64 = 0
        var reclaimableBytes: Int64 = 0
        var reclaimableTrackIDs: [UUID] = []
        var largeEpisodeCount = 0

        for input in inputs {
            let fileSize = measuredFileSize(at: input.url, fileManager: fileManager)
            let isAvailable = fileSize != nil
            let bytes = fileSize ?? 0

            if isAvailable {
                availableFileCount += 1
            } else {
                missingFileCount += 1
            }

            totalBytes += bytes
            switch input.status {
            case .played:
                playedBytes += bytes
            case .inProgress:
                inProgressBytes += bytes
            case .unplayed:
                unplayedBytes += bytes
            }

            let isLarge = isAvailable && bytes >= thresholdBytes
            if isLarge {
                largeEpisodeCount += 1
            }

            let protectionReason = protectionReasonFor(input: input, preferences: preferences)
            let isReclaimable = input.status == .played && protectionReason == nil
            if isReclaimable {
                reclaimableBytes += bytes
                reclaimableTrackIDs.append(input.trackID)
            }

            entries.append(LibraryStorageTrackEntry(
                trackID: input.trackID,
                title: input.title,
                showKey: input.showKey,
                showName: input.showName,
                url: input.url,
                duration: input.duration,
                fileSizeBytes: bytes,
                isFileAvailable: isAvailable,
                status: input.status,
                isPinned: input.isPinned,
                bookmarkCount: input.bookmarkCount,
                isCurrentlyPlaying: input.isCurrentlyPlaying,
                isLargeEpisode: isLarge,
                isReclaimable: isReclaimable,
                protectionReason: protectionReason
            ))
        }

        let sortedTracks = entries.sorted { lhs, rhs in
            if lhs.fileSizeBytes != rhs.fileSizeBytes {
                return lhs.fileSizeBytes > rhs.fileSizeBytes
            }
            let titleOrder = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            return lhs.trackID.uuidString < rhs.trackID.uuidString
        }

        var grouped: [String: (name: String, entries: [LibraryStorageTrackEntry])] = [:]
        for entry in sortedTracks {
            if var existing = grouped[entry.showKey] {
                existing.entries.append(entry)
                grouped[entry.showKey] = existing
            } else {
                grouped[entry.showKey] = (entry.showName, [entry])
            }
        }

        var shows: [LibraryStorageShowSummary] = []
        for (showKey, group) in grouped {
            var showBytes: Int64 = 0
            var showReclaimableBytes: Int64 = 0
            var showReclaimableIDs: [UUID] = []
            var playedCount = 0
            var inProgressCount = 0
            var unplayedCount = 0

            for entry in group.entries {
                showBytes += entry.fileSizeBytes
                switch entry.status {
                case .played: playedCount += 1
                case .inProgress: inProgressCount += 1
                case .unplayed: unplayedCount += 1
                }
                if entry.isReclaimable {
                    showReclaimableBytes += entry.fileSizeBytes
                    showReclaimableIDs.append(entry.trackID)
                }
            }

            let share = totalBytes > 0 ? Double(showBytes) / Double(totalBytes) : 0
            shows.append(LibraryStorageShowSummary(
                showKey: showKey,
                showName: group.name,
                episodeCount: group.entries.count,
                playedCount: playedCount,
                inProgressCount: inProgressCount,
                unplayedCount: unplayedCount,
                totalBytes: showBytes,
                reclaimableBytes: showReclaimableBytes,
                reclaimableTrackIDs: showReclaimableIDs,
                shareOfTotal: share
            ))
        }

        let sortedShows = sortShows(shows, by: preferences.sortOrder)
        let budgetBytes = preferences.budgetPreset.budgetBytes
        let isOverBudget: Bool
        let overBudgetBytes: Int64
        if let budgetBytes, totalBytes > budgetBytes {
            isOverBudget = true
            overBudgetBytes = totalBytes - budgetBytes
        } else {
            isOverBudget = false
            overBudgetBytes = 0
        }

        return LibraryStorageReport(
            scannedAt: now,
            totalTracks: inputs.count,
            availableFileCount: availableFileCount,
            missingFileCount: missingFileCount,
            totalBytes: totalBytes,
            playedBytes: playedBytes,
            inProgressBytes: inProgressBytes,
            unplayedBytes: unplayedBytes,
            reclaimableBytes: reclaimableBytes,
            reclaimableTrackIDs: reclaimableTrackIDs,
            largeEpisodeCount: largeEpisodeCount,
            budgetBytes: budgetBytes,
            isOverBudget: isOverBudget,
            overBudgetBytes: overBudgetBytes,
            shows: sortedShows,
            tracks: sortedTracks
        )
    }

    public static func filteredShows(
        in report: LibraryStorageReport,
        searchText: String,
        sortOrder: LibraryStorageSortOrder
    ) -> [LibraryStorageShowSummary] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [LibraryStorageShowSummary]
        if query.isEmpty {
            filtered = report.shows
        } else {
            filtered = report.shows.filter {
                $0.showName.localizedCaseInsensitiveContains(query)
            }
        }
        return sortShows(filtered, by: sortOrder)
    }

    public static func filteredReclaimableTracks(
        in report: LibraryStorageReport,
        searchText: String
    ) -> [LibraryStorageTrackEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return report.tracks.filter { entry in
            guard entry.isReclaimable else { return false }
            guard !query.isEmpty else { return true }
            return entry.title.localizedCaseInsensitiveContains(query)
                || entry.showName.localizedCaseInsensitiveContains(query)
        }
    }

    public static func filteredLargestTracks(
        in report: LibraryStorageReport,
        searchText: String,
        largeOnly: Bool
    ) -> [LibraryStorageTrackEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return report.tracks.filter { entry in
            if largeOnly && !entry.isLargeEpisode {
                return false
            }
            guard !query.isEmpty else { return true }
            return entry.title.localizedCaseInsensitiveContains(query)
                || entry.showName.localizedCaseInsensitiveContains(query)
        }
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let kb: Double = 1_024
        let mb: Double = 1_048_576
        let gb: Double = 1_073_741_824
        let value = Double(clamped)
        if clamped < 1_024 {
            return "\(clamped) B"
        } else if clamped < 1_048_576 {
            return String(format: "%.1f KB", value / kb)
        } else if clamped < 1_073_741_824 {
            return String(format: "%.1f MB", value / mb)
        } else {
            return String(format: "%.2f GB", value / gb)
        }
    }

    public static func summaryText(report: LibraryStorageReport) -> String {
        if report.totalTracks == 0 {
            return "Library is empty"
        }
        var parts = [
            "\(formatBytes(report.totalBytes)) across \(report.totalTracks) episode\(report.totalTracks == 1 ? "" : "s")"
        ]
        if report.reclaimableTrackIDs.count > 0 {
            parts.append("\(formatBytes(report.reclaimableBytes)) reclaimable")
        }
        if report.isOverBudget {
            parts.append("Over budget by \(formatBytes(report.overBudgetBytes))")
        }
        return parts.joined(separator: " • ")
    }

    public static func exportMarkdown(report: LibraryStorageReport) -> String {
        var lines: [String] = []
        lines.append("# Library Storage Report")
        lines.append("")
        lines.append("- Total Size: \(formatBytes(report.totalBytes))")
        lines.append("- Episodes: \(report.totalTracks) (\(report.availableFileCount) on disk, \(report.missingFileCount) missing)")
        lines.append("- Played: \(formatBytes(report.playedBytes))")
        lines.append("- In Progress: \(formatBytes(report.inProgressBytes))")
        lines.append("- Unplayed: \(formatBytes(report.unplayedBytes))")
        lines.append("- Reclaimable Played: \(formatBytes(report.reclaimableBytes)) (\(report.reclaimableTrackIDs.count) episode\(report.reclaimableTrackIDs.count == 1 ? "" : "s"))")
        if let budgetBytes = report.budgetBytes {
            let status = report.isOverBudget ? "Over by \(formatBytes(report.overBudgetBytes))" : "Within budget"
            lines.append("- Budget: \(formatBytes(budgetBytes)) (\(status))")
        }
        if !report.shows.isEmpty {
            lines.append("")
            lines.append("## Shows")
            for show in report.shows {
                let percent = Int((show.shareOfTotal * 100).rounded())
                lines.append("- \(show.showName): \(formatBytes(show.totalBytes)) (\(percent)%, \(show.episodeCount) ep, \(formatBytes(show.reclaimableBytes)) reclaimable)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func measuredFileSize(at url: URL, fileManager: FileManager) -> Int64? {
        guard url.isFileURL else { return nil }
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return nil
        }
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let number = attributes[.size] as? NSNumber else {
            return nil
        }
        return max(0, number.int64Value)
    }

    private static func protectionReasonFor(
        input: LibraryStorageTrackInput,
        preferences: LibraryStoragePreferences
    ) -> String? {
        if input.isCurrentlyPlaying {
            return "Currently playing"
        }
        if preferences.keepPinnedEpisodes && input.isPinned {
            return "Pinned"
        }
        if preferences.keepBookmarkedEpisodes && input.bookmarkCount > 0 {
            return "Has bookmarks"
        }
        return nil
    }

    private static func sortShows(
        _ shows: [LibraryStorageShowSummary],
        by sortOrder: LibraryStorageSortOrder
    ) -> [LibraryStorageShowSummary] {
        shows.sorted { lhs, rhs in
            switch sortOrder {
            case .sizeDescending:
                if lhs.totalBytes != rhs.totalBytes {
                    return lhs.totalBytes > rhs.totalBytes
                }
            case .episodeCountDescending:
                if lhs.episodeCount != rhs.episodeCount {
                    return lhs.episodeCount > rhs.episodeCount
                }
            case .nameAscending:
                break
            }
            let nameOrder = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.showKey < rhs.showKey
        }
    }
}
