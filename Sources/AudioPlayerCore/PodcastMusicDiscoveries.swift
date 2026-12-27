import Foundation

public enum PodcastMusicError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum PodcastMusicStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case unidentified
    case identified
    case dismissed

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .unidentified: return "Unidentified"
        case .identified: return "Identified"
        case .dismissed: return "Dismissed"
        }
    }
}

public struct PodcastMusicDiscovery: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var artist: String
    public var genre: String
    public var notes: String
    public var collection: String
    public var status: PodcastMusicStatus
    public var favorite: Bool
    public var localTrackID: UUID?
    public var occurrences: [PodcastGlossarySource]
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String = "",
        artist: String = "",
        genre: String = "",
        notes: String = "",
        collection: String = "",
        status: PodcastMusicStatus = .unidentified,
        favorite: Bool = false,
        localTrackID: UUID? = nil,
        occurrences: [PodcastGlossarySource] = [],
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.genre = genre
        self.notes = notes
        self.collection = collection
        self.status = status
        self.favorite = favorite
        self.localTrackID = localTrackID
        self.occurrences = occurrences
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    public var displayTitle: String {
        let cleaned = PodcastGlossaryText.clean(title)
        return cleaned.isEmpty ? "Unknown Music" : cleaned
    }

    public func normalized() -> PodcastMusicDiscovery {
        var value = self
        value.title = PodcastGlossaryText.clean(title)
        value.artist = PodcastGlossaryText.clean(artist)
        value.genre = PodcastGlossaryText.clean(genre)
        value.notes = PodcastGlossaryText.clean(notes)
        value.collection = PodcastGlossaryText.clean(collection)
        value.occurrences.sort {
            if $0.episodeTitle == $1.episodeTitle { return $0.timestamp < $1.timestamp }
            return $0.episodeTitle.localizedCaseInsensitiveCompare($1.episodeTitle) == .orderedAscending
        }
        return value
    }

    public func validate() throws {
        guard title.count <= 300, artist.count <= 300, genre.count <= 100,
              collection.count <= 120, notes.count <= 5_000 else {
            throw PodcastMusicError.invalid("One or more music discovery fields are too long")
        }
        if status == .identified && PodcastGlossaryText.clean(title).isEmpty {
            throw PodcastMusicError.invalid("Enter the song title before marking this music as identified")
        }
        guard !occurrences.isEmpty, occurrences.count <= 200,
              Set(occurrences.map(\.id)).count == occurrences.count else {
            throw PodcastMusicError.invalid("Keep between 1 and 200 unique episode references")
        }
        for occurrence in occurrences { try occurrence.validate() }
        guard createdAt.timeIntervalSinceReferenceDate.isFinite,
              updatedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw PodcastMusicError.invalid("The music discovery has an invalid date")
        }
    }
}

public enum PodcastMusicSort: String, CaseIterable, Sendable, Identifiable {
    case recent
    case title
    case artist
    case occurrences

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .recent: return "Recently Updated"
        case .title: return "Song Title"
        case .artist: return "Artist"
        case .occurrences: return "Most Heard"
        }
    }
}

public struct PodcastMusicFilter: Equatable, Sendable {
    public var query: String = ""
    public var status: PodcastMusicStatus?
    public var genre: String?
    public var collection: String?
    public var favoritesOnly: Bool = false
    public var currentEpisode: UUID?
    public var sort: PodcastMusicSort = .recent

    public init() {}
}

public struct PodcastMusicPlaylist: Equatable, Sendable {
    public let content: String
    public let included: Int
    public let skipped: Int

    public init(content: String, included: Int, skipped: Int) {
        self.content = content
        self.included = included
        self.skipped = skipped
    }
}

public struct PodcastMusicState: StudyPersistedState {
    public var version: Int
    public var discoveries: [PodcastMusicDiscovery]

    public init() {
        version = 1
        discoveries = []
    }

