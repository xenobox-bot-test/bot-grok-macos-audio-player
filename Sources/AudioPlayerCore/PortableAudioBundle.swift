import Foundation

public enum PortableBundleError: Error, Equatable, LocalizedError {
    case invalidFolderName
    case invalidSizeLimit
    case noSelection
    case unavailableFiles(Int)
    case noAvailableFiles
    case sizeLimitExceeded
    case invalidDestination
    case destinationExists(String)
    case copyMismatch(String)
    case invalidManifest
    case unsafePath(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFolderName: return "Enter a folder name of up to 80 characters without slashes, colons or a leading dot"
        case .invalidSizeLimit: return "The size limit must be between 0 and 1,000,000 MB"
        case .noSelection: return "Select at least one episode to copy"
        case .unavailableFiles(let count): return "\(count) selected audio files are unavailable. Remove them or allow skipping unavailable files"
        case .noAvailableFiles: return "None of the selected audio files can be copied"
        case .sizeLimitExceeded: return "The selected files exceed the bundle size limit"
        case .invalidDestination: return "Choose an existing local destination folder"
        case .destinationExists(let name): return "A folder or file named \(name) already exists in the destination. Choose another bundle name"
        case .copyMismatch(let name): return "The copied file \(name) does not match its original. The bundle was not created"
        case .invalidManifest: return "This folder does not contain a valid portable audio bundle manifest"
        case .unsafePath(let path): return "The bundle contains an unsafe file path: \(path)"
        }
    }
}

public struct PortableBundleOptions: Codable, Equatable, Sendable {
    public var folderName: String
    public var groupByShow: Bool
    public var includeTranscripts: Bool
    public var skipUnavailable: Bool
    public var maximumMegabytes: Int

    public init(
        folderName: String = "Portable Audio",
        groupByShow: Bool = true,
        includeTranscripts: Bool = true,
        skipUnavailable: Bool = false,
        maximumMegabytes: Int = 0
    ) {
        self.folderName = folderName
        self.groupByShow = groupByShow
        self.includeTranscripts = includeTranscripts
        self.skipUnavailable = skipUnavailable
        self.maximumMegabytes = maximumMegabytes
    }
}

public struct PortableBundleSource: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let url: URL
    public let title: String
    public let artist: String?
    public let show: String?
    public let duration: TimeInterval

    public init(track: AudioTrack, title: String? = nil) {
        self.id = track.id
        self.url = track.url
        self.title = title ?? track.title
        self.artist = track.artist
        self.show = ShowIdentity.name(for: track)
        self.duration = track.duration
    }
}

public struct PortableBundleItem: Identifiable, Equatable, Sendable {
    public var id: UUID { source.id }
    public let source: PortableBundleSource
    public let audioPath: String
    public let transcriptSource: URL?
    public let transcriptPath: String?
    public let byteCount: Int64
}

public struct PortableBundleIssue: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let reason: String
}

public struct PortableBundlePlan: Equatable, Sendable {
    public let options: PortableBundleOptions
    public let folderName: String
    public let items: [PortableBundleItem]
    public let unavailable: [PortableBundleIssue]
    public let transcriptWarnings: [PortableBundleIssue]

    public var totalBytes: Int64 {
        items.reduce(Int64(0)) { $0 + $1.byteCount }
    }

    public var exceedsSizeLimit: Bool {
        options.maximumMegabytes > 0 && totalBytes > Int64(options.maximumMegabytes) * 1_048_576
    }

    public var blockingError: PortableBundleError? {
        if !unavailable.isEmpty && !options.skipUnavailable {
            return .unavailableFiles(unavailable.count)
        }
        if items.isEmpty { return .noAvailableFiles }
        if exceedsSizeLimit { return .sizeLimitExceeded }
        return nil
    }
}

public struct PortableBundleFile: Codable, Equatable, Sendable, Identifiable {
    public var id: String { path }
    public let path: String
    public let fingerprint: AudioContentFingerprint
}

