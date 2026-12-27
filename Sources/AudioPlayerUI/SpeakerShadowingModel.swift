import Combine
import Foundation
import AudioPlayerCore

public enum ShadowingFilter: String, CaseIterable, Identifiable {
    case all
    case due
    case difficult
    case suspended
    case coaching

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All cards"
        case .due: return "Due for practice"
        case .difficult: return "Needs more practice"
        case .suspended: return "Suspended"
        case .coaching: return "With coaching notes"
        }
    }
}

@MainActor
public final class SpeakerShadowingModel: ObservableObject {
    public let storage = SpeakerToolStorage<SpeakerShadowingState>()
    public let playback = SpeakerSequencePlayer()
    @Published public var filter: ShadowingFilter = .all
    @Published public var coachingSearch = ""
    @Published public private(set) var repetition = 1
    @Published public private(set) var remainingSpeakingTime: TimeInterval = 0
    @Published public private(set) var speaking = false
    @Published public private(set) var awaitingRating = false
    @Published public private(set) var countdownPaused = false
    @Published public private(set) var transcriptRevealed = false

    public var now: () -> Date = { Date() }
    public var reviewCalendar: Calendar = .autoupdatingCurrent
    @Published public var showsDailyReview = false
    @Published var dailyReviewActive = false
    weak var player: PlayerViewModel?
    private var subscriptions = Set<AnyCancellable>()
    var sessionDeckID: UUID?
    var sessionSettings = ShadowingSettings()
    private var lastTick = Date()
    var loadedIndex: Int?

    public init() {
        storage.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        playback.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        playback.onChange = { [weak self] in
            guard let self else { return }
            if self.loadedIndex != self.playback.index {
                self.loadedIndex = self.playback.index
                self.resetTurn()
            }
        }
        playback.onSegmentEnd = { [weak self] turn in
            guard let self else { return false }
            self.beginSpeaking(turn)
            return true
        }
        playback.onTick = { [weak self] in self?.tick() }
        playback.onFinished = { [weak self] in self?.endSession() }
        playback.onInterrupted = { [weak self] in self?.endSession() }
        playback.onStopped = { [weak self] in self?.endSession() }
    }

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var sourceFailed: Bool { player?.speakerMap.loadFailed ?? false }
    public var deck: ShadowingDeck? {
        storage.saved.decks.first { $0.id == storage.saved.selectedDeckID }
    }
    public var activeCard: ShadowingCard? {
        guard let turn = playback.active, let id = sessionDeckID else { return nil }
        return storage.saved.decks.first(where: { $0.id == id })?.cards.first(where: { $0.id == turn.id })
    }
    public var speakers: [String] {
        guard let player, !sourceFailed else { return [] }
        return player.speakerSearch.storage.saved.summaries(map: player.speakerMap.saved).map { $0.name }
    }
    public var visibleCards: [ShadowingCard] {
        guard let deck else { return [] }
        let date = now()
        let search = ShadowingCoachingQuery(filter: .withNotes, text: coachingSearch)
        let searching = !coachingSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return deck.cards.filter { card in
            if searching && !search.matches(
                turn: card.turn,
                note: card.coachingNote,
                difficult: card.lastRating == .again || card.lastRating == .hard,
                episode: title(for: card.turn.trackID),
                includeTranscript: false
            ) {
                return false
            }
            switch filter {
            case .all: return true
            case .due: return card.isDue(at: date)
            case .difficult: return !card.suspended && (card.lastRating == .again || card.lastRating == .hard)
            case .suspended: return card.suspended
            case .coaching: return card.coachingNote != nil
            }
        }
    }
    public var showsTranscript: Bool {
        !sessionSettings.hideTranscript || transcriptRevealed || awaitingRating
    }

    public func attach(_ store: StudyFileStore<SpeakerShadowingState>) {
        stop()
        storage.attach(store)
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        objectWillChange.send()
    }

    public func close() {
        stop()
        showsDailyReview = false
    }

    public func title(for id: UUID) -> String {
        tracks.first(where: { $0.id == id })?.title ?? "Missing episode"
    }

