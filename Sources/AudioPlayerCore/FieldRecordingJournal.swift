import Foundation

public enum FieldRecordingHabitat: String, Codable, CaseIterable, Identifiable, Sendable {
    case forest
    case wetland
    case coast
    case grassland
    case urban

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .forest: return "Forest"
        case .wetland: return "Wetland"
        case .coast: return "Coast"
        case .grassland: return "Grassland"
        case .urban: return "Urban"
        }
    }
}

public enum FieldRecordingWeather: String, Codable, CaseIterable, Identifiable, Sendable {
    case clear
    case cloudy
    case rain
    case wind
    case snow

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .clear: return "Clear"
        case .cloudy: return "Cloudy"
        case .rain: return "Rain"
        case .wind: return "Windy"
        case .snow: return "Snow"
        }
    }
}

public enum FieldRecordingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case unidentified
    case confirmed
    case entireEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Observations"
        case .unidentified: return "Unidentified"
        case .confirmed: return "Confirmed"
        case .entireEpisode: return "Entire Episode"
        }
    }
}

public struct FieldIdentification: Codable, Equatable, Identifiable, Sendable {
    public var id: String { listener.lowercased() }
    public var listener: String
    public var species: String
    public var confidence: Int

    public init(listener: String, species: String, confidence: Int = 3) {
        self.listener = listener
        self.species = species
        self.confidence = confidence
    }
}

public struct FieldObservation: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var description: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var habitat: FieldRecordingHabitat
    public var weather: FieldRecordingWeather
    public var location: String
    public var sensitiveLocation: Bool
    public var count: Int
    public var temperature: Int?
    public var identifications: [FieldIdentification]

    public init(id: UUID = UUID(), description: String = "", start: TimeInterval = 0,
                end: TimeInterval = 5, habitat: FieldRecordingHabitat = .forest,
                weather: FieldRecordingWeather = .clear, location: String = "",
                sensitiveLocation: Bool = false, count: Int = 1, temperature: Int? = nil,
                identifications: [FieldIdentification] = []) {
        self.id = id
        self.description = description
        self.start = start
        self.end = end
        self.habitat = habitat
        self.weather = weather
        self.location = location
        self.sensitiveLocation = sensitiveLocation
        self.count = count
        self.temperature = temperature
        self.identifications = identifications
    }

    public func cleaned() -> FieldObservation {
        var value = self
        value.description = AudioToolText.clean(description)
        value.location = AudioToolText.clean(location)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(description, label: "sound description", limit: 1000)
        try ListenerEntryValidation.note(location, limit: 200)
        guard (1...10000).contains(count) else {
            throw AudioToolError.invalid("The number of observed animals must be between 1 and 10000")
        }
        if let temperature, !(-90...60).contains(temperature) {
            throw AudioToolError.invalid("Temperature must be between -90 and 60 degrees Celsius")
        }
        guard identifications.count <= 30,
              Set(identifications.map { $0.id }).count == identifications.count else {
            throw AudioToolError.invalid("Each listener can submit one identification, up to 30 listeners")
        }
        for identification in identifications {
            try ListenerEntryValidation.text(identification.listener, label: "listener", limit: 100)
            try ListenerEntryValidation.text(identification.species, label: "species", limit: 100)
            guard (1...5).contains(identification.confidence) else {
                throw AudioToolError.invalid("Identification confidence must be between 1 and 5")
            }
        }
    }

    public func consensus(minimumVotes: Int) -> String? {
        let reliable = identifications.filter { $0.confidence >= 3 }
        guard reliable.count >= minimumVotes else { return nil }
        var counts: [String: Int] = [:]
        for identification in reliable {
            counts[identification.species.lowercased(), default: 0] += 1
        }
        for identification in reliable {
            let votes = counts[identification.species.lowercased(), default: 0]
            if votes >= minimumVotes && votes * 2 > reliable.count {
                return identification.species
            }
        }
        return nil
    }
}

public struct FieldSpeciesSummary: Equatable, Identifiable, Sendable {
    public var id: String { species.lowercased() }
    public var species: String
    public var observations: Int
    public var animals: Int
    public var duration: TimeInterval
}

public struct FieldRecordingDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var minimumVotes: Int
    public var observations: [FieldObservation]
}

