import Foundation

public enum MediaCorruptionReason: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case missingFile
    case zeroByteFile
    case unsupportedFormat
    case corruptHeader
    case unreadableFile

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .missingFile: return "Missing File"
        case .zeroByteFile: return "Zero-Byte File"
        case .unsupportedFormat: return "Unsupported Format"
        case .corruptHeader: return "Corrupt Audio Header"
        case .unreadableFile: return "Unreadable File"
        }
    }

    public var recoveryHint: String {
        switch self {
        case .missingFile:
            return "Locate the moved audio file in a backup folder and relink it."
        case .zeroByteFile:
            return "Re-download the episode or relink to an intact copy."
        case .unsupportedFormat:
            return "Convert the audio to MP3, M4A, WAV or FLAC and relink."
        case .corruptHeader:
            return "File bytes do not match its audio format signature; replace with a clean copy."
        case .unreadableFile:
            return "Check file permissions or relink to a readable copy."
        }
    }
}

public enum MediaHeaderInspectionResult: Equatable, Sendable {
    case valid(formatName: String, fileSizeBytes: Int64)
    case invalid(MediaCorruptionReason, detail: String)

    public var isValid: Bool {
        if case .valid = self { return true }
        return false
    }
}

public struct MediaScanFinding: Identifiable, Equatable, Sendable {
    public let trackID: UUID
    public let trackTitle: String
    public let filePath: String
    public let reason: MediaCorruptionReason
    public let detail: String
    public let isQuarantined: Bool

    public var id: UUID { trackID }

    public init(
        trackID: UUID,
        trackTitle: String,
        filePath: String,
        reason: MediaCorruptionReason,
        detail: String,
        isQuarantined: Bool
    ) {
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.filePath = filePath
        self.reason = reason
        self.detail = detail
        self.isQuarantined = isQuarantined
    }
}

public struct QuarantinedMediaRecord: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let trackID: UUID
    public var trackTitle: String
    public var originalPath: String
    public var reason: MediaCorruptionReason
    public var detail: String
    public let quarantinedAt: Date
    public let wasHiddenBeforeQuarantine: Bool

    public var id: UUID { trackID }

    public init(
        trackID: UUID,
        trackTitle: String,
        originalPath: String,
        reason: MediaCorruptionReason,
        detail: String,
        quarantinedAt: Date = Date(),
        wasHiddenBeforeQuarantine: Bool = false
    ) {
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.originalPath = originalPath
        self.reason = reason
        self.detail = detail
        self.quarantinedAt = quarantinedAt
        self.wasHiddenBeforeQuarantine = wasHiddenBeforeQuarantine
    }
}

public struct RelinkCandidate: Identifiable, Equatable, Sendable {
    public let url: URL
    public let fileName: String
    public let formatName: String
    public let fileSizeBytes: Int64
    public let confidenceScore: Int
    public let matchReason: String

    public var id: String { url.path }

    public init(
        url: URL,
        fileName: String,
        formatName: String,
        fileSizeBytes: Int64,
        confidenceScore: Int,
        matchReason: String
    ) {
        self.url = url
        self.fileName = fileName
        self.formatName = formatName
        self.fileSizeBytes = fileSizeBytes
        self.confidenceScore = max(0, min(100, confidenceScore))
        self.matchReason = matchReason
    }
}

public enum RecoveryAuditAction: String, Codable, Equatable, Hashable, Sendable {
    case quarantined
    case restored
    case relinked
    case purged

    public var displayName: String {
        switch self {
        case .quarantined: return "Quarantined"
        case .restored: return "Restored"
        case .relinked: return "Relinked"
        case .purged: return "Purged"
        }
    }
}

public struct RecoveryAuditEntry: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let trackID: UUID
    public let trackTitle: String
    public let action: RecoveryAuditAction
    public let detail: String
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        trackTitle: String,
        action: RecoveryAuditAction,
        detail: String,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.action = action
        self.detail = detail
        self.timestamp = timestamp
    }
}

public struct MediaRecoveryPreferences: Codable, Equatable, Sendable {
    public var quarantinedRecords: [QuarantinedMediaRecord]
    public var auditLog: [RecoveryAuditEntry]
    public var lastSearchFolderPath: String?
    public var autoHideOnQuarantine: Bool

    public init(
        quarantinedRecords: [QuarantinedMediaRecord] = [],
        auditLog: [RecoveryAuditEntry] = [],
        lastSearchFolderPath: String? = nil,
        autoHideOnQuarantine: Bool = true
    ) {
        self.quarantinedRecords = quarantinedRecords
        self.auditLog = auditLog
        self.lastSearchFolderPath = lastSearchFolderPath
        self.autoHideOnQuarantine = autoHideOnQuarantine
    }