    private func candidates(speaker: String, maximumDuration: TimeInterval) throws -> [SpeakerTurn] {
        guard let player, !sourceFailed else {
            throw SpeakerMapError.invalid("Recover the speaker map before creating practice cards")
        }
        return try SpeakerShadowingState.candidates(
            speaker: speaker,
            map: player.speakerMap.saved,
            tracks: tracks,
            aliases: player.speakerSearch.storage.saved,
            maximumDuration: maximumDuration
        )
    }

    @discardableResult
    public func createDeck(name: String, speaker: String, maximumDuration: TimeInterval, limit: Int) -> Bool {
        guard !storage.loadFailed else {
            storage.errorText = "Recover the saved data before making changes"
            return false
        }
        let id = UUID()
        let success = storage.change("Created practice deck") { state in
            guard (1...500).contains(limit) else {
                throw SpeakerMapError.invalid("Choose between 1 and 500 practice cards")
            }
            let turns = try self.candidates(speaker: speaker, maximumDuration: maximumDuration)
            guard !turns.isEmpty else {
                throw SpeakerMapError.invalid("No available turns match this speaker and maximum length")
            }
            let canonical = self.player?.speakerSearch.storage.saved.canonical(SpeakerToolText.clean(speaker)) ?? speaker
            let deck = ShadowingDeck(
                id: id,
                name: SpeakerToolText.clean(name),
                speaker: canonical,
                cards: turns.prefix(limit).map { ShadowingCard(turn: $0) }
            )
            state.decks.append(deck)
            state.selectedDeckID = id
        }
        if success {
            stop()
            filter = .all
            coachingSearch = ""
        }
        return success
    }

    @discardableResult
    public func selectDeck(_ id: UUID?) -> Bool {
        guard id != storage.saved.selectedDeckID else { return true }
        stop()
        return storage.change(nil, recordUndo: false) { state in
            if let id, !state.decks.contains(where: { $0.id == id }) {
                throw SpeakerMapError.invalid("This practice deck no longer exists")
            }
            state.selectedDeckID = id
        }
    }

    @discardableResult
    private func editDeck(_ message: String, stopping: Bool = true, _ body: (inout ShadowingDeck) throws -> Void) -> Bool {
        guard let id = deck?.id else {
            storage.errorText = "Create or choose a practice deck first"
            return false
        }
        let success = storage.change(message) { try $0.modifyDeck(id, body) }
        if success && stopping { stop() }
        return success
    }

    @discardableResult
    public func renameDeck(_ name: String) -> Bool {
        editDeck("Renamed practice deck", stopping: false) { $0.name = SpeakerToolText.clean(name) }
    }

    @discardableResult
    public func deleteDeck() -> Bool {
        guard let id = deck?.id else { return false }
        let success = storage.change("Deleted practice deck") { state in
            state.decks.removeAll { $0.id == id }
            state.selectedDeckID = state.decks.first?.id
        }
        if success { stop() }
        return success
    }

    @discardableResult
    public func updateSettings(_ settings: ShadowingSettings) -> Bool {
        editDeck("Saved practice settings") { $0.settings = settings }
    }

