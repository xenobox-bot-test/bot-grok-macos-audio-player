import CryptoKit
import Foundation

public enum LibraryBackupSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case playlists
    case notebook
    case insights
    case smartPlaylists
    case audioProfiles
    case loops
    case routines
    case archive
    case timelines
    case alerts
    case sharedChoices

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .playlists: return "Chapter Playlists"
        case .notebook: return "Chapter Notebook"
        case .insights: return "Listening Insights"
        case .smartPlaylists: return "Smart Chapter Playlists"
        case .audioProfiles: return "Audio Profiles"
        case .loops: return "Loop Practice"
        case .routines: return "Listening Routines"
        case .archive: return "Episode Archive"
        case .timelines: return "Chapter Timelines"
        case .alerts: return "Shared Chapter Notifications"
        case .sharedChoices: return "Shared Chapter Choices"
        }
    }

    public var suffix: String? {
        switch self {
        case .playlists: return nil
        case .notebook: return "notebook"
        case .insights: return "insights"
        case .smartPlaylists: return "smart-chapters"
        case .audioProfiles: return "audio-profiles"
        case .loops: return "loop-practice"
        case .routines: return "listening-routines"
        case .archive: return "archive"
        case .timelines: return "chapter-timelines"
        case .alerts: return "alerts"
        case .sharedChoices: return "banner-choices"
        }
    }

    public func url(playlistURL: URL) -> URL {
        guard let suffix else { return playlistURL }
        let name = playlistURL.deletingPathExtension().lastPathComponent + "-" + suffix + ".json"
        return playlistURL.deletingLastPathComponent().appendingPathComponent(name)
    }
}

public indirect enum LibraryBackupJSON: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([LibraryBackupJSON])
    case object([String: LibraryBackupJSON])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let value = try? c.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? c.decode(Double.self) {
            self = .number(value)
        } else if let value = try? c.decode(String.self) {
            self = .string(value)
        } else if let value = try? c.decode([LibraryBackupJSON].self) {
            self = .array(value)
        } else {
            self = .object(try c.decode([String: LibraryBackupJSON].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var objectValue: [String: LibraryBackupJSON]? {
        if case .object(let value) = self { return value }
        return nil
    }

    public var arrayValue: [LibraryBackupJSON]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var summary: String {
        switch self {
        case .null: return "None"
        case .bool(let value): return value ? "On" : "Off"
        case .number(let value):
            if value.rounded() == value, abs(value) < 1_000_000_000 { return String(Int(value)) }
            return String(format: "%.2f", value)
        case .string(let value): return String(value.prefix(160))
        case .array(let value): return "\(value.count) items"
        case .object(let value):
            for key in ["title", "name", "text", "episodeTitle", "chapterTitle"] {
                if let text = value[key]?.stringValue, !text.isEmpty { return String(text.prefix(160)) }
            }
            return "\(value.count) fields"
        }
    }
}

public enum LibraryBackupMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case replace
    case mergeKeepCurrent
    case mergeUseBackup

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .replace: return "Replace with Backup"
        case .mergeKeepCurrent: return "Merge, Keep Current Conflicts"
        case .mergeUseBackup: return "Merge, Use Backup Conflicts"
        }
    }
}

public struct LibraryBackupEntry: Codable, Equatable, Sendable, Identifiable {
    public var section: LibraryBackupSection
    public var payload: Data
    public var checksum: String
    public var id: LibraryBackupSection { section }

    public init(section: LibraryBackupSection, payload: Data) {
        self.section = section
        self.payload = payload
        self.checksum = LibraryBackup.checksum(payload)
    }
}

public struct LibraryBackupEpisode: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var artist: String?
    public var duration: TimeInterval

    public init(track: AudioTrack) {
        id = track.id
        title = track.title
        artist = track.artist
        duration = track.duration
    }
}

public struct LibraryBackupArchive: Codable, Equatable, Sendable, Identifiable {
    public var format: String
    public var version: Int
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var automatic: Bool
    public var entries: [LibraryBackupEntry]
    public var episodes: [LibraryBackupEpisode]
    public var checksum: String

    public var sections: [LibraryBackupSection] { entries.map { $0.section } }

    public func entry(_ section: LibraryBackupSection) -> LibraryBackupEntry? {
        entries.first { $0.section == section }
    }
}

public struct LibraryBackupDifference: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case added = "Added"
        case removed = "Removed"
        case changed = "Changed"
    }

    public var id: String
    public var kind: Kind
    public var label: String
    public var detail: String
}

