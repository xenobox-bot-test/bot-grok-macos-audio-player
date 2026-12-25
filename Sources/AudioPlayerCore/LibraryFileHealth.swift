import Foundation

public enum LibraryFileHealthIssueKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case missing
    case emptyFile
    case unsupportedFormat
    case unreadable

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .missing: return "Missing File"
        case .emptyFile: return "Empty File"
        case .unsupportedFormat: return "Unsupported Format"
        case .unreadable: return "Unreadable File"
        }
    }
}

public enum LibraryFileHealthStatus: Equatable, Sendable {
    case healthy(fileSizeBytes: Int64)
    case issue(LibraryFileHealthIssueKind)

    public var isHealthy: Bool {
        if case .healthy = self { return true }
        return false
    }

    public var issueKind: LibraryFileHealthIssueKind? {
        if case .issue(let kind) = self { return kind }
        return nil
    }

    public var fileSizeBytes: Int64 {
        if case .healthy(let bytes) = self { return bytes }
        return 0
    }
}

public enum LibraryFileHealthFilter: String, CaseIterable, Identifiable, Sendable {
    case allIssues
    case missing
    case emptyFile
    case unsupportedFormat
    case unreadable
    case healthy
    case ignored

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allIssues: return "All Issues"
        case .missing: return "Missing"
        case .emptyFile: return "Empty"
        case .unsupportedFormat: return "Unsupported"
        case .unreadable: return "Unreadable"
        case .healthy: return "Healthy"
        case .ignored: return "Ignored"
        }
    }
}

public struct LibraryFileHealthEntry: Equatable, Identifiable, Sendable {
    public var id: UUID { trackID }
    public let trackID: UUID
    public let title: String
    public let showName: String?
    public let url: URL
    public let status: LibraryFileHealthStatus
    public let isIgnored: Bool

    public init(
        trackID: UUID,
        title: String,
        showName: String?,
        url: URL,
        status: LibraryFileHealthStatus,
        isIgnored: Bool = false
    ) {
        self.trackID = trackID
        self.title = title
        self.showName = showName
        self.url = url
        self.status = status
        self.isIgnored = isIgnored
    }
}

public struct LibraryFileHealthReport: Equatable, Sendable {
    public let entries: [LibraryFileHealthEntry]
    public let scannedAt: Date
    public let totalBytes: Int64
    public let healthyCount: Int
    public let issueCount: Int
    public let ignoredIssueCount: Int
    public let countsByIssueKind: [LibraryFileHealthIssueKind: Int]

    public init(
        entries: [LibraryFileHealthEntry],
        scannedAt: Date,
        totalBytes: Int64,
        healthyCount: Int,
        issueCount: Int,
        ignoredIssueCount: Int,
        countsByIssueKind: [LibraryFileHealthIssueKind: Int]
    ) {
        self.entries = entries
        self.scannedAt = scannedAt
        self.totalBytes = totalBytes
        self.healthyCount = healthyCount
        self.issueCount = issueCount
        self.ignoredIssueCount = ignoredIssueCount
        self.countsByIssueKind = countsByIssueKind
    }

    public static let empty = LibraryFileHealthReport(
        entries: [],
        scannedAt: Date(timeIntervalSince1970: 0),
        totalBytes: 0,
        healthyCount: 0,
        issueCount: 0,
        ignoredIssueCount: 0,
        countsByIssueKind: [:]
    )
}

private struct SkippedFileHealthUUIDEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedFileHealthUUIDEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedFileHealthUUIDEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

public struct LibraryFileHealthSettings: Codable, Equatable, Sendable {
    public var ignoredTrackIDs: [UUID]

    public static let empty = LibraryFileHealthSettings()

    public init(ignoredTrackIDs: [UUID] = []) {
        self.ignoredTrackIDs = LibraryFileHealthInspector.normalizedIgnored(ignoredTrackIDs)
    }

