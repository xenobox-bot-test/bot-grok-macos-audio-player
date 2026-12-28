import Foundation

public enum PodcastDataDimension: String, Codable, CaseIterable, Identifiable, Sendable {
    case distance
    case mass
    case temperature
    case duration
    case percentage
    case count

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .distance: return "Distance"
        case .mass: return "Mass"
        case .temperature: return "Temperature"
        case .duration: return "Duration"
        case .percentage: return "Percentage"
        case .count: return "Count"
        }
    }

    public var baseUnit: PodcastDataUnit {
        switch self {
        case .distance: return .meters
        case .mass: return .kilograms
        case .temperature: return .celsius
        case .duration: return .seconds
        case .percentage: return .percent
        case .count: return .items
        }
    }
}

public enum PodcastDataUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case meters
    case kilometers
    case miles
    case feet
    case kilograms
    case grams
    case pounds
    case celsius
    case fahrenheit
    case seconds
    case minutes
    case hours
    case percent
    case items

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .meters: return "m"
        case .kilometers: return "km"
        case .miles: return "mi"
        case .feet: return "ft"
        case .kilograms: return "kg"
        case .grams: return "g"
        case .pounds: return "lb"
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        case .seconds: return "s"
        case .minutes: return "min"
        case .hours: return "h"
        case .percent: return "%"
        case .items: return "items"
        }
    }

    public var dimension: PodcastDataDimension {
        switch self {
        case .meters, .kilometers, .miles, .feet: return .distance
        case .kilograms, .grams, .pounds: return .mass
        case .celsius, .fahrenheit: return .temperature
        case .seconds, .minutes, .hours: return .duration
        case .percent: return .percentage
        case .items: return .count
        }
    }

    private var factor: Double {
        switch self {
        case .kilometers: return 1000
        case .miles: return 1609.344
        case .feet: return 0.3048
        case .grams: return 0.001
        case .pounds: return 0.45359237
        case .minutes: return 60
        case .hours: return 3600
        default: return 1
        }
    }

    public func baseValue(_ value: Double) -> Double {
        switch self {
        case .fahrenheit: return (value - 32) * 5 / 9
        case .celsius: return value
        default: return value * factor
        }
    }

    public func value(fromBase value: Double) -> Double {
        switch self {
        case .fahrenheit: return value * 9 / 5 + 32
        case .celsius: return value
        default: return value / factor
        }
    }

    public func convert(_ value: Double, to target: PodcastDataUnit) throws -> Double {
        guard value.isFinite else {
            throw AudioToolError.invalid("Enter a finite number")
        }
        guard dimension == target.dimension else {
            throw AudioToolError.invalid("Cannot convert \(dimension.title.lowercased()) to \(target.dimension.title.lowercased())")
        }
        let result = target.value(fromBase: baseValue(value))
        guard result.isFinite else {
            throw AudioToolError.invalid("The converted value is too large")
        }
        return result
    }

    public static func format(_ value: Double) -> String {
        guard value.isFinite else { return "" }
        return String(format: "%.4g", value)
    }
}

public enum PodcastDataMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case entireEpisode
    case dataOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .entireEpisode: return "Entire Episode"
        case .dataOnly: return "Data Sections Only"
        }
    }
}

public struct PodcastDataPoint: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var topic: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var value: Double
    public var unit: PodcastDataUnit
    public var source: String
    public var note: String
    public var verified: Bool

    public init(id: UUID = UUID(), topic: String, start: TimeInterval, end: TimeInterval,
                value: Double, unit: PodcastDataUnit = .items, source: String = "",
                note: String = "", verified: Bool = false) {
        self.id = id
        self.topic = topic
        self.start = start
        self.end = end
        self.value = value
        self.unit = unit
        self.source = source
        self.note = note
        self.verified = verified
    }

    public var baseValue: Double { unit.baseValue(value) }

    public var topicKey: String {
        topic.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    public var groupKey: String { unit.dimension.rawValue + ":" + topicKey }

    public func cleaned() throws -> PodcastDataPoint {
        var result = self
        result.topic = try AudioToolText.name(topic, label: "topic", limit: 100)
        result.source = AudioToolText.clean(source)
        result.note = AudioToolText.clean(note)
        try ListenerEntryValidation.note(result.source, limit: 300)
        try ListenerEntryValidation.note(result.note)
        return result
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.text(topic, label: "topic", limit: 100)
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.note(source, limit: 300)
        try ListenerEntryValidation.note(note)
        guard value.isFinite, abs(value) <= 1_000_000_000_000 else {
            throw AudioToolError.invalid("Enter a number between -1,000,000,000,000 and 1,000,000,000,000")
        }
        if unit.dimension == .temperature {
            guard baseValue >= -273.15 - 0.000001 else {
                throw AudioToolError.invalid("Temperature cannot be below absolute zero")
            }
        } else if value < 0 {
            throw AudioToolError.invalid("\(unit.dimension.title) cannot be negative")
        }
        if verified && source.isEmpty {
            throw AudioToolError.invalid("Add a source before marking this value as verified")
        }
    }

    public static func parseValue(_ text: String) throws -> Double {
        let cleaned = AudioToolText.clean(text)
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else {
            throw AudioToolError.invalid("Enter a valid number using a period for decimals")
        }
        return value
    }
}