    @discardableResult
    public func addNewCards(maximumDuration: TimeInterval) -> Bool {
        guard let current = deck else { return false }
        do {
            let existing = Set(current.cards.map { $0.id })
            let additions = try candidates(speaker: current.speaker, maximumDuration: maximumDuration)
                .filter { !existing.contains($0.id) }
            guard !additions.isEmpty else {
                storage.errorText = "There are no new matching turns for this practice deck"
                return false
            }
            let capacity = 500 - current.cards.count
            guard capacity > 0 else {
                throw SpeakerMapError.invalid("This practice deck already contains 500 cards")
            }
            let selected = Array(additions.prefix(capacity))
            return editDeck("Added \(selected.count) practice cards") { deck in
                deck.cards.append(contentsOf: selected.map { ShadowingCard(turn: $0) })
            }
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func synchronizeDeck() -> Bool {
        guard let player, !sourceFailed else {
            storage.errorText = "Recover the speaker map before updating this practice deck"
            return false
        }
        let current = Dictionary(player.speakerMap.saved.turns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return editDeck("Updated practice cards from Speaker Map") { deck in
            deck.cards = deck.cards.compactMap { card in
                guard let turn = current[card.id], turn.trackID == card.turn.trackID else { return nil }
                var updated = card
                if turn != card.turn {
                    updated.turn = turn
                    updated.streak = 0
                    updated.dueAt = nil
                    updated.lastRating = nil
                    updated.scheduledBeforePractice = nil
                }
                return updated
            }
        }
    }

    public func sourceChanged(_ card: ShadowingCard) -> Bool {
        player?.speakerMap.saved.turns.first(where: { $0.id == card.id }) != card.turn
    }

    @discardableResult
    public func saveNote(_ note: String, cardID: UUID) -> Bool {
        editDeck("Saved practice note", stopping: false) { deck in
            guard let index = deck.cards.firstIndex(where: { $0.id == cardID }) else {
                throw SpeakerMapError.invalid("This practice card no longer exists")
            }
            let cleaned = note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard cleaned.count <= 2000 else {
                throw SpeakerMapError.invalid("A practice note can contain up to 2,000 characters")
            }
            deck.cards[index].note = cleaned
        }
    }

    @discardableResult
    public func toggleSuspended(_ cardID: UUID) -> Bool {
        editDeck("Updated suspended practice cards") { deck in
            guard let index = deck.cards.firstIndex(where: { $0.id == cardID }) else {
                throw SpeakerMapError.invalid("This practice card no longer exists")
            }
            deck.cards[index].suspended.toggle()
        }
    }

    @discardableResult
    public func removeCard(_ cardID: UUID) -> Bool {
        editDeck("Removed practice card") { deck in
            guard deck.cards.contains(where: { $0.id == cardID }) else {
                throw SpeakerMapError.invalid("This practice card no longer exists")
            }
            deck.cards.removeAll { $0.id == cardID }
        }
    }

    @discardableResult
    public func resetProgress() -> Bool {
        editDeck("Reset practice progress") { deck in
            deck.progressGeneration += 1
            for index in deck.cards.indices {
                deck.cards[index].attempts = 0
                deck.cards[index].streak = 0
                deck.cards[index].lastRating = nil
                deck.cards[index].scheduledBeforePractice = nil
                deck.cards[index].dueAt = nil
            }
        }
    }

    @discardableResult
    public func start(cardID: UUID? = nil) -> Bool {
        guard let player, let deck else {
            storage.errorText = "Create or choose a practice deck first"
            return false
        }
        guard !storage.loadFailed, !sourceFailed else {
            storage.errorText = "Recover saved data before starting practice"
            return false
        }
        var cards: [ShadowingCard]
        if let cardID {
            guard let card = deck.cards.first(where: { $0.id == cardID }), !card.suspended else {
                storage.errorText = "This practice card is unavailable or suspended"
                return false
            }
            cards = [card]
        } else {
            cards = visibleCards.filter { !$0.suspended }
        }
        let current = Dictionary(player.speakerMap.saved.turns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let originalCount = cards.count
        cards = cards.filter { current[$0.id] == $0.turn }
        guard !cards.isEmpty else {
            storage.errorText = originalCount == 0
                ? "There are no practice cards in this view"
                : "These practice cards changed in Speaker Map. Update the deck before practicing"
            return false
        }
        stop()
        player.speakerMap.stopPlayback()
        sessionDeckID = deck.id
        sessionSettings = deck.settings
        loadedIndex = nil
        resetTurn()
        storage.dismissError()
        let started = playback.start(cards.map { $0.turn }, player: player)
        if !started { endSession() }
        if originalCount != cards.count {
            storage.statusText = "Skipped \(originalCount - cards.count) cards changed in Speaker Map"
        }
        return started
    }

    private func beginSpeaking(_ turn: SpeakerTurn) {
        playback.hold()
        speaking = true
        awaitingRating = false
        countdownPaused = false
        remainingSpeakingTime = sessionSettings.speakingTime(for: turn)
        lastTick = now()
    }

    public func tick() {
        guard speaking, playback.active != nil else { return }
        let date = now()
        let elapsed = max(0, date.timeIntervalSince(lastTick))
        lastTick = date
        guard !countdownPaused else { return }
        remainingSpeakingTime = max(0, remainingSpeakingTime - elapsed)
        if remainingSpeakingTime <= 0 {
            finishSpeaking()
        }
    }

    public func toggleCountdown() {
        guard speaking else { return }
        if countdownPaused {
            lastTick = now()
            countdownPaused = false
        } else {
            tick()
            if speaking { countdownPaused = true }
        }
    }

    public func finishSpeaking() {
        guard speaking else { return }
        speaking = false
        countdownPaused = false
        remainingSpeakingTime = 0
        if repetition < sessionSettings.repetitions {
            repetition += 1
            if !playback.replay() {
                endSession()
            }
        } else if sessionSettings.automaticAdvance {
            playback.next()
        } else {
            awaitingRating = true
        }
    }

    public func revealTranscript() {
        transcriptRevealed = true
    }

    public func listenAgain() {
        guard playback.active != nil else { return }
        resetTurn()
        if !playback.replay() { endSession() }
    }

    @discardableResult
    public func rate(_ rating: ShadowingRating) -> Bool {
        guard let card = activeCard, let deckID = sessionDeckID else {
            storage.errorText = "Start practicing a card before rating it"
            return false
        }
        let date = now()
        let success = storage.change("Saved practice rating", recordUndo: false) { state in
            try state.modifyDeck(deckID) { deck in
                guard let index = deck.cards.firstIndex(where: { $0.id == card.id }) else {
                    throw SpeakerMapError.invalid("This practice card no longer exists")
                }
                deck.cards[index].rate(rating, at: date)
            }
            let key = ShadowingReviewKey(deckID: deckID, cardID: card.id)
            var record = ShadowingReviewRecord(
                id: UUID(),
                key: key,
                deckName: state.decks.first(where: { $0.id == deckID })?.name ?? "Practice deck",
                text: card.turn.text,
                date: date,
                rating: rating,
                previousDue: card.dueAt,
                nextDue: state.reviewCard(key)?.dueAt,
                isNew: card.lastRating == nil && card.scheduledBeforePractice != true,
                retry: false
            )
            record.turn = card.turn
            record.coachingContext = state.coachingContext(for: key)
            state.review.append(record)
            state.review.lastUndo = nil
        }
        if success {
            playback.next()
        }
        return success
    }

    public func stop() {
        playback.stop()
        endSession()
    }

    func resetTurn() {
        repetition = 1
        remainingSpeakingTime = 0
        speaking = false
        awaitingRating = false
        countdownPaused = false
        transcriptRevealed = false
    }

    func endSession() {
        dailyReviewActive = false
        sessionDeckID = nil
        loadedIndex = nil
        resetTurn()
    }

    @discardableResult
    public func undo() -> Bool {
        stop()
        return storage.undo { previous, current in
            previous.preserveCoachingNotes(from: current)
            for deckIndex in previous.decks.indices {
                guard let latest = current.decks.first(where: { $0.id == previous.decks[deckIndex].id }),
                      latest.progressGeneration == previous.decks[deckIndex].progressGeneration else { continue }
                for cardIndex in previous.decks[deckIndex].cards.indices {
                    let card = previous.decks[deckIndex].cards[cardIndex]
                    if let progress = latest.cards.first(where: { $0.id == card.id && $0.turn == card.turn }) {
                        previous.decks[deckIndex].cards[cardIndex].attempts = progress.attempts
                        previous.decks[deckIndex].cards[cardIndex].streak = progress.streak
                        previous.decks[deckIndex].cards[cardIndex].lastRating = progress.lastRating
                        previous.decks[deckIndex].cards[cardIndex].dueAt = progress.dueAt
                        previous.decks[deckIndex].cards[cardIndex].scheduledBeforePractice = progress.scheduledBeforePractice
                    }
                }
            }
            if let selected = current.selectedDeckID, previous.decks.contains(where: { $0.id == selected }) {
                previous.selectedDeckID = selected
            }
            previous.dailyReview = current.dailyReview
        }
    }

    @discardableResult
    public func recover() -> Bool {
        stop()
        return storage.recover()
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        guard let player, let deck else {
            storage.errorText = "Choose a practice deck before exporting"
            return false
        }
        return storage.export(SpeakerShadowingState.markdown(deck, tracks: tracks), to: url, tracks: tracks, speakerMap: player.speakerMap)
    }
}
