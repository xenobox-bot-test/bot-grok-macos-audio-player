import Foundation

public enum PodcastActionScope: String, CaseIterable, Identifiable, Sendable {
    case open = "Open Actions"
    case all = "All Actions"
    case todo = "To Do"
    case inProgress = "In Progress"
    case completed = "Completed"
    case dismissed = "Dismissed"

    public var id: String { rawValue }

    public func matches(_ status: PodcastActionStatus) -> Bool {
        switch self {
        case .open: return status.isOpen
        case .all: return true
        case .todo: return status == .todo
        case .inProgress: return status == .inProgress
        case .completed: return status == .completed
        case .dismissed: return status == .dismissed
        }
    }
}

public enum PodcastActionDueFilter: String, CaseIterable, Identifiable, Sendable {
    case any = "Any Due Date"
    case overdue = "Overdue"
    case today = "Due Today"
    case week = "Next 7 Days"
    case unscheduled = "No Due Date"

    public var id: String { rawValue }
}

public enum PodcastActionSort: String, CaseIterable, Identifiable, Sendable {
    case due = "Due Date"
    case priority = "Priority"
    case recent = "Recently Updated"
    case title = "Title"

    public var id: String { rawValue }
}

public enum PodcastActionGrouping: String, CaseIterable, Identifiable, Sendable {
    case due = "Due Date"
    case episode = "Episode"
    case priority = "Priority"
    case status = "Status"
    case none = "No Grouping"

    public var id: String { rawValue }
}

public struct PodcastActionFilter: Equatable, Sendable {
    public var search = ""
    public var scope: PodcastActionScope = .open
    public var due: PodcastActionDueFilter = .any
    public var priority: PodcastActionPriority?
    public var episodeID: UUID?
    public var tag: String?
    public var sort: PodcastActionSort = .due
    public var grouping: PodcastActionGrouping = .due

    public init(scope: PodcastActionScope = .open) {
        self.scope = scope
    }
}

public struct PodcastActionGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public var items: [PodcastActionItem]
}

public struct PodcastActionEpisode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
}

public struct PodcastActionSuggestion: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var item: PodcastActionItem

    public init(id: UUID = UUID(), item: PodcastActionItem) {
        self.id = id
        self.item = item
    }
}

public struct PodcastActionState: StudyPersistedState {
    public var items: [PodcastActionItem] = []

    public init() {}

    public init(items: [PodcastActionItem]) {
        self.items = items
    }

    public func validate() throws {
        guard items.count <= 10_000, Set(items.map(\.id)).count == items.count else {
            throw PodcastActionError.invalid("The saved action list is invalid or contains too many actions")
        }
        for item in items {
            try item.validate()
        }
    }

