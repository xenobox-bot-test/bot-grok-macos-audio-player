import SwiftUI
import AudioPlayerCore

struct ReviewCueBadge: View {
    let state: ReviewReplayState
    let key: ReviewRecallKey
    var showMissing = false

    var body: some View {
        let presentation = state.hintPresentation(for: key)
        if presentation.cue != nil {
            Label(presentation.automatic ? "Automatic Cue" : "Memory Cue", systemImage: "lightbulb.fill")
                .font(.caption)
                .foregroundColor(.accentColor)
                .help(presentation.automatic
                      ? "This clip shows its memory cue automatically"
                      : "This clip has a memory cue you can show during review")
        } else if showMissing {
            Label("No Memory Cue", systemImage: "lightbulb")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

struct ReviewMemoryHintView: View {
    @ObservedObject var replay: ReviewReplayModel
    let item: ReviewRecallItem
    let revealed: Bool

    var body: some View {
        let presentation = replay.hintPresentation(for: item.id)
        VStack(alignment: .leading, spacing: 0) {
            if let cue = presentation.cue {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Button {
                            replay.setMemoryHintVisible(item.id, visible: !presentation.visible, revealed: revealed)
                        } label: {
                            Label(presentation.visible ? "Hide Hint" : "Show Hint",
                                  systemImage: presentation.visible ? "eye.slash" : "lightbulb")
                        }
                        .accessibilityIdentifier("reviewMemoryHintToggle")
                        if presentation.automatic {
                            Text(replay.saved.hintPreferences.mode == .always
                                 ? "Hints are shown for every clip"
                                 : "Shown automatically because this clip is often forgotten")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    if presentation.visible {
                        Text(cue)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color.yellow.opacity(0.12))
                            .cornerRadius(6)
                            .accessibilityIdentifier("reviewMemoryHintText")
                    }
                }
            }
        }
        .onAppear {
            replay.recordAutomaticHintExposure(item.id, revealed: revealed)
        }
        .onChange(of: presentation.visible) { _ in
            replay.recordAutomaticHintExposure(item.id, revealed: revealed)
        }
        .onChange(of: revealed) { value in
            replay.recordAutomaticHintExposure(item.id, revealed: value)
        }
    }
}

struct ReviewAnnotationPanel: View {
    enum Display {
        case full
        case controlsOnly
        case editorOnly
        case list
    }

    @ObservedObject var replay: ReviewReplayModel
    let item: ReviewRecallItem
    var compact = false
    var display: Display = .full

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if display == .controlsOnly ||
                (display == .list && (replay.annotationDraft == nil ||
                 replay.annotationDraft?.key != item.id ||
                 replay.annotationDraft?.openedFromCoverage == true)) {
                controls
                    .disabled(replay.annotationDraft != nil)
            } else if let draft = replay.annotationDraft {
                if draft.key == item.id {
                    editor(draft)
                } else {
                    HStack {
                        Text("You have an unsaved note or memory cue for another clip.")
                            .font(.caption).foregroundColor(.orange)
                        Spacer()
                        Button("Save Previous Edit") { _ = replay.saveAnnotation() }
                        Button("Discard Previous Edit") { replay.cancelAnnotation() }
                    }
                }
            } else if display == .full {
                controls
            }
        }
    }

