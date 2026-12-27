import Foundation

public enum ClipStitchError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum StitchClipKind: String, Codable, Equatable, Sendable {
    case bookmark
    case transcript
    case manual

    public var title: String {
        switch self {
        case .bookmark: return "Bookmark"
        case .transcript: return "Transcript"
        case .manual: return "Custom"
        }
    }
}

public enum StitchTransition: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case crossfade
    case gap

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .crossfade: return "Crossfade"
        case .gap: return "Silence Gap"
        }
    }
}

public struct StitchClip: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var trackID: UUID
    public var trackTitle: String
    public var sourceKey: String
    public var kind: StitchClipKind
    public var title: String
    public var quote: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var gain: Double
    public var incomingTransition: TimeInterval?

    public init(id: UUID = UUID(), trackID: UUID, trackTitle: String, sourceKey: String, kind: StitchClipKind, title: String, quote: String = "", start: TimeInterval, end: TimeInterval, gain: Double = 1, incomingTransition: TimeInterval? = nil) {
        self.id = id
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.sourceKey = sourceKey
        self.kind = kind
        self.title = title
        self.quote = quote
        self.start = start
        self.end = end
        self.gain = gain
        self.incomingTransition = incomingTransition
    }

    public var duration: TimeInterval { end - start }

    public func validate() throws {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 300 else {
            throw ClipStitchError.invalid("Each clip needs a title of up to 300 characters")
        }
        guard start.isFinite, end.isFinite, start >= 0, end > start, end <= 604_800 else {
            throw ClipStitchError.invalid("Clip end must be after its start, and times must be within seven days")
        }
        guard gain.isFinite, (0...2).contains(gain) else {
            throw ClipStitchError.invalid("Clip volume must be between 0 and 200 percent")
        }
        if let incomingTransition {
            guard incomingTransition.isFinite, (0...10).contains(incomingTransition) else {
                throw ClipStitchError.invalid("Transitions must be between 0 and 10 seconds")
            }
        }
        guard quote.count <= 10_000 else {
            throw ClipStitchError.invalid("Clip quotes can have up to 10,000 characters")
        }
    }
}

