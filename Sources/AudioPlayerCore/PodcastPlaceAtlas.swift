import Foundation

public enum PodcastAtlasError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum PodcastAtlasCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case city, landmark, museum, nature, food, neighborhood, other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .city: return "City"
        case .landmark: return "Landmark"
        case .museum: return "Museum"
        case .nature: return "Nature"
        case .food: return "Food and Drink"
        case .neighborhood: return "Neighborhood"
        case .other: return "Other"
        }
    }

    public var systemImage: String {
        switch self {
        case .city: return "building.2"
        case .landmark: return "building.columns"
        case .museum: return "paintpalette"
        case .nature: return "leaf"
        case .food: return "fork.knife"
        case .neighborhood: return "house"
        case .other: return "mappin"
        }
    }
}

public enum PodcastAtlasVisitStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case mentioned, wishlist, visited

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .mentioned: return "Mentioned"
        case .wishlist: return "Want to Visit"
        case .visited: return "Visited"
        }
    }

    public var systemImage: String {
        switch self {
        case .mentioned: return "waveform"
        case .wishlist: return "star"
        case .visited: return "checkmark.circle.fill"
        }
    }
}

public struct PodcastAtlasCoordinate: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public static func parse(latitude: String, longitude: String) throws -> PodcastAtlasCoordinate? {
        let lat = PodcastGlossaryText.clean(latitude)
        let lon = PodcastGlossaryText.clean(longitude)
        if lat.isEmpty && lon.isEmpty { return nil }
        guard !lat.isEmpty, !lon.isEmpty, let a = Double(lat), let b = Double(lon) else {
            throw PodcastAtlasError.invalid("Enter both latitude and longitude as decimal numbers, or leave both empty")
        }
        let value = PodcastAtlasCoordinate(latitude: a, longitude: b)
        try value.validate()
        return value
    }

    public func validate() throws {
        guard latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            throw PodcastAtlasError.invalid("Latitude must be between -90 and 90, and longitude between -180 and 180")
        }
    }

    public func distance(to other: PodcastAtlasCoordinate) -> Double {
        let radians = Double.pi / 180
        let dLat = (other.latitude - latitude) * radians
        let dLon = (other.longitude - longitude) * radians
        let a = sin(dLat / 2) * sin(dLat / 2) +
            cos(latitude * radians) * cos(other.latitude * radians) * sin(dLon / 2) * sin(dLon / 2)
        let bounded = min(1, max(0, a))
        return 6_371 * 2 * atan2(sqrt(bounded), sqrt(1 - bounded))
    }

    public var text: String {
        String(format: "%.4f, %.4f", latitude, longitude)
    }
}

public struct PodcastAtlasMention: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var source: PodcastGlossarySource
    public var excerpt: String

    public init(id: UUID = UUID(), source: PodcastGlossarySource, excerpt: String = "") {
        self.id = id
        self.source = source
        self.excerpt = excerpt
    }

    public func sameMoment(as other: PodcastAtlasMention) -> Bool {
        source.trackID == other.source.trackID && abs(source.timestamp - other.source.timestamp) < 0.001
    }

    public func validate() throws {
        try source.validate()
        guard excerpt.count <= 3_000 else {
            throw PodcastAtlasError.invalid("A transcript excerpt can contain up to 3,000 characters")
        }
    }
}