public struct FieldRecordingProject: AudioProject {
    public static let kindName = "field recording journal"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var observations: [FieldObservation] = []
    public var mode = FieldRecordingMode.all
    public var habitatFilter: FieldRecordingHabitat?
    public var minimumVotes = 2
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
        guard (1...10).contains(minimumVotes) else {
            throw AudioToolError.invalid("Consensus requires between 1 and 10 identifications")
        }
        guard observations.count <= 200,
              Set(observations.map { $0.id }).count == observations.count else {
            throw AudioToolError.invalid("Save up to 200 observations with unique identifiers")
        }
        for observation in observations {
            try observation.validate(audio: audio)
        }
        for index in observations.indices.dropFirst() {
            guard observations[index - 1].start <= observations[index].start else {
                throw AudioToolError.invalid("Observations must be in time order")
            }
        }
    }

    public func species(for observation: FieldObservation) -> String? {
        observation.consensus(minimumVotes: minimumVotes)
    }

    public var visibleObservations: [FieldObservation] {
        observations.filter { observation in
            if let habitatFilter, observation.habitat != habitatFilter { return false }
            switch mode {
            case .unidentified: return species(for: observation) == nil
            case .confirmed: return species(for: observation) != nil
            case .all, .entireEpisode: return true
            }
        }
    }

    public var summary: [FieldSpeciesSummary] {
        var result: [FieldSpeciesSummary] = []
        for observation in observations {
            if let habitatFilter, observation.habitat != habitatFilter { continue }
            guard let name = species(for: observation) else { continue }
            if let index = result.firstIndex(where: { $0.id == name.lowercased() }) {
                result[index].observations += 1
                result[index].animals += observation.count
                result[index].duration += observation.end - observation.start
            } else {
                result.append(FieldSpeciesSummary(
                    species: name, observations: 1, animals: observation.count,
                    duration: observation.end - observation.start
                ))
            }
        }
        return result.sorted {
            $0.observations == $1.observations ? $0.id < $1.id : $0.observations > $1.observations
        }
    }

    public var confirmedCount: Int {
        observations.filter { species(for: $0) != nil }.count
    }

    public var playbackSegments: [AudioToolSegment] {
        if mode == .entireEpisode { return [audio] }
        return ListenerTimelinePlayback.merged(
            audio: audio, ranges: visibleObservations.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout FieldRecordingProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.observations = next.observations.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of observationID: UUID) throws -> Int {
        guard let index = observations.firstIndex(where: { $0.id == observationID }) else {
            throw AudioToolError.invalid("This observation no longer exists")
        }
        return index
    }

    public mutating func save(_ observation: FieldObservation) throws {
        let value = observation.cleaned()
        try change { next in
            if let index = next.observations.firstIndex(where: { $0.id == value.id }) {
                let old = next.observations[index]
                var updated = value
                if old.start != value.start || old.end != value.end ||
                    old.description != value.description || old.habitat != value.habitat {
                    updated.identifications = []
                } else {
                    updated.identifications = old.identifications
                }
                next.observations[index] = updated
            } else {
                var added = value
                added.identifications = []
                next.observations.append(added)
            }
        }
    }

    public mutating func remove(_ observationID: UUID) throws {
        let index = try index(of: observationID)
        try change { $0.observations.remove(at: index) }
    }

    public mutating func identify(_ observationID: UUID, listener: String,
                                  species: String, confidence: Int) throws {
        let index = try index(of: observationID)
        let identification = FieldIdentification(
            listener: try AudioToolText.name(listener, label: "listener", limit: 100),
            species: try AudioToolText.name(species, label: "species", limit: 100),
            confidence: confidence
        )
        try change { next in
            if let existing = next.observations[index].identifications.firstIndex(where: {
                $0.id == identification.id
            }) {
                next.observations[index].identifications[existing] = identification
            } else {
                next.observations[index].identifications.append(identification)
            }
        }
    }

    public mutating func removeIdentification(_ identificationID: String,
                                              from observationID: UUID) throws {
        let index = try index(of: observationID)
        guard observations[index].identifications.contains(where: { $0.id == identificationID }) else {
            throw AudioToolError.invalid("This identification no longer exists")
        }
        try change { next in
            next.observations[index].identifications.removeAll { $0.id == identificationID }
        }
    }

    public mutating func split(_ observationID: UUID, at time: TimeInterval) throws {
        let index = try index(of: observationID)
        let original = observations[index]
        try ListenerEntryValidation.range(start: original.start, end: time, audio: audio)
        try ListenerEntryValidation.range(start: time, end: original.end, audio: audio)
        try change { next in
            var first = original
            var second = original
            first.end = time
            second.id = UUID()
            second.start = time
            first.identifications = []
            second.identifications = []
            next.observations[index] = first
            next.observations.insert(second, at: index + 1)
        }
    }

    public mutating func merge(_ observationID: UUID, with otherID: UUID) throws {
        guard observationID != otherID else {
            throw AudioToolError.invalid("Choose two different observations to merge")
        }
        let first = observations[try index(of: observationID)]
        let second = observations[try index(of: otherID)]
        guard first.habitat == second.habitat, first.location == second.location else {
            throw AudioToolError.invalid("Only observations from the same habitat and location can be merged")
        }
        guard max(first.start, second.start) <= min(first.end, second.end) else {
            throw AudioToolError.invalid("Only overlapping or adjacent observations can be merged")
        }
        var merged = first.start <= second.start ? first : second
        let other = merged.id == first.id ? second : first
        merged.start = min(first.start, second.start)
        merged.end = max(first.end, second.end)
        merged.count = max(first.count, second.count)
        merged.sensitiveLocation = first.sensitiveLocation || second.sensitiveLocation
        if other.description != merged.description {
            merged.description += "\n" + other.description
        }
        if merged.temperature != other.temperature { merged.temperature = nil }
        merged.identifications = []
        try change { next in
            next.observations.removeAll { $0.id == other.id }
            let index = try next.index(of: merged.id)
            next.observations[index] = merged
        }
    }

    public func mergeCandidates(for observation: FieldObservation) -> [FieldObservation] {
        observations.filter {
            $0.id != observation.id && $0.habitat == observation.habitat &&
            $0.location == observation.location &&
            max($0.start, observation.start) <= min($0.end, observation.end)
        }
    }

    public mutating func configure(mode: FieldRecordingMode, habitat: FieldRecordingHabitat?,
                                   minimumVotes: Int) throws {
        try change { next in
            let changed = next.mode != mode || next.habitatFilter != habitat
            next.mode = mode
            next.habitatFilter = habitat
            next.minimumVotes = minimumVotes
            if changed { next.restart() }
        }
    }

    public mutating func renameSpecies(_ oldName: String, to newName: String) throws {
        let old = try AudioToolText.name(oldName, label: "species", limit: 100)
        let new = try AudioToolText.name(newName, label: "species", limit: 100)
        guard observations.contains(where: {
            $0.identifications.contains { $0.species.lowercased() == old.lowercased() }
        }) else {
            throw AudioToolError.invalid("No identification uses this species name")
        }
        try change { next in
            for i in next.observations.indices {
                for j in next.observations[i].identifications.indices
                where next.observations[i].identifications[j].species.lowercased() == old.lowercased() {
                    next.observations[i].identifications[j].species = new
                }
            }
        }
    }

    public mutating func select(_ observationID: UUID) throws {
        let observation = observations[try index(of: observationID)]
        if mode != .entireEpisode && !visibleObservations.contains(where: { $0.id == observationID }) {
            throw AudioToolError.invalid("This observation is hidden by the current filters")
        }
        try seekPlayback(to: observation.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.observations.removeAll { $0.end > next.audio.end }
            }
            for index in next.observations.indices {
                next.observations[index].identifications = []
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no field observations available with these filters")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the field observations")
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
        return try ListenerEntryValidation.encode(FieldRecordingDocument(
            format: "audio-player-field-recording-journal", version: 1,
            minimumVotes: minimumVotes, observations: observations
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(FieldRecordingDocument.self, from: data)
        guard document.format == "audio-player-field-recording-journal", document.version == 1 else {
            throw AudioToolError.invalid("This field recording format or version is not supported")
        }
        guard !document.observations.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any field observations")
        }
        guard (1...10).contains(document.minimumVotes) else {
            throw AudioToolError.invalid("Consensus requires between 1 and 10 identifications")
        }
        let imported = try document.observations.map { observation -> FieldObservation in
            var value = observation.cleaned()
            value.identifications = value.identifications.map { identification in
                var item = identification
                item.listener = AudioToolText.clean(item.listener)
                item.species = AudioToolText.clean(item.species)
                return item
            }
            try value.validate(audio: audio)
            value.id = UUID()
            return value
        }
        let wasEmpty = observations.isEmpty
        try change { next in
            next.observations = (replacing ? [] : next.observations) + imported
            if replacing || wasEmpty {
                next.minimumVotes = document.minimumVotes
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["description,start_seconds,end_seconds,habitat,weather,location,count,temperature_celsius,confirmed_species,identifications"]
        for observation in observations {
            let location = observation.sensitiveLocation ? "Hidden" : observation.location
            rows.append([
                ListenerCSV.field(observation.description),
                String(observation.start),
                String(observation.end),
                ListenerCSV.field(observation.habitat.title),
                ListenerCSV.field(observation.weather.title),
                ListenerCSV.field(location),
                String(observation.count),
                observation.temperature.map { String($0) } ?? "",
                ListenerCSV.field(species(for: observation) ?? ""),
                String(observation.identifications.count)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