    private var controls: some View {
        let cue = replay.saved.memoryCue(for: item.id)
        let undo = replay.saved.lastAnnotationChange(for: item.id)
        let redo = replay.saved.lastAnnotationChange(for: item.id, redo: true)
        return HStack(spacing: 8) {
            Button {
                _ = replay.beginAnnotation(item)
            } label: {
                Label(cue == nil ? "Edit Notes and Add Cue" : "Edit Notes and Cue", systemImage: "square.and.pencil")
            }
            .accessibilityIdentifier("reviewAnnotationEditButton")
            if cue != nil && !compact {
                Button("Remove Cue") { _ = replay.removeMemoryCue(item) }
                    .accessibilityIdentifier("reviewAnnotationRemoveCueButton")
            }
            Spacer()
            if let undo {
                Button {
                    _ = replay.undoAnnotation(item.id)
                } label: {
                    Label("Undo Edit", systemImage: "arrow.uturn.backward")
                }
                .help("Undo: " + undo.summary)
                .accessibilityIdentifier("reviewAnnotationUndoButton")
            }
            if let redo {
                Button {
                    _ = replay.redoAnnotation(item.id)
                } label: {
                    Label("Redo Edit", systemImage: "arrow.uturn.forward")
                }
                .help("Redo: " + redo.summary)
                .accessibilityIdentifier("reviewAnnotationRedoButton")
            }
        }
        .disabled(!replay.canEdit)
    }

    private func binding<Value>(
        _ path: WritableKeyPath<ReviewAnnotationDraft, Value>,
        fallback: Value
    ) -> Binding<Value> {
        let key = item.id
        return Binding<Value>(
            get: {
                guard let draft = replay.annotationDraft, draft.key == key else { return fallback }
                return draft[keyPath: path]
            },
            set: { value in
                guard replay.annotationDraft?.key == key else { return }
                replay.annotationDraft?[keyPath: path] = value
            }
        )
    }

    private func editor(_ draft: ReviewAnnotationDraft) -> some View {
        let cueCount = draft.cue.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }.joined(separator: " ").count
        let noteCount = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines).count
        let invalid = cueCount > ReviewAnnotationText.maximumCue || noteCount > ReviewAnnotationText.maximumNotes
        let suggestion = ReviewAnnotationText.suggestedCue(for: item.clip)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Memory Cue").font(.headline)
                Spacer()
                Text("\(cueCount) / \(ReviewAnnotationText.maximumCue)")
                    .font(.caption).monospacedDigit()
                    .foregroundColor(cueCount > ReviewAnnotationText.maximumCue ? .red : .secondary)
            }
            HStack {
                TextField("A short reminder to see before the full notes", text: binding(\.cue, fallback: ""))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("reviewAnnotationCueField")
                if !suggestion.isEmpty {
                    Button("Use First Letters") {
                        replay.annotationDraft?.cue = suggestion
                    }
                    .help("Create a hint from the first letters of this clip")
                }
                if !draft.cue.isEmpty {
                    Button("Clear") { replay.annotationDraft?.cue = "" }
                }
            }
            if ReviewAnnotationText.revealsAnswer(draft.cue, clip: item.clip) {
                Label("This cue contains the full title or notes and may give away the answer.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundColor(.orange)
            }
            HStack {
                Text("Clip Notes").font(.headline)
                Spacer()
                Text("\(noteCount) / \(ReviewAnnotationText.maximumNotes)")
                    .font(.caption).monospacedDigit()
                    .foregroundColor(noteCount > ReviewAnnotationText.maximumNotes ? .red : .secondary)
            }
            TextEditor(text: binding(\.notes, fallback: ""))
                .font(.body)
                .frame(minHeight: 90, maxHeight: 180)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.secondary.opacity(0.3))
                )
                .accessibilityIdentifier("reviewAnnotationNotesField")
            if draft.originalCopies.count > 1 {
                Toggle("Use these notes in all \(draft.originalCopies.count) copies of this clip",
                       isOn: binding(\.applyToAllCopies, fallback: false))
                Text("The memory cue is shared by every copy of this clip.")
                    .font(.caption).foregroundColor(.secondary)
            }
            HStack {
                Text("Saving keeps your review schedule and playback unchanged.")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Cancel") { replay.cancelAnnotation() }
                    .accessibilityIdentifier("reviewAnnotationCancelButton")
                Button("Save") { _ = replay.saveAnnotation() }
                    .buttonStyle(.borderedProminent)
                    .disabled(invalid || !replay.canEdit)
                    .accessibilityIdentifier("reviewAnnotationSaveButton")
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }
}

struct ReviewHintSettingsView: View {
    @ObservedObject var replay: ReviewReplayModel

