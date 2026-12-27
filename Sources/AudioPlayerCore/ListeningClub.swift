import Foundation

public struct ListeningClubMember: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String

    public init(name: String) {
        self.id = UUID()
        self.name = name
    }
}

public struct ListeningClubEpisode: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var audio: AudioToolSegment
    public var nominatedBy: UUID?
    public var voters: [UUID]
    public var scheduled: Bool
    public var archived: Bool

    public init(audio: AudioToolSegment, nominatedBy: UUID?) {
        self.id = UUID()
        self.audio = audio
        self.nominatedBy = nominatedBy
        self.voters = []
        self.scheduled = false
        self.archived = false
    }
}

public struct ListeningClubProgress: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var memberID: UUID
    public var episodeID: UUID
    public var position: TimeInterval
    public var furthest: TimeInterval
    public var completed: Bool
    public var rating: Int

    public init(memberID: UUID, episode: ListeningClubEpisode) {
        self.id = UUID()
        self.memberID = memberID
        self.episodeID = episode.id
        self.position = episode.audio.start
        self.furthest = episode.audio.start
        self.completed = false
        self.rating = 0
    }
}

public struct ListeningClubComment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var episodeID: UUID
    public var memberID: UUID
    public var time: TimeInterval
    public var text: String
    public var createdAt: Date
    public var replyTo: UUID?

    public init(episodeID: UUID, memberID: UUID, time: TimeInterval, text: String, replyTo: UUID? = nil) {
        self.id = UUID()
        self.episodeID = episodeID
        self.memberID = memberID
        self.time = time
        self.text = text
        self.createdAt = Date()
        self.replyTo = replyTo
    }
}

public struct ListeningClubMeeting: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var episodeID: UUID
    public var date: Date
    public var agenda: String
    public var attendees: [UUID]

    public init(episodeID: UUID, date: Date, agenda: String) {
        self.id = UUID()
        self.episodeID = episodeID
        self.date = date
        self.agenda = agenda
        self.attendees = []
    }
}