public struct LibraryBackupSectionPlan: Identifiable, Equatable, Sendable {
    public var section: LibraryBackupSection
    public var original: Data?
    public var result: Data
    public var differences: [LibraryBackupDifference]
    public var repairsUnreadableData: Bool
    public var id: LibraryBackupSection { section }

    public var changesData: Bool {
        repairsUnreadableData || !differences.isEmpty
    }
}

public struct LibraryBackupPlan: Equatable, Sendable {
    public var archiveID: UUID
    public var mode: LibraryBackupMode
    public var sections: [LibraryBackupSectionPlan]
    public var warnings: [String]
}

private struct LibraryBackupLegacy: Codable {
    var format: String
    var version: Int
    var name: String
    var createdAt: Date
    var sections: [String: LibraryBackupJSON]
}

private struct LibraryBackupHeader: Decodable {
    var format: String
    var version: Int
}

public enum LibraryBackup {
    public static let format = "xenobox-podcast-library"
    public static let currentVersion = 2
    public static let maximumBytes = 100 * 1024 * 1024

    public static func checksum(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }

    public static func read(_ url: URL) throws -> Data {
        try read(url, limit: maximumBytes)
    }

    static func read(_ url: URL, limit: Int) throws -> Data {
        guard url.isFileURL else {
            throw ChapterPlaylistError.invalid("Choose a backup file on this Mac")
        }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else {
            throw ChapterPlaylistError.invalid("\(url.lastPathComponent) is not a regular file")
        }
        guard (values.fileSize ?? 0) <= limit else {
            throw ChapterPlaylistError.invalid(limit == maximumBytes ? "The backup is larger than 100 MB" : "The restore recovery record is too large")
        }
        let data = try Data(contentsOf: url)
        guard data.count <= limit else {
            throw ChapterPlaylistError.invalid(limit == maximumBytes ? "The backup is larger than 100 MB" : "The restore recovery record is too large")
        }
        return data
    }