public struct StitchProject: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var clips: [StitchClip]
    public var transition: StitchTransition
    public var transitionSeconds: TimeInterval
    public var maximumDuration: TimeInterval
    public let createdAt: Date
    public var updatedAt: Date
    public var lastExportPath: String?
    public var lastExportDate: Date?

    public init(id: UUID = UUID(), title: String, now: Date) {
        self.id = id
        self.title = title
        self.clips = []
        self.transition = .crossfade
        self.transitionSeconds = 0.5
        self.maximumDuration = 1_800
        self.createdAt = now
        self.updatedAt = now
        self.lastExportPath = nil
        self.lastExportDate = nil
    }

    public func validate() throws {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 200 else {
            throw ClipStitchError.invalid("Enter a reel title of up to 200 characters")
        }
        guard transitionSeconds.isFinite, (0...10).contains(transitionSeconds) else {
            throw ClipStitchError.invalid("Transitions must be between 0 and 10 seconds")
        }
        guard maximumDuration.isFinite, (10...7_200).contains(maximumDuration) else {
            throw ClipStitchError.invalid("The maximum reel length must be between 10 seconds and 2 hours")
        }
        guard clips.count <= 200, Set(clips.map(\.id)).count == clips.count else {
            throw ClipStitchError.invalid("A reel can contain up to 200 unique clips")
        }
        for clip in clips {
            try clip.validate()
        }
    }

    public mutating func add(_ clip: StitchClip) throws {
        try clip.validate()
        guard clips.count < 200 else {
            throw ClipStitchError.invalid("A reel can contain up to 200 clips")
        }
        guard !clips.contains(where: { $0.id == clip.id || $0.sourceKey == clip.sourceKey }) else {
            throw ClipStitchError.invalid("This clip is already in the reel")
        }
        clips.append(clip)
    }

    public mutating func update(_ clip: StitchClip) throws {
        try clip.validate()
        guard let index = clips.firstIndex(where: { $0.id == clip.id }) else {
            throw ClipStitchError.invalid("This clip no longer exists")
        }
        clips[index] = clip
    }

    public mutating func move(_ id: UUID, to destination: Int) throws {
        guard let index = clips.firstIndex(where: { $0.id == id }), clips.indices.contains(destination) else {
            throw ClipStitchError.invalid("Cannot move the clip to that position")
        }
        let clip = clips.remove(at: index)
        clips.insert(clip, at: destination)
    }

    public mutating func remove(_ id: UUID) throws {
        guard clips.contains(where: { $0.id == id }) else {
            throw ClipStitchError.invalid("This clip no longer exists")
        }
        clips.removeAll { $0.id == id }
    }

    public mutating func split(_ id: UUID, at time: TimeInterval) throws {
        guard let index = clips.firstIndex(where: { $0.id == id }) else {
            throw ClipStitchError.invalid("This clip no longer exists")
        }
        let original = clips[index]
        guard time.isFinite, time > original.start, time < original.end else {
            throw ClipStitchError.invalid("Split the clip at a time between its start and end")
        }
        guard clips.count < 200 else {
            throw ClipStitchError.invalid("A reel can contain up to 200 clips")
        }
        var first = original
        first.end = time
        let secondID = UUID()
        let second = StitchClip(
            id: secondID,
            trackID: original.trackID,
            trackTitle: original.trackTitle,
            sourceKey: "split:\(secondID.uuidString)",
            kind: original.kind,
            title: String(original.title.prefix(290)) + " (2)",
            quote: original.quote,
            start: time,
            end: original.end,
            gain: original.gain,
            incomingTransition: 0
        )
        clips[index] = first
        clips.insert(second, at: index + 1)
    }

    @discardableResult
    public mutating func mergeAdjacent() -> Int {
        guard clips.count > 1 else { return 0 }
        var result: [StitchClip] = []
        var merged = 0
        for clip in clips {
            if var previous = result.last,
               previous.trackID == clip.trackID,
               previous.gain == clip.gain,
               clip.start >= previous.start,
               clip.start <= previous.end {
                previous.end = max(previous.end, clip.end)
                if !clip.quote.isEmpty && clip.quote != previous.quote {
                    let combined = previous.quote.isEmpty ? clip.quote : previous.quote + "\n" + clip.quote
                    previous.quote = String(combined.prefix(10_000))
                }
                result[result.count - 1] = previous
                merged += 1
            } else {
                result.append(clip)
            }
        }
        clips = result
        return merged
    }
}

public struct ClipStitchState: StudyPersistedState {
    public var projects: [StitchProject]
    public var selectedProjectID: UUID?

    public init() {
        projects = []
        selectedProjectID = nil
    }

    public var selected: StitchProject? {
        guard let selectedProjectID else { return nil }
        return projects.first { $0.id == selectedProjectID }
    }

    public func validate() throws {
        guard projects.count <= 100, Set(projects.map(\.id)).count == projects.count else {
            throw ClipStitchError.invalid("You can save up to 100 unique reels")
        }
        for project in projects {
            try project.validate()
        }
        if selectedProjectID != nil && selected == nil {
            throw ClipStitchError.invalid("The selected reel no longer exists")
        }
    }

    @discardableResult
    public mutating func create(title: String, now: Date) throws -> UUID {
        let project = StitchProject(title: title.trimmingCharacters(in: .whitespacesAndNewlines), now: now)
        try project.validate()
        guard projects.count < 100 else {
            throw ClipStitchError.invalid("You can save up to 100 reels")
        }
        projects.append(project)
        selectedProjectID = project.id
        return project.id
    }

    public mutating func set(_ project: StitchProject) throws {
        try project.validate()
        guard let index = projects.firstIndex(where: { $0.id == project.id }) else {
            throw ClipStitchError.invalid("This reel no longer exists")
        }
        projects[index] = project
    }

