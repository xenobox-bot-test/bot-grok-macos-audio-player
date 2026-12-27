import Foundation

public enum PodcastTravelError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum PodcastPlaceCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case restaurant
    case cafe
    case museum
    case nature
    case landmark
    case lodging
    case shopping
    case other

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .restaurant: return "Restaurant"
        case .cafe: return "Cafe"
        case .museum: return "Museum"
        case .nature: return "Nature"
        case .landmark: return "Landmark"
        case .lodging: return "Lodging"
        case .shopping: return "Shopping"
        case .other: return "Other"
        }
    }
}

public enum PodcastTravelText {
    public static func money(_ value: Double, currency: String) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value) + " " + currency
    }

    public static func amount(_ text: String) throws -> Double {
        let cleaned = PodcastGlossaryText.clean(text)
        guard let value = Double(cleaned), value.isFinite, value >= 0, value <= 100_000_000 else {
            throw PodcastTravelError.invalid("Enter an amount between 0 and 100000000")
        }
        return value
    }

    public static func validDate(_ date: Date) -> Bool {
        date.timeIntervalSinceReferenceDate.isFinite && abs(date.timeIntervalSince1970) < 32_503_680_000
    }

    public static func calendarEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
    }

    public static func foldCalendarLine(_ line: String) -> String {
        var result = ""
        var bytes = 0
        for scalar in line.unicodeScalars {
            let size = String(scalar).utf8.count
            if bytes + size > 75 {
                result += "\r\n "
                bytes = 1
            }
            result.unicodeScalars.append(scalar)
            bytes += size
        }
        return result
    }

    public static func calendarDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter.string(from: date)
    }
}

public struct PodcastPlaceVisit: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var date: Date
    public var rating: Int
    public var review: String

    public init(id: UUID = UUID(), date: Date, rating: Int, review: String) {
        self.id = id
        self.date = date
        self.rating = rating
        self.review = review
    }
}

public struct PodcastTravelPlace: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var city: String
    public var country: String
    public var address: String
    public var category: PodcastPlaceCategory
    public var website: String
    public var notes: String
    public var estimatedCost: Double
    public var currency: String
    public var suggestedMinutes: Int
    public var sources: [PodcastGlossarySource]
    public var visits: [PodcastPlaceVisit]
    public let createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), title: String = "", city: String = "", country: String = "",
                address: String = "", category: PodcastPlaceCategory = .landmark, website: String = "",
                notes: String = "", estimatedCost: Double = 0, currency: String = "USD",
                suggestedMinutes: Int = 60, sources: [PodcastGlossarySource] = [], createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.city = city
        self.country = country
        self.address = address
        self.category = category
        self.website = website
        self.notes = notes
        self.estimatedCost = estimatedCost
        self.currency = currency
        self.suggestedMinutes = suggestedMinutes
        self.sources = sources
        self.visits = []
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    public var location: String {
        [address, city, country].filter { !PodcastGlossaryText.clean($0).isEmpty }.joined(separator: ", ")
    }

    public var mapURL: URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = "/"
        let query = [title, location].filter { !$0.isEmpty }.joined(separator: ", ")
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        return components.url
    }

    public var websiteURL: URL? {
        guard let components = URLComponents(string: website),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty else { return nil }
        return components.url
    }

    public var averageRating: Double? {
        guard !visits.isEmpty else { return nil }
        return Double(visits.reduce(0) { $0 + $1.rating }) / Double(visits.count)
    }

    public func normalized() -> PodcastTravelPlace {
        var value = self
        value.title = PodcastGlossaryText.clean(title)
        value.city = PodcastGlossaryText.clean(city)
        value.country = PodcastGlossaryText.clean(country)
        value.address = PodcastGlossaryText.clean(address)
        value.website = PodcastGlossaryText.clean(website)
        value.notes = PodcastGlossaryText.clean(notes)
        value.currency = PodcastGlossaryText.clean(currency).uppercased()
        return value
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 300,
              !PodcastGlossaryText.clean(city).isEmpty, city.count <= 200,
              country.count <= 200, address.count <= 500, notes.count <= 5_000, website.count <= 2_000 else {
            throw PodcastTravelError.invalid("Enter a place name and city and keep all fields within their limits")
        }
        guard website.isEmpty || websiteURL != nil else {
            throw PodcastTravelError.invalid("Enter a website starting with http:// or https://")
        }
        guard estimatedCost.isFinite, estimatedCost >= 0, estimatedCost <= 100_000_000,
              currency.count == 3, currency.unicodeScalars.allSatisfy({ (65...90).contains(Int($0.value)) }),
              (5...1_440).contains(suggestedMinutes) else {
            throw PodcastTravelError.invalid("Enter a valid cost, a three-letter currency code and a duration from 5 to 1440 minutes")
        }
        guard !sources.isEmpty, sources.count <= 100, Set(sources.map(\.id)).count == sources.count else {
            throw PodcastTravelError.invalid("Keep between 1 and 100 unique episode references")
        }
        for source in sources { try source.validate() }
        guard visits.count <= 1_000, Set(visits.map(\.id)).count == visits.count,
              visits.allSatisfy({ (1...5).contains($0.rating) && $0.review.count <= 2_000 && PodcastTravelText.validDate($0.date) }) else {
            throw PodcastTravelError.invalid("A visit record is invalid")
        }
        guard PodcastTravelText.validDate(createdAt), PodcastTravelText.validDate(updatedAt) else {
            throw PodcastTravelError.invalid("The place has an invalid date")
        }
    }
}

