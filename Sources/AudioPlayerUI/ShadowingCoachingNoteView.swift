import SwiftUI
import AudioPlayerCore

@MainActor
extension SpeakerShadowingModel {
    @discardableResult
    func saveCoachingNote(
        _ text: String,
        focus: ShadowingCoachingFocus,
        for key: ShadowingReviewKey,
        expectedTurn: SpeakerTurn,
        expectedNote: ShadowingCoachingNote?
    ) -> Bool {
        guard canUseDailyReview() else { return false }
        let date = now()
        let success = storage.change("Saved coaching note", recordUndo: false) { state in
            try state.saveCoachingNote(
                text,
                focus: focus,
                for: key,
                expectedTurn: expectedTurn,
                expectedNote: expectedNote,
                at: date
            )
        }
        if success { updateCoachingNoteUndoHistory(for: key) }
        return success
    }

    @discardableResult
    func deleteCoachingNote(for key: ShadowingReviewKey, expectedNote: ShadowingCoachingNote?) -> Bool {
        guard canUseDailyReview() else { return false }
        let date = now()
        let success = storage.change("Deleted coaching note", recordUndo: false) { state in
            try state.deleteCoachingNote(for: key, expectedNote: expectedNote, at: date)
        }
        if success { updateCoachingNoteUndoHistory(for: key) }
        return success
    }

    func updateCoachingNoteUndoHistory(for key: ShadowingReviewKey) {
        let card = storage.saved.reviewCard(key)
        storage.updateUndoHistory { previous in
            previous.replaceCoachingNote(for: key, with: card?.coachingNote, revisions: card?.coachingRevisions)
        }
    }