    public mutating func delete(_ id: UUID) throws {
        guard projects.contains(where: { $0.id == id }) else {
            throw ClipStitchError.invalid("This reel no longer exists")
        }
        projects.removeAll { $0.id == id }
        if selectedProjectID == id {
            selectedProjectID = projects.first?.id
        }
    }
}

public struct StitchSource: Equatable, Sendable {
    public let trackID: UUID
    public let url: URL
    public let duration: TimeInterval

    public init(trackID: UUID, url: URL, duration: TimeInterval) {
        self.trackID = trackID
        self.url = url
        self.duration = duration
    }

    public init(track: AudioTrack) {
        self.init(trackID: track.id, url: track.url, duration: track.duration)
    }
}

public enum StitchIssueKind: String, Codable, Equatable, Sendable {
    case missingTrack
    case missingFile
    case outOfBounds
}

public struct StitchIssue: Equatable, Sendable, Identifiable {
    public var id: UUID { clipID }
    public let clipID: UUID
    public let kind: StitchIssueKind
    public let message: String

    public init(clipID: UUID, kind: StitchIssueKind, message: String) {
        self.clipID = clipID
        self.kind = kind
        self.message = message
    }
}

public struct StitchPlannedClip: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID { clip.id }
    public let clip: StitchClip
    public let sourcePath: String
    public let outputStart: TimeInterval
    public let outputEnd: TimeInterval
    public let crossfadeIn: TimeInterval
    public let crossfadeOut: TimeInterval

    public init(clip: StitchClip, sourcePath: String, outputStart: TimeInterval, outputEnd: TimeInterval, crossfadeIn: TimeInterval, crossfadeOut: TimeInterval) {
        self.clip = clip
        self.sourcePath = sourcePath
        self.outputStart = outputStart
        self.outputEnd = outputEnd
        self.crossfadeIn = crossfadeIn
        self.crossfadeOut = crossfadeOut
    }

    public func gain(atLocalTime time: TimeInterval) -> Double {
        var value = clip.gain
        if crossfadeIn > 0 && time < crossfadeIn {
            value *= max(0, time / crossfadeIn)
        }
        let remaining = clip.duration - time
        if crossfadeOut > 0 && remaining < crossfadeOut {
            value *= max(0, remaining / crossfadeOut)
        }
        return value
    }
}

public struct StitchChapter: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public let title: String
    public let start: TimeInterval
    public let end: TimeInterval

    public init(id: Int, title: String, start: TimeInterval, end: TimeInterval) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
    }
}

public struct StitchManifest: Codable, Equatable, Sendable {
    public let format: String
    public let version: Int
    public let project: StitchProject
    public let timeline: [StitchPlannedClip]
    public let chapters: [StitchChapter]
    public let totalDuration: TimeInterval

    public init(project: StitchProject, timeline: [StitchPlannedClip], chapters: [StitchChapter], totalDuration: TimeInterval) {
        self.format = "AudioPlayer.ClipStitch"
        self.version = 1
        self.project = project
        self.timeline = timeline
        self.chapters = chapters
        self.totalDuration = totalDuration
    }
}

public enum StitchExportFormat: String, CaseIterable, Identifiable, Sendable {
    case manifest
    case chapters
    case subtitles
    case audio

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .manifest: return "JSON Manifest"
        case .chapters: return "Chapter List"
        case .subtitles: return "WebVTT Subtitles"
        case .audio: return "WAV Audio"
        }
    }

    public var fileExtension: String {
        switch self {
        case .manifest: return "json"
        case .chapters: return "txt"
        case .subtitles: return "vtt"
        case .audio: return "wav"
        }
    }
}