public struct PodcastTravelTrip: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var start: Date
    public var end: Date
    public var budget: Double
    public var currency: String
    public var notes: String

    public init(id: UUID = UUID(), title: String = "", start: Date, end: Date,
                budget: Double = 0, currency: String = "USD", notes: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.budget = budget
        self.currency = currency
        self.notes = notes
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 300, notes.count <= 5_000 else {
            throw PodcastTravelError.invalid("Enter a trip title and keep notes within 5000 characters")
        }
        guard PodcastTravelText.validDate(start), PodcastTravelText.validDate(end), end > start,
              end.timeIntervalSince(start) <= 366 * 86_400 else {
            throw PodcastTravelError.invalid("The trip must end after it starts and last no longer than one year")
        }
        guard budget.isFinite, budget >= 0, budget <= 100_000_000,
              currency.count == 3, currency.unicodeScalars.allSatisfy({ (65...90).contains(Int($0.value)) }) else {
            throw PodcastTravelError.invalid("Enter a valid budget and a three-letter currency code")
        }
    }
}

public struct PodcastTravelStop: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var tripID: UUID
    public var placeID: UUID
    public var start: Date
    public var minutes: Int
    public var cost: Double
    public var reservation: String
    public var completed: Bool

    public init(id: UUID = UUID(), tripID: UUID, placeID: UUID, start: Date, minutes: Int,
                cost: Double, reservation: String = "", completed: Bool = false) {
        self.id = id
        self.tripID = tripID
        self.placeID = placeID
        self.start = start
        self.minutes = minutes
        self.cost = cost
        self.reservation = reservation
        self.completed = completed
    }

    public var end: Date {
        start.addingTimeInterval(Double(minutes) * 60)
    }

    public func overlaps(_ other: PodcastTravelStop) -> Bool {
        id != other.id && start < other.end && other.start < end
    }
}

public struct PodcastTravelSummary: Equatable, Sendable {
    public var stopCount: Int
    public var completedCount: Int
    public var totalCost: Double
    public var remainingBudget: Double
    public var totalMinutes: Int
}

public struct PodcastTravelFilter: Equatable, Sendable {
    public var query = ""
    public var city: String?
    public var category: PodcastPlaceCategory?
    public var unvisitedOnly = false
    public var currentEpisode: UUID?

