import Foundation

public struct MuseumGallery: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var floor: Int
    public var stepFree: Bool
    public var isOpen: Bool

    public init(id: UUID = UUID(), name: String = "", floor: Int = 1,
                stepFree: Bool = true, isOpen: Bool = true) {
        self.id = id
        self.name = name
        self.floor = floor
        self.stepFree = stepFree
        self.isOpen = isOpen
    }

    public func cleaned() -> MuseumGallery {
        var value = self
        value.name = AudioToolText.clean(name)
        return value
    }

    public func validate() throws {
        try ListenerEntryValidation.text(name, label: "gallery name", limit: 100)
        guard (-3...20).contains(floor) else {
            throw AudioToolError.invalid("Gallery floors must be between -3 and 20")
        }
    }
}

public struct MuseumExhibit: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var artist: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var galleryID: UUID?
    public var viewingSeconds: Int
    public var priority: Int
    public var minimumAge: Int
    public var loud: Bool
    public var description: String

    public init(id: UUID = UUID(), title: String = "", artist: String = "",
                start: TimeInterval = 0, end: TimeInterval = 5, galleryID: UUID? = nil,
                viewingSeconds: Int = 60, priority: Int = 3, minimumAge: Int = 0,
                loud: Bool = false, description: String = "") {
        self.id = id
        self.title = title
        self.artist = artist
        self.start = start
        self.end = end
        self.galleryID = galleryID
        self.viewingSeconds = viewingSeconds
        self.priority = priority
        self.minimumAge = minimumAge
        self.loud = loud
        self.description = description
    }

    public var visitSeconds: Double {
        end - start + Double(viewingSeconds)
    }

    public func cleaned() -> MuseumExhibit {
        var value = self
        value.title = AudioToolText.clean(title)
        value.artist = AudioToolText.clean(artist)
        value.description = AudioToolText.clean(description)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "exhibit title", limit: 200)
        try ListenerEntryValidation.note(artist, limit: 200)
        try ListenerEntryValidation.note(description, limit: 2000)
        guard (0...3600).contains(viewingSeconds) else {
            throw AudioToolError.invalid("Viewing time must be between 0 and 3600 seconds")
        }
        guard (1...5).contains(priority) else {
            throw AudioToolError.invalid("Exhibit priority must be between 1 and 5")
        }
        guard (0...18).contains(minimumAge) else {
            throw AudioToolError.invalid("Minimum age must be between 0 and 18")
        }
    }
}

public struct MuseumVisitor: Codable, Equatable, Sendable {
    public var age: Int
    public var stepFreeOnly: Bool
    public var avoidLoud: Bool
    public var budgetMinutes: Int
    public var walkingSeconds: Int

    public init(age: Int = 18, stepFreeOnly: Bool = false, avoidLoud: Bool = false,
                budgetMinutes: Int = 30, walkingSeconds: Int = 60) {
        self.age = age
        self.stepFreeOnly = stepFreeOnly
        self.avoidLoud = avoidLoud
        self.budgetMinutes = budgetMinutes
        self.walkingSeconds = walkingSeconds
    }

    public func validate() throws {
        guard (0...120).contains(age) else {
            throw AudioToolError.invalid("Visitor age must be between 0 and 120")
        }
        guard (1...480).contains(budgetMinutes) else {
            throw AudioToolError.invalid("The visit budget must be between 1 and 480 minutes")
        }
        guard (0...1800).contains(walkingSeconds) else {
            throw AudioToolError.invalid("Walking time between galleries must be between 0 and 1800 seconds")
        }
    }
}

public enum MuseumPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case tour
    case unvisited
    case eligible
    case all

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .tour: return "Planned Tour"
        case .unvisited: return "Not Yet Visited"
        case .eligible: return "Suitable Exhibits"
        case .all: return "All Exhibits"
        }
    }
}

public struct MuseumDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var galleries: [MuseumGallery]
    public var exhibits: [MuseumExhibit]
    public var visitor: MuseumVisitor
    public var tour: [UUID]
    public var visited: [UUID]
}