public struct PodcastAtlasPlace: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var aliases: [String]
    public var region: String
    public var country: String
    public var category: PodcastAtlasCategory
    public var coordinate: PodcastAtlasCoordinate?
    public var status: PodcastAtlasVisitStatus
    public var notes: String
    public var visitedAt: Date?
    public var mentions: [PodcastAtlasMention]

    public init(
        id: UUID = UUID(),
        name: String = "",
        aliases: [String] = [],
        region: String = "",
        country: String = "",
        category: PodcastAtlasCategory = .city,
        coordinate: PodcastAtlasCoordinate? = nil,
        status: PodcastAtlasVisitStatus = .mentioned,
        notes: String = "",
        visitedAt: Date? = nil,
        mentions: [PodcastAtlasMention] = []
    ) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.region = region
        self.country = country
        self.category = category
        self.coordinate = coordinate
        self.status = status
        self.notes = notes
        self.visitedAt = visitedAt
        self.mentions = mentions
    }

    public var location: String {
        [region, country].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    public var names: [String] {
        PodcastGlossaryText.unique([name] + aliases)
    }

    public func cleaned() throws -> PodcastAtlasPlace {
        var value = self
        value.name = PodcastGlossaryText.clean(name)
        value.aliases = PodcastGlossaryText.unique(aliases).filter {
            PodcastGlossaryText.key($0) != PodcastGlossaryText.key(name)
        }
        value.region = PodcastGlossaryText.clean(region)
        value.country = PodcastGlossaryText.clean(country)
        value.notes = PodcastGlossaryText.clean(notes)
        value.mentions = mentions.map {
            var mention = $0
            mention.excerpt = PodcastGlossaryText.clean(mention.excerpt)
            return mention
        }
        try value.validate()
        return value
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(name).isEmpty, name.count <= 200 else {
            throw PodcastAtlasError.invalid("Enter a place name of up to 200 characters")
        }
        guard aliases.count <= 20, aliases.allSatisfy({ !PodcastGlossaryText.clean($0).isEmpty && $0.count <= 200 }) else {
            throw PodcastAtlasError.invalid("Use up to 20 other names, each up to 200 characters")
        }
        guard region.count <= 200, country.count <= 200 else {
            throw PodcastAtlasError.invalid("Region and country can each contain up to 200 characters")
        }
        guard notes.count <= 5_000 else {
            throw PodcastAtlasError.invalid("Notes can contain up to 5,000 characters")
        }
        try coordinate?.validate()
        guard !mentions.isEmpty, mentions.count <= 500 else {
            throw PodcastAtlasError.invalid("A place needs between 1 and 500 episode mentions")
        }
        guard Set(mentions.map { $0.id }).count == mentions.count else {
            throw PodcastAtlasError.invalid("This place contains duplicate episode mentions")
        }
        for mention in mentions { try mention.validate() }
        if let visitedAt {
            guard status == .visited, visitedAt.timeIntervalSince1970.isFinite else {
                throw PodcastAtlasError.invalid("A visit date requires the place to be marked as visited")
            }
        }
    }

    public func matches(name candidate: String) -> Bool {
        let key = PodcastGlossaryText.key(candidate)
        return names.contains { PodcastGlossaryText.key($0) == key }
    }

    public func compatibleLocation(with other: PodcastAtlasPlace) -> Bool {
        func compatible(_ a: String, _ b: String) -> Bool {
            a.isEmpty || b.isEmpty || PodcastGlossaryText.key(a) == PodcastGlossaryText.key(b)
        }
        return compatible(country, other.country) && compatible(region, other.region)
    }

    public mutating func append(_ mention: PodcastAtlasMention) {
        if !mentions.contains(where: { $0.sameMoment(as: mention) }) {
            mentions.append(mention)
        }
    }
}

public struct PodcastAtlasEpisode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
}

public struct PodcastAtlasFilter: Equatable, Sendable {
    public var search = ""
    public var region: String?
    public var country: String?
    public var category: PodcastAtlasCategory?
    public var status: PodcastAtlasVisitStatus?
    public var episodeID: UUID?

    public init() {}
}

public struct PodcastAtlasRegion: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let places: [PodcastAtlasPlace]
}

public struct PodcastAtlasSuggestion: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var place: PodcastAtlasPlace
    public let targetID: UUID?
    public let detectedText: String

    public init(id: UUID = UUID(), place: PodcastAtlasPlace, targetID: UUID?, detectedText: String) {
        self.id = id
        self.place = place
        self.targetID = targetID
        self.detectedText = detectedText
    }
}

public struct PodcastAtlasState: StudyPersistedState {
    public var places: [PodcastAtlasPlace] = []

    public init() {}

    public func validate() throws {
        guard places.count <= 2_000 else {
            throw PodcastAtlasError.invalid("The atlas can save up to 2,000 places")
        }
        guard Set(places.map { $0.id }).count == places.count else {
            throw PodcastAtlasError.invalid("The saved atlas contains duplicate places")
        }
        for place in places { try place.validate() }
    }

    public func index(of id: UUID) throws -> Int {
        guard let index = places.firstIndex(where: { $0.id == id }) else {
            throw PodcastAtlasError.invalid("This place no longer exists")
        }
        return index
    }