    public init() {}
}

public struct PodcastTravelState: StudyPersistedState {
    public var version: Int
    public var items: [PodcastTravelPlace]
    public var trips: [PodcastTravelTrip]
    public var stops: [PodcastTravelStop]

    public init() {
        version = 1
        items = []
        trips = []
        stops = []
    }

    public var cities: [String] {
        PodcastGlossaryText.unique(items.map(\.city)).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public func validate() throws {
        guard version == 1 else {
            throw PodcastTravelError.invalid("This travel planner file version is not supported")
        }
        guard items.count <= 5_000, trips.count <= 1_000, stops.count <= 10_000,
              Set(items.map(\.id)).count == items.count,
              Set(trips.map(\.id)).count == trips.count,
              Set(stops.map(\.id)).count == stops.count else {
            throw PodcastTravelError.invalid("The travel planner contains duplicates or too many entries")
        }
        for item in items { try item.validate() }
        for trip in trips { try trip.validate() }
        let places = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let tripMap = Dictionary(trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for stop in stops {
            guard let trip = tripMap[stop.tripID], let place = places[stop.placeID] else {
                throw PodcastTravelError.invalid("An itinerary stop refers to a missing trip or place")
            }
            guard PodcastTravelText.validDate(stop.start), (5...1_440).contains(stop.minutes),
                  stop.start >= trip.start, stop.end <= trip.end else {
                throw PodcastTravelError.invalid("The stop at \(place.title) must fit within the dates of \(trip.title)")
            }
            guard stop.cost.isFinite, stop.cost >= 0, stop.cost <= 100_000_000, stop.reservation.count <= 500 else {
                throw PodcastTravelError.invalid("Enter a valid stop cost and reservation details")
            }
        }
        let ordered = stops.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.id.uuidString < $1.id.uuidString
        }
        for index in ordered.indices.dropFirst() {
            let previous = ordered[index - 1]
            let current = ordered[index]
            if previous.overlaps(current) {
                let first = places[previous.placeID]?.title ?? "another place"
                let second = places[current.placeID]?.title ?? "another place"
                throw PodcastTravelError.invalid("\(second) overlaps with \(first). Choose another time")
            }
        }
    }

    private mutating func commit(_ next: PodcastTravelState) throws {
        try next.validate()
        self = next
    }

    private func placeIndex(_ id: UUID) throws -> Int {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            throw PodcastTravelError.invalid("This place no longer exists")
        }
        return index
    }

    public mutating func save(_ place: PodcastTravelPlace, now: Date) throws {
        var value = place.normalized()
        value.updatedAt = now
        try value.validate()
        if items.contains(where: {
            $0.id != value.id &&
            PodcastGlossaryText.key($0.title) == PodcastGlossaryText.key(value.title) &&
            PodcastGlossaryText.key($0.city) == PodcastGlossaryText.key(value.city)
        }) {
            throw PodcastTravelError.invalid("This place is already saved in the same city")
        }
        var next = self
        if let index = next.items.firstIndex(where: { $0.id == value.id }) {
            value.visits = next.items[index].visits
            next.items[index] = value
        } else {
            next.items.append(value)
        }
        try commit(next)
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try placeIndex(id)
        var next = self
        next.items.remove(at: index)
        next.stops.removeAll { $0.placeID == id }
        try commit(next)
    }