    public func index(of id: UUID) throws -> Int {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            throw PodcastActionError.invalid("This action no longer exists")
        }
        return index
    }

    public var episodes: [PodcastActionEpisode] {
        var seen = Set<UUID>()
        var result: [PodcastActionEpisode] = []
        for item in items where seen.insert(item.source.trackID).inserted {
            result.append(PodcastActionEpisode(id: item.source.trackID, title: item.source.episodeTitle))
        }
        return result.sorted {
            let order = $0.title.localizedCaseInsensitiveCompare($1.title)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }

    public var tags: [String] {
        PodcastGlossaryText.unique(items.flatMap(\.tags)).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public func containsDuplicate(of item: PodcastActionItem) -> Bool {
        items.contains { existing in
            existing.id != item.id &&
                existing.source.trackID == item.source.trackID &&
                abs(existing.source.timestamp - item.source.timestamp) < 0.5 &&
                PodcastGlossaryText.key(existing.title) == PodcastGlossaryText.key(item.title)
        }
    }

    public mutating func put(_ input: PodcastActionItem, now: Date) throws {
        var item = try input.cleaned()
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            let previous = items[index]
            item.status = previous.status
            item.completedAt = previous.completedAt
            item.nextOccurrenceID = previous.nextOccurrenceID
            if item.repeats == .monthly {
                if previous.due != item.due || previous.repeats != .monthly {
                    item.repeatAnchor = item.due?.day
                } else {
                    item.repeatAnchor = previous.repeatAnchor ?? item.due?.day
                }
            } else {
                item.repeatAnchor = nil
            }
            if item != previous {
                item.updatedAt = now
                items[index] = item
            }
        } else {
            if containsDuplicate(of: item) {
                throw PodcastActionError.invalid("This action is already saved at this episode moment")
            }
            item.repeatAnchor = item.repeats == .monthly ? item.due?.day : nil
            item.updatedAt = now
            items.append(item)
        }
    }

    public mutating func setStatus(
        _ status: PodcastActionStatus,
        for ids: Set<UUID>,
        now: Date,
        calendar: Calendar = .current
    ) throws {
        guard !ids.isEmpty else { throw PodcastActionError.invalid("Select at least one action") }
        for id in ids { _ = try index(of: id) }
        let today = PodcastActionDay(now, calendar: calendar)
        let selected = items.map(\.id).filter { ids.contains($0) }
        for id in selected {
            let i = try index(of: id)
            guard items[i].status != status else { continue }
            items[i].status = status
            items[i].completedAt = status == .completed ? now : nil
            items[i].updatedAt = now
            if status == .completed, items[i].repeats != .never, items[i].nextOccurrenceID == nil {
                guard let next = items[i].nextDue(today: today, calendar: calendar), next.isValid else {
                    throw PodcastActionError.invalid("Could not schedule the next occurrence of this action")
                }
                let current = items[i]
                var following = PodcastActionItem(
                    title: current.title,
                    notes: current.notes,
                    quote: current.quote,
                    source: current.source,
                    priority: current.priority,
                    due: next,
                    repeats: current.repeats,
                    tags: current.tags,
                    steps: current.steps.map { PodcastActionStep(title: $0.title) },
                    createdAt: now
                )
                following.repeatAnchor = current.repeatAnchor
                items[i].nextOccurrenceID = following.id
                items.append(following)
            }
        }
    }

    public mutating func toggleStep(_ stepID: UUID, in id: UUID, now: Date) throws {
        let i = try index(of: id)
        guard let s = items[i].steps.firstIndex(where: { $0.id == stepID }) else {
            throw PodcastActionError.invalid("This step no longer exists")
        }
        guard items[i].status.isOpen else {
            throw PodcastActionError.invalid("Reopen this action before changing its steps")
        }
        items[i].steps[s].done.toggle()
        if items[i].steps[s].done && items[i].status == .todo {
            items[i].status = .inProgress
        }
        items[i].updatedAt = now
    }

    public mutating func postpone(
        _ ids: Set<UUID>,
        days: Int,
        now: Date,
        calendar: Calendar = .current
    ) throws {
        guard (1...365).contains(days) else {
            throw PodcastActionError.invalid("Postpone actions by 1 to 365 days")
        }
        guard !ids.isEmpty else { throw PodcastActionError.invalid("Select at least one action") }
        for id in ids { _ = try index(of: id) }
        let today = PodcastActionDay(now, calendar: calendar)
        let selected = items.indices.filter { ids.contains(items[$0].id) && items[$0].status.isOpen }
        guard !selected.isEmpty else {
            throw PodcastActionError.invalid("Only open actions can be postponed")
        }
        for i in selected {
            let base = max(items[i].due ?? today, today)
            let next = base.adding(days: days, calendar: calendar)
            guard next.isValid else { throw PodcastActionError.invalid("Choose a valid due date") }
            items[i].due = next
            items[i].repeatAnchor = items[i].repeats == .monthly ? next.day : nil
            items[i].updatedAt = now
        }
    }

    public mutating func setPriority(_ priority: PodcastActionPriority, for ids: Set<UUID>, now: Date) throws {
        guard !ids.isEmpty else { throw PodcastActionError.invalid("Select at least one action") }
        for id in ids { _ = try index(of: id) }
        for i in items.indices where ids.contains(items[i].id) && items[i].priority != priority {
            items[i].priority = priority
            items[i].updatedAt = now
        }
    }

    public mutating func delete(_ ids: Set<UUID>) throws {
        guard !ids.isEmpty else { throw PodcastActionError.invalid("Select at least one action") }
        for id in ids { _ = try index(of: id) }
        items.removeAll { ids.contains($0.id) }
    }

    public func filtered(
        _ filter: PodcastActionFilter,
        now: Date,
        calendar: Calendar = .current
    ) -> [PodcastActionItem] {
        let today = PodcastActionDay(now, calendar: calendar)
        let end = today.adding(days: 6, calendar: calendar)
        let terms = PodcastGlossaryText.key(filter.search).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let result = items.filter { item in
            guard filter.scope.matches(item.status) else { return false }
            if let priority = filter.priority, item.priority != priority { return false }
            if let episode = filter.episodeID, item.source.trackID != episode { return false }
            if let tag = filter.tag,
               !item.tags.contains(where: { PodcastGlossaryText.key($0) == PodcastGlossaryText.key(tag) }) {
                return false
            }
            switch filter.due {
            case .any: break
            case .overdue:
                guard item.isOverdue(today: today) else { return false }
            case .today:
                guard item.status.isOpen, item.due == today else { return false }
            case .week:
                guard item.status.isOpen, let due = item.due, due >= today, due <= end else { return false }
            case .unscheduled:
                guard item.due == nil else { return false }
            }
            if !terms.isEmpty {
                let fields = [item.title, item.notes, item.quote, item.completionNote,
                              item.source.episodeTitle, item.source.show] + item.tags + item.steps.map(\.title)
                let haystack = PodcastGlossaryText.key(fields.joined(separator: " "))
                guard terms.allSatisfy({ haystack.contains($0) }) else { return false }
            }
            return true
        }
        return result.sorted { a, b in
            switch filter.sort {
            case .due:
                if a.due != b.due {
                    guard let first = a.due else { return false }
                    guard let second = b.due else { return true }
                    return first < second
                }
                if a.priority != b.priority { return a.priority.rank < b.priority.rank }
            case .priority:
                if a.priority != b.priority { return a.priority.rank < b.priority.rank }
                if a.due != b.due {
                    guard let first = a.due else { return false }
                    guard let second = b.due else { return true }
                    return first < second
                }
            case .recent:
                if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            case .title:
                let order = a.title.localizedCaseInsensitiveCompare(b.title)
                if order != .orderedSame { return order == .orderedAscending }
            }
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    public func groups(
        _ filter: PodcastActionFilter,
        now: Date,
        calendar: Calendar = .current
    ) -> [PodcastActionGroup] {
        let values = filtered(filter, now: now, calendar: calendar)
        let today = PodcastActionDay(now, calendar: calendar)
        var result: [PodcastActionGroup] = []

        func append(_ item: PodcastActionItem, id: String, title: String) {
            if let index = result.firstIndex(where: { $0.id == id }) {
                result[index].items.append(item)
            } else {
                result.append(PodcastActionGroup(id: id, title: title, items: [item]))
            }
        }

        for item in values {
            switch filter.grouping {
            case .none:
                append(item, id: "all", title: "Actions")
            case .episode:
                append(item, id: item.source.trackID.uuidString, title: item.source.episodeTitle)
            case .priority:
                append(item, id: item.priority.rawValue, title: item.priority.rawValue)
            case .status:
                append(item, id: item.status.rawValue, title: item.status.rawValue)
            case .due:
                if item.status == .completed {
                    append(item, id: "4", title: "Completed")
                } else if item.status == .dismissed {
                    append(item, id: "5", title: "Dismissed")
                } else if let due = item.due {
                    if due < today {
                        append(item, id: "0", title: "Overdue")
                    } else if due == today {
                        append(item, id: "1", title: "Today")
                    } else {
                        append(item, id: "2", title: "Upcoming")
                    }
                } else {
                    append(item, id: "3", title: "No Due Date")
                }
            }
        }

        switch filter.grouping {
        case .none, .due:
            return result.sorted { $0.id < $1.id }
        case .episode:
            return result.sorted {
                let order = $0.title.localizedCaseInsensitiveCompare($1.title)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
        case .priority:
            return result.sorted {
                (PodcastActionPriority(rawValue: $0.id)?.rank ?? 0) < (PodcastActionPriority(rawValue: $1.id)?.rank ?? 0)
            }
        case .status:
            let order = PodcastActionStatus.allCases.map(\.rawValue)
            return result.sorted { (order.firstIndex(of: $0.id) ?? 0) < (order.firstIndex(of: $1.id) ?? 0) }
        }
    }

    public func markdown(
        _ filter: PodcastActionFilter,
        now: Date,
        calendar: Calendar = .current
    ) -> String {
        func single(_ value: String) -> String {
            PodcastGlossaryText.markdown(value.components(separatedBy: .newlines).joined(separator: " "))
        }
        var lines = ["# Podcast Action Items", ""]
        let grouped = groups(filter, now: now, calendar: calendar)
        if grouped.isEmpty {
            lines.append("No actions.")
            lines.append("")
        }
        for group in grouped {
            lines.append("## " + single(group.title))
            lines.append("")
            for item in group.items {
                let check = item.status == .completed ? "x" : " "
                lines.append("- [\(check)] **\(single(item.title))**")
                var details = ["Status: " + item.status.rawValue, "Priority: " + item.priority.rawValue]
                if let due = item.due { details.append("Due: " + due.text) }
                if item.repeats != .never { details.append("Repeats: " + item.repeats.rawValue) }
                if !item.tags.isEmpty { details.append("Tags: " + item.tags.map(single).joined(separator: ", ")) }
                lines.append("  - " + details.joined(separator: "; "))
                lines.append("  - Source: \(single(item.source.episodeTitle)) at \(PodcastGlossaryText.timestamp(item.source.timestamp))")
                if !item.quote.isEmpty {
                    for line in item.quote.components(separatedBy: .newlines) {
                        lines.append("  - " + (line.isEmpty ? "" : "Quote: ") + single(line))
                    }
                }
                if !item.notes.isEmpty {
                    lines.append("  - Notes: " + single(item.notes))
                }
                for step in item.steps {
                    lines.append("    - [\(step.done ? "x" : " ")] \(single(step.title))")
                }
                if !item.completionNote.isEmpty {
                    lines.append("  - Completion note: " + single(item.completionNote))
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public enum PodcastActionExtractor {
    public static func suggestions(
        cues: [TranscriptCue],
        track: AudioTrack,
        state: PodcastActionState,
        now: Date
    ) -> [PodcastActionSuggestion] {
        let english = [
            "you should ", "you could try ", "try to ", "remember to ", "don't forget to ",
            "make sure to ", "i recommend ", "i suggest ", "we need to ", "i need to ",
            "follow up ", "action item: "
        ]
        let other = ["해야 합니다", "해보세요", "해 보세요", "잊지 말고", "おすすめ", "試してみて", "忘れずに"]
        var result: [PodcastActionSuggestion] = []
        for cue in cues.sorted(by: { $0.startTime < $1.startTime }) {
            guard let source = try? PodcastGlossarySource(track: track, timestamp: cue.startTime) else { continue }
            let sentences = cue.text.components(separatedBy: CharacterSet(charactersIn: ".!?。！？\n"))
            for sentence in sentences {
                let text = PodcastGlossaryText.clean(sentence)
                guard !text.isEmpty else { continue }
                let lower = text.lowercased().replacingOccurrences(of: "’", with: "'")
                var title: String?
                for phrase in english {
                    if let range = lower.range(of: phrase) {
                        let prefix = String(lower[..<range.lowerBound])
                        if let last = prefix.last, last.isLetter || last.isNumber { continue }
                        if prefix.hasSuffix("not ") || (prefix.hasSuffix("n't ") && phrase != "don't forget to ") {
                            continue
                        }
                        let offset = lower.distance(from: lower.startIndex, to: range.upperBound)
                        if lower.count == text.count {
                            let start = text.index(text.startIndex, offsetBy: offset)
                            title = PodcastGlossaryText.clean(String(text[start...]))
                        } else {
                            title = PodcastGlossaryText.clean(String(lower[range.upperBound...]))
                        }
                        break
                    }
                }
                if title == nil && other.contains(where: { text.contains($0) }) {
                    title = text
                }
                guard var action = title, !action.isEmpty else { continue }
                action = String(action.prefix(300))
                if let first = action.first {
                    action = String(first).uppercased() + String(action.dropFirst())
                }
                let item = PodcastActionItem(
                    title: action,
                    quote: String(PodcastGlossaryText.clean(cue.text).prefix(5_000)),
                    source: source,
                    createdAt: now
                )
                if state.containsDuplicate(of: item) { continue }
                if result.contains(where: {
                    $0.item.source.trackID == source.trackID &&
                        PodcastGlossaryText.key($0.item.title) == PodcastGlossaryText.key(item.title)
                }) { continue }
                result.append(PodcastActionSuggestion(item: item))
            }
        }
        return result
    }
}