    public var sorted: [PodcastAtlasPlace] {
        places.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            if order == .orderedSame { return $0.id.uuidString < $1.id.uuidString }
            return order == .orderedAscending
        }
    }

    public var regions: [String] {
        PodcastGlossaryText.unique(places.map { $0.region }).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public var countries: [String] {
        PodcastGlossaryText.unique(places.map { $0.country }).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public var episodes: [PodcastAtlasEpisode] {
        var seen: Set<UUID> = []
        var result: [PodcastAtlasEpisode] = []
        for place in places {
            for mention in place.mentions where seen.insert(mention.source.trackID).inserted {
                result.append(PodcastAtlasEpisode(id: mention.source.trackID, title: mention.source.episodeTitle))
            }
        }
        return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    public func filtered(_ filter: PodcastAtlasFilter) -> [PodcastAtlasPlace] {
        let query = PodcastGlossaryText.key(filter.search)
        return sorted.filter { place in
            if let region = filter.region, PodcastGlossaryText.key(place.region) != PodcastGlossaryText.key(region) { return false }
            if let country = filter.country, PodcastGlossaryText.key(place.country) != PodcastGlossaryText.key(country) { return false }
            if let category = filter.category, place.category != category { return false }
            if let status = filter.status, place.status != status { return false }
            if let episode = filter.episodeID, !place.mentions.contains(where: { $0.source.trackID == episode }) { return false }
            guard !query.isEmpty else { return true }
            let fields = [place.name, place.region, place.country, place.category.title, place.notes] +
                place.aliases + place.mentions.flatMap { [$0.excerpt, $0.source.episodeTitle, $0.source.show] }
            return fields.contains { PodcastGlossaryText.key($0).contains(query) }
        }
    }

    public func groups(_ filter: PodcastAtlasFilter) -> [PodcastAtlasRegion] {
        var order: [String] = []
        var titles: [String: String] = [:]
        var grouped: [String: [PodcastAtlasPlace]] = [:]
        for place in filtered(filter) {
            let key = PodcastGlossaryText.key(place.region)
            if grouped[key] == nil {
                order.append(key)
                titles[key] = place.region.isEmpty ? "No Region" : place.region
            }
            grouped[key, default: []].append(place)
        }
        order.sort {
            if $0.isEmpty != $1.isEmpty { return !$0.isEmpty }
            return $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
        return order.map { PodcastAtlasRegion(id: $0, title: titles[$0] ?? $0, places: grouped[$0] ?? []) }
    }

    public func matchingIndex(for candidate: PodcastAtlasPlace) -> Int? {
        let matches = places.indices.filter { index in
            let existing = places[index]
            return existing.compatibleLocation(with: candidate) &&
                candidate.names.contains { existing.matches(name: $0) }
        }
        if let exact = matches.first(where: {
            PodcastGlossaryText.key(places[$0].country) == PodcastGlossaryText.key(candidate.country) &&
                PodcastGlossaryText.key(places[$0].region) == PodcastGlossaryText.key(candidate.region)
        }) {
            return exact
        }
        return matches.count == 1 ? matches[0] : nil
    }

    @discardableResult
    public mutating func put(_ input: PodcastAtlasPlace) throws -> UUID {
        let place = try input.cleaned()
        if let index = places.firstIndex(where: { $0.id == place.id }) {
            let duplicate = places.contains {
                $0.id != place.id && PodcastGlossaryText.key($0.name) == PodcastGlossaryText.key(place.name) &&
                    PodcastGlossaryText.key($0.country) == PodcastGlossaryText.key(place.country) &&
                    PodcastGlossaryText.key($0.region) == PodcastGlossaryText.key(place.region)
            }
            guard !duplicate else {
                throw PodcastAtlasError.invalid("Another place with this name and location already exists. Merge the places instead")
            }
            places[index] = place
            return place.id
        }
        if let index = matchingIndex(for: place) {
            throw PodcastAtlasError.invalid("\(places[index].name) is already in the atlas. Add this moment to that place instead")
        }
        places.append(place)
        return place.id
    }

    @discardableResult
    public mutating func collect(_ input: PodcastAtlasPlace, targetID: UUID? = nil) throws -> UUID {
        let place = try input.cleaned()
        let index: Int?
        if let targetID {
            index = try self.index(of: targetID)
        } else {
            index = matchingIndex(for: place)
        }
        guard let index else {
            places.append(place)
            return place.id
        }
        for mention in place.mentions {
            places[index].append(mention)
        }
        if places[index].region.isEmpty { places[index].region = place.region }
        if places[index].country.isEmpty { places[index].country = place.country }
        if places[index].coordinate == nil { places[index].coordinate = place.coordinate }
        return places[index].id
    }

    public mutating func merge(_ sourceID: UUID, into targetID: UUID) throws {
        guard sourceID != targetID else {
            throw PodcastAtlasError.invalid("Choose a different place to merge into")
        }
        let sourceIndex = try index(of: sourceID)
        let targetIndex = try index(of: targetID)
        let source = places[sourceIndex]
        var target = places[targetIndex]
        for mention in source.mentions { target.append(mention) }
        target.aliases = PodcastGlossaryText.unique(target.aliases + source.names).filter {
            PodcastGlossaryText.key($0) != PodcastGlossaryText.key(target.name)
        }
        if target.region.isEmpty { target.region = source.region }
        if target.country.isEmpty { target.country = source.country }
        if target.coordinate == nil { target.coordinate = source.coordinate }
        if !source.notes.isEmpty && source.notes != target.notes {
            target.notes = [target.notes, source.notes].filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        if target.status != .visited && source.status == .visited {
            target.status = .visited
            target.visitedAt = source.visitedAt
        } else if target.status == .mentioned && source.status == .wishlist {
            target.status = .wishlist
        }
        try target.validate()
        places[targetIndex] = target
        places.remove(at: sourceIndex)
    }

    public func nearby(_ id: UUID, within kilometers: Double = 100) -> [PodcastAtlasPlace] {
        guard let origin = places.first(where: { $0.id == id }), let coordinate = origin.coordinate else { return [] }
        return places.filter { place in
            guard place.id != id, let other = place.coordinate else { return false }
            return coordinate.distance(to: other) <= kilometers
        }.sorted {
            let a = $0.coordinate.map { coordinate.distance(to: $0) } ?? 0
            let b = $1.coordinate.map { coordinate.distance(to: $0) } ?? 0
            if a == b { return $0.name < $1.name }
            return a < b
        }
    }

    public func markdown(filter: PodcastAtlasFilter = PodcastAtlasFilter()) -> String {
        let escape = PodcastGlossaryText.markdown
        var lines = ["# Podcast Place Atlas", ""]
        let groups = groups(filter)
        if groups.isEmpty {
            lines.append("No places")
            return lines.joined(separator: "\n") + "\n"
        }
        for group in groups {
            lines.append("## \(escape(group.title))")
            lines.append("")
            for place in group.places {
                lines.append("### \(escape(place.name))")
                lines.append("")
                lines.append("- Category: \(place.category.title)")
                if !place.location.isEmpty { lines.append("- Location: \(escape(place.location))") }
                if let coordinate = place.coordinate { lines.append("- Coordinates: \(coordinate.text)") }
                if !place.aliases.isEmpty { lines.append("- Other names: \(place.aliases.map(escape).joined(separator: ", "))") }
                lines.append("- Status: \(place.status.title)")
                if let date = place.visitedAt {
                    lines.append("- Visited on: \(Self.dateText(date))")
                }
                if !place.notes.isEmpty {
                    lines.append("")
                    lines.append(contentsOf: place.notes.components(separatedBy: .newlines).map { "> " + escape($0) })
                    lines.append("")
                }
                lines.append("")
                lines.append("Mentions:")
                lines.append("")
                for mention in place.mentions {
                    var line = "- \(escape(mention.source.episodeTitle))"
                    if !mention.source.show.isEmpty { line += " (\(escape(mention.source.show)))" }
                    line += " at \(PodcastGlossaryText.timestamp(mention.source.timestamp))"
                    if !mention.excerpt.isEmpty {
                        line += ": " + escape(mention.excerpt.components(separatedBy: .newlines).joined(separator: " "))
                    }
                    lines.append(line)
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    public func csv(filter: PodcastAtlasFilter = PodcastAtlasFilter()) -> String {
        let header = [
            "Place", "Other names", "Region", "Country", "Category", "Latitude", "Longitude",
            "Status", "Visited on", "Notes", "Episode", "Show", "Timestamp", "Seconds", "Excerpt"
        ]
        var rows = [header.map(PodcastGlossaryText.csv).joined(separator: ",")]
        for place in filtered(filter) {
            for mention in place.mentions {
                let text = PodcastGlossaryText.csv
                var fields = [
                    text(place.name), text(place.aliases.joined(separator: "; ")), text(place.region),
                    text(place.country), text(place.category.title)
                ]
                fields.append(place.coordinate.map { String($0.latitude) } ?? "")
                fields.append(place.coordinate.map { String($0.longitude) } ?? "")
                fields.append(text(place.status.title))
                fields.append(text(place.visitedAt.map(Self.dateText) ?? ""))
                fields.append(text(place.notes))
                fields.append(text(mention.source.episodeTitle))
                fields.append(text(mention.source.show))
                fields.append(text(PodcastGlossaryText.timestamp(mention.source.timestamp)))
                fields.append(String(mention.source.timestamp))
                fields.append(text(mention.excerpt))
                rows.append(fields.joined(separator: ","))
            }
        }
        return rows.joined(separator: "\r\n") + "\r\n"
    }

    public static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