    @discardableResult
    func selectFilteredFollowUpCards(_ identifier: String, query: ShadowingCoachingQuery) -> Bool {
        guard canUseDailyReview() else { return false }
        do {
            let summary = try focusedSummary(identifier)
            let shown = Set(summary.filteredCards(
                query,
                tracks: tracks,
                includeTranscript: !dailyReview.settings.hideTranscript
            ).map { $0.id })
            let available = summary.cards.filter { $0.canPracticeAgain }
            guard available.contains(where: { shown.contains($0.id) }) else {
                throw SpeakerMapError.invalid("None of the shown cards are available for another focused practice")
            }
            return storage.change("Selected shown cards for follow-up practice", recordUndo: false) { state in
                try state.updateFocusedSession(identifier) { session in
                    guard session.isFinished else {
                        throw SpeakerMapError.invalid("Finish this focused practice before choosing follow-up cards")
                    }
                    session.focusedFollowUpExcluded = summary.cards.map { $0.id }.filter { !shown.contains($0) }
                }
            }
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func exportFilteredFocusedSummary(_ identifier: String, query: ShadowingCoachingQuery, to url: URL) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        do {
            let summary = try focusedSummary(identifier)
            let hide = dailyReview.settings.hideTranscript
            guard !summary.filteredCards(query, tracks: tracks, includeTranscript: !hide).isEmpty else {
                throw SpeakerMapError.invalid("No cards match the current filters")
            }
            return storage.export(
                summary.markdown(tracks: tracks, filter: query, includeTranscriptInSearch: !hide),
                to: url,
                tracks: tracks,
                speakerMap: player.speakerMap
            )
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }
}

struct ShadowingCoachingNoteView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    let key: ShadowingReviewKey
    let turn: SpeakerTurn
    var allowsCreation = true

    @State private var editing: ShadowingReviewKey?

    private var card: ShadowingCard? {
        shadowing.storage.saved.reviewCard(key)
    }

    private var blocked: Bool {
        shadowing.storage.loadFailed || shadowing.sourceFailed
    }

    var body: some View {
        let current = card
        let note = current?.coachingNote
        VStack(alignment: .leading, spacing: 6) {
            if let note {
                HStack(alignment: .firstTextBaseline) {
                    Label("Coaching note — \(note.focus.title)", systemImage: "text.bubble")
                        .font(.callout.weight(.semibold))
                    Spacer()
                    Text("Updated \(note.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundColor(.secondary)
                }
                Text(note.text)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let current, note.turn != current.turn {
                    Text("This speaker turn changed after the note was written. Edit and save the note to confirm it still applies.")
                        .font(.caption).foregroundColor(.orange)
                }
            }
            if let current {
                if current.turn != turn {
                    if note != nil {
                        Text("Open this card in its practice deck to update the coaching note for the changed turn.")
                            .font(.caption).foregroundColor(.orange)
                    }
                } else if note != nil || allowsCreation {
                    Button(note == nil ? "Add Coaching Note…" : "Edit Coaching Note…") {
                        openEditor()
                    }
                    .disabled(blocked)
                }
                if current.turn != turn, note != nil {
                    Button("Review or Delete Coaching Note…") { openEditor() }
                        .disabled(blocked)
                }
            } else if allowsCreation {
                Text("Coaching notes are unavailable because this card or its practice deck was removed.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(note == nil ? 0 : 8)
        .background(note == nil ? Color.clear : Color.orange.opacity(0.08))
        .cornerRadius(6)
        .sheet(item: $editing, onDismiss: nil) { selected in
            ShadowingCoachingEditor(shadowing: shadowing, key: selected, expectedTurn: turn)
        }
    }

    private func openEditor() {
        shadowing.storage.dismissError()
        if shadowing.speaking && !shadowing.countdownPaused {
            shadowing.toggleCountdown()
        }
        editing = key
    }
}

private struct ShadowingCoachingEditor: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    @Environment(\.dismiss) private var dismiss
    let key: ShadowingReviewKey
    let expectedTurn: SpeakerTurn

    @State private var original: ShadowingCoachingNote?
    @State private var text: String
    @State private var focus: ShadowingCoachingFocus
    @State private var error: String?
    @State private var confirmsDelete = false

    init(shadowing: SpeakerShadowingModel, key: ShadowingReviewKey, expectedTurn: SpeakerTurn) {
        self.shadowing = shadowing
        self.key = key
        self.expectedTurn = expectedTurn
        let note = shadowing.storage.saved.reviewCard(key)?.coachingNote
        _original = State(initialValue: note)
        _text = State(initialValue: note?.text ?? "")
        _focus = State(initialValue: note?.focus ?? .pronunciation)
    }

    private var current: ShadowingCard? {
        shadowing.storage.saved.reviewCard(key)
    }

    private var count: Int {
        ShadowingCoachingNote.normalized(text).count
    }

    private var blocked: Bool {
        shadowing.storage.loadFailed || shadowing.sourceFailed
    }

    private var conflict: Bool {
        current?.coachingNote != original
    }

    private var canSave: Bool {
        !blocked && !conflict && current?.turn == expectedTurn && count > 0
            && count <= ShadowingCoachingNote.maximumLength
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(original == nil ? "Add Coaching Note" : "Edit Coaching Note")
                .font(.title3.bold())
            Text(expectedTurn.speaker)
                .font(.caption).foregroundColor(.secondary)
            Picker("Focus", selection: $focus) {
                ForEach(ShadowingCoachingFocus.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            Text(focus.prompt)
                .foregroundColor(.secondary)
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 150)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                .accessibilityLabel("Coaching note")
            HStack {
                Text("This note appears in later practice and is separate from the card's general note.")
                Spacer()
                Text("\(count) / \(ShadowingCoachingNote.maximumLength)")
                    .foregroundColor(count > ShadowingCoachingNote.maximumLength ? .red : .secondary)
            }
            .font(.caption)

            if current == nil {
                Text("This card or its practice deck was removed.")
                    .foregroundColor(.red)
            } else if current?.turn != expectedTurn {
                Text("This card changed in Speaker Map. You can delete the saved note, or close this editor and open the current card.")
                    .foregroundColor(.orange)
            }
            if current != nil && conflict {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The saved coaching note changed while this editor was open.")
                        .foregroundColor(.orange)
                    if let latest = current?.coachingNote {
                        Text("\(latest.focus.title): \(latest.text)")
                            .font(.callout).textSelection(.enabled)
                    } else {
                        Text("The saved coaching note was deleted.")
                            .font(.callout)
                    }
                    Button("Reload Saved Note") {
                        let latest = current?.coachingNote
                        original = latest
                        text = latest?.text ?? ""
                        focus = latest?.focus ?? .pronunciation
                        error = nil
                    }
                }
            }
            if let error {
                Text(error).foregroundColor(.red)
            } else if blocked {
                Text("Recover saved data before changing coaching notes.")
                    .foregroundColor(.red)
            }

            HStack {
                if original != nil {
                    Button("Delete Note", role: .destructive) { confirmsDelete = true }
                        .disabled(blocked || conflict || current == nil)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save Note") {
                    if shadowing.saveCoachingNote(
                        text,
                        focus: focus,
                        for: key,
                        expectedTurn: expectedTurn,
                        expectedNote: original
                    ) {
                        dismiss()
                    } else {
                        error = shadowing.storage.errorText ?? "Could not save the coaching note"
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 520)
        .confirmationDialog("Delete this coaching note?", isPresented: $confirmsDelete) {
            Button("Delete Note", role: .destructive) {
                if shadowing.deleteCoachingNote(for: key, expectedNote: original) {
                    dismiss()
                } else {
                    error = shadowing.storage.errorText ?? "Could not delete the coaching note"
                }
            }
        } message: {
            Text("The deleted note will remain in Coaching Impact revision history, where you can restore it. The card's general note and practice progress will be kept.")
        }
    }
}

struct ShadowingCoachingFilterView: View {
    @Binding var query: ShadowingCoachingQuery
    let shown: Int
    let total: Int
    let hidesTranscript: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Search coaching notes, speakers or episodes", text: $query.text)
                    .textFieldStyle(.roundedBorder)
                Picker("Coaching notes", selection: $query.filter) {
                    ForEach(ShadowingCoachingFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .labelsHidden()
                .frame(width: 230)
                Picker("Focus", selection: $query.focus) {
                    Text("All focus areas").tag(Optional<ShadowingCoachingFocus>.none)
                    ForEach(ShadowingCoachingFocus.allCases) { focus in
                        Text(focus.title).tag(Optional(focus))
                    }
                }
                .labelsHidden()
                .frame(width: 160)
                if query.isActive {
                    Button("Clear Filters") { query = ShadowingCoachingQuery() }
                }
            }
            HStack {
                Text("Showing \(shown) of \(total) cards. Filters do not change the cards selected for follow-up practice.")
                if hidesTranscript {
                    Text("Hidden transcripts are not searched.")
                }
                Spacer()
            }
            .font(.caption).foregroundColor(.secondary)
        }
    }
}