    private enum CodingKeys: String, CodingKey {
        case ignoredTrackIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var decoded: [UUID] = []
        if var array = try? container.nestedUnkeyedContainer(forKey: .ignoredTrackIDs) {
            while !array.isAtEnd {
                if let id = try? array.decode(UUID.self) {
                    decoded.append(id)
                } else if (try? array.decode(SkippedFileHealthUUIDEntry.self)) == nil {
                    break
                }
            }
        }
        ignoredTrackIDs = LibraryFileHealthInspector.normalizedIgnored(decoded)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(LibraryFileHealthInspector.normalizedIgnored(ignoredTrackIDs), forKey: .ignoredTrackIDs)
    }
}

public enum LibraryFileHealthRelinkError: Equatable, Error, Sendable {
    case trackNotFound
    case replacementMissing
    case replacementIsDirectory
    case replacementEmpty
    case replacementUnsupportedFormat(String)
    case replacementUnreadable
    case replacementAlreadyInLibrary

    public var message: String {
        switch self {
        case .trackNotFound:
            return "That track is no longer in the library"
        case .replacementMissing:
            return "The selected replacement file does not exist"
        case .replacementIsDirectory:
            return "Choose an audio file instead of a folder"
        case .replacementEmpty:
            return "The selected replacement file is empty"
        case .replacementUnsupportedFormat(let ext):
            let suffix = ext.isEmpty ? "unknown" : ext
            return "Unsupported audio format (\(suffix))"
        case .replacementUnreadable:
            return "The selected replacement file cannot be read"
        case .replacementAlreadyInLibrary:
            return "That file is already linked to another track in the library"
        }
    }
}

public enum LibraryFileHealthInspector {
    public static func normalizedIgnored(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }

    public static func normalizedPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    public static func inspectFile(
        at url: URL,
        fileManager: FileManager = .default
    ) -> LibraryFileHealthStatus {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: resolved.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return .issue(.missing)
        }
        guard AudioLibraryImporter.isSupportedAudioFile(resolved) else {
            return .issue(.unsupportedFormat)
        }
        guard fileManager.isReadableFile(atPath: resolved.path) else {
            return .issue(.unreadable)
        }
        guard let attributes = try? fileManager.attributesOfItem(atPath: resolved.path),
              let number = attributes[.size] as? NSNumber else {
            return .issue(.unreadable)
        }
        let size = number.int64Value
        guard size > 0 else {
            return .issue(.emptyFile)
        }
        return .healthy(fileSizeBytes: size)
    }

    public static func scan(
        tracks: [AudioTrack],
        ignoredTrackIDs: Set<UUID> = [],
        titleProvider: (AudioTrack) -> String = { $0.title },
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> LibraryFileHealthReport {
        var entries: [LibraryFileHealthEntry] = []
        var totalBytes: Int64 = 0
        var healthyCount = 0
        var issueCount = 0
        var ignoredIssueCount = 0
        var countsByKind: [LibraryFileHealthIssueKind: Int] = [:]

        for track in tracks {
            let status = inspectFile(at: track.url, fileManager: fileManager)
            let isIgnored = ignoredTrackIDs.contains(track.id)
            switch status {
            case .healthy(let bytes):
                healthyCount += 1
                totalBytes += bytes
            case .issue(let kind):
                if isIgnored {
                    ignoredIssueCount += 1
                } else {
                    issueCount += 1
                    countsByKind[kind, default: 0] += 1
                }
            }
            entries.append(LibraryFileHealthEntry(
                trackID: track.id,
                title: titleProvider(track),
                showName: ShowIdentity.name(for: track),
                url: track.url,
                status: status,
                isIgnored: isIgnored
            ))
        }

        let sorted = entries.sorted { lhs, rhs in
            let lhsRank = sortRank(for: lhs)
            let rhsRank = sortRank(for: rhs)
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            let cmp = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return lhs.trackID.uuidString < rhs.trackID.uuidString
        }

        return LibraryFileHealthReport(
            entries: sorted,
            scannedAt: now,
            totalBytes: totalBytes,
            healthyCount: healthyCount,
            issueCount: issueCount,
            ignoredIssueCount: ignoredIssueCount,
            countsByIssueKind: countsByKind
        )
    }

    private static func sortRank(for entry: LibraryFileHealthEntry) -> Int {
        switch entry.status {
        case .issue:
            return entry.isIgnored ? 1 : 0
        case .healthy:
            return 2
        }
    }

    public static func validateRelink(
        trackID: UUID,
        replacementURL: URL,
        in tracks: [AudioTrack],
        fileManager: FileManager = .default
    ) -> Result<AudioTrack, LibraryFileHealthRelinkError> {
        guard let existing = tracks.first(where: { $0.id == trackID }) else {
            return .failure(.trackNotFound)
        }
        let resolved = replacementURL.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: resolved.path, isDirectory: &isDirectory) else {
            return .failure(.replacementMissing)
        }
        if isDirectory.boolValue {
            return .failure(.replacementIsDirectory)
        }
        guard AudioLibraryImporter.isSupportedAudioFile(resolved) else {
            return .failure(.replacementUnsupportedFormat(resolved.pathExtension.lowercased()))
        }
        guard fileManager.isReadableFile(atPath: resolved.path) else {
            return .failure(.replacementUnreadable)
        }
        guard let attributes = try? fileManager.attributesOfItem(atPath: resolved.path),
              let number = attributes[.size] as? NSNumber else {
            return .failure(.replacementUnreadable)
        }
        guard number.int64Value > 0 else {
            return .failure(.replacementEmpty)
        }
        let targetPath = normalizedPath(resolved)
        if tracks.contains(where: { $0.id != trackID && normalizedPath($0.url) == targetPath }) {
            return .failure(.replacementAlreadyInLibrary)
        }
        let updated = AudioTrack(
            id: existing.id,
            url: resolved,
            title: existing.title,
            artist: existing.artist,
            album: existing.album,
            duration: existing.duration,
            kind: existing.kind
        )
        return .success(updated)
    }

    public static func matching(
        _ entries: [LibraryFileHealthEntry],
        filter: LibraryFileHealthFilter,
        search: String
    ) -> [LibraryFileHealthEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            switch filter {
            case .allIssues:
                guard !entry.status.isHealthy && !entry.isIgnored else { return false }
            case .missing:
                guard entry.status.issueKind == .missing && !entry.isIgnored else { return false }
            case .emptyFile:
                guard entry.status.issueKind == .emptyFile && !entry.isIgnored else { return false }
            case .unsupportedFormat:
                guard entry.status.issueKind == .unsupportedFormat && !entry.isIgnored else { return false }
            case .unreadable:
                guard entry.status.issueKind == .unreadable && !entry.isIgnored else { return false }
            case .healthy:
                guard entry.status.isHealthy else { return false }
            case .ignored:
                guard !entry.status.isHealthy && entry.isIgnored else { return false }
            }
            guard !query.isEmpty else { return true }
            if entry.title.localizedCaseInsensitiveContains(query) { return true }
            if let show = entry.showName, show.localizedCaseInsensitiveContains(query) { return true }
            return entry.url.path.localizedCaseInsensitiveContains(query)
        }
    }

    public static func formatByteCount(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let kb: Double = 1024
        let mb: Double = kb * 1024
        let gb: Double = mb * 1024
        let value = Double(clamped)
        if value >= gb {
            return String(format: "%.1f GB", value / gb)
        }
        if value >= mb {
            return String(format: "%.1f MB", value / mb)
        }
        if value >= kb {
            return String(format: "%.1f KB", value / kb)
        }
        return "\(clamped) B"
    }

    public static func statusLabel(for entry: LibraryFileHealthEntry) -> String {
        switch entry.status {
        case .healthy(let bytes):
            return "Healthy · \(formatByteCount(bytes))"
        case .issue(let kind):
            return entry.isIgnored ? "\(kind.title) (Ignored)" : kind.title
        }
    }

    public static func summaryText(report: LibraryFileHealthReport) -> String {
        let total = report.entries.count
        guard total > 0 else { return "Library is empty" }
        var parts: [String] = []
        if report.issueCount == 0 {
            parts.append("All \(report.healthyCount) healthy")
        } else {
            let word = report.issueCount == 1 ? "issue" : "issues"
            parts.append("\(report.issueCount) \(word)")
            parts.append("\(report.healthyCount) healthy")
        }
        if report.ignoredIssueCount > 0 {
            parts.append("\(report.ignoredIssueCount) ignored")
        }
        parts.append(formatByteCount(report.totalBytes))
        return parts.joined(separator: " · ")
    }
}