public struct PortableBundleManifest: Codable, Equatable, Sendable {
    public let version: Int
    public let name: String
    public let createdAt: Date
    public let trackCount: Int
    public let files: [PortableBundleFile]
}

public struct PortableBundleRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let folder: URL
    public let createdAt: Date
    public let trackCount: Int
    public let skippedCount: Int
    public let byteCount: Int64
}

public struct PortableBundleSavedState: Codable, Equatable, Sendable {
    public var options: PortableBundleOptions
    public var history: [PortableBundleRecord]

    public init(options: PortableBundleOptions = PortableBundleOptions(), history: [PortableBundleRecord] = []) {
        self.options = options
        self.history = history
    }
}

public enum PortableBundleFileStatus: String, Equatable, Sendable {
    case intact
    case missing
    case changed
    case unreadable

    public var title: String {
        switch self {
        case .intact: return "Intact"
        case .missing: return "Missing"
        case .changed: return "Changed"
        case .unreadable: return "Unreadable"
        }
    }
}

public struct PortableBundleVerificationEntry: Identifiable, Equatable, Sendable {
    public var id: String { path }
    public let path: String
    public let status: PortableBundleFileStatus
    public let detail: String?
}

public struct PortableBundleVerification: Equatable, Sendable {
    public let folder: URL
    public let entries: [PortableBundleVerificationEntry]

    public var isIntact: Bool {
        !entries.isEmpty && entries.allSatisfy { $0.status == .intact }
    }

    public var problemCount: Int {
        entries.filter { $0.status != .intact }.count
    }
}

public enum PortableAudioBundle {
    public static let manifestName = "bundle-manifest.json"
    public static let playlistName = "Playlist.m3u8"