public enum ClipStitchPlanner {
    public static func issues(for project: StitchProject, sources: [StitchSource], checkFiles: Bool = true) -> [StitchIssue] {
        var lookup: [UUID: StitchSource] = [:]
        for source in sources where lookup[source.trackID] == nil {
            lookup[source.trackID] = source
        }
        return project.clips.compactMap { clip in
            guard let source = lookup[clip.trackID] else {
                return StitchIssue(clipID: clip.id, kind: .missingTrack, message: "\(clip.trackTitle) is no longer in the library or queue")
            }
            if source.duration > 0 && clip.end > source.duration + 0.001 {
                return StitchIssue(clipID: clip.id, kind: .outOfBounds, message: "\(clip.title) extends beyond the end of \(clip.trackTitle)")
            }
            if checkFiles {
                var directory: ObjCBool = false
                if !source.url.isFileURL
                    || !FileManager.default.fileExists(atPath: source.url.path, isDirectory: &directory)
                    || directory.boolValue
                    || !FileManager.default.isReadableFile(atPath: source.url.path) {
                    return StitchIssue(clipID: clip.id, kind: .missingFile, message: "The audio file for \(clip.trackTitle) is missing or unreadable")
                }
            }
            return nil
        }
    }

    public static func plan(project: StitchProject, sources: [StitchSource], checkFiles: Bool = true) throws -> StitchManifest {
        try project.validate()
        guard !project.clips.isEmpty else {
            throw ClipStitchError.invalid("Add at least one clip to the reel")
        }
        let problems = issues(for: project, sources: sources, checkFiles: checkFiles)
        if let first = problems.first {
            throw ClipStitchError.invalid(first.message)
        }
        var lookup: [UUID: StitchSource] = [:]
        for source in sources where lookup[source.trackID] == nil {
            lookup[source.trackID] = source
        }

        let clips = project.clips
        var transitions = Array(repeating: 0.0, count: clips.count)
        for index in clips.indices where index > 0 {
            let requested = clips[index].incomingTransition ?? project.transitionSeconds
            if project.transition == .crossfade {
                transitions[index] = min(requested, min(clips[index - 1].duration, clips[index].duration) / 2)
            } else {
                transitions[index] = requested
            }
        }

        var timeline: [StitchPlannedClip] = []
        var cursor: TimeInterval = 0
        for index in clips.indices {
            let clip = clips[index]
            guard let source = lookup[clip.trackID] else {
                throw ClipStitchError.invalid("The source for \(clip.title) is unavailable")
            }
            let incoming = project.transition == .crossfade ? transitions[index] : 0
            let outgoing = index + 1 < clips.count && project.transition == .crossfade ? transitions[index + 1] : 0
            let start: TimeInterval
            if index == 0 {
                start = 0
            } else if project.transition == .crossfade {
                start = cursor - incoming
            } else {
                start = cursor + transitions[index]
            }
            let end = start + clip.duration
            timeline.append(StitchPlannedClip(
                clip: clip,
                sourcePath: source.url.path,
                outputStart: start,
                outputEnd: end,
                crossfadeIn: incoming,
                crossfadeOut: outgoing
            ))
            cursor = end
        }
        guard cursor <= project.maximumDuration + 0.001 else {
            throw ClipStitchError.invalid("The reel is \(timestamp(cursor)) long, which exceeds its limit of \(timestamp(project.maximumDuration))")
        }
        let chapters = timeline.enumerated().map { index, item in
            StitchChapter(
                id: index + 1,
                title: item.clip.title,
                start: item.outputStart,
                end: index + 1 < timeline.count ? timeline[index + 1].outputStart : cursor
            )
        }
        return StitchManifest(project: project, timeline: timeline, chapters: chapters, totalDuration: cursor)
    }

    @discardableResult
    public static func repair(_ project: inout StitchProject, sources: [StitchSource], removeUnavailable: Bool) -> Int {
        var lookup: [UUID: StitchSource] = [:]
        for source in sources where lookup[source.trackID] == nil {
            lookup[source.trackID] = source
        }
        let problems = issues(for: project, sources: sources)
        var changed = 0
        for problem in problems {
            guard let index = project.clips.firstIndex(where: { $0.id == problem.clipID }) else { continue }
            if problem.kind == .outOfBounds,
               let source = lookup[project.clips[index].trackID],
               project.clips[index].start < source.duration {
                project.clips[index].end = source.duration
                changed += 1
            } else if removeUnavailable {
                project.clips.remove(at: index)
                changed += 1
            }
        }
        return changed
    }