public struct PodcastDataSummary: Equatable, Identifiable, Sendable {
    public var id: String
    public var topic: String
    public var dimension: PodcastDataDimension
    public var count: Int
    public var minimum: Double
    public var maximum: Double
    public var average: Double
    public var median: Double
    public var outliers: Set<UUID>
}

public struct PodcastDataDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var points: [PodcastDataPoint]
}

public struct PodcastDataProject: AudioProject {
    public static let kindName = "podcast data notebook"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var points: [PodcastDataPoint] = []
    public var mode = PodcastDataMode.entireEpisode
    public var contextSeconds: Double = 2
    public var tolerance: Double = 25
    public var playbackGroup: String?
    public var verifiedOnly = false
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard points.count <= 200, Set(points.map(\.id)).count == points.count else {
            throw AudioToolError.invalid("Save up to 200 data points with unique identifiers")
        }
        for point in points {
            try point.validate(audio: audio)
        }
        for index in points.indices.dropFirst() where points[index - 1].start > points[index].start {
            throw AudioToolError.invalid("Data points must be saved in time order")
        }
        guard contextSeconds.isFinite, (0...30).contains(contextSeconds) else {
            throw AudioToolError.invalid("Context must be between 0 and 30 seconds")
        }
        guard tolerance.isFinite, (1...100).contains(tolerance) else {
            throw AudioToolError.invalid("The difference threshold must be between 1 and 100")
        }
        if let playbackGroup, !points.contains(where: { $0.groupKey == playbackGroup }) {
            throw AudioToolError.invalid("The selected data group no longer exists")
        }
    }

    public var summaries: [PodcastDataSummary] {
        var order: [String] = []
        var groups: [String: [PodcastDataPoint]] = [:]
        for point in points {
            if groups[point.groupKey] == nil { order.append(point.groupKey) }
            groups[point.groupKey, default: []].append(point)
        }
        return order.compactMap { key in
            guard let group = groups[key], let first = group.first else { return nil }
            let values = group.map(\.baseValue).sorted()
            guard let minimum = values.first, let maximum = values.last else { return nil }
            let middle = values.count / 2
            let median = values.count % 2 == 0 ? (values[middle - 1] + values[middle]) / 2 : values[middle]
            let dimension = first.unit.dimension
            var outliers = Set<UUID>()
            if group.count >= 2 {
                for point in group {
                    let difference = abs(point.baseValue - median)
                    if dimension == .temperature {
                        if difference > tolerance + 0.000001 { outliers.insert(point.id) }
                    } else {
                        let scale = max(abs(median), abs(point.baseValue))
                        if difference > scale * tolerance / 100 + 0.000001 {
                            outliers.insert(point.id)
                        }
                    }
                }
            }
            return PodcastDataSummary(
                id: key, topic: first.topic, dimension: dimension, count: group.count,
                minimum: minimum, maximum: maximum,
                average: values.reduce(0, +) / Double(values.count),
                median: median, outliers: outliers
            )
        }
    }

    public var includedPoints: [PodcastDataPoint] {
        points.filter { point in
            (playbackGroup == nil || point.groupKey == playbackGroup) && (!verifiedOnly || point.verified)
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        if mode == .entireEpisode { return [audio] }
        return ListenerTimelinePlayback.merged(audio: audio, ranges: includedPoints.map {
            ListenerTimeRange(max(audio.start, $0.start - contextSeconds),
                              min(audio.end, $0.end + contextSeconds))
        })
    }

    public var playbackDuration: TimeInterval {
        playbackSegments.reduce(0) { $0 + $1.duration }
    }

    private mutating func change(_ body: (inout PodcastDataProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.points = next.points.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map(\.element)
        if let group = next.playbackGroup, !next.points.contains(where: { $0.groupKey == group }) {
            next.playbackGroup = nil
        }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    public mutating func save(_ point: PodcastDataPoint) throws {
        let value = try point.cleaned()
        try change { next in
            if let index = next.points.firstIndex(where: { $0.id == value.id }) {
                next.points[index] = value
            } else {
                next.points.append(value)
            }
        }
    }

    public mutating func remove(_ pointID: UUID) throws {
        try change { next in
            guard let index = next.points.firstIndex(where: { $0.id == pointID }) else {
                throw AudioToolError.invalid("This data point no longer exists")
            }
            next.points.remove(at: index)
        }
    }

    public mutating func convert(_ pointID: UUID, to unit: PodcastDataUnit) throws {
        guard var point = points.first(where: { $0.id == pointID }) else {
            throw AudioToolError.invalid("This data point no longer exists")
        }
        point.value = try point.unit.convert(point.value, to: unit)
        point.unit = unit
        try save(point)
    }

    public mutating func setVerified(_ pointID: UUID, _ verified: Bool) throws {
        guard var point = points.first(where: { $0.id == pointID }) else {
            throw AudioToolError.invalid("This data point no longer exists")
        }
        point.verified = verified
        try save(point)
    }

    public mutating func configure(mode: PodcastDataMode, group: String?, verifiedOnly: Bool,
                                   contextSeconds: Double, tolerance: Double) throws {
        if let group, !points.contains(where: { $0.groupKey == group }) {
            throw AudioToolError.invalid("The selected data group no longer exists")
        }
        try change { next in
            let playbackChanged = next.mode != mode || next.playbackGroup != group ||
                next.verifiedOnly != verifiedOnly || next.contextSeconds != contextSeconds
            next.mode = mode
            next.playbackGroup = group
            next.verifiedOnly = verifiedOnly
            next.contextSeconds = contextSeconds
            next.tolerance = tolerance
            if playbackChanged { next.restart() }
        }
    }

    public mutating func select(_ pointID: UUID) throws {
        guard let point = points.first(where: { $0.id == pointID }) else {
            throw AudioToolError.invalid("This data point no longer exists")
        }
        if mode == .dataOnly && !includedPoints.contains(where: { $0.id == pointID }) {
            throw AudioToolError.invalid("This data point is excluded by the current playback filters")
        }
        try seekPlayback(to: point.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.points.removeAll { $0.end > track.duration }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "Add data points or change the filters before playing data sections")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the data notebook")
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
        return try ListenerEntryValidation.encode(PodcastDataDocument(
            format: "audio-player-podcast-data", version: 1,
            episodeTitle: audio.sourceTitle, points: points
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastDataDocument.self, from: data)
        guard document.format == "audio-player-podcast-data", document.version == 1 else {
            throw AudioToolError.invalid("This podcast data format or version is not supported")
        }
        guard !document.points.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any data points")
        }
        let imported = try document.points.map { point -> PodcastDataPoint in
            var value = try point.cleaned()
            value.id = UUID()
            return value
        }
        try change { next in
            next.points = (replacing ? [] : next.points) + imported
            if replacing { next.playbackGroup = nil }
        }
    }

    public func csvData() -> Data {
        var lines = ["episode,topic,start_seconds,end_seconds,value,unit,base_value,base_unit,source,verified,note"]
        for point in points {
            lines.append([
                ListenerCSV.field(audio.sourceTitle),
                ListenerCSV.field(point.topic),
                String(point.start),
                String(point.end),
                String(point.value),
                ListenerCSV.field(point.unit.symbol),
                String(point.baseValue),
                ListenerCSV.field(point.unit.dimension.baseUnit.symbol),
                ListenerCSV.field(point.source),
                point.verified ? "yes" : "no",
                ListenerCSV.field(point.note)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