    public var genres: [String] {
        PodcastGlossaryText.unique(discoveries.map(\.genre)).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public var collections: [String] {
        PodcastGlossaryText.unique(discoveries.map(\.collection)).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public func validate() throws {
        guard version == 1 else {
            throw PodcastMusicError.invalid("This music discoveries file version is not supported")
        }
        guard discoveries.count <= 10_000,
              Set(discoveries.map(\.id)).count == discoveries.count else {
            throw PodcastMusicError.invalid("Music discoveries contain duplicates or too many items")
        }
        for discovery in discoveries { try discovery.validate() }
    }

    public func duplicate(of discovery: PodcastMusicDiscovery) -> PodcastMusicDiscovery? {
        let title = PodcastGlossaryText.key(discovery.title)
        guard !title.isEmpty else { return nil }
        let artist = PodcastGlossaryText.key(discovery.artist)
        return discoveries.first {
            $0.id != discovery.id &&
            PodcastGlossaryText.key($0.title) == title &&
            PodcastGlossaryText.key($0.artist) == artist
        }
    }

    public mutating func save(_ discovery: PodcastMusicDiscovery, now: Date) throws {
        var value = discovery.normalized()
        value.updatedAt = now
        try value.validate()
        if let duplicate = duplicate(of: value) {
            throw PodcastMusicError.invalid("\(duplicate.displayTitle) is already saved. Add another episode reference to that song")
        }
        var next = self
        if let index = next.discoveries.firstIndex(where: { $0.id == value.id }) {
            next.discoveries[index] = value
        } else {
            next.discoveries.append(value)
        }
        try next.validate()
        self = next
    }

    private func index(_ id: UUID) throws -> Int {
        guard let index = discoveries.firstIndex(where: { $0.id == id }) else {
            throw PodcastMusicError.invalid("This music discovery no longer exists")
        }
        return index
    }

    @discardableResult
    public mutating func capture(_ source: PodcastGlossarySource, notes: String, now: Date) throws -> UUID {
        try source.validate()
        if let existing = discoveries.first(where: { discovery in
            discovery.status == .unidentified && discovery.occurrences.contains {
                $0.trackID == source.trackID && abs($0.timestamp - source.timestamp) < 2
            }
        }) {
            throw PodcastMusicError.invalid("Unidentified music is already saved at this moment in \(existing.occurrences.first?.episodeTitle ?? source.episodeTitle)")
        }
        let discovery = PodcastMusicDiscovery(notes: notes, occurrences: [source], createdAt: now)
        try save(discovery, now: now)
        return discovery.id
    }

    public mutating func addOccurrence(_ source: PodcastGlossarySource, to id: UUID, now: Date) throws {
        let index = try index(id)
        try source.validate()
        var value = discoveries[index]
        guard !value.occurrences.contains(where: { $0.trackID == source.trackID && abs($0.timestamp - source.timestamp) < 2 }) else {
            throw PodcastMusicError.invalid("This music is already linked to that moment")
        }
        var reference = source
        if value.occurrences.contains(where: { $0.id == source.id }) {
            reference = PodcastGlossarySource(trackID: source.trackID, episodeTitle: source.episodeTitle, show: source.show, timestamp: source.timestamp)
        }
        value.occurrences.append(reference)
        try save(value, now: now)
    }

    public mutating func removeOccurrence(_ occurrenceID: UUID, from id: UUID, now: Date) throws {
        let index = try index(id)
        var value = discoveries[index]
        guard value.occurrences.contains(where: { $0.id == occurrenceID }) else {
            throw PodcastMusicError.invalid("This episode reference no longer exists")
        }
        guard value.occurrences.count > 1 else {
            throw PodcastMusicError.invalid("Keep at least one episode reference or delete the music discovery")
        }
        value.occurrences.removeAll { $0.id == occurrenceID }
        value.updatedAt = now
        discoveries[index] = value
    }

    public mutating func merge(_ sourceID: UUID, into targetID: UUID, now: Date) throws {
        guard sourceID != targetID else {
            throw PodcastMusicError.invalid("Choose two different music discoveries")
        }
        let sourceIndex = try index(sourceID)
        let targetIndex = try index(targetID)
        let source = discoveries[sourceIndex]
        var target = discoveries[targetIndex]
        if target.title.isEmpty { target.title = source.title }
        if target.artist.isEmpty { target.artist = source.artist }
        if target.genre.isEmpty { target.genre = source.genre }
        if target.collection.isEmpty { target.collection = source.collection }
        if target.localTrackID == nil { target.localTrackID = source.localTrackID }
        if !source.notes.isEmpty && source.notes != target.notes {
            target.notes = target.notes.isEmpty ? source.notes : target.notes + "\n" + source.notes
        }
        target.favorite = target.favorite || source.favorite
        if target.status == .unidentified && !target.title.isEmpty {
            target.status = .identified
        }
        for occurrence in source.occurrences {
            if !target.occurrences.contains(where: { $0.trackID == occurrence.trackID && abs($0.timestamp - occurrence.timestamp) < 2 }) {
                var reference = occurrence
                if target.occurrences.contains(where: { $0.id == occurrence.id }) {
                    reference = PodcastGlossarySource(trackID: occurrence.trackID, episodeTitle: occurrence.episodeTitle, show: occurrence.show, timestamp: occurrence.timestamp)
                }
                target.occurrences.append(reference)
            }
        }
        var next = self
        next.discoveries.remove(at: sourceIndex)
        try next.save(target, now: now)
        self = next
    }

    public mutating func setStatus(_ status: PodcastMusicStatus, for id: UUID, now: Date) throws {
        let index = try index(id)
        var value = discoveries[index]
        value.status = status
        value.updatedAt = now
        try value.validate()
        discoveries[index] = value
    }

    public mutating func toggleFavorite(_ id: UUID, now: Date) throws {
        let index = try index(id)
        discoveries[index].favorite.toggle()
        discoveries[index].updatedAt = now
    }

    public mutating func remove(_ id: UUID) throws {
        discoveries.remove(at: try index(id))
    }

    public func filtered(_ filter: PodcastMusicFilter) -> [PodcastMusicDiscovery] {
        let words = PodcastGlossaryText.key(filter.query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return discoveries.filter { item in
            if let status = filter.status, item.status != status { return false }
            if let genre = filter.genre, PodcastGlossaryText.key(item.genre) != PodcastGlossaryText.key(genre) { return false }
            if let collection = filter.collection, PodcastGlossaryText.key(item.collection) != PodcastGlossaryText.key(collection) { return false }
            if filter.favoritesOnly && !item.favorite { return false }
            if let episode = filter.currentEpisode, !item.occurrences.contains(where: { $0.trackID == episode }) { return false }
            let text = PodcastGlossaryText.key(
                ([item.displayTitle, item.artist, item.genre, item.notes, item.collection] +
                 item.occurrences.flatMap { [$0.episodeTitle, $0.show] }).joined(separator: "\n")
            )
            return words.allSatisfy { text.contains($0) }
        }.sorted { left, right in
            switch filter.sort {
            case .recent:
                if left.updatedAt != right.updatedAt { return left.updatedAt > right.updatedAt }
            case .title:
                let order = left.displayTitle.localizedCaseInsensitiveCompare(right.displayTitle)
                if order != .orderedSame { return order == .orderedAscending }
            case .artist:
                let order = left.artist.localizedCaseInsensitiveCompare(right.artist)
                if order != .orderedSame { return order == .orderedAscending }
            case .occurrences:
                if left.occurrences.count != right.occurrences.count {
                    return left.occurrences.count > right.occurrences.count
                }
            }
            return left.id.uuidString < right.id.uuidString
        }
    }

    public static func localMatches(for discovery: PodcastMusicDiscovery, tracks: [AudioTrack]) -> [AudioTrack] {
        let title = PodcastGlossaryText.key(discovery.title)
        guard !title.isEmpty else { return [] }
        let artist = PodcastGlossaryText.key(discovery.artist)
        return tracks.filter { track in
            guard track.kind == .music, PodcastGlossaryText.key(track.title) == title else { return false }
            return artist.isEmpty || PodcastGlossaryText.key(track.artist ?? "") == artist
        }
    }

    public static func playlist(_ discoveries: [PodcastMusicDiscovery], tracks: [AudioTrack]) -> PodcastMusicPlaylist {
        var lines = ["#EXTM3U"]
        var included = 0
        var skipped = 0
        var seen: Set<UUID> = []
        for discovery in discoveries {
            guard let id = discovery.localTrackID,
                  let track = tracks.first(where: { $0.id == id }),
                  track.url.isFileURL,
                  track.url.path.rangeOfCharacter(from: .newlines) == nil else {
                skipped += 1
                continue
            }
            if !seen.insert(track.id).inserted { continue }
            let label = [discovery.artist, discovery.displayTitle]
                .filter { !$0.isEmpty }
                .joined(separator: " - ")
                .components(separatedBy: .newlines)
                .joined(separator: " ")
            let duration = track.duration < Double(Int32.max) ? Int(track.duration) : -1
            lines.append("#EXTINF:\(duration),\(label)")
            lines.append(track.url.path)
            included += 1
        }
        return PodcastMusicPlaylist(content: lines.joined(separator: "\n") + "\n", included: included, skipped: skipped)
    }

    public static func csv(_ discoveries: [PodcastMusicDiscovery]) -> String {
        var rows = [["Title", "Artist", "Genre", "Collection", "Status", "Favorite", "Notes", "Episodes"]]
        for item in discoveries {
            rows.append([
                item.displayTitle, item.artist, item.genre, item.collection,
                item.status.title, item.favorite ? "Yes" : "No", item.notes,
                item.occurrences.map { $0.episodeTitle + " @ " + PodcastGlossaryText.timestamp($0.timestamp) }.joined(separator: "; ")
            ])
        }
        return rows.map { $0.map(PodcastGlossaryText.csv).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    public static func markdown(_ discoveries: [PodcastMusicDiscovery]) -> String {
        var lines = ["# Music Discovered in Podcasts", ""]
        for item in discoveries {
            let heading = item.artist.isEmpty ? item.displayTitle : item.displayTitle + " — " + item.artist
            lines.append("## " + PodcastGlossaryText.markdown(heading.components(separatedBy: .newlines).joined(separator: " ")))
            lines.append("")
            lines.append("Status: " + item.status.title)
            if !item.genre.isEmpty { lines.append("Genre: " + PodcastGlossaryText.markdown(item.genre)) }
            if !item.collection.isEmpty { lines.append("Collection: " + PodcastGlossaryText.markdown(item.collection)) }
            lines.append("")
            if !item.notes.isEmpty {
                lines.append(PodcastGlossaryText.markdown(item.notes))
                lines.append("")
            }
            for occurrence in item.occurrences {
                lines.append("- " + PodcastGlossaryText.markdown(occurrence.episodeTitle) + " at " + PodcastGlossaryText.timestamp(occurrence.timestamp))
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
