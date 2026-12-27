import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct DictationReviewView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var review: DictationReviewModel
    private let onClose: () -> Void
    @State private var manualTarget = ""
    @State private var manualContext = ""
    @State private var linkManualCard = false
    @State private var editingNoteID: UUID?
    @State private var noteDraft = ""
    @State private var deletingID: UUID?
    @State private var confirmsDelete = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.review = model.dictationReview
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Dictation Mistake Review").font(.headline)
                Spacer()
                Button("Close") {
                    if review.close() { onClose() }
                }
                .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    summary
                    Divider()
                    session
                    Divider()
                    collection
                    Divider()
                    manualEntry
                    Divider()
                    settings
                }
                .padding(.trailing, 4)
                .disabled(review.loadFailed)
            }
            messages
        }
        .padding(14)
        .frame(width: 600, height: 660)
        .onAppear { review.open(player: model) }
        .onDisappear { _ = review.close() }
        .confirmationDialog("Delete this review card?", isPresented: $confirmsDelete) {
            Button("Delete Card", role: .destructive) {
                if let deletingID { _ = review.remove(deletingID) }
                deletingID = nil
            }
            Button("Cancel", role: .cancel) { deletingID = nil }
        }
        .accessibilityIdentifier("dictationReviewView")
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(review.dueCount) due")
                Spacer()
                Text("\(review.saved.records.filter { Calendar.current.isDate($0.date, inSameDayAs: review.now) }.count) of \(review.saved.settings.dailyLimit) reviews today")
                Spacer()
                Text("\(review.saved.cards.filter(\.isMastered).count) mastered")
            }
            .font(.caption)
            HStack {
                Toggle("Current episode only", isOn: $review.onlyCurrentEpisode)
                Spacer()
                Button("Collect Saved Mistakes") {
                    review.open(player: model)
                    _ = review.synchronize()
                }
            }
        }
    }

    @ViewBuilder
    private var session: some View {
        if let session = review.saved.session, let card = review.saved.currentCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Card \(session.index + 1) of \(session.cardIDs.count)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(card.episodeTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                ProgressView(value: Double(session.index), total: Double(max(1, session.cardIDs.count)))
                Text(session.feedback == nil ? card.maskedContext : card.context)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    if review.isListening {
                        Button("Stop Listening") { review.stopListening() }
                    } else {
                        Button("Play Audio") { _ = review.play(card) }
                            .disabled(card.trackID == nil || card.endTime <= card.startTime)
                    }
                    Button("Hint") { _ = review.showHint() }
                        .disabled(session.usedHint || session.feedback != nil)
                    Spacer()
                    Button("Skip") { _ = review.skipCurrent() }
                        .disabled(session.cardIDs.count - session.index <= 1)
                }
                if session.usedHint && session.feedback == nil {
                    Text(DictationPractice.hint(for: card.target))
                        .font(.body.monospaced())
                }
                TextField("Type the missing words", text: $review.answer)
                    .textFieldStyle(.roundedBorder)
                    .disabled(session.feedback != nil)
                    .onSubmit {
                        if review.saved.session?.feedback == nil {
                            _ = review.checkAnswer()
                        }
                    }
                    .accessibilityIdentifier("dictationReviewAnswer")
                if let feedback = session.feedback {
                    feedbackView(card: card, feedback: feedback)
                } else {
                    HStack {
                        Button("Check Answer") { _ = review.checkAnswer() }
                            .disabled(review.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("Reveal Answer") { _ = review.checkAnswer(reveal: true) }
                    }
                }
                if !card.note.isEmpty {
                    Text(card.note).font(.caption).foregroundStyle(.secondary)
                }
                sessionControls
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let session = review.saved.session, session.isFinished {
                    Text("Session finished: \(session.correct) of \(session.completed) answers correct")
                        .font(.subheadline.weight(.semibold))
                }
                Button("Start Review") { _ = review.startSession() }
                    .disabled(review.dueCount == 0)
                    .accessibilityIdentifier("dictationReviewStart")
                if review.dueCount == 0 {
                    if let next = review.saved.cards.filter({ !$0.suspended }).map(\.dueAt).min() {
                        Text("Next review: \(next.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Mistakes from dictation practice will appear here for review.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if review.saved.session != nil || review.saved.undo != nil {
                    sessionControls
                }
            }
        }
    }

    private func feedbackView(card: DictationReviewCard, feedback: DictationReviewFeedback) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                feedback.correct ? "Correct" : (feedback.revealed ? "Answer revealed" : "Not quite"),
                systemImage: feedback.correct ? "checkmark.circle.fill" : "arrow.counterclockwise.circle"
            )
            .foregroundStyle(feedback.correct ? Color.green : Color.orange)
            Text(card.target).font(.body.weight(.semibold)).textSelection(.enabled)
            if !feedback.correct && !card.previousAnswer.isEmpty {
                Text("Earlier answer: \(card.previousAnswer)").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                ForEach(review.saved.allowedGrades) { grade in
                    let scheduled = DictationReviewState.scheduled(card, grade: grade, now: review.now)
                    Button {
                        _ = review.grade(grade)
                    } label: {
                        VStack(spacing: 2) {
                            Text(grade.title)
                            Text(intervalText(scheduled.dueAt.timeIntervalSince(review.now)))
                                .font(.caption2)
                        }
                    }
                }
            }
        }
    }

    private func intervalText(_ seconds: TimeInterval) -> String {
        if seconds < 3_600 {
            return "\(max(1, Int((seconds / 60).rounded()))) min"
        }
        let days = seconds / 86_400
        return String(format: "%.1f days", days)
    }

    private var sessionControls: some View {
        HStack {
            Button("Undo Last Review") { _ = review.undoLastReview() }
                .disabled(review.saved.undo == nil)
            Spacer()
            if review.saved.session != nil {
                Button(review.saved.session?.isFinished == true ? "Dismiss Summary" : "End Session") {
                    _ = review.endSession()
                }
            }
        }
    }

    private var collection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Collection (\(review.saved.cards.count))").font(.subheadline.weight(.semibold))
                Spacer()
                Picker("Show", selection: $review.filter) {
                    ForEach(DictationReviewFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .frame(width: 190)
            }
            TextField("Search review cards", text: $review.search)
                .textFieldStyle(.roundedBorder)
            if review.visibleCards.isEmpty {
                Text("No review cards match this view").font(.caption).foregroundStyle(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(review.visibleCards) { card in
                    cardRow(card)
                    Divider()
                }
            }
        }
    }

    private func cardRow(_ card: DictationReviewCard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(card.target).font(.body.weight(.medium))
                Spacer()
                Menu {
                    Button("Play Audio") { _ = review.play(card) }
                        .disabled(card.trackID == nil || card.endTime <= card.startTime)
                    Button("Postpone One Day") { _ = review.postpone(card.id) }
                        .disabled(card.suspended)
                    Button(card.suspended ? "Resume Card" : "Suspend Card") {
                        _ = review.setSuspended(card.id, !card.suspended)
                    }
                    Button("Edit Note") {
                        editingNoteID = card.id
                        noteDraft = card.note
                    }
                    Button("Delete Card", role: .destructive) {
                        deletingID = card.id
                        confirmsDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .frame(width: 36)
            }
            Text(card.episodeTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack {
                if card.suspended {
                    Text("Suspended")
                } else if card.isDue(at: review.now) {
                    Text("Due now").foregroundStyle(.orange)
                } else {
                    Text("Next: \(card.dueAt.formatted(date: .abbreviated, time: .shortened))")
                }
                Spacer()
                Text("Missed \(card.occurrences + card.lapses) times")
            }
            .font(.caption)
            if editingNoteID == card.id {
                TextField("Memory note", text: $noteDraft)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Save Note") {
                        if review.updateNote(card.id, note: noteDraft) {
                            editingNoteID = nil
                        }
                    }
                    Button("Cancel") { editingNoteID = nil }
                }
            } else if !card.note.isEmpty {
                Text(card.note).font(.caption)
            }
        }
    }

    private var manualEntry: some View {
        DisclosureGroup("Add a Word or Phrase") {
            VStack(alignment: .leading, spacing: 6) {
                TextField("Word or phrase", text: $manualTarget)
                    .textFieldStyle(.roundedBorder)
                TextField("Sentence containing the word or phrase (optional)", text: $manualContext)
                    .textFieldStyle(.roundedBorder)
                Toggle("Link to current episode", isOn: $linkManualCard)
                    .disabled(model.currentTrack == nil)
                Button("Add Card") {
                    if review.addManual(target: manualTarget, context: manualContext, attachToCurrentEpisode: linkManualCard) {
                        manualTarget = ""
                        manualContext = ""
                    }
                }
                .disabled(manualTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
    }

    private func setting<Value>(_ keyPath: WritableKeyPath<DictationReviewSettings, Value>) -> Binding<Value> {
        Binding(
            get: { review.saved.settings[keyPath: keyPath] },
            set: { value in
                var settings = review.saved.settings
                settings[keyPath: keyPath] = value
                _ = review.updateSettings(settings)
            }
        )
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Review Settings").font(.subheadline.weight(.semibold))
            Toggle("Automatically collect dictation mistakes", isOn: setting(\.collectAutomatically))
            Stepper("Cards per session: \(review.saved.settings.sessionSize)", value: setting(\.sessionSize), in: 1...50)
            Stepper("Daily review limit: \(review.saved.settings.dailyLimit)", value: setting(\.dailyLimit), in: 1...500)
            Button("Export Markdown", action: exportCollection)
                .disabled(review.saved.cards.isEmpty)
        }
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let error = review.errorText {
                HStack(alignment: .top) {
                    Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if review.loadFailed {
                        Button("Retry or Reset Saved Data") { _ = review.recover() }
                            .help("Retry reading saved data. If it is corrupted, keep a backup and reset it")
                    } else {
                        Button("Dismiss") { review.dismissError() }
                    }
                }
            }
            if let status = review.statusText {
                Text(status).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }

    private func exportCollection() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "Dictation Mistake Review.md"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = review.export(to: url)
    }
}
