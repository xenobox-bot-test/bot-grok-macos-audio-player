import Combine
import Foundation
import AudioPlayerCore

public enum PodcastTravelPlannerExportFormat: String, CaseIterable, Identifiable {
    case markdown
    case itinerary
    case calendar
    case backup

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .markdown: return "Places as Markdown"
        case .itinerary: return "Trip Itinerary"
        case .calendar: return "Trip Calendar"
        case .backup: return "JSON Backup"
        }
    }
    public var fileExtension: String {
        switch self {
        case .markdown, .itinerary: return "md"
        case .calendar: return "ics"
        case .backup: return "json"
        }
    }
}

@MainActor
public final class PodcastTravelPlannerModel: ObservableObject {
    @Published public private(set) var saved = PodcastTravelState()
    @Published public var filter = PodcastTravelFilter()
    @Published public var draft: PodcastTravelPlace?
    @Published public var costText = "0"
    @Published public var tripDraft: PodcastTravelTrip?
    @Published public var budgetText = "0"
    @Published public var stopDraft: PodcastTravelStop?
    @Published public var stopCostText = "0"
    @Published public var selectedTripID: UUID?

    @Published public private(set) var selectedID: UUID?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastTravelState] = []

    private var store: StudyFileStore<PodcastTravelState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var now: Date { player?.currentDate() ?? Date() }
    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var visible: [PodcastTravelPlace] { saved.filtered(filter) }
    public var selected: PodcastTravelPlace? { saved.items.first { $0.id == selectedID } }
    public var selectedTrip: PodcastTravelTrip? { saved.trips.first { $0.id == selectedTripID } }
    public var isEditing: Bool { draft != nil || tripDraft != nil || stopDraft != nil }

    public func attach(_ store: StudyFileStore<PodcastTravelState>) {
        self.store = store
        cancelDraft()
        selectedID = nil
        selectedTripID = nil
        reload()
    }

    public func open(player: PlayerViewModel) {
        self.player = player
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? PodcastTravelState()
            loadFailed = false
            errorText = nil
            undoStack = []
            repairSelection()
        } catch {
            loadFailed = true
            errorText = "Could not read the saved travel planner: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastTravelState
            do {
                value = try store.load() ?? PodcastTravelState()
            } catch is DecodingError {
                value = PodcastTravelState()
            } catch is PodcastTravelError {
                value = PodcastTravelState()
            } catch is PodcastGlossaryError {
                value = PodcastTravelState()
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            undoStack = []
            repairSelection()
            statusText = "Travel planner recovered"
            return true
        } catch {
            errorText = "Could not recover the travel planner: \(error.localizedDescription)"
            return false
        }
    }

    private func repairSelection() {
        if !saved.items.contains(where: { $0.id == selectedID }) {
            selectedID = saved.items.first?.id
        }
        if !saved.trips.contains(where: { $0.id == selectedTripID }) {
            selectedTripID = saved.trips.first?.id
        }
    }

    @discardableResult
    public func change(_ message: String, savingDraft: Bool = false, _ body: (inout PodcastTravelState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved travel planner before making changes"
            return false
        }
        guard !isEditing || savingDraft else {
            errorText = "Save or cancel the place you are editing first"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            if next != saved {
                try store?.save(next)
                undoStack.append(saved)
                if undoStack.count > 30 { undoStack.removeFirst() }
                saved = next
            }
            repairSelection()
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func select(_ id: UUID?) {
        guard !isEditing else { return }
        selectedID = id
    }

    @discardableResult
    public func beginNew(trackID: UUID?, timeText: String?) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved travel planner before making changes"
            return false
        }
        guard !isEditing else {
            errorText = "Save or cancel the place you are editing first"
            return false
        }
        do {
            let source = try makeSource(trackID: trackID, timeText: timeText)
            draft = PodcastTravelPlace(sources: [source], createdAt: now)
            costText = "0"
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func makeSource(trackID: UUID?, timeText: String?) throws -> PodcastGlossarySource {
        guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
            throw PodcastTravelError.invalid("Choose an episode that is still in the library")
        }
        let time: TimeInterval
        if let timeText {
            time = try PodcastGlossaryText.parseTimestamp(timeText)
        } else {
            guard let player, player.currentTrack?.id == trackID else {
                throw PodcastTravelError.invalid("This episode is not the current episode")
            }
            time = player.currentTime
        }
        return try PodcastGlossarySource(track: track, timestamp: time)
    }

    public func beginEditing(_ id: UUID) {
        guard !loadFailed, !isEditing else { return }
        guard let item = saved.items.first(where: { $0.id == id }) else {
            errorText = "This place no longer exists"
            return
        }
        draft = item
        costText = String(item.estimatedCost)
        errorText = nil
    }

    public func cancelDraft() {
        draft = nil
        tripDraft = nil
        stopDraft = nil
        costText = "0"
        budgetText = "0"
        stopCostText = "0"
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard var value = draft else {
            errorText = "Create or edit a place first"
            return false
        }
        do {
            value.estimatedCost = try PodcastTravelText.amount(costText)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        let final = value
        let date = now
        let success = change("Saved place", savingDraft: true) { try $0.save(final, now: date) }
        if success {
            selectedID = final.id
            draft = nil
        }
        return success
    }

    @discardableResult
    public func addReference(trackID: UUID?, timeText: String?) -> Bool {
        guard var value = draft else {
            errorText = "Edit a place before adding an episode reference"
            return false
        }
        do {
            let source = try makeSource(trackID: trackID, timeText: timeText)
            guard !value.sources.contains(where: { $0.trackID == source.trackID && abs($0.timestamp - source.timestamp) < 2 }) else {
                throw PodcastTravelError.invalid("This episode moment is already linked")
            }
            guard value.sources.count < 100 else {
                throw PodcastTravelError.invalid("A place can have up to 100 episode references")
            }
            value.sources.append(source)
            draft = value
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func removeReference(_ id: UUID) -> Bool {
        guard let value = draft else { return false }
        guard value.sources.count > 1 else {
            errorText = "Keep at least one episode reference"
            return false
        }
        draft?.sources.removeAll { $0.id == id }
        return true
    }

    public func beginTrip(_ id: UUID? = nil) {
        guard !loadFailed, !isEditing else { return }
        if let id {
            guard let trip = saved.trips.first(where: { $0.id == id }) else {
                errorText = "This trip no longer exists"
                return
            }
            tripDraft = trip
        } else {
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: now)
            let end = calendar.date(byAdding: .day, value: 3, to: start) ?? start.addingTimeInterval(3 * 86_400)
            tripDraft = PodcastTravelTrip(start: start, end: end, currency: selected?.currency ?? "USD")
        }
        budgetText = String(tripDraft?.budget ?? 0)
        errorText = nil
    }

    @discardableResult
    public func saveTripDraft() -> Bool {
        guard var value = tripDraft else {
            errorText = "Create or edit a trip first"
            return false
        }
        do {
            value.budget = try PodcastTravelText.amount(budgetText)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        let final = value
        let success = change("Saved trip", savingDraft: true) { try $0.saveTrip(final) }
        if success {
            selectedTripID = final.id
            tripDraft = nil
        }
        return success
    }

    @discardableResult
    public func beginStop(placeID: UUID, tripID: UUID?) -> Bool {
        guard !loadFailed, !isEditing else { return false }
        guard let place = saved.items.first(where: { $0.id == placeID }) else {
            errorText = "This place no longer exists"
            return false
        }
        guard let tripID, let trip = saved.trips.first(where: { $0.id == tripID }) else {
            errorText = "Create or choose a trip first"
            return false
        }
        do {
            let start = try saved.suggestedStart(tripID: tripID, after: trip.start, minutes: place.suggestedMinutes)
            stopDraft = PodcastTravelStop(
                tripID: tripID, placeID: placeID, start: start, minutes: place.suggestedMinutes,
                cost: place.currency == trip.currency ? place.estimatedCost : 0
            )
            stopCostText = String(stopDraft?.cost ?? 0)
            selectedTripID = tripID
            errorText = nil
            if place.currency != trip.currency {
                statusText = "Enter the stop cost in \(trip.currency); the place estimate uses \(place.currency)"
            }
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func editStop(_ id: UUID) {
        guard !loadFailed, !isEditing else { return }
        guard let stop = saved.stops.first(where: { $0.id == id }) else {
            errorText = "This itinerary stop no longer exists"
            return
        }
        stopDraft = stop
        stopCostText = String(stop.cost)
        errorText = nil
    }

    @discardableResult
    public func findFreeTime(travelMinutes: Int) -> Bool {
        guard let value = stopDraft else { return false }
        do {
            var state = saved
            state.stops.removeAll { $0.id == value.id }
            let start = try state.suggestedStart(tripID: value.tripID, after: value.start, minutes: value.minutes, travelMinutes: travelMinutes)
            stopDraft?.start = start
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func saveStopDraft() -> Bool {
        guard var value = stopDraft else {
            errorText = "Create or edit an itinerary stop first"
            return false
        }
        do {
            value.cost = try PodcastTravelText.amount(stopCostText)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        let final = value
        let success = change("Saved itinerary stop", savingDraft: true) { try $0.saveStop(final) }
        if success {
            selectedTripID = final.tripID
            stopDraft = nil
        }
        return success
    }

    @discardableResult
    public func merge(_ source: UUID, into target: UUID) -> Bool {
        let date = now
        let success = change("Merged places") { try $0.merge(source, into: target, now: date) }
        if success { selectedID = target }
        return success
    }

    @discardableResult
    public func undo() -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved travel planner before making changes"
            return false
        }
        guard !isEditing else {
            errorText = "Save or cancel the place you are editing first"
            return false
        }
        guard let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            saved = previous
            undoStack.removeLast()
            repairSelection()
            errorText = nil
            statusText = "Undid the last travel planner change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ trackID: UUID) -> Bool {
        tracks.contains { $0.id == trackID }
    }

    @discardableResult
    public func play(_ source: PodcastGlossarySource) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved travel planner before continuing"
            return false
        }
        guard let player, let track = tracks.first(where: { $0.id == source.trackID }) else {
            errorText = "This episode is no longer in the library"
            return false
        }
        guard track.duration == 0 || source.timestamp <= track.duration else {
            errorText = "The saved timestamp is beyond the end of this episode"
            return false
        }
        guard player.playFromLibrary(trackID: track.id), player.seek(to: source.timestamp) else {
            errorText = "Could not play this episode"
            return false
        }
        errorText = nil
        return true
    }

    @discardableResult
    public func export(to url: URL, format: PodcastTravelPlannerExportFormat) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved travel planner before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == format.fileExtension else {
            errorText = "Save this export as a .\(format.fileExtension) file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() }
        if let store {
            protected += [store.fileURL, store.backupURL].map { $0.standardizedFileURL.resolvingSymlinksInPath() }
        }
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved travel planner data"
            return false
        }
        do {
            let data: Data
            switch format {
            case .markdown:
                data = Data(saved.markdown(places: visible, tripID: nil).utf8)
            case .itinerary:
                guard let tripID = selectedTripID else {
                    throw PodcastTravelError.invalid("Choose a trip to export its itinerary")
                }
                data = Data(saved.markdown(places: [], tripID: tripID).utf8)
            case .calendar:
                guard let tripID = selectedTripID else {
                    throw PodcastTravelError.invalid("Choose a trip to export its calendar")
                }
                data = Data(try saved.calendarExport(tripID: tripID, now: now).utf8)
            case .backup:
                try saved.validate()
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                data = try encoder.encode(saved)
            }
            try data.write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported travel planner data"
            return true
        } catch {
            errorText = "Could not export travel planner data: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func restoreBackup(from url: URL) -> Bool {
        guard url.isFileURL else {
            errorText = "Choose a local travel planner backup"
            return false
        }
        let success = change("Restored travel planner backup") { state in
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 20_000_000 else {
                throw PodcastTravelError.invalid("The backup is larger than 20 MB")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= 20_000_000 else {
                throw PodcastTravelError.invalid("The backup is larger than 20 MB")
            }
            let incoming = try JSONDecoder().decode(PodcastTravelState.self, from: data)
            try incoming.validate()
            state = incoming
        }
        return success
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
