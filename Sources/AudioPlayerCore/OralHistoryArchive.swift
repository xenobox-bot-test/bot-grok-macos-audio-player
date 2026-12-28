import Foundation

public enum OralHistoryConsent: String, Codable, CaseIterable, Identifiable, Sendable {
    case pending
    case privateOnly
    case publicNamed
    case publicAnonymous
    case withdrawn

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pending: return "Awaiting Consent"
        case .privateOnly: return "Private Only"
        case .publicNamed: return "Share with Name"
        case .publicAnonymous: return "Share Anonymously"
        case .withdrawn: return "Consent Withdrawn"
        }
    }
}

public enum OralHistoryMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case privateReview
    case shared
    case entireEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .privateReview: return "Private Review"
        case .shared: return "Shareable Testimonies"
        case .entireEpisode: return "Entire Episode"
        }
    }
}

public struct OralHistoryTestimony: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var narrator: String
    public var year: Int
    public var location: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var summary: String
    public var privateNote: String
    public var consent: OralHistoryConsent
    public var embargoYear: Int?

    public init(id: UUID = UUID(), title: String = "", narrator: String = "", year: Int = 2000,
                location: String = "", start: TimeInterval = 0, end: TimeInterval = 5,
                summary: String = "", privateNote: String = "",
                consent: OralHistoryConsent = .pending, embargoYear: Int? = nil) {
        self.id = id
        self.title = title
        self.narrator = narrator
        self.year = year
        self.location = location
        self.start = start
        self.end = end
        self.summary = summary
        self.privateNote = privateNote
        self.consent = consent
        self.embargoYear = embargoYear
    }

    public func cleaned() -> OralHistoryTestimony {
        var value = self
        value.title = AudioToolText.clean(title)
        value.narrator = AudioToolText.clean(narrator)
        value.location = AudioToolText.clean(location)
        value.summary = AudioToolText.clean(summary)
        value.privateNote = AudioToolText.clean(privateNote)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "testimony title")
        try ListenerEntryValidation.text(narrator, label: "narrator")
        try ListenerEntryValidation.note(location, limit: 200)
        try ListenerEntryValidation.note(summary)
        try ListenerEntryValidation.note(privateNote)
        guard (1...9999).contains(year) else {
            throw AudioToolError.invalid("The historical year must be between 1 and 9999")
        }
        if let embargoYear {
            guard (1...9999).contains(embargoYear) else {
                throw AudioToolError.invalid("The embargo year must be between 1 and 9999")
            }
            guard consent == .publicNamed || consent == .publicAnonymous else {
                throw AudioToolError.invalid("An embargo can only be used with consent to share")
            }
        }
    }

    public func isShareable(in releaseYear: Int) -> Bool {
        guard consent == .publicNamed || consent == .publicAnonymous else { return false }
        if let embargoYear, releaseYear < embargoYear { return false }
        return true
    }

    public func sharedVersion() -> OralHistoryTestimony {
        var value = self
        value.privateNote = ""
        value.embargoYear = nil
        if consent == .publicAnonymous {
            func redact(_ text: String) -> String {
                guard !narrator.isEmpty else { return text }
                return text.replacingOccurrences(of: narrator, with: "Anonymous narrator",
                                                 options: [.caseInsensitive, .diacriticInsensitive])
            }
            value.title = redact(title)
            value.location = redact(location)
            value.summary = redact(summary)
            value.narrator = "Anonymous narrator"
            value.title = String(value.title.prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines)
            value.location = String(value.location.prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines)
            value.summary = String(value.summary.prefix(2000)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value
    }
}

public struct OralHistoryNarratorSummary: Equatable, Identifiable, Sendable {
    public var name: String
    public var count: Int
    public var shareable: Int
    public var duration: TimeInterval

    public var id: String { name.lowercased() }
}

public struct OralHistoryDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var testimonies: [OralHistoryTestimony]
}