    public mutating func merge(_ sourceID: UUID, into targetID: UUID, now: Date) throws {
        guard sourceID != targetID else {
            throw PodcastTravelError.invalid("Choose a different place to merge into")
        }
        let sourceIndex = try placeIndex(sourceID)
        let targetIndex = try placeIndex(targetID)
        let source = items[sourceIndex]
        var target = items[targetIndex]
        for reference in source.sources {
            if !target.sources.contains(where: {
                $0.id == reference.id || ($0.trackID == reference.trackID && abs($0.timestamp - reference.timestamp) < 2)
            }) {
                target.sources.append(reference)
            }
        }
        for visit in source.visits where !target.visits.contains(where: { $0.id == visit.id }) {
            target.visits.append(visit)
        }
        target.visits.sort { $0.date < $1.date }
        if !source.notes.isEmpty && source.notes != target.notes {
            target.notes = target.notes.isEmpty ? source.notes : target.notes + "\n\n" + source.notes
        }
        if target.address.isEmpty { target.address = source.address }
        if target.country.isEmpty { target.country = source.country }
        if target.website.isEmpty { target.website = source.website }
        target.updatedAt = now
        var next = self
        next.items[targetIndex] = target
        next.items.remove(at: sourceIndex)
        for index in next.stops.indices where next.stops[index].placeID == sourceID {
            next.stops[index].placeID = targetID
        }
        try commit(next)
    }

    public mutating func saveTrip(_ trip: PodcastTravelTrip) throws {
        var value = trip
        value.title = PodcastGlossaryText.clean(value.title)
        value.currency = PodcastGlossaryText.clean(value.currency).uppercased()
        value.notes = PodcastGlossaryText.clean(value.notes)
        try value.validate()
        if let existing = trips.first(where: { $0.id == value.id }), existing.currency != value.currency,
           stops.contains(where: { $0.tripID == value.id }) {
            throw PodcastTravelError.invalid("Remove this trip's stops before changing its currency")
        }
        var next = self
        if let index = next.trips.firstIndex(where: { $0.id == value.id }) {
            next.trips[index] = value
        } else {
            next.trips.append(value)
        }
        next.trips.sort { $0.start < $1.start }
        try commit(next)
    }

    public mutating func removeTrip(_ id: UUID) throws {
        guard trips.contains(where: { $0.id == id }) else {
            throw PodcastTravelError.invalid("This trip no longer exists")
        }
        var next = self
        next.trips.removeAll { $0.id == id }
        next.stops.removeAll { $0.tripID == id }
        try commit(next)
    }

    public mutating func saveStop(_ stop: PodcastTravelStop) throws {
        var value = stop
        value.reservation = PodcastGlossaryText.clean(value.reservation)
        var next = self
        if let index = next.stops.firstIndex(where: { $0.id == value.id }) {
            next.stops[index] = value
        } else {
            next.stops.append(value)
        }
        try commit(next)
    }

    public mutating func removeStop(_ id: UUID) throws {
        guard stops.contains(where: { $0.id == id }) else {
            throw PodcastTravelError.invalid("This itinerary stop no longer exists")
        }
        var next = self
        next.stops.removeAll { $0.id == id }
        try commit(next)
    }