public struct ListeningClub: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var members: [ListeningClubMember]
    public var episodes: [ListeningClubEpisode]
    public var progress: [ListeningClubProgress]
    public var comments: [ListeningClubComment]
    public var meetings: [ListeningClubMeeting]
    public var activeMemberID: UUID?
    public var selectedEpisodeID: UUID?
    public var hideSpoilers: Bool

    public init(name: String, firstMember: String) throws {
        self.id = UUID()
        self.name = try AudioToolText.name(name, label: "club name")
        let member = ListeningClubMember(name: try AudioToolText.name(firstMember, label: "member name", limit: 80))
        self.members = [member]
        self.episodes = []
        self.progress = []
        self.comments = []
        self.meetings = []
        self.activeMemberID = member.id
        self.selectedEpisodeID = nil
        self.hideSpoilers = true
    }

    public func episode(_ id: UUID?) -> ListeningClubEpisode? {
        guard let id else { return nil }
        return episodes.first(where: { $0.id == id })
    }

    public func memberName(_ id: UUID?) -> String {
        members.first(where: { $0.id == id })?.name ?? "Former member"
    }

    public func listeningProgress(member: UUID?, episode: UUID) -> ListeningClubProgress? {
        guard let member else { return nil }
        return progress.first(where: { $0.memberID == member && $0.episodeID == episode })
    }

    public var rankedNominations: [ListeningClubEpisode] {
        episodes.enumerated().filter { !$0.element.scheduled && !$0.element.archived }
            .sorted { left, right in
                if left.element.voters.count != right.element.voters.count {
                    return left.element.voters.count > right.element.voters.count
                }
                return left.offset < right.offset
            }.map(\.element)
    }

    public var currentEpisode: ListeningClubEpisode? {
        episodes.first(where: { $0.scheduled && !$0.archived })
    }

    public func completedCount(_ episodeID: UUID) -> Int {
        progress.filter { $0.episodeID == episodeID && $0.completed }.count
    }

    public func averageRating(_ episodeID: UUID) -> Double? {
        let ratings = progress.filter { $0.episodeID == episodeID && $0.rating > 0 }.map(\.rating)
        guard !ratings.isEmpty else { return nil }
        return Double(ratings.reduce(0, +)) / Double(ratings.count)
    }

    public func validate() throws {
        _ = try AudioToolText.name(name, label: "club name")
        guard (1...30).contains(members.count) else {
            throw AudioToolError.invalid("A listening club needs 1 to 30 members")
        }
        guard episodes.count <= 200, comments.count <= 2000, meetings.count <= 200 else {
            throw AudioToolError.invalid("This listening club has reached its storage limit")
        }
        let memberIDs = Set(members.map(\.id))
        let episodeIDs = Set(episodes.map(\.id))
        guard memberIDs.count == members.count, episodeIDs.count == episodes.count,
              Set(progress.map(\.id)).count == progress.count,
              Set(comments.map(\.id)).count == comments.count,
              Set(meetings.map(\.id)).count == meetings.count else {
            throw AudioToolError.invalid("The listening club contains duplicate identifiers")
        }
        var names = Set<String>()
        for member in members {
            let name = try AudioToolText.name(member.name, label: "member name", limit: 80)
            guard names.insert(name.lowercased()).inserted else {
                throw AudioToolError.invalid("Each club member needs a different name")
            }
        }
        guard let activeMemberID, memberIDs.contains(activeMemberID) else {
            throw AudioToolError.invalid("Choose an active club member")
        }
        if let selectedEpisodeID, !episodeIDs.contains(selectedEpisodeID) {
            throw AudioToolError.invalid("The selected episode no longer exists")
        }
        guard episodes.filter({ $0.scheduled && !$0.archived }).count <= 1 else {
            throw AudioToolError.invalid("Only one episode can be the current club selection")
        }
        guard Set(episodes.map { $0.audio.trackID }).count == episodes.count else {
            throw AudioToolError.invalid("This recording is already in the club")
        }
        for episode in episodes {
            try episode.audio.validate()
            guard Set(episode.voters).count == episode.voters.count,
                  episode.voters.allSatisfy({ memberIDs.contains($0) }) else {
                throw AudioToolError.invalid("An episode contains invalid votes")
            }
            if let nominatedBy = episode.nominatedBy, !memberIDs.contains(nominatedBy) {
                throw AudioToolError.invalid("An episode refers to a missing member")
            }
        }
        var pairs = Set<String>()
        for value in progress {
            guard memberIDs.contains(value.memberID), let episode = episode(value.episodeID) else {
                throw AudioToolError.invalid("Listening progress refers to a missing member or episode")
            }
            let key = value.memberID.uuidString + value.episodeID.uuidString
            guard pairs.insert(key).inserted else {
                throw AudioToolError.invalid("A member has duplicate progress for an episode")
            }
            guard value.position.isFinite, value.furthest.isFinite,
                  value.position >= episode.audio.start, value.position <= episode.audio.end,
                  value.furthest >= episode.audio.start, value.furthest <= episode.audio.end,
                  (0...5).contains(value.rating) else {
                throw AudioToolError.invalid("A member's listening progress is invalid")
            }
        }
        let commentByID = Dictionary(uniqueKeysWithValues: comments.map { ($0.id, $0) })
        for comment in comments {
            guard memberIDs.contains(comment.memberID), let episode = episode(comment.episodeID) else {
                throw AudioToolError.invalid("A discussion comment refers to a missing member or episode")
            }
            _ = try AudioToolText.name(comment.text, label: "comment", limit: 4000)
            guard comment.time.isFinite, comment.time >= episode.audio.start,
                  comment.time <= episode.audio.end else {
                throw AudioToolError.invalid("A discussion comment is outside its episode")
            }
            if let parentID = comment.replyTo {
                guard let parent = commentByID[parentID], parent.id != comment.id,
                      parent.episodeID == comment.episodeID, parent.replyTo == nil else {
                    throw AudioToolError.invalid("A discussion reply refers to an invalid comment")
                }
            }
        }
        for meeting in meetings {
            guard episodeIDs.contains(meeting.episodeID), meeting.date.timeIntervalSinceReferenceDate.isFinite else {
                throw AudioToolError.invalid("A meeting refers to a missing episode or has an invalid date")
            }
            guard meeting.agenda.count <= 4000 else {
                throw AudioToolError.invalid("Enter a meeting agenda of up to 4,000 characters")
            }
            guard Set(meeting.attendees).count == meeting.attendees.count,
                  meeting.attendees.allSatisfy({ memberIDs.contains($0) }) else {
                throw AudioToolError.invalid("A meeting contains invalid attendees")
            }
        }
    }

    private func requireMember() throws -> UUID {
        guard let activeMemberID, members.contains(where: { $0.id == activeMemberID }) else {
            throw AudioToolError.invalid("Choose an active club member")
        }
        return activeMemberID
    }

    private func episodeIndex(_ id: UUID) throws -> Int {
        guard let i = episodes.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This episode no longer exists")
        }
        return i
    }

    public mutating func addMember(_ name: String) throws {
        let value = try AudioToolText.name(name, label: "member name", limit: 80)
        guard members.count < 30 else {
            throw AudioToolError.invalid("A listening club can have up to 30 members")
        }
        guard !members.contains(where: { $0.name.lowercased() == value.lowercased() }) else {
            throw AudioToolError.invalid("A member with this name already exists")
        }
        members.append(ListeningClubMember(name: value))
    }

    public mutating func renameMember(_ id: UUID, to name: String) throws {
        let value = try AudioToolText.name(name, label: "member name", limit: 80)
        guard let i = members.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This member no longer exists")
        }
        guard !members.contains(where: { $0.id != id && $0.name.lowercased() == value.lowercased() }) else {
            throw AudioToolError.invalid("A member with this name already exists")
        }
        members[i].name = value
    }

    public mutating func removeMember(_ id: UUID) throws {
        guard members.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This member no longer exists")
        }
        guard members.count > 1 else {
            throw AudioToolError.invalid("Keep at least one member in the club")
        }
        members.removeAll { $0.id == id }
        progress.removeAll { $0.memberID == id }
        let removedComments = Set(comments.filter { $0.memberID == id }.map(\.id))
        comments.removeAll { removedComments.contains($0.id) || ($0.replyTo.map { removedComments.contains($0) } ?? false) }
        for i in episodes.indices {
            episodes[i].voters.removeAll { $0 == id }
            if episodes[i].nominatedBy == id { episodes[i].nominatedBy = nil }
        }
        for i in meetings.indices {
            meetings[i].attendees.removeAll { $0 == id }
        }
        if activeMemberID == id { activeMemberID = members.first?.id }
    }

    @discardableResult
    public mutating func nominate(_ track: AudioTrack) throws -> UUID {
        let member = try requireMember()
        guard episodes.count < 200 else {
            throw AudioToolError.invalid("A listening club can contain up to 200 episodes")
        }
        guard !episodes.contains(where: { $0.audio.trackID == track.id }) else {
            throw AudioToolError.invalid("This recording is already in the club")
        }
        let audio = AudioToolSegment(track: track)
        try audio.validate()
        let episode = ListeningClubEpisode(audio: audio, nominatedBy: member)
        episodes.append(episode)
        if selectedEpisodeID == nil { selectedEpisodeID = episode.id }
        return episode.id
    }

    public mutating func toggleVote(_ episodeID: UUID) throws {
        let member = try requireMember()
        let i = try episodeIndex(episodeID)
        guard !episodes[i].scheduled && !episodes[i].archived else {
            throw AudioToolError.invalid("Voting is closed for this episode")
        }
        if episodes[i].voters.contains(member) {
            episodes[i].voters.removeAll { $0 == member }
        } else {
            episodes[i].voters.append(member)
        }
    }

    @discardableResult
    public mutating func chooseNextEpisode(_ episodeID: UUID? = nil) throws -> UUID {
        let chosen: UUID
        if let episodeID {
            chosen = episodeID
        } else {
            guard let first = rankedNominations.first else {
                throw AudioToolError.invalid("Nominate an episode before choosing the next one")
            }
            chosen = first.id
        }
        let i = try episodeIndex(chosen)
        guard !episodes[i].archived, !episodes[i].scheduled else {
            throw AudioToolError.invalid("Choose an episode that is still nominated")
        }
        for j in episodes.indices where episodes[j].scheduled && !episodes[j].archived {
            episodes[j].archived = true
        }
        episodes[i].scheduled = true
        selectedEpisodeID = chosen
        return chosen
    }

    public mutating func archive(_ episodeID: UUID) throws {
        let i = try episodeIndex(episodeID)
        episodes[i].archived = true
    }

    public mutating func restoreEpisode(_ episodeID: UUID) throws {
        let i = try episodeIndex(episodeID)
        guard episodes[i].archived else { return }
        episodes[i].archived = false
        episodes[i].scheduled = false
    }

    public mutating func removeEpisode(_ episodeID: UUID) throws {
        let i = try episodeIndex(episodeID)
        episodes.remove(at: i)
        progress.removeAll { $0.episodeID == episodeID }
        comments.removeAll { $0.episodeID == episodeID }
        meetings.removeAll { $0.episodeID == episodeID }
        if selectedEpisodeID == episodeID { selectedEpisodeID = episodes.first?.id }
    }

    public mutating func replaceAudio(_ episodeID: UUID, with track: AudioTrack) throws {
        let i = try episodeIndex(episodeID)
        let old = episodes[i].audio
        guard !episodes.contains(where: { $0.id != episodeID && $0.audio.trackID == track.id }) else {
            throw AudioToolError.invalid("This recording is already in the club")
        }
        let replacement = AudioToolSegment(track: track, start: old.start, end: old.end)
        _ = try replacement.validate(in: [track])
        episodes[i].audio = replacement
    }

    public mutating func updateProgress(member: UUID, episode episodeID: UUID, time: TimeInterval,
                                        completed: Bool = false, advanceFurthest: Bool = true) throws {
        guard members.contains(where: { $0.id == member }), let episode = episode(episodeID) else {
            throw AudioToolError.invalid("This member or episode no longer exists")
        }
        guard time.isFinite else {
            throw AudioToolError.invalid("The current playback time is unavailable")
        }
        let clamped = min(episode.audio.end, max(episode.audio.start, time))
        var value = listeningProgress(member: member, episode: episodeID) ??
            ListeningClubProgress(memberID: member, episode: episode)
        value.position = clamped
        if advanceFurthest { value.furthest = max(value.furthest, clamped) }
        if completed {
            value.completed = true
            value.furthest = episode.audio.end
        }
        if let i = progress.firstIndex(where: { $0.id == value.id }) {
            progress[i] = value
        } else {
            progress.append(value)
        }
    }

    public mutating func rate(_ episodeID: UUID, rating: Int) throws {
        let member = try requireMember()
        guard (0...5).contains(rating) else {
            throw AudioToolError.invalid("Choose a rating from 0 to 5")
        }
        guard let i = progress.firstIndex(where: { $0.memberID == member && $0.episodeID == episodeID }),
              progress[i].completed else {
            throw AudioToolError.invalid("Finish the episode before rating it")
        }
        progress[i].rating = rating
    }

    public mutating func addComment(_ episodeID: UUID, time: TimeInterval, text: String,
                                    replyTo: UUID? = nil) throws {
        let member = try requireMember()
        guard let episode = episode(episodeID) else {
            throw AudioToolError.invalid("This episode no longer exists")
        }
        guard comments.count < 2000 else {
            throw AudioToolError.invalid("This club has reached its comment limit")
        }
        let value = try AudioToolText.name(text, label: "comment", limit: 4000)
        guard time.isFinite, time >= episode.audio.start, time <= episode.audio.end else {
            throw AudioToolError.invalid("Choose a comment time inside the episode")
        }
        var commentTime = time
        if let replyTo {
            guard let parent = comments.first(where: { $0.id == replyTo }),
                  parent.episodeID == episodeID, parent.replyTo == nil else {
                throw AudioToolError.invalid("Choose a discussion comment to reply to")
            }
            commentTime = parent.time
        }
        comments.append(ListeningClubComment(episodeID: episodeID, memberID: member, time: commentTime,
                                              text: value, replyTo: replyTo))
    }

    public mutating func editComment(_ id: UUID, text: String) throws {
        let member = try requireMember()
        guard let i = comments.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This comment no longer exists")
        }
        guard comments[i].memberID == member else {
            throw AudioToolError.invalid("Only the comment's author can edit it")
        }
        comments[i].text = try AudioToolText.name(text, label: "comment", limit: 4000)
    }

    public mutating func deleteComment(_ id: UUID) throws {
        let member = try requireMember()
        guard let comment = comments.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This comment no longer exists")
        }
        guard comment.memberID == member else {
            throw AudioToolError.invalid("Only the comment's author can delete it")
        }
        comments.removeAll { $0.id == id || $0.replyTo == id }
    }

    public func visibleComments(for episodeID: UUID, reveal: Bool = false) -> [ListeningClubComment] {
        let value = listeningProgress(member: activeMemberID, episode: episodeID)
        return comments.filter { comment in
            guard comment.episodeID == episodeID else { return false }
            if reveal || !hideSpoilers || comment.memberID == activeMemberID || value?.completed == true {
                return true
            }
            guard let value else { return false }
            return comment.time <= value.furthest
        }.sorted {
            if $0.time != $1.time { return $0.time < $1.time }
            return $0.createdAt < $1.createdAt
        }
    }

    public mutating func saveMeeting(_ meeting: ListeningClubMeeting) throws {
        guard episode(meeting.episodeID) != nil else {
            throw AudioToolError.invalid("Choose an episode for the meeting")
        }
        var value = meeting
        value.agenda = AudioToolText.clean(value.agenda)
        guard value.agenda.count <= 4000, value.date.timeIntervalSinceReferenceDate.isFinite else {
            throw AudioToolError.invalid("Enter a valid meeting date and an agenda of up to 4,000 characters")
        }
        if let i = meetings.firstIndex(where: { $0.id == value.id }) {
            meetings[i] = value
        } else {
            guard meetings.count < 200 else {
                throw AudioToolError.invalid("This club has reached its meeting limit")
            }
            meetings.append(value)
        }
    }

    public mutating func toggleAttendance(_ meetingID: UUID) throws {
        let member = try requireMember()
        guard let i = meetings.firstIndex(where: { $0.id == meetingID }) else {
            throw AudioToolError.invalid("This meeting no longer exists")
        }
        if meetings[i].attendees.contains(member) {
            meetings[i].attendees.removeAll { $0 == member }
        } else {
            meetings[i].attendees.append(member)
        }
    }

    public func report(reveal: Bool = false) -> String {
        var lines = [name, "Members: \(members.map(\.name).joined(separator: ", "))"]
        for episode in episodes {
            lines.append("")
            lines.append(episode.audio.sourceTitle)
            lines.append("\(completedCount(episode.id)) of \(members.count) members finished")
            if let rating = averageRating(episode.id) {
                lines.append(String(format: "Average rating: %.1f of 5", rating))
            }
            let visible = visibleComments(for: episode.id, reveal: reveal)
            for comment in visible {
                let prefix = comment.replyTo == nil ? "" : "Reply: "
                lines.append("\(AudioToolText.format(comment.time)) \(memberName(comment.memberID)): \(prefix)\(comment.text)")
            }
            let hidden = comments.filter { $0.episodeID == episode.id }.count - visible.count
            if hidden > 0 { lines.append("\(hidden) comments hidden to avoid spoilers") }
            for meeting in meetings.filter({ $0.episodeID == episode.id }).sorted(by: { $0.date < $1.date }) {
                lines.append("Meeting: \(ISO8601DateFormatter().string(from: meeting.date))")
                if !meeting.agenda.isEmpty { lines.append(meeting.agenda) }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public struct ListeningClubState: StudyPersistedState {
    public var clubs: [ListeningClub] = []
    public var selectedID: UUID?

    public init() {}

    public var selected: ListeningClub? {
        clubs.first(where: { $0.id == selectedID })
    }

    public func validate() throws {
        guard clubs.count <= 50 else {
            throw AudioToolError.invalid("You can save up to 50 listening clubs")
        }
        guard Set(clubs.map(\.id)).count == clubs.count else {
            throw AudioToolError.invalid("Saved listening clubs contain duplicate identifiers")
        }
        if let selectedID, !clubs.contains(where: { $0.id == selectedID }) {
            throw AudioToolError.invalid("The selected listening club no longer exists")
        }
        for club in clubs { try club.validate() }
    }
}
