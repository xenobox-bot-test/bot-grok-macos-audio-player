import Foundation

public enum ReviewClipTags {
    public static let maximumPerClip = 20
    public static let maximumLength = 40

    public static func normalize(_ input: String) throws -> String {
        var value = input.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix("#") {
            value.removeFirst()
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        value = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        value = value.lowercased(with: Locale(identifier: "en_US_POSIX"))
        guard !value.isEmpty, value.count <= maximumLength else {
            throw ReviewReplayError.invalid("Enter a tag of 1 to 40 characters")
        }
        guard !value.contains(","), !value.contains("，"), !value.contains("、"),
              !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw ReviewReplayError.invalid("Tags cannot contain commas or control characters")
        }
        return value
    }

    public static func normalized(_ input: [String]) throws -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in input {
            let tag = try normalize(item)
            if seen.insert(tag).inserted { result.append(tag) }
        }
        guard result.count <= maximumPerClip else {
            throw ReviewReplayError.invalid("A clip can have up to 20 tags")
        }
        return result
    }

    public static func parse(_ input: String) throws -> [String] {
        let separators = CharacterSet(charactersIn: ",，、").union(.newlines)
        let parts = input.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else {
            throw ReviewReplayError.invalid("Enter at least one tag, separating tags with commas")
        }
        return try normalized(parts)
    }

    static func stored(_ input: [String]) -> [String]? {
        input.isEmpty ? nil : input
    }

    static func display(_ input: [String]?) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in input ?? [] {
            let tag = (try? normalize(item)) ?? item
            if seen.insert(tag).inserted { result.append(tag) }
        }
        return result
    }
}

public enum ReviewTagMatch: String, CaseIterable, Identifiable, Sendable {
    case all = "Match All Tags"
    case any = "Match Any Tag"

    public var id: String { rawValue }
}

public struct ReviewTagSummary: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let count: Int
}

public enum ReviewTagEdit: Equatable, Sendable {
    case add([String])
    case remove([String])
    case replace([String])
}

public extension ReviewReplayClip {
    var clipTags: [String] { ReviewClipTags.display(tags) }
}

public extension ReviewReplayState {
    func reviewTagSummaries() -> [ReviewTagSummary] {
        var counts: [String: Int] = [:]
        for playlist in playlists {
            for clip in playlist.clips {
                for tag in clip.clipTags { counts[tag, default: 0] += 1 }
            }
        }
        return counts.map { ReviewTagSummary(name: $0.key, count: $0.value) }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            if order != .orderedSame { return order == .orderedAscending }
            return $0.name < $1.name
        }
    }

    var hasUnnormalizedClipTags: Bool {
        playlists.contains { playlist in
            playlist.clips.contains { clip in
                guard let tags = clip.tags else { return false }
                return tags != clip.clipTags || tags.isEmpty
            }
        }
    }

    @discardableResult
    mutating func editClipTags(_ edit: ReviewTagEdit, at locations: Set<ReviewAnnotationLocation>) throws -> Int {
        guard !locations.isEmpty else {
            throw ReviewReplayError.invalid("Select at least one clip to change its tags")
        }
        let values: [String]
        switch edit {
        case .add(let tags), .remove(let tags):
            values = try ReviewClipTags.normalized(tags)
            guard !values.isEmpty else {
                throw ReviewReplayError.invalid("Enter at least one tag")
            }
        case .replace(let tags):
            values = try ReviewClipTags.normalized(tags)
        }
        var next = self
        var found = Set<ReviewAnnotationLocation>()
        var changed = 0
        for p in next.playlists.indices {
            for c in next.playlists[p].clips.indices {
                let clip = next.playlists[p].clips[c]
                let location = ReviewAnnotationLocation(playlistID: next.playlists[p].id, clipID: clip.id)
                guard locations.contains(location) else { continue }
                found.insert(location)
                var result: [String]
                switch edit {
                case .add:
                    result = clip.clipTags + values
                case .remove:
                    result = clip.clipTags.filter { !values.contains($0) }
                case .replace:
                    result = values
                }
                do {
                    result = try ReviewClipTags.normalized(result)
                } catch {
                    throw ReviewReplayError.invalid("Could not change tags for \"\(clip.title)\": \(error.localizedDescription)")
                }
                let stored = ReviewClipTags.stored(result)
                if stored != clip.tags {
                    next.playlists[p].clips[c].tags = stored
                    changed += 1
                }
            }
        }
        guard found == locations else {
            throw ReviewReplayError.invalid("Some selected clips are no longer in your review playlists")
        }
        next.reconcileSmartCollectionTags(previous: self)
        try next.validate()
        self = next
        return changed
    }

    @discardableResult
    mutating func renameClipTag(_ old: String, to new: String) throws -> Int {
        let source = try ReviewClipTags.normalize(old)
        let destination = try ReviewClipTags.normalize(new)
        guard reviewTagSummaries().contains(where: { $0.name == source }) else {
            throw ReviewReplayError.invalid("The tag \"\(source)\" no longer exists")
        }
        var next = self
        var changed = 0
        for p in next.playlists.indices {
            for c in next.playlists[p].clips.indices {
                let clip = next.playlists[p].clips[c]
                guard clip.clipTags.contains(source) else { continue }
                let result = try ReviewClipTags.normalized(clip.clipTags.map { $0 == source ? destination : $0 })
                if clip.tags != result {
                    next.playlists[p].clips[c].tags = ReviewClipTags.stored(result)
                    changed += 1
                }
            }
        }
        next.renameSmartCollectionTags(from: source, to: destination)
        next.reconcileSmartCollectionTags(previous: self)
        try next.validate()
        self = next
        return changed
    }

    @discardableResult
    mutating func deleteClipTag(_ tag: String) throws -> Int {
        let source = try ReviewClipTags.normalize(tag)
        let locations = Set(notesLibraryEntries().filter { $0.clip.clipTags.contains(source) }.map(\.id))
        guard !locations.isEmpty else {
            throw ReviewReplayError.invalid("The tag \"\(source)\" no longer exists")
        }
        return try editClipTags(.remove([source]), at: locations)
    }

    @discardableResult
    mutating func normalizeAllClipTags() throws -> Int {
        var next = self
        var changed = 0
        for p in next.playlists.indices {
            for c in next.playlists[p].clips.indices {
                let clip = next.playlists[p].clips[c]
                guard let tags = clip.tags else { continue }
                let result = ReviewClipTags.stored(try ReviewClipTags.normalized(tags))
                if result != clip.tags {
                    next.playlists[p].clips[c].tags = result
                    changed += 1
                }
            }
        }
        try next.validate()
        self = next
        return changed
    }

    @discardableResult
    mutating func createTaggedPlaylist(tag: String, title: String? = nil, at date: Date) throws -> UUID {
        let normalized = try ReviewClipTags.normalize(tag)
        let locations = notesLibraryEntries().filter { $0.clip.clipTags.contains(normalized) }.map(\.id)
        guard !locations.isEmpty else {
            throw ReviewReplayError.invalid("No clips have the tag \"\(normalized)\"")
        }
        return try createNotesPlaylist(
            title: title ?? normalized,
            locations: Set(locations),
            at: date,
            ordered: locations
        )
    }
}