    public static func encoded(_ manifest: StitchManifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(manifest)
    }

    public static func importedProject(from data: Data, now: Date) throws -> StitchProject {
        guard data.count <= 10_000_000 else {
            throw ClipStitchError.invalid("The manifest is too large to import")
        }
        let manifest: StitchManifest
        do {
            manifest = try JSONDecoder().decode(StitchManifest.self, from: data)
        } catch {
            throw ClipStitchError.invalid("This file is not a readable clip stitch manifest")
        }
        guard manifest.format == "AudioPlayer.ClipStitch", manifest.version == 1 else {
            throw ClipStitchError.invalid("This manifest format or version is not supported")
        }
        try manifest.project.validate()
        var project = StitchProject(title: manifest.project.title, now: now)
        project.clips = manifest.project.clips
        project.transition = manifest.project.transition
        project.transitionSeconds = manifest.project.transitionSeconds
        project.maximumDuration = manifest.project.maximumDuration
        return project
    }

    public static func text(for manifest: StitchManifest, format: StitchExportFormat) throws -> Data {
        switch format {
        case .manifest:
            return try encoded(manifest)
        case .chapters:
            let lines = manifest.chapters.map {
                "\(timestamp($0.start)) \(singleLine($0.title))"
            }
            return Data((lines.joined(separator: "\n") + "\n").utf8)
        case .subtitles:
            var output = "WEBVTT\n\n"
            for item in manifest.timeline {
                let text = item.clip.quote.isEmpty ? item.clip.title : item.clip.quote
                let cleaned = text.components(separatedBy: .newlines)
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    .joined(separator: "\n")
                    .replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;")
                    .replacingOccurrences(of: ">", with: "&gt;")
                output += "\(timestamp(item.outputStart)) --> \(timestamp(item.outputEnd))\n\(cleaned)\n\n"
            }
            return Data(output.utf8)
        case .audio:
            throw ClipStitchError.invalid("Audio must be rendered before exporting")
        }
    }

    public static func validateDestination(_ url: URL, format: StitchExportFormat, sources: [StitchSource]) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == format.fileExtension else {
            throw ClipStitchError.invalid("Choose a .\(format.fileExtension) file for this export")
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        guard !sources.contains(where: { $0.url.standardizedFileURL.resolvingSymlinksInPath() == destination }) else {
            throw ClipStitchError.invalid("The export cannot overwrite a source audio file")
        }
        var directory: ObjCBool = false
        if FileManager.default.fileExists(atPath: destination.path, isDirectory: &directory), directory.boolValue {
            throw ClipStitchError.invalid("Choose a file, not a folder, for the export")
        }
    }

    public static func timestamp(_ time: TimeInterval) -> String {
        let safe = time.isFinite ? min(max(0, time), 604_800) : 0
        let milliseconds = Int((safe * 1_000).rounded())
        let hours = milliseconds / 3_600_000
        let minutes = (milliseconds / 60_000) % 60
        let seconds = (milliseconds / 1_000) % 60
        let fraction = milliseconds % 1_000
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, seconds, fraction)
    }

    public static func parseTime(_ text: String) throws -> TimeInterval {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = value.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard (1...3).contains(parts.count), !parts.contains(where: { $0.isEmpty }) else {
            throw ClipStitchError.invalid("Enter a time as seconds, minutes:seconds or hours:minutes:seconds")
        }
        var total = 0.0
        for (index, part) in parts.enumerated() {
            guard let number = Double(part), number.isFinite, number >= 0 else {
                throw ClipStitchError.invalid("Enter a valid non-negative time")
            }
            if index > 0 && number >= 60 {
                throw ClipStitchError.invalid("Minutes and seconds after a colon must be less than 60")
            }
            if index < parts.count - 1 && number.rounded() != number {
                throw ClipStitchError.invalid("Only the last time component can contain a fraction")
            }
            total = total * 60 + number
        }
        guard total <= 604_800 else {
            throw ClipStitchError.invalid("The time is too large")
        }
        return total
    }

    private static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
    }
}