public struct OralHistoryProject: AudioProject {
    public static let kindName = "oral history archive"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var testimonies: [OralHistoryTestimony] = []
    public var mode = OralHistoryMode.privateReview
    public var releaseYear: Int
    public var narratorFilter: String?
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        self.releaseYear = Calendar(identifier: .gregorian).component(.year, from: Date())
        try validate()
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard (1...9999).contains(releaseYear) else {
            throw AudioToolError.invalid("The release year must be between 1 and 9999")
        }
        guard testimonies.count <= 200, Set(testimonies.map { $0.id }).count == testimonies.count else {
            throw AudioToolError.invalid("Save up to 200 testimonies with unique identifiers")
        }
        for testimony in testimonies {
            try testimony.validate(audio: audio)
        }
        for index in testimonies.indices.dropFirst() where testimonies[index - 1].start > testimonies[index].start {
            throw AudioToolError.invalid("Testimonies must be saved in recording order")
        }
        if let narratorFilter {
            guard testimonies.contains(where: { Self.sameName($0.narrator, narratorFilter) }) else {
                throw AudioToolError.invalid("The selected narrator no longer has any testimonies")
            }
        }
    }

    private static func sameName(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    public var narrators: [OralHistoryNarratorSummary] {
        var result: [OralHistoryNarratorSummary] = []
        for testimony in testimonies {
            if let index = result.firstIndex(where: { Self.sameName($0.name, testimony.narrator) }) {
                result[index].count += 1
                result[index].duration += testimony.end - testimony.start
                if testimony.isShareable(in: releaseYear) { result[index].shareable += 1 }
            } else {
                result.append(OralHistoryNarratorSummary(
                    name: testimony.narrator, count: 1,
                    shareable: testimony.isShareable(in: releaseYear) ? 1 : 0,
                    duration: testimony.end - testimony.start
                ))
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var chronology: [OralHistoryTestimony] {
        testimonies.enumerated().filter { _, testimony in
            guard let narratorFilter else { return true }
            return Self.sameName(testimony.narrator, narratorFilter)
        }.sorted {
            if $0.element.year != $1.element.year { return $0.element.year < $1.element.year }
            if $0.element.start != $1.element.start { return $0.element.start < $1.element.start }
            return $0.offset < $1.offset
        }.map { $0.element }
    }

    public var shareableTestimonies: [OralHistoryTestimony] {
        testimonies.filter { $0.isShareable(in: releaseYear) }
    }

    private var restrictedRanges: [ListenerTimeRange] {
        testimonies.filter { !$0.isShareable(in: releaseYear) }.map {
            ListenerTimeRange($0.start, $0.end)
        }
    }

    public func sharedRanges(for testimony: OralHistoryTestimony) -> [ListenerTimeRange] {
        guard testimony.isShareable(in: releaseYear) else { return [] }
        var ranges = [ListenerTimeRange(testimony.start, testimony.end)]
        for restricted in restrictedRanges {
            var next: [ListenerTimeRange] = []
            for range in ranges {
                if restricted.end <= range.start || restricted.start >= range.end {
                    next.append(range)
                } else {
                    if restricted.start > range.start {
                        next.append(ListenerTimeRange(range.start, restricted.start))
                    }
                    if restricted.end < range.end {
                        next.append(ListenerTimeRange(restricted.end, range.end))
                    }
                }
            }
            ranges = next
        }
        return ranges.filter { $0.end - $0.start >= 0.1 - 0.000001 }
    }

    public var playbackSegments: [AudioToolSegment] {
        switch mode {
        case .entireEpisode:
            return [audio]
        case .privateReview:
            return ListenerTimelinePlayback.merged(
                audio: audio, ranges: chronology.map { ListenerTimeRange($0.start, $0.end) }
            )
        case .shared:
            return ListenerTimelinePlayback.merged(
                audio: audio, ranges: chronology.flatMap { sharedRanges(for: $0) }
            )
        }
    }

    public var sharedDuration: TimeInterval {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: testimonies.flatMap { sharedRanges(for: $0) }
        ).reduce(0) { $0 + $1.duration }
    }

    private mutating func change(_ body: (inout OralHistoryProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.testimonies = next.testimonies.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        if let filter = next.narratorFilter {
            next.narratorFilter = next.testimonies.first(where: { Self.sameName($0.narrator, filter) })?.narrator
        }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of testimonyID: UUID) throws -> Int {
        guard let index = testimonies.firstIndex(where: { $0.id == testimonyID }) else {
            throw AudioToolError.invalid("This testimony no longer exists")
        }
        return index
    }

    public mutating func save(_ testimony: OralHistoryTestimony) throws {
        let value = testimony.cleaned()
        try change { next in
            if let index = next.testimonies.firstIndex(where: { $0.id == value.id }) {
                next.testimonies[index] = value
            } else {
                next.testimonies.append(value)
            }
        }
    }

    public mutating func remove(_ testimonyID: UUID) throws {
        let index = try index(of: testimonyID)
        try change { $0.testimonies.remove(at: index) }
    }

    public mutating func split(_ testimonyID: UUID, at time: TimeInterval) throws {
        let index = try index(of: testimonyID)
        let original = testimonies[index]
        guard time.isFinite, time - original.start >= 0.1, original.end - time >= 0.1 else {
            throw AudioToolError.invalid("Split the testimony so that both parts last at least 0.1 seconds")
        }
        try change { next in
            var second = original
            second.id = UUID()
            second.start = time
            second.title = String(original.title.prefix(185)) + " (continued)"
            next.testimonies[index].end = time
            next.testimonies.insert(second, at: index + 1)
        }
    }

    public mutating func renameNarrator(_ oldName: String, to newName: String) throws {
        let name = try AudioToolText.name(newName, label: "narrator")
        guard testimonies.contains(where: { Self.sameName($0.narrator, oldName) }) else {
            throw AudioToolError.invalid("This narrator no longer exists")
        }
        try change { next in
            for index in next.testimonies.indices where Self.sameName(next.testimonies[index].narrator, oldName) {
                next.testimonies[index].narrator = name
                next.testimonies[index].consent = .pending
                next.testimonies[index].embargoYear = nil
            }
            if let filter = next.narratorFilter, Self.sameName(filter, oldName) {
                next.narratorFilter = name
            }
        }
    }

    public mutating func withdrawConsent(for narrator: String) throws {
        guard testimonies.contains(where: { Self.sameName($0.narrator, narrator) }) else {
            throw AudioToolError.invalid("This narrator no longer exists")
        }
        try change { next in
            for index in next.testimonies.indices where Self.sameName(next.testimonies[index].narrator, narrator) {
                next.testimonies[index].consent = .withdrawn
                next.testimonies[index].embargoYear = nil
            }
        }
    }

    public mutating func configure(mode: OralHistoryMode, releaseYear: Int, narrator: String?) throws {
        try change { next in
            let changed = next.mode != mode || next.releaseYear != releaseYear || next.narratorFilter != narrator
            next.mode = mode
            next.releaseYear = releaseYear
            next.narratorFilter = narrator
            if let narrator {
                guard next.testimonies.contains(where: { Self.sameName($0.narrator, narrator) }) else {
                    throw AudioToolError.invalid("This narrator no longer exists")
                }
            }
            if changed { next.restart() }
        }
    }

    public mutating func select(_ testimonyID: UUID) throws {
        let testimony = testimonies[try index(of: testimonyID)]
        if let narratorFilter, !Self.sameName(testimony.narrator, narratorFilter), mode != .entireEpisode {
            throw AudioToolError.invalid("This testimony is hidden by the narrator filter")
        }
        if mode == .shared {
            guard let first = sharedRanges(for: testimony).first else {
                throw AudioToolError.invalid("This testimony cannot be shared in the selected release year")
            }
            try seekPlayback(to: first.start)
        } else {
            try seekPlayback(to: testimony.start)
        }
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.testimonies.removeAll { $0.end > next.audio.end }
            }
            for index in next.testimonies.indices {
                next.testimonies[index].consent = .pending
                next.testimonies[index].embargoYear = nil
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no testimonies available in this playback mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the oral history archive")
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        try timeline.seek(to: position, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }

    public func documentData() throws -> Data {
        try validate()
        var exported: [OralHistoryTestimony] = []
        for testimony in shareableTestimonies {
            for (index, range) in sharedRanges(for: testimony).enumerated() {
                var value = testimony.sharedVersion()
                if index > 0 { value.id = UUID() }
                value.start = range.start
                value.end = range.end
                exported.append(value)
            }
        }
        guard exported.count <= 200 else {
            throw AudioToolError.invalid("Excluding restricted audio splits this archive into more than 200 shared testimonies. Export CSV or reduce the number of testimonies")
        }
        exported = exported.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        return try ListenerEntryValidation.encode(OralHistoryDocument(
            format: "audio-player-oral-history", version: 1, testimonies: exported
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(OralHistoryDocument.self, from: data)
        guard document.format == "audio-player-oral-history", document.version == 1 else {
            throw AudioToolError.invalid("This oral history format or version is not supported")
        }
        guard !document.testimonies.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any testimonies")
        }
        let imported = document.testimonies.map { testimony -> OralHistoryTestimony in
            var value = testimony.cleaned()
            value.id = UUID()
            value.consent = .pending
            value.embargoYear = nil
            return value
        }
        try change { next in
            next.testimonies = (replacing ? [] : next.testimonies) + imported
        }
    }

    public func csvData() -> Data {
        var lines = ["historical_year,title,narrator,location,start_seconds,end_seconds,summary"]
        let sorted = shareableTestimonies.sorted {
            $0.year == $1.year ? $0.start < $1.start : $0.year < $1.year
        }
        for testimony in sorted {
            let shared = testimony.sharedVersion()
            for range in sharedRanges(for: testimony) {
                lines.append([
                    String(shared.year),
                    ListenerCSV.field(shared.title),
                    ListenerCSV.field(shared.narrator),
                    ListenerCSV.field(shared.location),
                    String(range.start),
                    String(range.end),
                    ListenerCSV.field(shared.summary)
                ].joined(separator: ","))
            }
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