    public static func existing(_ url: URL) throws -> Data? {
        if FileManager.default.fileExists(atPath: url.path) {
            return try read(url)
        }
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            throw ChapterPlaylistError.invalid("\(url.lastPathComponent) is a broken symbolic link")
        }
        return nil
    }

    public static func validatedName(_ name: String) throws -> String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 120 else {
            throw ChapterPlaylistError.invalid("Enter a backup name of 1 to 120 characters")
        }
        return value
    }

    private static func normalized<T: StudyPersistedState>(_ data: Data?, as type: T.Type) throws -> Data {
        let value: T
        if let data {
            value = try JSONDecoder().decode(T.self, from: data)
        } else {
            value = T()
        }
        try value.validate()
        return try encode(value)
    }

    public static func normalize(_ data: Data?, section: LibraryBackupSection) throws -> Data {
        switch section {
        case .playlists: return try normalized(data, as: ChapterPlaylistState.self)
        case .notebook: return try normalized(data, as: ChapterNotebookState.self)
        case .insights: return try normalized(data, as: ChapterInsightsState.self)
        case .smartPlaylists: return try normalized(data, as: SmartChapterPlaylistState.self)
        case .audioProfiles: return try normalized(data, as: ChapterAudioProfileState.self)
        case .loops: return try normalized(data, as: LoopPracticeState.self)
        case .routines: return try normalized(data, as: ListeningRoutineState.self)
        case .archive: return try normalized(data, as: ChapterArchiveState.self)
        case .timelines: return try normalized(data, as: ChapterTimelineEditorState.self)
        case .alerts: return try normalized(data, as: PendingChapterAlertPreferences.self)
        case .sharedChoices: return try normalized(data, as: SharedChapterBannerState.self)
        }
    }

    public static func seal(_ archive: LibraryBackupArchive) throws -> LibraryBackupArchive {
        var result = archive
        result.checksum = ""
        result.checksum = checksum(try encode(result))
        return result
    }

    public static func make(
        name: String,
        playlistURL: URL,
        sections: Set<LibraryBackupSection>,
        tracks: [AudioTrack] = [],
        automatic: Bool = false,
        date: Date = Date()
    ) throws -> LibraryBackupArchive {
        let name = try validatedName(name)
        guard !sections.isEmpty else {
            throw ChapterPlaylistError.invalid("Choose at least one section to back up")
        }
        var entries: [LibraryBackupEntry] = []
        for section in LibraryBackupSection.allCases where sections.contains(section) {
            do {
                let data = try existing(section.url(playlistURL: playlistURL))
                entries.append(LibraryBackupEntry(section: section, payload: try normalize(data, section: section)))
            } catch {
                throw ChapterPlaylistError.invalid("Could not back up \(section.title): \(error.localizedDescription)")
            }
        }
        var seen = Set<UUID>()
        let episodes = tracks.filter { seen.insert($0.id).inserted }.map { LibraryBackupEpisode(track: $0) }
        let archive = try seal(LibraryBackupArchive(
            format: format,
            version: currentVersion,
            id: UUID(),
            name: name,
            createdAt: date,
            automatic: automatic,
            entries: entries,
            episodes: episodes,
            checksum: ""
        ))
        try verify(archive)
        return archive
    }

    public static func verify(_ archive: LibraryBackupArchive) throws {
        guard archive.format == format else {
            throw ChapterPlaylistError.invalid("This file is not a podcast library backup")
        }
        guard archive.version == currentVersion else {
            throw ChapterPlaylistError.invalid("Backup version \(archive.version) is not supported")
        }
        _ = try validatedName(archive.name)
        guard !archive.entries.isEmpty,
              Set(archive.entries.map { $0.section }).count == archive.entries.count,
              Set(archive.episodes.map { $0.id }).count == archive.episodes.count else {
            throw ChapterPlaylistError.invalid("The backup is empty or contains duplicate sections or episodes")
        }
        for entry in archive.entries {
            guard checksum(entry.payload) == entry.checksum else {
                throw ChapterPlaylistError.invalid("The checksum for \(entry.section.title) does not match. The backup may be damaged")
            }
        }
        var unsigned = archive
        unsigned.checksum = ""
        guard checksum(try encode(unsigned)) == archive.checksum else {
            throw ChapterPlaylistError.invalid("The backup checksum does not match. The backup may be damaged")
        }
        for entry in archive.entries {
            do {
                _ = try normalize(entry.payload, section: entry.section)
            } catch {
                throw ChapterPlaylistError.invalid("\(entry.section.title) in the backup is invalid: \(error.localizedDescription)")
            }
        }
    }

    public static func decode(_ data: Data) throws -> (archive: LibraryBackupArchive, migrated: Bool) {
        guard data.count <= maximumBytes else {
            throw ChapterPlaylistError.invalid("The backup is larger than 100 MB")
        }
        let header: LibraryBackupHeader
        do {
            header = try JSONDecoder().decode(LibraryBackupHeader.self, from: data)
        } catch {
            throw ChapterPlaylistError.invalid("This file is not a readable podcast library backup")
        }
        guard header.format == format else {
            throw ChapterPlaylistError.invalid("This file is not a podcast library backup")
        }
        if header.version == 1 {
            let legacy = try JSONDecoder().decode(LibraryBackupLegacy.self, from: data)
            var entries: [LibraryBackupEntry] = []
            for key in legacy.sections.keys.sorted() {
                guard let section = LibraryBackupSection(rawValue: key), let value = legacy.sections[key] else {
                    throw ChapterPlaylistError.invalid("The older backup contains an unknown section: \(key)")
                }
                entries.append(LibraryBackupEntry(
                    section: section,
                    payload: try normalize(try encode(value), section: section)
                ))
            }
            entries.sort {
                (LibraryBackupSection.allCases.firstIndex(of: $0.section) ?? 0) <
                (LibraryBackupSection.allCases.firstIndex(of: $1.section) ?? 0)
            }
            let archive = try seal(LibraryBackupArchive(
                format: format,
                version: currentVersion,
                id: UUID(),
                name: try validatedName(legacy.name),
                createdAt: legacy.createdAt,
                automatic: false,
                entries: entries,
                episodes: [],
                checksum: ""
            ))
            try verify(archive)
            return (archive, true)
        }
        guard header.version == currentVersion else {
            throw ChapterPlaylistError.invalid("Backup version \(header.version) is not supported. Update the app to open newer backups")
        }
        let archive = try JSONDecoder().decode(LibraryBackupArchive.self, from: data)
        try verify(archive)
        return (archive, false)
    }

    public static func rename(_ archive: LibraryBackupArchive, to name: String) throws -> LibraryBackupArchive {
        try verify(archive)
        var result = archive
        result.name = try validatedName(name)
        return try seal(result)
    }

    private static func combine<T: Equatable, K: Hashable>(
        _ current: [T],
        _ incoming: [T],
        preferBackup: Bool,
        key: (T) -> K
    ) -> [T] {
        var result = current
        var indexes: [K: Int] = [:]
        for (index, item) in current.enumerated() {
            indexes[key(item)] = index
        }
        for item in incoming {
            let id = key(item)
            if let index = indexes[id] {
                if preferBackup { result[index] = item }
            } else {
                indexes[id] = result.count
                result.append(item)
            }
        }
        return result
    }

    private static func combineNamed<T: Equatable>(
        _ current: [T],
        _ incoming: [T],
        preferBackup: Bool,
        id: (T) -> UUID,
        name: (T) -> String,
        rename: (inout T, String) -> Void,
        fold: (String) -> String
    ) -> [T] {
        var result = combine(current, incoming, preferBackup: preferBackup, key: id)
        var used = Set<String>()
        for index in result.indices {
            let original = name(result[index])
            var candidate = original
            var number = 1
            while used.contains(fold(candidate)) {
                let suffix = number == 1 ? " (Restored)" : " (Restored \(number))"
                candidate = String(original.prefix(120 - suffix.count)) + suffix
                number += 1
            }
            used.insert(fold(candidate))
            if candidate != original {
                rename(&result[index], candidate)
            }
        }
        return result
    }

    private static func merged<T: StudyPersistedState>(
        _ current: Data,
        _ incoming: Data,
        as type: T.Type,
        _ change: (T, T) -> T
    ) throws -> Data {
        let a = try JSONDecoder().decode(T.self, from: current)
        let b = try JSONDecoder().decode(T.self, from: incoming)
        let result = change(a, b)
        try result.validate()
        return try encode(result)
    }

    public static func merge(
        current: Data,
        incoming: Data,
        section: LibraryBackupSection,
        mode: LibraryBackupMode
    ) throws -> Data {
        if mode == .replace { return try normalize(incoming, section: section) }
        let p = mode == .mergeUseBackup
        let fold: (String) -> String = { SmartChapterPlaylist.fold($0) }
        switch section {
        case .playlists:
            return try merged(current, incoming, as: ChapterPlaylistState.self) { a, b in
                var r = p ? b : a
                r.playlists = combineNamed(a.playlists, b.playlists, preferBackup: p,
                    id: { $0.id }, name: { $0.name }, rename: { $0.name = $1 },
                    fold: { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
                if a.pendingImports != nil || b.pendingImports != nil {
                    r.pendingImports = combine(a.pendingImports ?? [], b.pendingImports ?? [], preferBackup: p, key: { $0.id })
                }
                r.selectedID = r.selectedID ?? a.selectedID ?? b.selectedID
                return r
            }
        case .notebook:
            return try merged(current, incoming, as: ChapterNotebookState.self) { a, b in
                var r = p ? b : a
                r.notes = combine(a.notes, b.notes, preferBackup: p, key: { $0.id })
                r.draft = r.draft ?? a.draft ?? b.draft
                return r
            }
        case .insights:
            return try merged(current, incoming, as: ChapterInsightsState.self) { a, b in
                var r = p ? b : a
                r.records = combine(a.records, b.records, preferBackup: p, key: { $0.id })
                return r
            }
        case .smartPlaylists:
            return try merged(current, incoming, as: SmartChapterPlaylistState.self) { a, b in
                var r = p ? b : a
                r.playlists = combineNamed(a.playlists, b.playlists, preferBackup: p,
                    id: { $0.id }, name: { $0.name }, rename: { $0.name = $1 }, fold: fold)
                r.selectedID = r.selectedID ?? a.selectedID ?? b.selectedID
                return r
            }
        case .audioProfiles:
            return try merged(current, incoming, as: ChapterAudioProfileState.self) { a, b in
                var r = p ? b : a
                r.profiles = combineNamed(a.profiles, b.profiles, preferBackup: p,
                    id: { $0.id }, name: { $0.name }, rename: { $0.name = $1 }, fold: fold)
                r.assignments = combine(a.assignments, b.assignments, preferBackup: p, key: { $0.id })
                return r
            }
        case .loops:
            return try merged(current, incoming, as: LoopPracticeState.self) { a, b in
                var r = p ? b : a
                r.segments = combine(a.segments, b.segments, preferBackup: p, key: { $0.id })
                r.selectedID = r.selectedID ?? a.selectedID ?? b.selectedID
                return r
            }
        case .routines:
            return try merged(current, incoming, as: ListeningRoutineState.self) { a, b in
                var r = p ? b : a
                r.routines = combineNamed(a.routines, b.routines, preferBackup: p,
                    id: { $0.id }, name: { $0.name }, rename: { $0.name = $1 }, fold: fold)
                r.selectedID = r.selectedID ?? a.selectedID ?? b.selectedID
                return r
            }
        case .archive:
            return try merged(current, incoming, as: ChapterArchiveState.self) { a, b in
                var r = p ? b : a
                r.showRules = combine(a.showRules, b.showRules, preferBackup: p, key: { $0.id })
                r.history = combine(a.history, b.history, preferBackup: p, key: { $0.id })
                r.seen = combine(a.seen, b.seen, preferBackup: p, key: { $0.trackID })
                let preferred = p ? b : a
                let other = p ? a : b
                var archived = preferred.archived
                var kept = preferred.keptIDs
                let decided = Set(preferred.archived.map { $0.id }).union(preferred.keptIDs)
                for item in other.archived where !decided.contains(item.id) {
                    archived.append(item)
                }
                for id in other.keptIDs where !decided.contains(id) {
                    kept.append(id)
                }
                r.archived = archived
                r.keptIDs = kept
                return r
            }
        case .timelines:
            return try merged(current, incoming, as: ChapterTimelineEditorState.self) { a, b in
                var r = p ? b : a
                r.records = combine(a.records, b.records, preferBackup: p, key: { $0.trackID })
                r.selectedTrackID = r.selectedTrackID ?? a.selectedTrackID ?? b.selectedTrackID
                return r
            }
        case .alerts:
            return try merged(current, incoming, as: PendingChapterAlertPreferences.self) { a, b in
                var r = p ? b : a
                r.suppressions = combine(a.suppressions, b.suppressions, preferBackup: p, key: { $0.pendingID })
                return r
            }
        case .sharedChoices:
            return try merged(current, incoming, as: SharedChapterBannerState.self) { a, b in
                var r = p ? b : a
                r.groups = combine(a.groups, b.groups, preferBackup: p, key: { $0.pendingID })
                return r
            }
        }
    }

    private static func identity(_ value: LibraryBackupJSON) -> String? {
        if let text = value.stringValue { return "value:" + text }
        guard let object = value.objectValue else { return nil }
        for key in ["id", "trackID", "pendingID"] {
            if let text = object[key]?.stringValue { return key + ":" + text }
        }
        if let key = object["key"]?.objectValue,
           let track = key["trackID"]?.stringValue,
           let chapter = key["chapterID"]?.stringValue {
            return "key:" + track + ":" + chapter
        }
        return nil
    }

    public static func differences(before: Data?, after: Data) throws -> [LibraryBackupDifference] {
        let decoder = JSONDecoder()
        let next = try decoder.decode(LibraryBackupJSON.self, from: after).objectValue ?? [:]
        let previous = before.flatMap { try? decoder.decode(LibraryBackupJSON.self, from: $0) }?.objectValue ?? [:]
        var result: [LibraryBackupDifference] = []
        for field in Set(previous.keys).union(next.keys).sorted() {
            let old = previous[field]
            let new = next[field]
            if old == new { continue }
            let oldArray = old?.arrayValue ?? (old == nil ? [] : nil)
            let newArray = new?.arrayValue ?? (new == nil ? [] : nil)
            if let oldArray, let newArray, old?.arrayValue != nil || new?.arrayValue != nil {
                let oldIDs = oldArray.compactMap { identity($0) }
                let newIDs = newArray.compactMap { identity($0) }
                if oldIDs.count == oldArray.count, newIDs.count == newArray.count,
                   Set(oldIDs).count == oldIDs.count, Set(newIDs).count == newIDs.count {
                    var oldMap: [String: LibraryBackupJSON] = [:]
                    var newMap: [String: LibraryBackupJSON] = [:]
                    for (id, value) in zip(oldIDs, oldArray) { oldMap[id] = value }
                    for (id, value) in zip(newIDs, newArray) { newMap[id] = value }
                    for (id, value) in zip(oldIDs, oldArray) {
                        if let replacement = newMap[id] {
                            if replacement != value {
                                var changed: [String] = []
                                if let a = value.objectValue, let b = replacement.objectValue {
                                    changed = Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }.sorted()
                                }
                                result.append(LibraryBackupDifference(
                                    id: field + ":" + id,
                                    kind: .changed,
                                    label: replacement.summary,
                                    detail: field + (changed.isEmpty ? "" : ": " + changed.joined(separator: ", "))
                                ))
                            }
                        } else {
                            result.append(LibraryBackupDifference(id: field + ":" + id, kind: .removed, label: value.summary, detail: field))
                        }
                    }
                    for (id, value) in zip(newIDs, newArray) where oldMap[id] == nil {
                        result.append(LibraryBackupDifference(id: field + ":" + id, kind: .added, label: value.summary, detail: field))
                    }
                    let commonOld = oldIDs.filter { newMap[$0] != nil }
                    let commonNew = newIDs.filter { oldMap[$0] != nil }
                    if commonOld != commonNew {
                        result.append(LibraryBackupDifference(id: field + ":order", kind: .changed, label: field, detail: "The order of items changes"))
                    }
                    continue
                }
            }
            let kind: LibraryBackupDifference.Kind = old == nil ? .added : (new == nil ? .removed : .changed)
            result.append(LibraryBackupDifference(
                id: field,
                kind: kind,
                label: field,
                detail: (old?.summary ?? "None") + " → " + (new?.summary ?? "None")
            ))
        }
        return result
    }

    public static func suggestedMapping(archive: LibraryBackupArchive, tracks: [AudioTrack]) -> [UUID: UUID] {
        let present = Set(tracks.map { $0.id })
        var result: [UUID: UUID] = [:]
        var used = present.intersection(Set(archive.episodes.map { $0.id }))
        for episode in archive.episodes where !present.contains(episode.id) {
            let matches = tracks.filter {
                !used.contains($0.id) &&
                SmartChapterPlaylist.fold($0.title) == SmartChapterPlaylist.fold(episode.title) &&
                SmartChapterPlaylist.fold($0.artist ?? "") == SmartChapterPlaylist.fold(episode.artist ?? "") &&
                abs($0.duration - episode.duration) <= 2
            }
            if matches.count == 1, let match = matches.first {
                result[episode.id] = match.id
                used.insert(match.id)
            }
        }
        return result
    }

    public static func remap(
        _ archive: LibraryBackupArchive,
        mapping: [UUID: UUID],
        tracks: [AudioTrack]
    ) throws -> LibraryBackupArchive {
        try verify(archive)
        guard !mapping.isEmpty else { return archive }
        guard Set(mapping.values).count == mapping.count else {
            throw ChapterPlaylistError.invalid("Two episodes cannot be moved to the same episode")
        }
        let local = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (source, target) in mapping {
            guard source != target, local[target] != nil else {
                throw ChapterPlaylistError.invalid("Choose a different episode that exists in this library")
            }
            if mapping[target] != nil || archive.episodes.contains(where: { $0.id == target }) {
                throw ChapterPlaylistError.invalid("The destination episode is already included in this backup")
            }
        }
        var lookup: [UUID: UUID] = mapping
        func mapped(_ text: String) -> String? {
            guard let id = UUID(uuidString: text), let target = lookup[id] else { return nil }
            return target.uuidString
        }
        func transform(_ value: LibraryBackupJSON, key: String? = nil) -> LibraryBackupJSON {
            switch value {
            case .string(let text):
                if let key, ["trackID", "trackFilter", "selectedTrackID", "chapterID"].contains(key),
                   let replacement = mapped(text) {
                    return .string(replacement)
                }
                return value
            case .array(let values):
                if key == "trackIDs" || key == "keptIDs" || key == "restoredIDs" {
                    return .array(values.map { item in
                        if let text = item.stringValue, let replacement = mapped(text) { return .string(replacement) }
                        return transform(item)
                    })
                }
                return .array(values.map { transform($0) })
            case .object(let object):
                var result: [String: LibraryBackupJSON] = [:]
                for (childKey, child) in object {
                    result[childKey] = transform(child, key: childKey)
                }
                return .object(result)
            default:
                return value
            }
        }
        lookup = mapping
        var result = archive
        for index in result.entries.indices {
            let section = result.entries[index].section
            var json = transform(try JSONDecoder().decode(LibraryBackupJSON.self, from: result.entries[index].payload))
            if section == .archive, var object = json.objectValue, let archived = object["archived"]?.arrayValue {
                object["archived"] = .array(archived.map { item in
                    guard var episode = item.objectValue,
                          let text = episode["id"]?.stringValue,
                          let source = UUID(uuidString: text),
                          let target = mapping[source],
                          let track = local[target] else { return item }
                    episode["id"] = .string(target.uuidString)
                    episode["url"] = .string(track.url.absoluteString)
                    return .object(episode)
                })
                json = .object(object)
            }
            result.entries[index] = LibraryBackupEntry(
                section: section,
                payload: try normalize(try encode(json), section: section)
            )
        }
        result.episodes = archive.episodes.map { episode in
            if let target = mapping[episode.id], let track = local[target] {
                return LibraryBackupEpisode(track: track)
            }
            return episode
        }
        result = try seal(result)
        try verify(result)
        return result
    }

    public static func plan(
        archive: LibraryBackupArchive,
        playlistURL: URL,
        sections: Set<LibraryBackupSection>,
        mode: LibraryBackupMode,
        tracks: [AudioTrack] = []
    ) throws -> LibraryBackupPlan {
        try verify(archive)
        let selected = LibraryBackupSection.allCases.filter { sections.contains($0) }
        guard !selected.isEmpty else {
            throw ChapterPlaylistError.invalid("Choose at least one section to restore")
        }
        var plans: [LibraryBackupSectionPlan] = []
        var warnings: [String] = []
        var resulting: [LibraryBackupSection: Data] = [:]
        for section in selected {
            guard let entry = archive.entry(section) else {
                throw ChapterPlaylistError.invalid("This backup does not contain \(section.title)")
            }
            let original = try existing(section.url(playlistURL: playlistURL))
            var current: Data?
            do {
                current = try normalize(original, section: section)
            } catch {
                guard mode == .replace else {
                    throw ChapterPlaylistError.invalid("\(section.title) cannot be read. Choose Replace with Backup to repair it")
                }
            }
            let output: Data
            do {
                if let current {
                    output = try merge(current: current, incoming: entry.payload, section: section, mode: mode)
                } else {
                    output = try normalize(entry.payload, section: section)
                }
            } catch {
                throw ChapterPlaylistError.invalid("Could not restore \(section.title): \(error.localizedDescription)")
            }
            var diff = try differences(before: current, after: output)
            if current == nil {
                diff.insert(LibraryBackupDifference(
                    id: "unreadable",
                    kind: .changed,
                    label: section.title,
                    detail: "The unreadable current file will be replaced. A copy will be kept"
                ), at: 0)
            }
            plans.append(LibraryBackupSectionPlan(
                section: section,
                original: original,
                result: output,
                differences: diff,
                repairsUnreadableData: current == nil
            ))
            resulting[section] = output
        }
        for section in LibraryBackupSection.allCases where resulting[section] == nil {
            if let data = try? existing(section.url(playlistURL: playlistURL)) {
                resulting[section] = data
            }
        }
        if let data = resulting[.playlists],
           let playlists = try? JSONDecoder().decode(ChapterPlaylistState.self, from: data) {
            let ids = Set(playlists.playlists.map { $0.id })
            let missing = (playlists.pendingImports ?? []).filter { !ids.contains($0.playlistID) }.count
            if missing > 0 {
                warnings.append("\(missing) pending shared imports refer to playlists that will not exist")
            }
            let pending = Set((playlists.pendingImports ?? []).map { $0.id })
            if let choices = resulting[.sharedChoices],
               let state = try? JSONDecoder().decode(SharedChapterBannerState.self, from: choices) {
                let orphaned = state.groups.filter { !pending.contains($0.pendingID) }.count
                if orphaned > 0 {
                    warnings.append("\(orphaned) shared chapter choices refer to imports that will not exist. Restore chapter playlists together with shared choices")
                }
            }
        }
        let available = Set(tracks.map { $0.id })
        let missingEpisodes = archive.episodes.filter { !available.contains($0.id) }
        if !missingEpisodes.isEmpty {
            warnings.append("\(missingEpisodes.count) episodes in this backup are not in the current library. Their saved data will be restored, but audio files are not included in backups")
        }
        if sections.contains(.archive) != sections.contains(.playlists),
           archive.entry(.archive) != nil, archive.entry(.playlists) != nil {
            warnings.append("The episode archive and chapter playlists refer to each other. Restoring both keeps their entries consistent")
        }
        return LibraryBackupPlan(archiveID: archive.id, mode: mode, sections: plans, warnings: warnings)
    }
}