    private func binding<Value>(_ path: WritableKeyPath<ReviewHintPreferences, Value>) -> Binding<Value> {
        Binding<Value>(
            get: { replay.saved.hintPreferences[keyPath: path] },
            set: { value in
                var preferences = replay.saved.hintPreferences
                preferences[keyPath: path] = value
                _ = replay.updateHintPreferences(preferences)
            }
        )
    }

    var body: some View {
        let preferences = replay.saved.hintPreferences
        VStack(alignment: .leading, spacing: 8) {
            Picker("Memory Cues", selection: binding(\.mode)) {
                ForEach(ReviewHintMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .frame(maxWidth: 420)
            .accessibilityIdentifier("reviewHintModePicker")
            if preferences.mode == .automatic {
                Stepper(
                    "Show automatically after \(preferences.difficultyThreshold) forgotten \(preferences.difficultyThreshold == 1 ? "review" : "reviews")",
                    value: binding(\.difficultyThreshold),
                    in: 1...10
                )
                Toggle("Stop showing automatically after three Good or Easy reviews in a row",
                       isOn: binding(\.hideAfterRecovery))
            }
        }
        .disabled(!replay.canEdit)
    }
}

struct ReviewCueCoverageView: View {
    @ObservedObject var replay: ReviewReplayModel
    let playlistID: UUID?
    let weeksAgo: Int
    @State private var showsMissing = false

    var body: some View {
        let coverage = replay.cueCoverage(playlistID: playlistID, weeksAgo: weeksAgo)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Memory Cue Coverage", systemImage: "lightbulb").font(.headline)
                Spacer()
                Text("\(coverage.withCue) of \(coverage.total) active clips (\(Int((coverage.fraction * 100).rounded()))%)")
                    .font(.caption).monospacedDigit()
            }
            ProgressView(value: coverage.fraction)
            Text("Difficult clips: \(coverage.difficultWithCue) of \(coverage.difficult) have a cue. \(coverage.automatic) clips show their cue automatically.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 16) {
                Text("With a hint: " + retention(coverage.hintedRemembered, total: coverage.hintedReviews))
                Text("Without a hint: " + retention(coverage.unhintedRemembered, total: coverage.unhintedReviews))
            }
            .font(.caption)
            Text("Hint results cover the selected 7 days. Coverage counts current active clips.")
                .font(.caption2).foregroundColor(.secondary)
            if !coverage.missingDifficult.isEmpty {
                DisclosureGroup("Difficult Clips Without a Cue (\(coverage.missingDifficult.count))", isExpanded: $showsMissing) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(coverage.missingDifficult) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.clip.title)
                                    Text(item.clip.source.episodeTitle)
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("Add Cue") {
                                    if replay.beginAnnotation(item) {
                                        replay.annotationDraft?.openedFromCoverage = true
                                    }
                                }
                                    .disabled(!replay.canEdit || replay.annotationDraft != nil)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.callout)
            }
            if let draft = replay.annotationDraft, draft.openedFromCoverage {
                if let item = replay.saved.insightItems(playlistID: draft.location.playlistID)
                    .first(where: { $0.id == draft.key && $0.clip.id == draft.location.clipID }) {
                    Text(item.clip.title).font(.headline)
                    ReviewAnnotationPanel(replay: replay, item: item, display: .editorOnly)
                } else {
                    HStack {
                        Text("The clip you were editing is no longer available.")
                        Spacer()
                        Button("Discard Edit") { replay.cancelAnnotation() }
                    }
                }
            }
            DisclosureGroup("Memory Cue Settings") {
                ReviewHintSettingsView(replay: replay).padding(.top, 6)
            }
            .font(.callout)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private func retention(_ remembered: Int, total: Int) -> String {
        guard total > 0 else { return "No reviews" }
        let percent = Int((Double(remembered) / Double(total) * 100).rounded())
        return "\(remembered) of \(total) remembered (\(percent)%)"
    }
}