    public static let standard = MediaRecoveryPreferences()

    private enum CodingKeys: String, CodingKey {
        case quarantinedRecords
        case auditLog
        case lastSearchFolderPath
        case autoHideOnQuarantine
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        quarantinedRecords = try container.decodeIfPresent([QuarantinedMediaRecord].self, forKey: .quarantinedRecords) ?? []
        auditLog = try container.decodeIfPresent([RecoveryAuditEntry].self, forKey: .auditLog) ?? []
        lastSearchFolderPath = try container.decodeIfPresent(String.self, forKey: .lastSearchFolderPath)
        autoHideOnQuarantine = try container.decodeIfPresent(Bool.self, forKey: .autoHideOnQuarantine) ?? true
    }
}

public enum MediaRecoveryError: Error, LocalizedError, Equatable, Sendable {
    case trackNotFound
    case alreadyQuarantined
    case notQuarantined
    case replacementInvalid(String)
    case searchFolderUnavailable(String)
    case nothingToUndo
    case auditLogEmpty

    public var errorDescription: String? {
        switch self {
        case .trackNotFound:
            return "That track is no longer in the library."
        case .alreadyQuarantined:
            return "This track is already in the quarantine vault."
        case .notQuarantined:
            return "This track is not currently quarantined."
        case .replacementInvalid(let detail):
            return "Replacement file failed verification: \(detail)"
        case .searchFolderUnavailable(let path):
            return "Recovery folder is unavailable: \(path)"
        case .nothingToUndo:
            return "There is no quarantined track to undo."
        case .auditLogEmpty:
            return "No recovery audit entries to export yet."
        }
    }
}