public struct LibraryBackupJournal: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var section: LibraryBackupSection
        public var original: Data?
    }
    public var items: [Item]
    public var hiddenTracks: [HiddenTrackRecord]?
}

public enum LibraryBackupTransaction {
    public static func directory(for playlistURL: URL) -> URL {
        playlistURL.deletingLastPathComponent().appendingPathComponent(
            playlistURL.deletingPathExtension().lastPathComponent + "-library-backups",
            isDirectory: true
        )
    }

    public static func journalURL(for playlistURL: URL) -> URL {
        directory(for: playlistURL).appendingPathComponent("restore-journal.data")
    }

    public static func checkCurrent(_ plan: LibraryBackupPlan, playlistURL: URL) throws {
        for section in plan.sections {
            let current = try LibraryBackup.existing(section.section.url(playlistURL: playlistURL))
            guard current == section.original else {
                throw ChapterPlaylistError.invalid("\(section.section.title) changed after the preview. Preview the restore again")
            }
            _ = try LibraryBackup.normalize(section.result, section: section.section)
        }
    }

    public static func rollback(_ journal: LibraryBackupJournal, playlistURL: URL) throws {
        var failures: [String] = []
        let manager = FileManager.default
        for item in journal.items.reversed() {
            let url = item.section.url(playlistURL: playlistURL)
            do {
                if let original = item.original {
                    try original.write(to: url, options: .atomic)
                } else if manager.fileExists(atPath: url.path) {
                    try manager.removeItem(at: url)
                }
            } catch {
                failures.append("\(item.section.title): \(error.localizedDescription)")
            }
        }
        guard failures.isEmpty else {
            throw ChapterPlaylistError.invalid("Some sections could not be rolled back. " + failures.joined(separator: "; "))
        }
        let journalFile = journalURL(for: playlistURL)
        if manager.fileExists(atPath: journalFile.path) {
            try manager.removeItem(at: journalFile)
        }
    }

