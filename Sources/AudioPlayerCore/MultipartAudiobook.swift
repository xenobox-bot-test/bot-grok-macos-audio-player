import Foundation

public struct AudiobookPart: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var audio: AudioToolSegment

    public init(title: String, audio: AudioToolSegment) {
        self.id = UUID()
        self.title = title
        self.audio = audio
    }
}

public struct AudiobookBookmark: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var partID: UUID
    public var time: TimeInterval
    public var title: String
    public var note: String

    public init(partID: UUID, time: TimeInterval, title: String, note: String = "") {
        self.id = UUID()
        self.partID = partID
        self.time = time
        self.title = title
        self.note = note
    }
}

public struct AudiobookLocation: Equatable, Sendable {
    public let index: Int
    public let time: TimeInterval
}

public struct AudiobookSession: Equatable, Identifiable, Sendable {
    public let id: Int
    public let start: TimeInterval
    public let end: TimeInterval
    public let listeningTime: TimeInterval
}

public struct MultipartAudiobook: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var author: String
    public var parts: [AudiobookPart]
    public var bookmarks: [AudiobookBookmark]
    public var currentPartID: UUID?
    public var position: TimeInterval
    public var finished: Bool
    public var stopAtEndOfPart: Bool

    public init(name: String, author: String = "", tracks: [AudioTrack]) throws {
        self.id = UUID()
        self.name = try AudioToolText.name(name, label: "audiobook name")
        self.author = AudioToolText.clean(author)
        self.parts = tracks.map { AudiobookPart(title: String($0.title.prefix(200)), audio: AudioToolSegment(track: $0)) }
        self.bookmarks = []
        self.currentPartID = parts.first?.id
        self.position = parts.first?.audio.start ?? 0
        self.finished = false
        self.stopAtEndOfPart = false
        try validate()
    }

    public var duration: TimeInterval {
        parts.reduce(0) { $0 + $1.audio.duration }
    }

    public var currentIndex: Int? {
        parts.firstIndex(where: { $0.id == currentPartID })
    }

    public var currentPart: AudiobookPart? {
        currentIndex.map { parts[$0] }
    }

    public var remaining: TimeInterval {
        max(0, duration - globalPosition)
    }

    public var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, globalPosition / duration))
    }

    public var globalPosition: TimeInterval {
        if finished { return duration }
        guard let index = currentIndex else { return 0 }
        return offset(of: index) + position - parts[index].audio.start
    }

    public func offset(of index: Int) -> TimeInterval {
        parts.prefix(max(0, index)).reduce(0) { $0 + $1.audio.duration }
    }

    public func index(of partID: UUID) throws -> Int {
        guard let index = parts.firstIndex(where: { $0.id == partID }) else {
            throw AudioToolError.invalid("This audiobook part no longer exists")
        }
        return index
    }

    public func validate() throws {
        guard try AudioToolText.name(name, label: "audiobook name") == name else {
            throw AudioToolError.invalid("The audiobook name contains extra spaces")
        }
        guard author.count <= 200 else {
            throw AudioToolError.invalid("Enter an author of up to 200 characters")
        }
        guard parts.count <= 500, bookmarks.count <= 1000 else {
            throw AudioToolError.invalid("An audiobook can contain up to 500 parts and 1,000 bookmarks")
        }
        guard Set(parts.map(\.id)).count == parts.count,
              Set(bookmarks.map(\.id)).count == bookmarks.count else {
            throw AudioToolError.invalid("The audiobook contains duplicate identifiers")
        }
        for part in parts {
            _ = try AudioToolText.name(part.title, label: "part title")
            try part.audio.validate()
        }
        guard duration <= 10_000_000 else {
            throw AudioToolError.invalid("The audiobook is too long")
        }
        if parts.isEmpty {
            guard currentPartID == nil, position == 0, !finished, bookmarks.isEmpty else {
                throw AudioToolError.invalid("The empty audiobook has inconsistent progress")
            }
        } else {
            guard let part = currentPart, position.isFinite,
                  position >= part.audio.start, position <= part.audio.end else {
                throw AudioToolError.invalid("The saved audiobook position is outside its part")
            }
            if finished {
                guard currentIndex == parts.count - 1, position == part.audio.end else {
                    throw AudioToolError.invalid("The finished audiobook has inconsistent progress")
                }
            }
        }
        for bookmark in bookmarks {
            let part = parts[try index(of: bookmark.partID)]
            _ = try AudioToolText.name(bookmark.title, label: "bookmark title")
            guard bookmark.note.count <= 4000 else {
                throw AudioToolError.invalid("Enter a bookmark note of up to 4,000 characters")
            }
            guard bookmark.time.isFinite, bookmark.time >= part.audio.start,
                  bookmark.time <= part.audio.end else {
                throw AudioToolError.invalid("The bookmark \(bookmark.title) is outside its audiobook part")
            }
        }
    }

    public func locate(_ global: TimeInterval) throws -> AudiobookLocation {
        guard !parts.isEmpty else {
            throw AudioToolError.invalid("Add audio to this audiobook first")
        }
        guard global.isFinite, global >= 0, global <= duration + 0.001 else {
            throw AudioToolError.invalid("Choose a position inside the audiobook")
        }
        var remainingTime = min(global, duration)
        for (index, part) in parts.enumerated() {
            if remainingTime < part.audio.duration {
                return AudiobookLocation(index: index, time: part.audio.start + remainingTime)
            }
            remainingTime -= part.audio.duration
        }
        let last = parts.count - 1
        return AudiobookLocation(index: last, time: parts[last].audio.end)
    }

    public mutating func seek(global: TimeInterval) throws {
        let location = try locate(global)
        finished = global >= duration - 0.000001
        if finished {
            currentPartID = parts[parts.count - 1].id
            position = parts[parts.count - 1].audio.end
        } else {
            currentPartID = parts[location.index].id
            position = location.time
        }
    }

    public mutating func updatePosition(_ time: TimeInterval) {
        guard let part = currentPart, time.isFinite else { return }
        position = min(part.audio.end, max(part.audio.start, time))
        finished = false
    }

    public mutating func completeCurrentPart() throws {
        guard let index = currentIndex else {
            throw AudioToolError.invalid("Add audio to this audiobook first")
        }
        if index + 1 < parts.count {
            currentPartID = parts[index + 1].id
            position = parts[index + 1].audio.start
            finished = false
        } else {
            position = parts[index].audio.end
            finished = true
        }
    }

    public mutating func append(_ tracks: [AudioTrack]) throws {
        guard !tracks.isEmpty else {
            throw AudioToolError.invalid("Choose audio to add")
        }
        guard parts.count + tracks.count <= 500 else {
            throw AudioToolError.invalid("An audiobook can contain up to 500 parts")
        }
        for track in tracks {
            try AudioToolSegment(track: track).validate()
        }
        let added = tracks.map {
            AudiobookPart(title: String($0.title.prefix(200)), audio: AudioToolSegment(track: $0))
        }
        parts.append(contentsOf: added)
        if currentPartID == nil || finished {
            currentPartID = added[0].id
            position = added[0].audio.start
            finished = false
        }
    }

    public mutating func move(_ partID: UUID, by delta: Int) throws {
        let source = try index(of: partID)
        let destination = source + delta
        guard parts.indices.contains(destination), destination != source else {
            throw AudioToolError.invalid("This part cannot move further")
        }
        let part = parts.remove(at: source)
        parts.insert(part, at: destination)
        reconcileFinished()
    }

    public mutating func sortNaturally() {
        parts = parts.enumerated().sorted { left, right in
            let order = left.element.title.localizedStandardCompare(right.element.title)
            return order == .orderedSame ? left.offset < right.offset : order == .orderedAscending
        }.map(\.element)
        reconcileFinished()
    }

    public mutating func remove(_ partID: UUID) throws {
        let removed = try index(of: partID)
        parts.remove(at: removed)
        bookmarks.removeAll { $0.partID == partID }
        if parts.isEmpty {
            currentPartID = nil
            position = 0
            finished = false
        } else if currentPartID == partID {
            if removed < parts.count {
                currentPartID = parts[removed].id
                position = parts[removed].audio.start
                finished = false
            } else {
                currentPartID = parts[parts.count - 1].id
                position = parts[parts.count - 1].audio.end
                finished = true
            }
        } else {
            reconcileFinished()
        }
    }

    public mutating func trim(_ partID: UUID, title: String, start: TimeInterval, end: TimeInterval) throws {
        let i = try index(of: partID)
        let cleaned = try AudioToolText.name(title, label: "part title")
        var audio = parts[i].audio
        audio.start = start
        audio.end = end
        try audio.validate()
        let outside = bookmarks.filter { $0.partID == partID && ($0.time < start || $0.time > end) }
        guard outside.isEmpty else {
            throw AudioToolError.invalid("Move or delete bookmarks outside the new range first: \(outside.map(\.title).joined(separator: ", "))")
        }
        parts[i].title = cleaned
        parts[i].audio = audio
        if currentPartID == partID {
            position = min(end, max(start, position))
            reconcileFinished()
            if i == parts.count - 1 && position == end {
                finished = true
            }
        }
    }

    public mutating func split(_ partID: UUID, at time: TimeInterval, secondTitle: String) throws {
        let i = try index(of: partID)
        let title = try AudioToolText.name(secondTitle, label: "part title")
        guard parts.count < 500 else {
            throw AudioToolError.invalid("An audiobook can contain up to 500 parts")
        }
        let original = parts[i]
        guard time.isFinite, time - original.audio.start >= 0.1,
              original.audio.end - time >= 0.1 else {
            throw AudioToolError.invalid("Split at least 0.1 seconds from either end of the part")
        }
        var secondAudio = original.audio
        secondAudio.start = time
        let second = AudiobookPart(title: title, audio: secondAudio)
        parts[i].audio.end = time
        parts.insert(second, at: i + 1)
        for b in bookmarks.indices where bookmarks[b].partID == partID && bookmarks[b].time >= time {
            bookmarks[b].partID = second.id
        }
        if currentPartID == partID && position >= time {
            currentPartID = second.id
        }
    }

    public mutating func mergeWithNext(_ partID: UUID) throws {
        let i = try index(of: partID)
        guard i + 1 < parts.count else {
            throw AudioToolError.invalid("There is no following part to merge")
        }
        let first = parts[i]
        let second = parts[i + 1]
        guard first.audio.trackID == second.audio.trackID,
              abs(first.audio.end - second.audio.start) < 0.000001 else {
            throw AudioToolError.invalid("Only adjacent continuous sections of the same audio can be merged")
        }
        parts[i].audio.end = second.audio.end
        parts.remove(at: i + 1)
        for b in bookmarks.indices where bookmarks[b].partID == second.id {
            bookmarks[b].partID = first.id
        }
        if currentPartID == second.id {
            currentPartID = first.id
        }
    }

    public mutating func replaceAudio(_ partID: UUID, with track: AudioTrack) throws {
        let i = try index(of: partID)
        let replacement = AudioToolSegment(track: track, start: parts[i].audio.start, end: parts[i].audio.end)
        _ = try replacement.validate(in: [track])
        parts[i].audio = replacement
    }

    public func globalPosition(of bookmark: AudiobookBookmark) -> TimeInterval? {
        guard let i = parts.firstIndex(where: { $0.id == bookmark.partID }) else { return nil }
        return offset(of: i) + bookmark.time - parts[i].audio.start
    }

    public var orderedBookmarks: [AudiobookBookmark] {
        bookmarks.sorted {
            let left = globalPosition(of: $0) ?? 0
            let right = globalPosition(of: $1) ?? 0
            if left == right { return $0.title < $1.title }
            return left < right
        }
    }

    public mutating func saveBookmark(_ bookmark: AudiobookBookmark) throws {
        var value = bookmark
        value.title = try AudioToolText.name(value.title, label: "bookmark title")
        value.note = AudioToolText.clean(value.note)
        if let i = bookmarks.firstIndex(where: { $0.id == value.id }) {
            bookmarks[i] = value
        } else {
            bookmarks.append(value)
        }
        try validate()
    }

    public func sessions(minutes: Double, speed: Double) throws -> [AudiobookSession] {
        guard minutes.isFinite, minutes >= 1, minutes <= 600,
              speed.isFinite, speed >= 0.5, speed <= 3 else {
            throw AudioToolError.invalid("Choose sessions of 1 to 600 minutes and a speed from 0.5 to 3")
        }
        guard !finished, !parts.isEmpty else { return [] }
        let length = minutes * 60 * speed
        let count = Int(ceil(remaining / length))
        guard count <= 500 else {
            throw AudioToolError.invalid("This plan needs more than 500 sessions. Choose longer sessions")
        }
        var result: [AudiobookSession] = []
        var start = globalPosition
        while start < duration - 0.000001 {
            let end = min(duration, start + length)
            result.append(AudiobookSession(id: result.count + 1, start: start, end: end, listeningTime: (end - start) / speed))
            start = end
        }
        return result
    }

    public func report() -> String {
        var lines = [name]
        if !author.isEmpty { lines.append(author) }
        lines.append("\(AudioToolText.format(globalPosition)) of \(AudioToolText.format(duration))")
        lines.append("")
        var elapsed = 0.0
        for (i, part) in parts.enumerated() {
            lines.append("\(i + 1). \(part.title) [\(AudioToolText.format(elapsed))]")
            elapsed += part.audio.duration
        }
        if !bookmarks.isEmpty {
            lines.append("")
            lines.append("Bookmarks")
            for bookmark in orderedBookmarks {
                lines.append("\(AudioToolText.format(globalPosition(of: bookmark) ?? 0)) \(bookmark.title)")
                if !bookmark.note.isEmpty { lines.append(bookmark.note) }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private mutating func reconcileFinished() {
        guard let i = currentIndex else { return }
        if finished {
            finished = i == parts.count - 1 && position == parts[i].audio.end
            if !finished {
                if i + 1 < parts.count {
                    currentPartID = parts[i + 1].id
                    position = parts[i + 1].audio.start
                }
            }
        }
    }
}

public struct MultipartAudiobookState: StudyPersistedState {
    public var books: [MultipartAudiobook] = []
    public var selectedID: UUID?

    public init() {}

    public var selected: MultipartAudiobook? {
        books.first(where: { $0.id == selectedID })
    }

    public func validate() throws {
        guard books.count <= 100 else {
            throw AudioToolError.invalid("You can save up to 100 audiobooks")
        }
        guard Set(books.map(\.id)).count == books.count else {
            throw AudioToolError.invalid("Saved audiobooks contain duplicate identifiers")
        }
        if let selectedID, !books.contains(where: { $0.id == selectedID }) {
            throw AudioToolError.invalid("The selected audiobook no longer exists")
        }
        for book in books { try book.validate() }
    }
}
