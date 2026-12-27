import SwiftUI
import AudioPlayerCore

public struct SpeakerShadowingView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var shadowing: SpeakerShadowingModel
    @ObservedObject private var speakerMap: SpeakerMapModel
    private let onClose: () -> Void

    @State private var showsCreator = false
    @State private var deckName = ""
    @State private var speaker = ""
    @State private var maximumDuration: Double = 30
    @State private var limit = 20
    @State private var editingNote: ShadowingCard?
    @State private var noteText = ""
    @State private var showsRename = false
    @State private var renameText = ""
    @State private var confirmsDelete = false
    @State private var confirmsReset = false
    @State private var confirmsSync = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.shadowing = model.speakerShadowing
        self.speakerMap = model.speakerMap
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            SpeakerToolMessages(storage: shadowing.storage, speakerMap: speakerMap) {
                _ = shadowing.recover()
            }
            Divider()
            if shadowing.showsDailyReview {
                ShadowingDailyReviewView(shadowing: shadowing)
            } else if let deck = shadowing.deck {
                deckControls(deck)
                if let card = shadowing.activeCard {
                    practice(card)
                }
                cards
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "mic").font(.largeTitle)
                    Text("Create a practice deck to listen to a speaker and repeat each turn aloud.")
                    if shadowing.speakers.isEmpty {
                        Text("Add or import speaker turns in Speaker Map first.")
                            .foregroundColor(.secondary)
                    }
                    Button("New Practice Deck…") { openCreator() }
                        .disabled(shadowing.storage.loadFailed || shadowing.speakers.isEmpty)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            if shadowing.showsDailyReview {
                if let error = shadowing.playback.errorText {
                    Text(error).foregroundColor(.red)
                }
                if shadowing.activeReviewItem != nil {
                    HStack {
                        Spacer()
                        Button(shadowing.playback.isPlaying ? "Pause Audio" : "Play Audio") {
                            shadowing.playback.togglePause()
                        }
                        .disabled(shadowing.playback.waiting)
                    }
                }
            } else {
                SpeakerSequenceControls(playback: shadowing.playback, tracks: shadowing.tracks)
            }
            if let status = shadowing.storage.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 860, idealWidth: 1000, minHeight: 640, idealHeight: 740)
        .onAppear { shadowing.open(player: model) }
        .onDisappear { shadowing.close() }
        .sheet(isPresented: $showsCreator) { creator }
        .sheet(item: $editingNote) { card in noteEditor(card) }
        .sheet(isPresented: $showsRename) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Practice Deck").font(.headline)
                TextField("Deck name", text: $renameText)
                if let error = shadowing.storage.errorText {
                    Text(error).foregroundColor(.red)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { showsRename = false }
                    Button("Save") {
                        if shadowing.renameDeck(renameText) { showsRename = false }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 400)
        }
        .confirmationDialog("Delete this practice deck?", isPresented: $confirmsDelete) {
            Button("Delete Deck", role: .destructive) { _ = shadowing.deleteDeck() }
        }
        .confirmationDialog("Reset progress for this practice deck?", isPresented: $confirmsReset) {
            Button("Reset Progress", role: .destructive) { _ = shadowing.resetProgress() }
        } message: {
            Text("Cards and notes will be kept.")
        }
        .confirmationDialog("Update this deck from Speaker Map?", isPresented: $confirmsSync) {
            Button("Update Deck", role: .destructive) { _ = shadowing.synchronizeDeck() }
        } message: {
            Text("Deleted speaker turns will be removed. Changed turns will need to be practiced again.")
        }
    }

    private var header: some View {
        HStack {
            Label("Speaker Shadowing Practice", systemImage: "mic").font(.title2.bold())
            Spacer()
            if shadowing.showsDailyReview {
                Button("Back to Practice Decks") { shadowing.closeDailyReview() }
            } else {
                Button("Daily Review…") { shadowing.openDailyReview(player: model) }
                    .disabled(shadowing.storage.loadFailed || shadowing.sourceFailed)
            }
            if !shadowing.showsDailyReview {
                Button("New Deck…") { openCreator() }
                    .disabled(shadowing.storage.loadFailed || shadowing.sourceFailed)
                Button("Undo") { _ = shadowing.undo() }
                    .disabled(shadowing.storage.loadFailed || shadowing.storage.undoStack.isEmpty)
                Menu("More") {
                    Button("Rename Deck…") {
                        renameText = shadowing.deck?.name ?? ""
                        shadowing.storage.dismissError()
                        showsRename = true
                    }
                    .disabled(shadowing.storage.loadFailed)
                    Button("Add New Matching Turns") {
                        _ = shadowing.addNewCards(maximumDuration: maximumDuration)
                    }
                    .disabled(shadowing.storage.loadFailed || shadowing.sourceFailed)
                    Button("Update from Speaker Map…") { confirmsSync = true }
                        .disabled(shadowing.storage.loadFailed || shadowing.sourceFailed)
                    Button("Export Markdown…") {
                        if let url = SpeakerToolExportPanel.choose(name: "Speaker Shadowing Practice") {
                            _ = shadowing.export(to: url)
                        }
                    }
                    .disabled(shadowing.storage.loadFailed || (shadowing.deck?.cards.isEmpty ?? true))
                    Divider()
                    Button("Reset Progress…", role: .destructive) { confirmsReset = true }
                        .disabled(shadowing.storage.loadFailed)
                    Button("Delete Deck…", role: .destructive) { confirmsDelete = true }
                        .disabled(shadowing.storage.loadFailed)
            }
            .fixedSize()
            .disabled(shadowing.deck == nil)
            }
            Button("Done") {
                shadowing.close()
                onClose()
            }
            .keyboardShortcut(.cancelAction)
        }
    }

    private func deckControls(_ deck: ShadowingDeck) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Practice deck", selection: Binding(
                    get: { shadowing.storage.saved.selectedDeckID },
                    set: {
                        if shadowing.selectDeck($0) {
                            shadowing.coachingSearch = ""
                        }
                    }
                )) {
                    ForEach(shadowing.storage.saved.decks) { item in
                        Text(item.name).tag(Optional(item.id))
                    }
                }
                .disabled(shadowing.storage.loadFailed)
                Text("Speaker: \(deck.speaker)").foregroundColor(.secondary)
                Spacer()
                let due = deck.cards.filter { $0.isDue(at: shadowing.now()) }.count
                Text("\(due) due · \(deck.cards.count) cards").foregroundColor(.secondary)
            }
            HStack {
                Stepper("Repetitions: \(deck.settings.repetitions)", value: setting(\.repetitions, default: 2), in: 1...5)
                Picker("Speaking time", selection: setting(\.pauseMultiplier, default: 1.0)) {
                    Text("0.5×").tag(0.5)
                    Text("1×").tag(1.0)
                    Text("1.5×").tag(1.5)
                    Text("2×").tag(2.0)
                    Text("3×").tag(3.0)
                }
                .frame(width: 190)
                Toggle("Hide transcript", isOn: setting(\.hideTranscript, default: true))
                Toggle("Advance automatically", isOn: setting(\.automaticAdvance, default: false))
            }
            .disabled(shadowing.storage.loadFailed || shadowing.playback.active != nil)
            HStack {
                Picker("Show", selection: $shadowing.filter) {
                    ForEach(ShadowingFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .frame(width: 260)
                TextField("Search cards with coaching notes", text: $shadowing.coachingSearch)
                    .textFieldStyle(.roundedBorder)
                if !shadowing.coachingSearch.isEmpty {
                    Button("Clear") { shadowing.coachingSearch = "" }
                }
                Spacer()
                Button("Start Practice") { _ = shadowing.start() }
                    .disabled(shadowing.storage.loadFailed || shadowing.sourceFailed
                              || !shadowing.visibleCards.contains(where: { !$0.suspended }))
            }
        }
    }

    private func setting<T>(_ keyPath: WritableKeyPath<ShadowingSettings, T>, default fallback: T) -> Binding<T> {
        Binding(
            get: { shadowing.deck?.settings[keyPath: keyPath] ?? fallback },
            set: { value in
                guard var settings = shadowing.deck?.settings else { return }
                settings[keyPath: keyPath] = value
                _ = shadowing.updateSettings(settings)
            }
        )
    }

    private func practice(_ card: ShadowingCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if shadowing.speaking {
                    Label("Your turn — \(Int(ceil(shadowing.remainingSpeakingTime))) seconds", systemImage: "mic.fill")
                        .font(.headline)
                } else if shadowing.awaitingRating {
                    Label("How did that go?", systemImage: "checkmark.circle").font(.headline)
                } else {
                    Label("Listen to \(card.turn.speaker)", systemImage: "ear").font(.headline)
                }
                Spacer()
                Text("Repetition \(shadowing.repetition) of \(shadowing.deck?.settings.repetitions ?? 1)")
                    .foregroundColor(.secondary)
            }
            if shadowing.showsTranscript {
                Text(card.turn.text.isEmpty ? "This turn has no transcript. Repeat what you hear." : card.turn.text)
                    .font(.title3)
                    .textSelection(.enabled)
            } else {
                Button("Reveal Transcript") { shadowing.revealTranscript() }
            }
            if !card.note.isEmpty {
                Text(card.note).font(.callout).foregroundColor(.secondary)
            }
            if let deckID = shadowing.sessionDeckID {
                ShadowingCoachingNoteView(
                    shadowing: shadowing,
                    key: ShadowingReviewKey(deckID: deckID, cardID: card.id),
                    turn: card.turn
                )
                .id(ShadowingReviewKey(deckID: deckID, cardID: card.id))
            }
            HStack {
                Button("Listen Again") { shadowing.listenAgain() }
                if shadowing.speaking {
                    Button(shadowing.countdownPaused ? "Resume Countdown" : "Pause Countdown") {
                        shadowing.toggleCountdown()
                    }
                    Button("Finished Speaking") { shadowing.finishSpeaking() }
                }
                Spacer()
                ForEach(ShadowingRating.allCases) { rating in
                    Button(rating.title) { _ = shadowing.rate(rating) }
                }
            }
        }
        .padding(14)
        .background(Color.accentColor.opacity(0.08))
        .cornerRadius(10)
    }

    private var cards: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if shadowing.visibleCards.isEmpty {
                    Text("No practice cards in this view.")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 100)
                }
                ForEach(shadowing.visibleCards) { card in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("\(shadowing.title(for: card.turn.trackID)) · \(SpeakerMapTime.format(card.turn.start))–\(SpeakerMapTime.format(card.turn.end))")
                                .font(.caption).foregroundColor(.secondary)
                            Spacer()
                            if card.suspended {
                                Text("Suspended").font(.caption).foregroundColor(.secondary)
                            } else if let due = card.dueAt {
                                Text(card.isDue(at: shadowing.now()) ? "Due now" : "Due \(due.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundColor(.secondary)
                            } else {
                                Text("New").font(.caption).foregroundColor(.accentColor)
                            }
                        }
                        if shadowing.activeCard?.id == card.id && !shadowing.showsTranscript {
                            Text("Transcript hidden during practice").foregroundColor(.secondary)
                        } else {
                            Text(card.turn.text.isEmpty ? "(No transcript)" : card.turn.text)
                        }
                        if !card.note.isEmpty {
                            Text("Note: " + card.note).font(.caption).foregroundColor(.secondary)
                        }
                        if let deckID = shadowing.deck?.id,
                           !(shadowing.activeCard?.id == card.id),
                           card.coachingNote != nil || card.lastRating == .again || card.lastRating == .hard {
                            ShadowingCoachingNoteView(
                                shadowing: shadowing,
                                key: ShadowingReviewKey(deckID: deckID, cardID: card.id),
                                turn: card.turn
                            )
                        }
                        if !shadowing.sourceFailed && shadowing.sourceChanged(card) {
                            Text("This turn changed in Speaker Map. Update the deck to practice it.")
                                .font(.caption).foregroundColor(.orange)
                        } else if let reason = SpeakerSequencePlayer.unavailableReason(card.turn, tracks: shadowing.tracks) {
                            Text(reason).font(.caption).foregroundColor(.orange)
                        }
                        HStack {
                            Text("\(card.attempts) attempts · \(card.lastRating?.title ?? "Not practiced")")
                                .font(.caption).foregroundColor(.secondary)
                            Spacer()
                            Button("Practice") { _ = shadowing.start(cardID: card.id) }
                                .disabled(card.suspended || shadowing.storage.loadFailed || shadowing.sourceFailed)
                            Button("Note…") {
                                noteText = card.note
                                shadowing.storage.dismissError()
                                editingNote = card
                            }
                            .disabled(shadowing.storage.loadFailed)
                            Button(card.suspended ? "Unsuspend" : "Suspend") {
                                _ = shadowing.toggleSuspended(card.id)
                            }
                            .disabled(shadowing.storage.loadFailed)
                            Button("Remove", role: .destructive) { _ = shadowing.removeCard(card.id) }
                                .disabled(shadowing.storage.loadFailed)
                        }
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(0.06))
                    .cornerRadius(8)
                }
            }
        }
    }

    private func openCreator() {
        speaker = shadowing.speakers.first ?? ""
        deckName = speaker.isEmpty ? "" : "Practice with \(speaker)"
        shadowing.storage.dismissError()
        showsCreator = true
    }

    private var creator: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Practice Deck").font(.title3.bold())
            TextField("Deck name", text: $deckName)
            Picker("Speaker", selection: $speaker) {
                Text("Choose a speaker").tag("")
                ForEach(shadowing.speakers, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            Stepper("Maximum turn length: \(Int(maximumDuration)) seconds", value: $maximumDuration, in: 5...120, step: 5)
            Stepper("Maximum cards: \(limit)", value: $limit, in: 5...500, step: 5)
            Text("Cards are collected from this speaker's turns across your episodes.")
                .font(.caption).foregroundColor(.secondary)
            if let error = shadowing.storage.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    showsCreator = false
                    shadowing.storage.dismissError()
                }
                Button("Create Deck") {
                    if shadowing.createDeck(name: deckName, speaker: speaker, maximumDuration: maximumDuration, limit: limit) {
                        showsCreator = false
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func noteEditor(_ card: ShadowingCard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Practice Note").font(.headline)
            TextEditor(text: $noteText)
                .frame(height: 150)
                .border(Color.secondary.opacity(0.3))
            if let error = shadowing.storage.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    editingNote = nil
                    shadowing.storage.dismissError()
                }
                Button("Save") {
                    if shadowing.saveNote(noteText, cardID: card.id) {
                        editingNote = nil
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