public struct AudioMuseumProject: AudioProject {
    public static let kindName = "audio museum exhibition"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var galleries: [MuseumGallery] = [MuseumGallery(name: "Main Gallery")]
    public var exhibits: [MuseumExhibit] = []
    public var visitor = MuseumVisitor()
    public var tour: [UUID] = []
    public var visited: [UUID] = []
    public var mode = MuseumPlaybackMode.tour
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
        try visitor.validate()
        guard galleries.count <= 50, Set(galleries.map { $0.id }).count == galleries.count else {
            throw AudioToolError.invalid("Save up to 50 galleries with unique identifiers")
        }
        var names = Set<String>()
        for gallery in galleries {
            try gallery.validate()
            guard names.insert(gallery.name.lowercased()).inserted else {
                throw AudioToolError.invalid("Gallery names must be unique")
            }
        }
        guard exhibits.count <= 300, Set(exhibits.map { $0.id }).count == exhibits.count else {
            throw AudioToolError.invalid("Save up to 300 exhibits with unique identifiers")
        }
        let galleryIDs = Set(galleries.map { $0.id })
        for exhibit in exhibits {
            try exhibit.validate(audio: audio)
            guard let galleryID = exhibit.galleryID, galleryIDs.contains(galleryID) else {
                throw AudioToolError.invalid("Choose an existing gallery for \(exhibit.title)")
            }
        }
        for index in exhibits.indices.dropFirst() {
            guard exhibits[index - 1].start <= exhibits[index].start else {
                throw AudioToolError.invalid("Exhibits must be in time order")
            }
        }
        let exhibitIDs = Set(exhibits.map { $0.id })
        guard Set(tour).count == tour.count, Set(tour).isSubset(of: exhibitIDs) else {
            throw AudioToolError.invalid("The tour contains missing or repeated exhibits")
        }
        guard Set(visited).count == visited.count, Set(visited).isSubset(of: exhibitIDs) else {
            throw AudioToolError.invalid("The visit record contains missing or repeated exhibits")
        }
        for exhibit in exhibits where tour.contains(exhibit.id) {
            if let reason = exclusionReason(exhibit) {
                throw AudioToolError.invalid("\(exhibit.title) cannot be in this tour: \(reason)")
            }
        }
    }

    public func gallery(_ id: UUID?) -> MuseumGallery? {
        guard let id else { return nil }
        return galleries.first { $0.id == id }
    }

    public func exclusionReason(_ exhibit: MuseumExhibit) -> String? {
        guard let gallery = gallery(exhibit.galleryID) else { return "Gallery is missing" }
        if !gallery.isOpen { return "Gallery is closed" }
        if visitor.stepFreeOnly && !gallery.stepFree { return "Gallery has no step-free access" }
        if exhibit.minimumAge > visitor.age { return "For visitors aged \(exhibit.minimumAge) and older" }
        if visitor.avoidLoud && exhibit.loud { return "Loud exhibit" }
        return nil
    }

    public var orderedGalleries: [MuseumGallery] {
        galleries.enumerated().sorted {
            if $0.element.floor != $1.element.floor { return $0.element.floor < $1.element.floor }
            return $0.offset < $1.offset
        }.map { $0.element }
    }

    public func route(for ids: [UUID]) -> [MuseumExhibit] {
        let selected = Set(ids)
        var result: [MuseumExhibit] = []
        for gallery in orderedGalleries {
            result.append(contentsOf: exhibits.filter { selected.contains($0.id) && $0.galleryID == gallery.id })
        }
        return result
    }

    public var tourExhibits: [MuseumExhibit] { route(for: tour) }

    public func duration(for ids: [UUID]) -> Double {
        let route = route(for: ids)
        var total = 0.0
        var previous: UUID?
        for exhibit in route {
            total += exhibit.visitSeconds
            if let previous, previous != exhibit.galleryID {
                total += Double(visitor.walkingSeconds)
            }
            previous = exhibit.galleryID
        }
        return total
    }

    public var tourDuration: Double { duration(for: tour) }
    public var overBudget: Bool { tourDuration > Double(visitor.budgetMinutes * 60) }

    public var playbackExhibits: [MuseumExhibit] {
        switch mode {
        case .tour:
            return exhibits.filter { tour.contains($0.id) }
        case .unvisited:
            return exhibits.filter { tour.contains($0.id) && !visited.contains($0.id) }
        case .eligible:
            return exhibits.filter { exclusionReason($0) == nil }
        case .all:
            return exhibits
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: playbackExhibits.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout AudioMuseumProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.exhibits = next.exhibits.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        let existing = Set(next.exhibits.map { $0.id })
        let eligible = Set(next.exhibits.filter { next.exclusionReason($0) == nil }.map { $0.id })
        next.tour = next.tour.filter { eligible.contains($0) }
        next.visited = next.visited.filter { existing.contains($0) }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func exhibitIndex(_ id: UUID) throws -> Int {
        guard let index = exhibits.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This exhibit no longer exists")
        }
        return index
    }

    public mutating func saveGallery(_ gallery: MuseumGallery) throws {
        let value = gallery.cleaned()
        try value.validate()
        try change { next in
            if let index = next.galleries.firstIndex(where: { $0.id == value.id }) {
                next.galleries[index] = value
            } else {
                next.galleries.append(value)
            }
        }
    }

    public mutating func removeGallery(_ galleryID: UUID, movingTo destination: UUID? = nil) throws {
        guard galleries.contains(where: { $0.id == galleryID }) else {
            throw AudioToolError.invalid("This gallery no longer exists")
        }
        let count = exhibits.filter { $0.galleryID == galleryID }.count
        if count > 0 {
            guard let destination, destination != galleryID,
                  galleries.contains(where: { $0.id == destination }) else {
                throw AudioToolError.invalid("Choose another gallery for the exhibits before deleting this gallery")
            }
        }
        try change { next in
            for index in next.exhibits.indices where next.exhibits[index].galleryID == galleryID {
                next.exhibits[index].galleryID = destination
            }
            next.galleries.removeAll { $0.id == galleryID }
        }
    }

    public mutating func save(_ exhibit: MuseumExhibit) throws {
        var value = exhibit.cleaned()
        if value.galleryID == nil {
            guard let first = galleries.first else {
                throw AudioToolError.invalid("Add a gallery before adding exhibits")
            }
            value.galleryID = first.id
        }
        try value.validate(audio: audio)
        guard gallery(value.galleryID) != nil else {
            throw AudioToolError.invalid("Choose an existing gallery for \(value.title)")
        }
        let saved = value
        try change { next in
            if let index = next.exhibits.firstIndex(where: { $0.id == saved.id }) {
                next.exhibits[index] = saved
            } else {
                next.exhibits.append(saved)
            }
        }
    }

    public mutating func remove(_ exhibitID: UUID) throws {
        let index = try exhibitIndex(exhibitID)
        try change { $0.exhibits.remove(at: index) }
    }

    public mutating func setVisitor(_ visitor: MuseumVisitor) throws {
        try visitor.validate()
        try change { $0.visitor = visitor }
    }

    public mutating func setIncluded(_ included: Bool, for exhibitID: UUID) throws {
        let exhibit = exhibits[try exhibitIndex(exhibitID)]
        if included, let reason = exclusionReason(exhibit) {
            throw AudioToolError.invalid("\(exhibit.title) cannot be in this tour: \(reason)")
        }
        try change { next in
            next.tour.removeAll { $0 == exhibitID }
            if included { next.tour.append(exhibitID) }
        }
    }

    public mutating func planTour() throws {
        let candidates = exhibits.filter { exclusionReason($0) == nil && !visited.contains($0.id) }
        let sorted = candidates.enumerated().sorted {
            if $0.element.priority != $1.element.priority {
                return $0.element.priority > $1.element.priority
            }
            if $0.element.visitSeconds != $1.element.visitSeconds {
                return $0.element.visitSeconds < $1.element.visitSeconds
            }
            return $0.offset < $1.offset
        }.map { $0.element }
        var chosen: [UUID] = []
        let budget = Double(visitor.budgetMinutes * 60)
        for exhibit in sorted {
            let candidate = chosen + [exhibit.id]
            if duration(for: candidate) <= budget {
                chosen = candidate
            }
        }
        guard !chosen.isEmpty else {
            throw AudioToolError.invalid("No unvisited exhibit fits this visitor and time budget")
        }
        let planned = route(for: chosen).map { $0.id }
        try change { next in
            next.tour = planned
            next.mode = .tour
            next.restart()
        }
    }

    public mutating func clearTour() throws {
        try change { next in
            next.tour = []
            next.restart()
        }
    }

    public mutating func setVisited(_ value: Bool, for exhibitID: UUID) throws {
        let exhibit = exhibits[try exhibitIndex(exhibitID)]
        if value, let reason = exclusionReason(exhibit) {
            throw AudioToolError.invalid("\(exhibit.title) cannot be visited: \(reason)")
        }
        try change { next in
            next.visited.removeAll { $0 == exhibitID }
            if value { next.visited.append(exhibitID) }
        }
    }

    public mutating func resetVisits() throws {
        try change { $0.visited = [] }
    }

    public mutating func setMode(_ mode: MuseumPlaybackMode) throws {
        try change { next in
            let changed = next.mode != mode
            next.mode = mode
            if changed { next.restart() }
        }
    }

    public mutating func select(_ exhibitID: UUID) throws {
        let exhibit = exhibits[try exhibitIndex(exhibitID)]
        guard playbackExhibits.contains(where: { $0.id == exhibitID }) else {
            throw AudioToolError.invalid("This exhibit is not included in the current playback mode")
        }
        try seekPlayback(to: exhibit.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.exhibits.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no museum exhibits available in this playback mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the museum exhibition")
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
        return try ListenerEntryValidation.encode(MuseumDocument(
            format: "audio-player-museum-exhibition", version: 1,
            galleries: galleries, exhibits: exhibits, visitor: visitor,
            tour: tour, visited: visited
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        try validate()
        let document = try ListenerEntryValidation.decode(MuseumDocument.self, from: data)
        guard document.format == "audio-player-museum-exhibition", document.version == 1 else {
            throw AudioToolError.invalid("This museum exhibition format or version is not supported")
        }
        var imported = self
        imported.galleries = document.galleries.map { $0.cleaned() }
        imported.exhibits = document.exhibits.map { $0.cleaned() }.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        imported.visitor = document.visitor
        imported.tour = document.tour
        imported.visited = document.visited
        try imported.validate()

        let replaceAll = replacing || (exhibits.isEmpty && galleries.count <= 1 &&
                                      galleries.allSatisfy { $0.name == "Main Gallery" && $0.floor == 1 && $0.stepFree && $0.isOpen })
        var resultGalleries = replaceAll ? [] : galleries
        var galleryMap: [UUID: UUID] = [:]
        for gallery in imported.galleries {
            if let existing = resultGalleries.first(where: { $0.name.lowercased() == gallery.name.lowercased() }) {
                guard existing.floor == gallery.floor, existing.stepFree == gallery.stepFree,
                      existing.isOpen == gallery.isOpen else {
                    throw AudioToolError.invalid("The imported gallery \(gallery.name) has different settings. Rename one gallery or replace the existing exhibition")
                }
                galleryMap[gallery.id] = existing.id
            } else {
                var value = gallery
                value.id = UUID()
                galleryMap[gallery.id] = value.id
                resultGalleries.append(value)
            }
        }
        var exhibitMap: [UUID: UUID] = [:]
        var resultExhibits: [MuseumExhibit] = []
        for exhibit in imported.exhibits {
            guard let oldGallery = exhibit.galleryID, let newGallery = galleryMap[oldGallery] else {
                throw AudioToolError.invalid("An imported exhibit refers to a missing gallery")
            }
            var value = exhibit
            value.id = UUID()
            value.galleryID = newGallery
            exhibitMap[exhibit.id] = value.id
            resultExhibits.append(value)
        }
        let newTour = imported.tour.compactMap { exhibitMap[$0] }
        let newVisited = imported.visited.compactMap { exhibitMap[$0] }
        let finalGalleries = resultGalleries
        let finalExhibits = resultExhibits
        let importedVisitor = imported.visitor
        try change { next in
            next.galleries = finalGalleries
            next.exhibits = (replaceAll ? [] : next.exhibits) + finalExhibits
            next.tour = (replaceAll ? [] : next.tour) + newTour
            next.visited = (replaceAll ? [] : next.visited) + newVisited
            if replaceAll { next.visitor = importedVisitor }
        }
    }

    public func csvData() -> Data {
        var rows = ["title,artist,gallery,floor,start_seconds,end_seconds,viewing_seconds,priority,minimum_age,loud,in_tour,visited,description"]
        for exhibit in exhibits {
            let location = gallery(exhibit.galleryID)
            rows.append([
                ListenerCSV.field(exhibit.title),
                ListenerCSV.field(exhibit.artist),
                ListenerCSV.field(location?.name ?? ""),
                String(location?.floor ?? 0),
                String(exhibit.start),
                String(exhibit.end),
                String(exhibit.viewingSeconds),
                String(exhibit.priority),
                String(exhibit.minimumAge),
                exhibit.loud ? "true" : "false",
                tour.contains(exhibit.id) ? "true" : "false",
                visited.contains(exhibit.id) ? "true" : "false",
                ListenerCSV.field(exhibit.description)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
