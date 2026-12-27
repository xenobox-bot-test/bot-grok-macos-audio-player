import Foundation

public enum ContentIntegrityError: Error, Equatable, LocalizedError {
    case noTracks
    case noBaseline
    case noMatchingBackup
    case invalidBackupFolder
    case missingParentFolder
    case symbolicLink
    case fileChanged
    case notRestorable
    case currentTrackPlaying
    case trackRemoved
    case unsafeReportDestination

    public var errorDescription: String? {
        switch self {
        case .noTracks: return "There are no audio files to check"
        case .noBaseline: return "Save a baseline for this audio file first"
        case .noMatchingBackup: return "No file in the backup folder matches the saved original content"
        case .invalidBackupFolder: return "Choose an existing local backup folder"
        case .missingParentFolder: return "The original folder no longer exists. Reconnect its drive or recreate the folder before restoring"
        case .symbolicLink: return "This audio file is a symbolic link. Restore the file it points to directly"
        case .fileChanged: return "The audio file changed after the last scan. Scan again before continuing"
        case .notRestorable: return "Only changed or missing files can be restored"
        case .currentTrackPlaying: return "Pause playback before restoring the current audio file"
        case .trackRemoved: return "This audio file is no longer in the library or queue"
        case .unsafeReportDestination: return "Save the report as a CSV file without replacing an audio file"
        }
    }
}

public enum ContentIntegrityStatus: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case unchanged
    case unrecorded
    case changed
    case missing
    case unreadable
    case relocated

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unchanged: return "Unchanged"
        case .unrecorded: return "No Baseline"
        case .changed: return "Content Changed"
        case .missing: return "Missing"
        case .unreadable: return "Unreadable"
        case .relocated: return "Different Location"
        }
    }

    public var needsAttention: Bool {
        switch self {
        case .changed, .missing, .unreadable, .relocated: return true
        case .unchanged, .unrecorded: return false
        }
    }
}

public enum ContentIntegrityFilter: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case all
    case attention
    case unrecorded

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All"
        case .attention: return "Needs Attention"
        case .unrecorded: return "No Baseline"
        }
    }
}

public struct ContentIntegrityBaseline: Codable, Equatable, Sendable {
    public let trackID: UUID
    public let path: String
    public let fingerprint: AudioContentFingerprint
    public let recordedAt: Date

    public init(trackID: UUID, path: String, fingerprint: AudioContentFingerprint, recordedAt: Date) {
        self.trackID = trackID
        self.path = path
        self.fingerprint = fingerprint
        self.recordedAt = recordedAt
    }
}

public struct ContentIntegrityEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID { trackID }
    public let trackID: UUID
    public let title: String
    public let path: String
    public let status: ContentIntegrityStatus
    public let current: AudioContentFingerprint?
    public let detail: String?

    public init(trackID: UUID, title: String, path: String, status: ContentIntegrityStatus, current: AudioContentFingerprint?, detail: String? = nil) {
        self.trackID = trackID
        self.title = title
        self.path = path
        self.status = status
        self.current = current
        self.detail = detail
    }
}

public struct ContentIntegritySavedState: Codable, Equatable, Sendable {
    public var baselines: [ContentIntegrityBaseline]
    public var entries: [ContentIntegrityEntry]
    public var lastScan: Date?
    public var filter: ContentIntegrityFilter

    public init(
        baselines: [ContentIntegrityBaseline] = [],
        entries: [ContentIntegrityEntry] = [],
        lastScan: Date? = nil,
        filter: ContentIntegrityFilter = .all
    ) {
        self.baselines = baselines
        self.entries = entries
        self.lastScan = lastScan
        self.filter = filter
    }

    public func baseline(for id: UUID) -> ContentIntegrityBaseline? {
        baselines.first { $0.trackID == id }
    }

    public mutating func setBaseline(_ baseline: ContentIntegrityBaseline) {
        if let index = baselines.firstIndex(where: { $0.trackID == baseline.trackID }) {
            baselines[index] = baseline
        } else {
            baselines.append(baseline)
        }
    }

