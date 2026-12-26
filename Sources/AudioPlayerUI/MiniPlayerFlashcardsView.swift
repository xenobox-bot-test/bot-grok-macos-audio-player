import SwiftUI
import AudioPlayerCore

public struct MiniPlayerFlashcardsView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    private func draftBinding(_ keyPath: WritableKeyPath<MiniPlayerFlashcardDraft, String>) -> Binding<String> {
        Binding(
            get: { model.miniPlayerFlashcardDraft?[keyPath: keyPath] ?? "" },
            set: { value in model.miniPlayerFlashcardDraft?[keyPath: keyPath] = value }
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Flashcards")
                    .font(.headline)
                Spacer()
                Picker("Episodes", selection: Binding(
                    get: { model.miniPlayerFlashcardDeck.scope },
                    set: { model.setMiniPlayerFlashcardScope($0) }
                )) {
                    ForEach(MiniPlayerFlashcardScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 230)
                .disabled(model.miniPlayerFlashcardLoadFailed)
                .accessibilityIdentifier("miniPlayerFlashcardScope")
            }
            if model.miniPlayerFlashcardDraft != nil {
                editor
            } else {
                HStack {
                    Button("New Card") {
                        model.beginNewMiniPlayerFlashcard()
                    }
                    .accessibilityIdentifier("miniPlayerFlashcardNew")
                    Button("From Current Transcript Line") {
                        _ = model.beginMiniPlayerFlashcard()
                    }
                    .disabled(model.miniPlayerTranscriptCurrentLine == nil)
                    .accessibilityIdentifier("miniPlayerFlashcardFromCurrentLine")
                    Spacer()
                }
                .disabled(model.miniPlayerFlashcardLoadFailed)
                review
                Divider()
                collection
            }
            messages
        }
        .padding(12)
        .frame(width: 420)
        .controlSize(.small)
        .accessibilityIdentifier("miniPlayerFlashcardsPopover")
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.miniPlayerFlashcardDraft?.editingID == nil ? "New Flashcard" : "Edit Flashcard")
                .font(.subheadline.weight(.semibold))
            if let title = model.miniPlayerFlashcardDraft?.episodeTitle {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text("Question")
                .font(.caption)
            TextField("Question", text: draftBinding(\.question), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...5)
                .accessibilityIdentifier("miniPlayerFlashcardQuestion")
            Text("Answer")
                .font(.caption)
            TextField("Answer", text: draftBinding(\.answer), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...6)
                .accessibilityIdentifier("miniPlayerFlashcardAnswer")
            HStack {
                Spacer()
                Button("Cancel") {
                    model.cancelMiniPlayerFlashcardDraft()
                }
                .accessibilityIdentifier("miniPlayerFlashcardCancel")
                Button("Save Flashcard") {
                    _ = model.saveMiniPlayerFlashcardDraft()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.miniPlayerFlashcardLoadFailed)
                .accessibilityIdentifier("miniPlayerFlashcardSave")
            }
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let card = model.miniPlayerReviewFlashcard {
                Text("\(model.miniPlayerDueFlashcards.count) due for review")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(card.question)
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("miniPlayerFlashcardReviewQuestion")
                if model.miniPlayerFlashcardRevealedID == card.id {
                    Text(card.answer)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("miniPlayerFlashcardReviewAnswer")
                    HStack {
                        ForEach(MiniPlayerFlashcardRating.allCases) { rating in
                            Button(card.ratingTitle(rating, now: model.currentDate())) {
                                _ = model.rateMiniPlayerFlashcard(id: card.id, rating: rating)
                            }
                            .accessibilityIdentifier("miniPlayerFlashcardRate_\(rating.rawValue)")
                        }
                    }
                } else {
                    HStack {
                        Button("Show Answer") {
                            model.revealMiniPlayerFlashcard(id: card.id)
                        }
                        .accessibilityIdentifier("miniPlayerFlashcardReveal")
                        if model.miniPlayerDueFlashcards.count > 1 {
                            Button("Next Card") {
                                model.skipMiniPlayerFlashcard()
                            }
                            .accessibilityIdentifier("miniPlayerFlashcardSkip")
                        }
                        Spacer()
                        if card.trackID != nil {
                            Button("Open Audio") {
                                _ = model.openMiniPlayerFlashcardSource(id: card.id)
                            }
                            .disabled(!model.canOpenMiniPlayerFlashcardSource(card))
                        }
                    }
                }
            } else {
                Text(model.miniPlayerScopedFlashcards.isEmpty
                     ? "Create a flashcard to remember something from this episode"
                     : "No flashcards are due for review")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerFlashcardReviewEmpty")
            }
        }
    }

    private var collection: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Search flashcards", text: $model.miniPlayerFlashcardSearchText)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("miniPlayerFlashcardSearch")
            if model.miniPlayerVisibleFlashcards.isEmpty {
                Text(model.miniPlayerScopedFlashcards.isEmpty ? "No saved flashcards" : "No flashcards match your search")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(model.miniPlayerVisibleFlashcards) { card in
                            HStack(alignment: .top, spacing: 6) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.question)
                                        .lineLimit(2)
                                    Text(card.dueAt <= model.currentDate()
                                         ? "Due now"
                                         : "Next review \(card.dueAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                if card.trackID != nil {
                                    Button {
                                        _ = model.openMiniPlayerFlashcardSource(id: card.id)
                                    } label: {
                                        Image(systemName: "waveform")
                                    }
                                    .disabled(!model.canOpenMiniPlayerFlashcardSource(card))
                                    .help("Open the audio for this flashcard")
                                }
                                Button {
                                    _ = model.editMiniPlayerFlashcard(id: card.id)
                                } label: {
                                    Image(systemName: "pencil")
                                }
                                .help("Edit flashcard")
                                .accessibilityIdentifier("miniPlayerFlashcardEdit_\(card.id.uuidString)")
                                Button {
                                    _ = model.deleteMiniPlayerFlashcard(id: card.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .help("Delete flashcard")
                                .accessibilityIdentifier("miniPlayerFlashcardDelete_\(card.id.uuidString)")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .frame(maxHeight: 200)
            }
        }
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error = model.miniPlayerFlashcardErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("miniPlayerFlashcardError")
            }
            if model.miniPlayerFlashcardLoadFailed {
                Button("Recover Flashcards") {
                    _ = model.recoverMiniPlayerFlashcards()
                }
                .help("Keep a backup of the unreadable file and start with an empty deck")
                .accessibilityIdentifier("miniPlayerFlashcardRecover")
            }
            HStack {
                if let status = model.miniPlayerFlashcardStatusText {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("miniPlayerFlashcardStatus")
                }
                Spacer()
                if model.canUndoMiniPlayerFlashcardChange {
                    Button("Undo") {
                        _ = model.undoMiniPlayerFlashcardChange()
                    }
                    .accessibilityIdentifier("miniPlayerFlashcardUndo")
                }
                if model.miniPlayerFlashcardStatusText != nil || (model.miniPlayerFlashcardErrorText != nil && !model.miniPlayerFlashcardLoadFailed) {
                    Button("Dismiss") {
                        model.dismissMiniPlayerFlashcardMessage()
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}