    public func itinerary(_ tripID: UUID) -> [PodcastTravelStop] {
        stops.filter { $0.tripID == tripID }.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    public func suggestedStart(tripID: UUID, after requested: Date, minutes: Int, travelMinutes: Int = 15) throws -> Date {
        guard let trip = trips.first(where: { $0.id == tripID }) else {
            throw PodcastTravelError.invalid("Choose an existing trip")
        }
        guard (5...1_440).contains(minutes), (0...240).contains(travelMinutes),
              PodcastTravelText.validDate(requested) else {
            throw PodcastTravelError.invalid("Enter a valid duration and travel time")
        }
        var candidate = max(requested, trip.start)
        let duration = Double(minutes) * 60
        let gap = Double(travelMinutes) * 60
        let ordered = stops.sorted { $0.start < $1.start }
        for stop in ordered {
            if stop.end.addingTimeInterval(gap) <= candidate { continue }
            if candidate.addingTimeInterval(duration + gap) <= stop.start { break }
            candidate = max(candidate, stop.end.addingTimeInterval(gap))
        }
        guard candidate.addingTimeInterval(duration) <= trip.end else {
            throw PodcastTravelError.invalid("There is no free time for this stop during the trip")
        }
        return candidate
    }

    public func summary(_ tripID: UUID) throws -> PodcastTravelSummary {
        guard let trip = trips.first(where: { $0.id == tripID }) else {
            throw PodcastTravelError.invalid("This trip no longer exists")
        }
        let entries = itinerary(tripID)
        let total = entries.reduce(0) { $0 + $1.cost }
        return PodcastTravelSummary(
            stopCount: entries.count,
            completedCount: entries.filter(\.completed).count,
            totalCost: total,
            remainingBudget: trip.budget - total,
            totalMinutes: entries.reduce(0) { $0 + $1.minutes }
        )
    }

    public mutating func shiftTrip(_ id: UUID, days: Int, calendar: Calendar = .current) throws {
        guard let index = trips.firstIndex(where: { $0.id == id }) else {
            throw PodcastTravelError.invalid("This trip no longer exists")
        }
        guard days != 0, (-365...365).contains(days) else {
            throw PodcastTravelError.invalid("Move the trip by 1 to 365 days")
        }
        func shifted(_ date: Date) throws -> Date {
            guard let result = calendar.date(byAdding: .day, value: days, to: date) else {
                throw PodcastTravelError.invalid("Could not move this date")
            }
            return result
        }
        var next = self
        next.trips[index].start = try shifted(trips[index].start)
        next.trips[index].end = try shifted(trips[index].end)
        for stopIndex in next.stops.indices where next.stops[stopIndex].tripID == id {
            next.stops[stopIndex].start = try shifted(next.stops[stopIndex].start)
        }
        next.trips.sort { $0.start < $1.start }
        try commit(next)
    }

    public mutating func recordVisit(_ placeID: UUID, rating: Int, review: String, stopID: UUID?, now: Date) throws {
        let index = try placeIndex(placeID)
        var next = self
        if let stopID {
            guard let stopIndex = next.stops.firstIndex(where: { $0.id == stopID }),
                  next.stops[stopIndex].placeID == placeID else {
                throw PodcastTravelError.invalid("This itinerary stop does not match the place")
            }
            guard !next.stops[stopIndex].completed else {
                throw PodcastTravelError.invalid("This itinerary stop is already completed")
            }
            next.stops[stopIndex].completed = true
        }
        next.items[index].visits.append(PodcastPlaceVisit(date: now, rating: rating, review: PodcastGlossaryText.clean(review)))
        next.items[index].updatedAt = now
        try commit(next)
    }

    public mutating func removeVisit(_ visitID: UUID, from placeID: UUID) throws {
        let index = try placeIndex(placeID)
        guard items[index].visits.contains(where: { $0.id == visitID }) else {
            throw PodcastTravelError.invalid("This visit no longer exists")
        }
        var next = self
        next.items[index].visits.removeAll { $0.id == visitID }
        try commit(next)
    }

    public func filtered(_ filter: PodcastTravelFilter) -> [PodcastTravelPlace] {
        let terms = PodcastGlossaryText.key(filter.query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return items.filter { place in
            if let city = filter.city, PodcastGlossaryText.key(city) != PodcastGlossaryText.key(place.city) { return false }
            if let category = filter.category, category != place.category { return false }
            if filter.unvisitedOnly && !place.visits.isEmpty { return false }
            if let episode = filter.currentEpisode, !place.sources.contains(where: { $0.trackID == episode }) { return false }
            let text = PodcastGlossaryText.key(
                ([place.title, place.city, place.country, place.address, place.notes, place.category.title] +
                 place.sources.flatMap { [$0.episodeTitle, $0.show] }).joined(separator: " ")
            )
            return terms.allSatisfy { text.contains($0) }
        }.sorted {
            let city = $0.city.localizedCaseInsensitiveCompare($1.city)
            if city != .orderedSame { return city == .orderedAscending }
            let title = $0.title.localizedCaseInsensitiveCompare($1.title)
            if title != .orderedSame { return title == .orderedAscending }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    public func markdown(places: [PodcastTravelPlace], tripID: UUID?) -> String {
        var lines = ["# Podcast Travel Planner", ""]
        if let tripID, let trip = trips.first(where: { $0.id == tripID }) {
            lines.append("## " + PodcastGlossaryText.markdown(trip.title.components(separatedBy: .newlines).joined(separator: " ")))
            lines.append("")
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm ZZZZZ"
            lines.append(formatter.string(from: trip.start) + " to " + formatter.string(from: trip.end))
            if let summary = try? summary(tripID) {
                lines.append("Planned cost: " + PodcastTravelText.money(summary.totalCost, currency: trip.currency))
                lines.append("Budget: " + PodcastTravelText.money(trip.budget, currency: trip.currency))
            }
            if !trip.notes.isEmpty { lines.append(PodcastGlossaryText.markdown(trip.notes)) }
            lines.append("")
            for stop in itinerary(tripID) {
                guard let place = items.first(where: { $0.id == stop.placeID }) else { continue }
                var line = (stop.completed ? "- [x] " : "- [ ] ") + formatter.string(from: stop.start) + " " + PodcastGlossaryText.markdown(place.title)
                line += ", " + PodcastGlossaryText.markdown(place.location) + ", " + String(stop.minutes) + " minutes"
                if !stop.reservation.isEmpty { line += ", reservation: " + PodcastGlossaryText.markdown(stop.reservation) }
                lines.append(line)
            }
            return lines.joined(separator: "\n") + "\n"
        }
        for place in places {
            lines.append("## " + PodcastGlossaryText.markdown(place.title.components(separatedBy: .newlines).joined(separator: " ")))
            lines.append("")
            lines.append(place.category.title + ", " + PodcastGlossaryText.markdown(place.location))
            if !place.website.isEmpty { lines.append(PodcastGlossaryText.markdown(place.website)) }
            if !place.notes.isEmpty { lines.append(PodcastGlossaryText.markdown(place.notes)) }
            for source in place.sources {
                lines.append("- Heard in " + PodcastGlossaryText.markdown(source.episodeTitle) + " at " + PodcastGlossaryText.timestamp(source.timestamp))
            }
            for visit in place.visits {
                lines.append("- Visited: \(visit.rating)/5 " + PodcastGlossaryText.markdown(visit.review))
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public func calendarExport(tripID: UUID, now: Date) throws -> String {
        guard let trip = trips.first(where: { $0.id == tripID }) else {
            throw PodcastTravelError.invalid("Choose a trip to export its calendar")
        }
        let entries = itinerary(tripID)
        guard !entries.isEmpty else {
            throw PodcastTravelError.invalid("Add stops to this trip before exporting its calendar")
        }
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//AudioPlayer//Podcast Travel Planner//EN", "CALSCALE:GREGORIAN"]
        for stop in entries {
            guard let place = items.first(where: { $0.id == stop.placeID }) else {
                throw PodcastTravelError.invalid("An itinerary stop refers to a missing place")
            }
            var description = [trip.title]
            if !place.notes.isEmpty { description.append(place.notes) }
            if !stop.reservation.isEmpty { description.append("Reservation: " + stop.reservation) }
            lines += [
                "BEGIN:VEVENT",
                "UID:" + stop.id.uuidString + "@audioplayer.local",
                "DTSTAMP:" + PodcastTravelText.calendarDate(now),
                "DTSTART:" + PodcastTravelText.calendarDate(stop.start),
                "DTEND:" + PodcastTravelText.calendarDate(stop.end),
                "SUMMARY:" + PodcastTravelText.calendarEscape(place.title),
                "LOCATION:" + PodcastTravelText.calendarEscape(place.location),
                "DESCRIPTION:" + PodcastTravelText.calendarEscape(description.joined(separator: "\n")),
                "END:VEVENT"
            ]
        }
        lines.append("END:VCALENDAR")
        return lines.map(PodcastTravelText.foldCalendarLine).joined(separator: "\r\n") + "\r\n"
    }
}