    public mutating func replaceEntry(_ entry: ContentIntegrityEntry) {
        if let index = entries.firstIndex(where: { $0.trackID == entry.trackID }) {
            entries[index] = entry
        }
    }
}

public struct ContentIntegrityRestoration: Equatable, Sendable {
    public let source: URL
    public let preservedFile: URL?
    public let entry: ContentIntegrityEntry
}

public enum ContentIntegrity {
    public static func path(of url: URL) -> String {
        url.standardizedFileURL.path
    }

    public static func inspect(
        track: AudioTrack,
        title: String? = nil,
        baseline: ContentIntegrityBaseline?,
        isCancelled: () -> Bool = { false }
    ) throws -> ContentIntegrityEntry {
        if isCancelled() { throw CancellationError() }
        let filePath = path(of: track.url)
        let name = title ?? track.title
        do {
            let current = try AudioContentHasher.fingerprint(of: track.url, isCancelled: isCancelled)
            let status: ContentIntegrityStatus
            if let baseline {
                if baseline.path != filePath {
                    status = .relocated
                } else if baseline.fingerprint == current {
                    status = .unchanged
                } else {
                    status = .changed
                }
            } else {
                status = .unrecorded
            }
            return ContentIntegrityEntry(trackID: track.id, title: name, path: filePath, status: status, current: current)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AudioContentError {
            let status: ContentIntegrityStatus
            if case .missing = error {
                status = .missing
            } else {
                status = .unreadable
            }
            return ContentIntegrityEntry(trackID: track.id, title: name, path: filePath, status: status, current: nil, detail: error.localizedDescription)
        } catch {
            return ContentIntegrityEntry(trackID: track.id, title: name, path: filePath, status: .unreadable, current: nil, detail: error.localizedDescription)
        }
    }

    public static func scan(
        tracks: [AudioTrack],
        titles: [UUID: String] = [:],
        baselines: [ContentIntegrityBaseline],
        isCancelled: () -> Bool = { false }
    ) throws -> [ContentIntegrityEntry] {
        guard !tracks.isEmpty else { throw ContentIntegrityError.noTracks }
        var lookup: [UUID: ContentIntegrityBaseline] = [:]
        for baseline in baselines {
            lookup[baseline.trackID] = baseline
        }
        var seen: Set<UUID> = []
        var entries: [ContentIntegrityEntry] = []
        for track in tracks where seen.insert(track.id).inserted {
            entries.append(try inspect(track: track, title: titles[track.id], baseline: lookup[track.id], isCancelled: isCancelled))
        }
        return entries
    }

    public static func visibleEntries(
        _ entries: [ContentIntegrityEntry],
        filter: ContentIntegrityFilter,
        search: String
    ) -> [ContentIntegrityEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            switch filter {
            case .all: break
            case .attention:
                if !entry.status.needsAttention { return false }
            case .unrecorded:
                if entry.status != .unrecorded { return false }
            }
            return query.isEmpty
                || entry.title.localizedCaseInsensitiveContains(query)
                || entry.path.localizedCaseInsensitiveContains(query)
                || (entry.detail ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    private static func attributes(_ url: URL) -> [FileAttributeKey: Any]? {
        try? FileManager.default.attributesOfItem(atPath: url.path)
    }

    public static func findBackup(
        for baseline: ContentIntegrityBaseline,
        in folder: URL,
        isCancelled: () -> Bool = { false }
    ) throws -> URL {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard folder.isFileURL,
              manager.fileExists(atPath: folder.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw ContentIntegrityError.invalidBackupFolder
        }
        guard let enumerator = manager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            throw ContentIntegrityError.invalidBackupFolder
        }
        var candidates: [URL] = []
        for case let url as URL in enumerator {
            if isCancelled() { throw CancellationError() }
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  let size = values.fileSize,
                  Int64(size) == baseline.fingerprint.byteCount else { continue }
            candidates.append(url)
        }
        let originalName = URL(fileURLWithPath: baseline.path).lastPathComponent.lowercased()
        candidates.sort { lhs, rhs in
            let left = lhs.lastPathComponent.lowercased() == originalName
            let right = rhs.lastPathComponent.lowercased() == originalName
            if left != right { return left }
            return lhs.path < rhs.path
        }
        for candidate in candidates {
            if isCancelled() { throw CancellationError() }
            do {
                let fingerprint = try AudioContentHasher.fingerprint(of: candidate, isCancelled: isCancelled)
                if fingerprint == baseline.fingerprint {
                    return candidate
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue
            }
        }
        throw ContentIntegrityError.noMatchingBackup
    }

    public static func restore(
        track: AudioTrack,
        entry: ContentIntegrityEntry,
        baseline: ContentIntegrityBaseline,
        from folder: URL,
        isCancelled: () -> Bool = { false }
    ) throws -> ContentIntegrityRestoration {
        guard baseline.trackID == track.id, entry.trackID == track.id,
              baseline.path == path(of: track.url), entry.path == path(of: track.url) else {
            throw ContentIntegrityError.fileChanged
        }
        guard entry.status == .changed || entry.status == .missing else {
            throw ContentIntegrityError.notRestorable
        }
        let manager = FileManager.default
        let target = track.url
        if (attributes(target)?[.type] as? FileAttributeType) == .typeSymbolicLink {
            throw ContentIntegrityError.symbolicLink
        }
        let parent = target.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: parent.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ContentIntegrityError.missingParentFolder
        }
        let backup = try findBackup(for: baseline, in: folder, isCancelled: isCancelled)
        let staging = parent.appendingPathComponent(".integrity-restore-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: staging) }
        try manager.copyItem(at: backup, to: staging)
        guard try AudioContentHasher.fingerprint(of: staging, isCancelled: isCancelled) == baseline.fingerprint else {
            throw ContentIntegrityError.fileChanged
        }
        if isCancelled() { throw CancellationError() }

        var preserved: URL?
        if entry.status == .missing {
            guard attributes(target) == nil else { throw ContentIntegrityError.fileChanged }
            try manager.moveItem(at: staging, to: target)
        } else {
            if (attributes(target)?[.type] as? FileAttributeType) == .typeSymbolicLink {
                throw ContentIntegrityError.symbolicLink
            }
            guard let expected = entry.current,
                  let actual = try? AudioContentHasher.fingerprint(of: target),
                  actual == expected else {
                throw ContentIntegrityError.fileChanged
            }
            let preservedURL = parent.appendingPathComponent(
                target.lastPathComponent + ".before-restore-" + UUID().uuidString
            )
            try manager.moveItem(at: target, to: preservedURL)
            do {
                try manager.moveItem(at: staging, to: target)
            } catch {
                try? manager.moveItem(at: preservedURL, to: target)
                throw error
            }
            preserved = preservedURL
        }
        let restored = ContentIntegrityEntry(
            trackID: track.id,
            title: entry.title,
            path: entry.path,
            status: .unchanged,
            current: baseline.fingerprint
        )
        return ContentIntegrityRestoration(source: backup, preservedFile: preserved, entry: restored)
    }

    private static func csvField(_ value: String) -> String {
        var text = value
        if let first = text.first, first == "=" || first == "+" || first == "-" || first == "@" || first == "\t" || first == "\r" {
            text = "'" + text
        }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static func csv(entries: [ContentIntegrityEntry], baselines: [ContentIntegrityBaseline]) -> String {
        var rows = [["Title", "Path", "Status", "Baseline SHA-256", "Current SHA-256", "Details"]]
        for entry in entries {
            let baseline = baselines.first { $0.trackID == entry.trackID }
            rows.append([
                entry.title,
                entry.path,
                entry.status.title,
                baseline?.fingerprint.sha256 ?? "",
                entry.current?.sha256 ?? "",
                entry.detail ?? ""
            ])
        }
        return rows.map { $0.map(csvField).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    public static func writeReport(_ content: String, to url: URL, tracks: [AudioTrack]) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "csv" else {
            throw ContentIntegrityError.unsafeReportDestination
        }
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath().path
        guard !tracks.contains(where: { $0.url.standardizedFileURL.resolvingSymlinksInPath().path == resolved }) else {
            throw ContentIntegrityError.unsafeReportDestination
        }
        try Data(content.utf8).write(to: url, options: .atomic)
    }
}