public enum MediaRecoveryVaultEngine {
    public static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "aac", "wav", "flac", "ogg", "aiff", "aif", "caf", "mp4"
    ]

    public static let maxAuditEntries = 200

    public static func inspectAudioFile(
        at url: URL,
        fileManager: FileManager = .default
    ) -> MediaHeaderInspectionResult {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return .invalid(.missingFile, detail: "File does not exist at \(url.lastPathComponent).")
        }
        guard fileManager.isReadableFile(atPath: url.path) else {
            return .invalid(.unreadableFile, detail: "File is not readable due to permissions.")
        }
        let ext = url.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else {
            return .invalid(.unsupportedFormat, detail: "Extension .\(ext.isEmpty ? "none" : ext) is not a supported audio format.")
        }
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let fileSize = (attrs[.size] as? NSNumber)?.int64Value else {
            return .invalid(.unreadableFile, detail: "Could not read file attributes.")
        }
        guard fileSize > 0 else {
            return .invalid(.zeroByteFile, detail: "File size is 0 bytes.")
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return .invalid(.unreadableFile, detail: "Could not open file for header verification.")
        }
        defer { try? handle.close() }
        let headerData = (try? handle.read(upToCount: 16)) ?? Data()
        let bytes = [UInt8](headerData)
        guard let formatName = verifyMagicBytes(bytes, extension: ext) else {
            return .invalid(
                .corruptHeader,
                detail: "Header bytes do not match a valid \(ext.uppercased()) audio container."
            )
        }
        return .valid(formatName: formatName, fileSizeBytes: fileSize)
    }

    private static func verifyMagicBytes(_ bytes: [UInt8], extension ext: String) -> String? {
        switch ext {
        case "mp3":
            if bytes.count >= 3 && bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33 {
                return "MP3 (ID3)"
            }
            if bytes.count >= 2 && bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0 {
                return "MP3 (MPEG Frame)"
            }
            return nil
        case "m4a", "m4b", "mp4":
            if bytes.count >= 8 && bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70 {
                return ext.uppercased()
            }
            return nil
        case "aac":
            if bytes.count >= 2 && bytes[0] == 0xFF && (bytes[1] & 0xF0) == 0xF0 {
                return "AAC (ADTS)"
            }
            if bytes.count >= 4 && bytes[0] == 0x41 && bytes[1] == 0x44 && bytes[2] == 0x49 && bytes[3] == 0x46 {
                return "AAC (ADIF)"
            }
            return nil
        case "wav":
            if bytes.count >= 12 &&
                bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
                bytes[8] == 0x57 && bytes[9] == 0x41 && bytes[10] == 0x56 && bytes[11] == 0x45 {
                return "WAV"
            }
            return nil
        case "flac":
            if bytes.count >= 4 && bytes[0] == 0x66 && bytes[1] == 0x4C && bytes[2] == 0x61 && bytes[3] == 0x43 {
                return "FLAC"
            }
            return nil
        case "ogg":
            if bytes.count >= 4 && bytes[0] == 0x4F && bytes[1] == 0x67 && bytes[2] == 0x67 && bytes[3] == 0x53 {
                return "OGG"
            }
            return nil
        case "aiff", "aif":
            if bytes.count >= 12 &&
                bytes[0] == 0x46 && bytes[1] == 0x4F && bytes[2] == 0x52 && bytes[3] == 0x4D &&
                bytes[8] == 0x41 && bytes[9] == 0x49 && bytes[10] == 0x46 && (bytes[11] == 0x46 || bytes[11] == 0x43) {
                return "AIFF"
            }
            return nil
        case "caf":
            if bytes.count >= 4 && bytes[0] == 0x63 && bytes[1] == 0x61 && bytes[2] == 0x66 && bytes[3] == 0x66 {
                return "CAF"
            }
            return nil
        default:
            return nil
        }
    }

    public static func scanTracks(
        _ tracks: [AudioTrack],
        quarantinedIDs: Set<UUID>,
        titleProvider: (AudioTrack) -> String,
        fileManager: FileManager = .default
    ) -> [MediaScanFinding] {
        var findings: [MediaScanFinding] = []
        for track in tracks {
            let inspection = inspectAudioFile(at: track.url, fileManager: fileManager)
            if case .invalid(let reason, let detail) = inspection {
                findings.append(
                    MediaScanFinding(
                        trackID: track.id,
                        trackTitle: titleProvider(track),
                        filePath: track.url.path,
                        reason: reason,
                        detail: detail,
                        isQuarantined: quarantinedIDs.contains(track.id)
                    )
                )
            }
        }
        return findings
    }

    public static func quarantineTrack(
        _ track: AudioTrack,
        title: String,
        reason: MediaCorruptionReason,
        detail: String,
        wasHiddenBefore: Bool,
        in preferences: MediaRecoveryPreferences,
        now: Date = Date()
    ) -> Result<MediaRecoveryPreferences, MediaRecoveryError> {
        if preferences.quarantinedRecords.contains(where: { $0.trackID == track.id }) {
            return .failure(.alreadyQuarantined)
        }
        var updated = preferences
        let record = QuarantinedMediaRecord(
            trackID: track.id,
            trackTitle: title,
            originalPath: track.url.path,
            reason: reason,
            detail: detail,
            quarantinedAt: now,
            wasHiddenBeforeQuarantine: wasHiddenBefore
        )
        updated.quarantinedRecords.insert(record, at: 0)
        appendAudit(
            RecoveryAuditEntry(
                trackID: track.id,
                trackTitle: title,
                action: .quarantined,
                detail: "\(reason.displayName): \(detail)",
                timestamp: now
            ),
            to: &updated
        )
        return .success(updated)
    }

    public static func restoreQuarantinedTrack(
        trackID: UUID,
        in preferences: MediaRecoveryPreferences,
        now: Date = Date()
    ) -> Result<(preferences: MediaRecoveryPreferences, record: QuarantinedMediaRecord), MediaRecoveryError> {
        guard let index = preferences.quarantinedRecords.firstIndex(where: { $0.trackID == trackID }) else {
            return .failure(.notQuarantined)
        }
        var updated = preferences
        let record = updated.quarantinedRecords.remove(at: index)
        appendAudit(
            RecoveryAuditEntry(
                trackID: record.trackID,
                trackTitle: record.trackTitle,
                action: .restored,
                detail: "Restored from quarantine vault.",
                timestamp: now
            ),
            to: &updated
        )
        return .success((updated, record))
    }

    public static func purgeQuarantinedRecord(
        trackID: UUID,
        in preferences: MediaRecoveryPreferences,
        now: Date = Date()
    ) -> Result<MediaRecoveryPreferences, MediaRecoveryError> {
        guard let index = preferences.quarantinedRecords.firstIndex(where: { $0.trackID == trackID }) else {
            return .failure(.notQuarantined)
        }
        var updated = preferences
        let record = updated.quarantinedRecords.remove(at: index)
        appendAudit(
            RecoveryAuditEntry(
                trackID: record.trackID,
                trackTitle: record.trackTitle,
                action: .purged,
                detail: "Purged quarantine record for \(URL(fileURLWithPath: record.originalPath).lastPathComponent).",
                timestamp: now
            ),
            to: &updated
        )
        return .success(updated)
    }

    public static func findRelinkCandidates(
        for record: QuarantinedMediaRecord,
        in folderURL: URL,
        fileManager: FileManager = .default
    ) -> Result<[RelinkCandidate], MediaRecoveryError> {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: folderURL.path, isDirectory: &isDir), isDir.boolValue else {
            return .failure(.searchFolderUnavailable(folderURL.path))
        }
        guard let enumerator = fileManager.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return .failure(.searchFolderUnavailable(folderURL.path))
        }

        let originalURL = URL(fileURLWithPath: record.originalPath)
        let originalFileName = originalURL.lastPathComponent.lowercased()
        let originalStem = normalizedTokenString(originalURL.deletingPathExtension().lastPathComponent)
        let titleTokens = Set(normalizedTokenString(record.trackTitle).split(separator: " ").map(String.init))

        var candidates: [RelinkCandidate] = []
        for case let fileURL as URL in enumerator {
            guard fileURL.standardizedFileURL.path != originalURL.standardizedFileURL.path else { continue }
            guard case .valid(let formatName, let sizeBytes) = inspectAudioFile(at: fileURL, fileManager: fileManager) else {
                continue
            }
            let nameLower = fileURL.lastPathComponent.lowercased()
            let stemNorm = normalizedTokenString(fileURL.deletingPathExtension().lastPathComponent)
            let stemTokens = Set(stemNorm.split(separator: " ").map(String.init))

            let score: Int
            let reason: String
            if nameLower == originalFileName {
                score = 100
                reason = "Exact filename match"
            } else if !originalStem.isEmpty && stemNorm == originalStem {
                score = 85
                reason = "Matching file stem"
            } else if !titleTokens.isEmpty && !titleTokens.intersection(stemTokens).isEmpty {
                let overlap = titleTokens.intersection(stemTokens).count
                score = min(80, 50 + overlap * 10)
                reason = "Title keyword overlap (\(overlap))"
            } else {
                score = 35
                reason = "Valid \(formatName) audio file"
            }

            candidates.append(
                RelinkCandidate(
                    url: fileURL,
                    fileName: fileURL.lastPathComponent,
                    formatName: formatName,
                    fileSizeBytes: sizeBytes,
                    confidenceScore: score,
                    matchReason: reason
                )
            )
        }

        candidates.sort {
            if $0.confidenceScore != $1.confidenceScore {
                return $0.confidenceScore > $1.confidenceScore
            }
            return $0.fileName.localizedCaseInsensitiveCompare($1.fileName) == .orderedAscending
        }
        return .success(candidates)
    }

    public static func validateReplacement(
        track: AudioTrack,
        replacementURL: URL,
        fileManager: FileManager = .default
    ) -> Result<AudioTrack, MediaRecoveryError> {
        switch inspectAudioFile(at: replacementURL, fileManager: fileManager) {
        case .invalid(_, let detail):
            return .failure(.replacementInvalid(detail))
        case .valid:
            let updated = AudioTrack(
                id: track.id,
                url: replacementURL,
                title: track.title,
                artist: track.artist,
                album: track.album,
                duration: track.duration,
                kind: track.kind
            )
            return .success(updated)
        }
    }

    public static func recordRelinkSuccess(
        trackID: UUID,
        trackTitle: String,
        replacementURL: URL,
        in preferences: MediaRecoveryPreferences,
        now: Date = Date()
    ) -> MediaRecoveryPreferences {
        var updated = preferences
        updated.quarantinedRecords.removeAll { $0.trackID == trackID }
        appendAudit(
            RecoveryAuditEntry(
                trackID: trackID,
                trackTitle: trackTitle,
                action: .relinked,
                detail: "Verified header and relinked to \(replacementURL.lastPathComponent).",
                timestamp: now
            ),
            to: &updated
        )
        return updated
    }

    public static func exportAuditLogMarkdown(from preferences: MediaRecoveryPreferences) -> Result<String, MediaRecoveryError> {
        guard !preferences.auditLog.isEmpty else {
            return .failure(.auditLogEmpty)
        }
        let formatter = ISO8601DateFormatter()
        var lines = ["# Media Recovery Audit Log", ""]
        for entry in preferences.auditLog {
            lines.append("- [\(formatter.string(from: entry.timestamp))] **\(entry.action.displayName)** — \(entry.trackTitle): \(entry.detail)")
        }
        return .success(lines.joined(separator: "\n"))
    }

    private static func appendAudit(_ entry: RecoveryAuditEntry, to preferences: inout MediaRecoveryPreferences) {
        preferences.auditLog.insert(entry, at: 0)
        if preferences.auditLog.count > maxAuditEntries {
            preferences.auditLog = Array(preferences.auditLog.prefix(maxAuditEntries))
        }
    }

    private static func normalizedTokenString(_ raw: String) -> String {
        let scalars = raw.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(scalars)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