    public static func apply(
        _ plan: LibraryBackupPlan,
        playlistURL: URL,
        hiddenTracks: [HiddenTrackRecord]? = nil,
        beforeWrite: ((LibraryBackupSection) throws -> Void)? = nil
    ) throws -> LibraryBackupJournal {
        let manager = FileManager.default
        let journalFile = journalURL(for: playlistURL)
        guard !manager.fileExists(atPath: journalFile.path) else {
            throw ChapterPlaylistError.invalid("Recover the interrupted restore before restoring another backup")
        }
        try checkCurrent(plan, playlistURL: playlistURL)
        try manager.createDirectory(at: directory(for: playlistURL), withIntermediateDirectories: true)
        let journal = LibraryBackupJournal(
            items: plan.sections.map { LibraryBackupJournal.Item(section: $0.section, original: $0.original) },
            hiddenTracks: hiddenTracks
        )
        try LibraryBackup.encode(journal).write(to: journalFile, options: .atomic)
        do {
            for section in plan.sections {
                try beforeWrite?(section.section)
                let url = section.section.url(playlistURL: playlistURL)
                if section.repairsUnreadableData, let original = section.original {
                    let copy = directory(for: playlistURL).appendingPathComponent(
                        "unreadable-\(section.section.rawValue)-\(UUID().uuidString).data"
                    )
                    try original.write(to: copy, options: .atomic)
                }
                try section.result.write(to: url, options: .atomic)
                let written = try Data(contentsOf: url)
                guard written == section.result else {
                    throw ChapterPlaylistError.invalid("The restored \(section.section.title) could not be verified")
                }
            }
        } catch {
            do {
                try rollback(journal, playlistURL: playlistURL)
            } catch let rollbackError {
                throw ChapterPlaylistError.invalid(
                    "Restore failed: \(error.localizedDescription). \(rollbackError.localizedDescription)"
                )
            }
            throw ChapterPlaylistError.invalid("Restore failed and the previous data was put back: \(error.localizedDescription)")
        }
        return journal
    }