    public static func validatedFolderName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80, name.utf8.count <= 200,
              !name.hasPrefix("."), !name.contains("/"), !name.contains("\\"), !name.contains(":"),
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw PortableBundleError.invalidFolderName
        }
        return name
    }

    public static func safeComponent(_ raw: String, fallback: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        var result = ""
        for scalar in raw.precomposedStringWithCanonicalMapping.unicodeScalars {
            let piece = forbidden.contains(scalar) ? "-" : String(scalar)
            if result.utf8.count + piece.utf8.count > 120 { break }
            result += piece
        }
        result = result.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return result.isEmpty ? fallback : result
    }

    public static func plan(sources: [PortableBundleSource], options: PortableBundleOptions) throws -> PortableBundlePlan {
        let folderName = try validatedFolderName(options.folderName)
        guard (0...1_000_000).contains(options.maximumMegabytes) else {
            throw PortableBundleError.invalidSizeLimit
        }
        var seen: Set<UUID> = []
        let unique = sources.filter { seen.insert($0.id).inserted }
        guard !unique.isEmpty else { throw PortableBundleError.noSelection }

        let manager = FileManager.default
        var items: [PortableBundleItem] = []
        var unavailable: [PortableBundleIssue] = []
        var warnings: [PortableBundleIssue] = []
        var directoryListings: [String: [String]] = [:]
        var showFolders: [String: String] = [:]
        var usedShowFolders: Set<String> = []

        for source in unique {
            let audioSize: Int64
            do {
                audioSize = try AudioContentHasher.regularFileSize(source.url)
                guard audioSize > 0 else {
                    throw AudioContentError.unreadable(source.url.lastPathComponent)
                }
                guard AudioLibraryImporter.isSupportedAudioFile(source.url) else {
                    throw PortableBundleUnsupportedError.unsupported(source.url.pathExtension)
                }
            } catch {
                unavailable.append(PortableBundleIssue(id: source.id, title: source.title, reason: error.localizedDescription))
                continue
            }

            var folder = ""
            if options.groupByShow {
                let rawShow = source.show?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let show = rawShow.isEmpty ? "Other Audio" : rawShow
                let key = show.lowercased()
                if let existing = showFolders[key] {
                    folder = existing
                } else {
                    let base = safeComponent(show, fallback: "Other Audio")
                    var candidate = base
                    var suffix = 2
                    while usedShowFolders.contains(candidate.lowercased()) {
                        candidate = "\(base) \(suffix)"
                        suffix += 1
                    }
                    usedShowFolders.insert(candidate.lowercased())
                    showFolders[key] = candidate
                    folder = candidate
                }
            }

            let number = String(format: "%03d", items.count + 1)
            let stem = number + " " + safeComponent(source.title, fallback: "Untitled")
            let prefix = folder.isEmpty ? stem : folder + "/" + stem
            let audioPath = prefix + "." + source.url.pathExtension.lowercased()
            var transcriptSource: URL?
            var transcriptPath: String?
            var total = audioSize

            if options.includeTranscripts {
                let directory = source.url.deletingLastPathComponent()
                let names: [String]
                if let cached = directoryListings[directory.path] {
                    names = cached
                } else {
                    names = (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
                    directoryListings[directory.path] = names
                }
                if let chosen = TranscriptSidecarLoader.sidecarCandidates(for: source.url, fileNames: names).first {
                    let candidate = directory.appendingPathComponent(chosen)
                    do {
                        let size = try AudioContentHasher.regularFileSize(candidate)
                        transcriptSource = candidate
                        transcriptPath = prefix + "." + candidate.pathExtension.lowercased()
                        total += size
                    } catch {
                        warnings.append(PortableBundleIssue(
                            id: source.id,
                            title: source.title,
                            reason: "Transcript will not be copied: \(error.localizedDescription)"
                        ))
                    }
                }
            }

            items.append(PortableBundleItem(
                source: source,
                audioPath: audioPath,
                transcriptSource: transcriptSource,
                transcriptPath: transcriptPath,
                byteCount: total
            ))
        }
        return PortableBundlePlan(
            options: options,
            folderName: folderName,
            items: items,
            unavailable: unavailable,
            transcriptWarnings: warnings
        )
    }

    private static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
    }

    public static func playlist(for plan: PortableBundlePlan) -> String {
        var lines = [PlaylistM3U.header, "#PLAYLIST:" + singleLine(plan.folderName)]
        for item in plan.items {
            let duration = item.source.duration
            let seconds = duration.isFinite && duration >= 0 && duration < Double(Int32.max) ? Int(duration.rounded()) : -1
            var title = item.source.title
            if let artist = item.source.artist, !artist.isEmpty {
                title = artist + " - " + title
            }
            lines.append("#EXTINF:\(seconds)," + singleLine(title))
            lines.append(item.audioPath)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func existsIncludingLink(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    public static func export(
        plan: PortableBundlePlan,
        to parent: URL,
        now: Date = Date(),
        isCancelled: () -> Bool = { false }
    ) throws -> PortableBundleRecord {
        if let error = plan.blockingError { throw error }
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard parent.isFileURL,
              manager.fileExists(atPath: parent.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw PortableBundleError.invalidDestination
        }
        let folderName = try validatedFolderName(plan.folderName)
        let destination = parent.appendingPathComponent(folderName, isDirectory: true)
        guard !existsIncludingLink(destination) else {
            throw PortableBundleError.destinationExists(folderName)
        }
        let staging = parent.appendingPathComponent(".audio-bundle-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        var completed = false
        defer {
            if !completed {
                try? manager.removeItem(at: staging)
            }
        }

        var files: [PortableBundleFile] = []

        func copy(_ source: URL, to relativePath: String) throws {
            if isCancelled() { throw CancellationError() }
            let target = try containedURL(relativePath, in: staging)
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let before = try AudioContentHasher.fingerprint(of: source, isCancelled: isCancelled)
            try manager.copyItem(at: source.resolvingSymlinksInPath(), to: target)
            let copied = try AudioContentHasher.fingerprint(of: target, isCancelled: isCancelled)
            let after = try AudioContentHasher.fingerprint(of: source, isCancelled: isCancelled)
            guard before == copied, copied == after else {
                throw PortableBundleError.copyMismatch(source.lastPathComponent)
            }
            files.append(PortableBundleFile(path: relativePath, fingerprint: copied))
        }

        for item in plan.items {
            try copy(item.source.url, to: item.audioPath)
            if let transcriptSource = item.transcriptSource, let transcriptPath = item.transcriptPath {
                try copy(transcriptSource, to: transcriptPath)
            }
        }

        let copiedBytes = files.reduce(Int64(0)) { $0 + $1.fingerprint.byteCount }
        if plan.options.maximumMegabytes > 0,
           copiedBytes > Int64(plan.options.maximumMegabytes) * 1_048_576 {
            throw PortableBundleError.sizeLimitExceeded
        }

        if isCancelled() { throw CancellationError() }
        let playlistURL = staging.appendingPathComponent(playlistName)
        try Data(playlist(for: plan).utf8).write(to: playlistURL, options: .atomic)
        files.append(PortableBundleFile(
            path: playlistName,
            fingerprint: try AudioContentHasher.fingerprint(of: playlistURL, isCancelled: isCancelled)
        ))
        let manifest = PortableBundleManifest(
            version: 1,
            name: folderName,
            createdAt: now,
            trackCount: plan.items.count,
            files: files
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: staging.appendingPathComponent(manifestName), options: .atomic)

        if isCancelled() { throw CancellationError() }
        guard !existsIncludingLink(destination) else {
            throw PortableBundleError.destinationExists(folderName)
        }
        try manager.moveItem(at: staging, to: destination)
        completed = true
        return PortableBundleRecord(
            id: UUID(),
            name: folderName,
            folder: destination,
            createdAt: now,
            trackCount: plan.items.count,
            skippedCount: plan.unavailable.count,
            byteCount: copiedBytes
        )
    }

    public static func containedURL(_ path: String, in root: URL) throws -> URL {
        let components = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\u{0}") }) else {
            throw PortableBundleError.unsafePath(path)
        }
        let manager = FileManager.default
        var current = root
        for component in components {
            current = current.appendingPathComponent(component)
            if let attributes = try? manager.attributesOfItem(atPath: current.path),
               (attributes[.type] as? FileAttributeType) == .typeSymbolicLink {
                throw PortableBundleError.unsafePath(path)
            }
        }
        return current
    }

    public static func verify(folder: URL, isCancelled: () -> Bool = { false }) throws -> PortableBundleVerification {
        guard folder.isFileURL else { throw PortableBundleError.invalidDestination }
        let manifestURL = try containedURL(manifestName, in: folder)
        let manifest: PortableBundleManifest
        do {
            _ = try AudioContentHasher.regularFileSize(manifestURL)
            manifest = try JSONDecoder().decode(PortableBundleManifest.self, from: Data(contentsOf: manifestURL))
        } catch let error as PortableBundleError {
            throw error
        } catch {
            throw PortableBundleError.invalidManifest
        }
        guard manifest.version == 1, !manifest.files.isEmpty,
              Set(manifest.files.map(\.path)).count == manifest.files.count else {
            throw PortableBundleError.invalidManifest
        }
        var entries: [PortableBundleVerificationEntry] = []
        for file in manifest.files {
            if isCancelled() { throw CancellationError() }
            let url = try containedURL(file.path, in: folder)
            if !existsIncludingLink(url) {
                entries.append(PortableBundleVerificationEntry(path: file.path, status: .missing, detail: nil))
                continue
            }
            do {
                let actual = try AudioContentHasher.fingerprint(of: url, isCancelled: isCancelled)
                entries.append(PortableBundleVerificationEntry(
                    path: file.path,
                    status: actual == file.fingerprint ? .intact : .changed,
                    detail: nil
                ))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                entries.append(PortableBundleVerificationEntry(path: file.path, status: .unreadable, detail: error.localizedDescription))
            }
        }
        return PortableBundleVerification(folder: folder, entries: entries)
    }
}

enum PortableBundleUnsupportedError: Error, LocalizedError {
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let ext): return "Unsupported audio format: \(ext.isEmpty ? "no extension" : ext)"
        }
    }
}