    public static func finish(playlistURL: URL) throws {
        let url = journalURL(for: playlistURL)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    public static let maximumJournalBytes = LibraryBackup.maximumBytes * 2 * LibraryBackupSection.allCases.count

    public static func pendingJournal(playlistURL: URL) throws -> LibraryBackupJournal? {
        let url = journalURL(for: playlistURL)
        let data: Data?
        if FileManager.default.fileExists(atPath: url.path) {
            data = try LibraryBackup.read(url, limit: maximumJournalBytes)
        } else {
            data = try LibraryBackup.existing(url)
        }
        guard let data else { return nil }
        let journal = try JSONDecoder().decode(LibraryBackupJournal.self, from: data)
        guard Set(journal.items.map { $0.section }).count == journal.items.count else {
            throw ChapterPlaylistError.invalid("The restore recovery record contains duplicate sections")
        }
        return journal
    }
}

public struct LibraryBackupPreferences: StudyPersistedState {
    public var excludedSections: [LibraryBackupSection] = []
    public var keepAutomaticBackups = 10
    public var automaticBackupEnabled = false
    public var automaticIntervalDays = 7
    public var defaultMode: LibraryBackupMode = .mergeKeepCurrent

    public init() {}

    public func validate() throws {
        guard Set(excludedSections).count == excludedSections.count,
              (1...100).contains(keepAutomaticBackups),
              (1...90).contains(automaticIntervalDays) else {
            throw ChapterPlaylistError.invalid("The backup settings are invalid")
        }
    }
}
