import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct DictationPracticeView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var practice: DictationPracticeModel
    private let onClose: () -> Void
    @State private var confirmsReset = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.practice = model.dictationPractice
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dictation Practice").font(.headline)
                    if !practice.episodeTitle.isEmpty {
                        Text(practice.episodeTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button("Close") {
                    practice.close()
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
            }
            if model.currentTrack?.id != practice.trackID {
                HStack {
                    Text("The current episode changed.")
                    Spacer()
                    Button("Load Current Episode") {
                        practice.open(player: model)
                    }
                }
                .font(.caption)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    summary
                    if practice.selectedLine != nil {
                        exercise
                        Divider()
                        lineList
                    } else {
                        Text("Choose an episode with a transcript to practice writing what you hear.")
                            .foregroundStyle(.secondary)
                        Button("Reload Transcript") {
                            practice.open(player: model, reload: true)
                        }
                        .disabled(model.currentTrack == nil)
                    }
                    Divider()
                    settings
                    savedEpisodes
                }
                .padding(.trailing, 4)
            }
            messages
        }
        .padding(14)
        .frame(width: 540, height: 620)
        .onAppear { practice.open(player: model) }
        .onDisappear { practice.close() }
        .onChange(of: model.currentTrack?.id) { _ in
            practice.open(player: model)
        }
        .confirmationDialog("Reset dictation practice for this episode?", isPresented: $confirmsReset) {
            Button("Reset Episode", role: .destructive) {
                _ = practice.resetEpisode()
            }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityIdentifier("dictationPracticeView")
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("\(practice.summary.passed) of \(practice.summary.total) lines passed")
                Spacer()
                if practice.summary.attempted > 0 {
                    Text("Average best score \(practice.summary.averageAccuracy)%")
                }
            }
            .font(.caption)
            ProgressView(
                value: Double(practice.summary.passed),
                total: Double(max(1, practice.summary.total))
            )
        }
    }

    private var exercise: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let line = practice.selectedLine {
                HStack {
                    Text("Line \((practice.lines.firstIndex(where: { $0.id == line.id }) ?? 0) + 1)")
                        .font(.subheadline.weight(.semibold))
                    Text("\(TimeFormatting.clock(line.startTime)) – \(TimeFormatting.clock(line.endTime))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    if practice.isListening {
                        Button("Stop Listening") { practice.stopListening() }
                    } else {
                        Button("Play Line") { _ = practice.playSelectedLine() }
                            .disabled(model.currentTrack?.id != practice.trackID)
                            .accessibilityIdentifier("dictationPlayLine")
                    }
                }
                Text("\(DictationPractice.words(line.text, preferences: practice.saved.preferences).count) words")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let hint = practice.hintText {
                    Text(hint)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                TextEditor(text: $practice.answer)
                    .font(.body)
                    .frame(height: 76)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                    .disabled(practice.isAnswerLocked || practice.loadFailed)
                    .accessibilityLabel("Type what you heard")
                    .accessibilityIdentifier("dictationAnswer")

                HStack {
                    if practice.isAnswerLocked {
                        Button("Try Again") { practice.retry() }
                    } else {
                        Button("Check Answer") { _ = practice.submit() }
                            .disabled(practice.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || practice.loadFailed)
                            .accessibilityIdentifier("dictationCheckAnswer")
                        Button("Hint") { practice.showHint() }
                            .disabled(practice.hintText != nil)
                        Button("Reveal Answer") { _ = practice.revealAnswer() }
                            .disabled(practice.loadFailed)
                    }
                    Spacer()
                    Button("Previous") { practice.move(by: -1) }
                        .disabled(!canMove(-1))
                    Button("Next") { practice.move(by: 1) }
                        .disabled(!canMove(1))
                }
                .disabled(practice.loadFailed)

                if let result = practice.result {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Score: \(result.accuracy)%").font(.subheadline.weight(.semibold))
                        ForEach(result.differences) { difference in
                            differenceRow(difference)
                        }
                    }
                    .accessibilityIdentifier("dictationResult")
                }
                if let revealed = practice.revealedText {
                    Text(revealed)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func canMove(_ offset: Int) -> Bool {
        let visible = practice.visibleLines
        guard !visible.isEmpty else { return false }
        guard let id = practice.selectedLineID,
              let index = visible.firstIndex(where: { $0.id == id }) else { return true }
        return visible.indices.contains(index + offset)
    }

    private func differenceRow(_ difference: DictationDifference) -> some View {
        HStack(alignment: .top, spacing: 6) {
            switch difference.kind {
            case .correct:
                Image(systemName: "checkmark").foregroundStyle(.green)
                Text(difference.expected ?? "")
            case .missing:
                Image(systemName: "minus.circle").foregroundStyle(.orange)
                Text("Missing: \(difference.expected ?? "")")
            case .extra:
                Image(systemName: "plus.circle").foregroundStyle(.orange)
                Text("Extra: \(difference.actual ?? "")")
            case .substituted:
                Image(systemName: "xmark.circle").foregroundStyle(.red)
                Text("Expected \(difference.expected ?? ""), wrote \(difference.actual ?? "")")
            }
        }
        .font(.caption)
    }

    private var lineList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Lines", selection: $practice.filter) {
                    ForEach(DictationFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Button("Reload") { practice.open(player: model, reload: true) }
                    .help("Reload the transcript and keep saved progress")
            }
            if practice.visibleLines.isEmpty {
                Text("No lines match this filter").font(.caption).foregroundStyle(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 3) {
                ForEach(practice.visibleLines) { line in
                    Button {
                        _ = practice.selectLine(line.id)
                    } label: {
                        HStack {
                            Text("Line \((practice.lines.firstIndex(where: { $0.id == line.id }) ?? 0) + 1)")
                            Text(TimeFormatting.clock(line.startTime))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let progress = practice.episode?.progress(for: line.id) {
                                if progress.passed {
                                    Label("\(progress.bestAccuracy)%", systemImage: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                } else if progress.attempts > 0 {
                                    Text("\(progress.bestAccuracy)%").foregroundStyle(.orange)
                                } else if progress.revealed {
                                    Text("Revealed").foregroundStyle(.secondary)
                                }
                            } else if practice.episode?.drafts[line.id] != nil {
                                Text("Draft").foregroundStyle(.secondary)
                            } else {
                                Text("Not started").foregroundStyle(.secondary)
                            }
                        }
                        .padding(5)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(practice.selectedLineID == line.id ? Color.accentColor.opacity(0.15) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(practice.loadFailed)
                }
            }
        }
    }

    private func preference<Value>(_ keyPath: WritableKeyPath<DictationPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { practice.saved.preferences[keyPath: keyPath] },
            set: { value in
                var preferences = practice.saved.preferences
                preferences[keyPath: keyPath] = value
                _ = practice.updatePreferences(preferences)
            }
        )
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Settings").font(.subheadline.weight(.semibold))
            Toggle("Ignore uppercase and lowercase differences", isOn: preference(\.ignoreCase))
            Toggle("Ignore punctuation", isOn: preference(\.ignorePunctuation))
            Toggle("Move to the next line after passing", isOn: preference(\.autoAdvance))
            Stepper(
                "Passing score: \(practice.saved.preferences.passingPercentage)%",
                value: preference(\.passingPercentage),
                in: 50...100,
                step: 5
            )
            HStack {
                Button("Export Markdown", action: exportReport)
                    .disabled(practice.episode?.progress.isEmpty != false)
                Spacer()
                Button("Reset Episode", role: .destructive) { confirmsReset = true }
                    .disabled(practice.episode == nil)
            }
        }
        .disabled(practice.loadFailed)
    }

    private var savedEpisodes: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !practice.saved.episodes.isEmpty {
                DisclosureGroup("Saved Episodes (\(practice.saved.episodes.count))") {
                    ForEach(practice.saved.episodes) { episode in
                        HStack {
                            Text(episode.title).lineLimit(1)
                            Spacer()
                            Text("\(episode.progress.filter(\.passed).count) passed")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("Open") {
                                _ = practice.openSavedEpisode(episode.trackID, player: model)
                            }
                            .disabled(!model.portableToolTracks.contains(where: { $0.id == episode.trackID }))
                            Button {
                                _ = practice.removeSavedEpisode(episode.trackID)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .help("Remove saved practice for this episode")
                        }
                    }
                }
                .disabled(practice.loadFailed)
            }
        }
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let error = practice.errorText {
                HStack(alignment: .top) {
                    Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if practice.loadFailed {
                        Button("Retry or Reset Saved Data") { _ = practice.recover() }
                            .help("Retry reading saved data. If it is still unreadable, keep a backup and reset it")
                    } else {
                        Button("Dismiss") { practice.dismissError() }
                    }
                }
            }
            if let status = practice.statusText {
                Text(status).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }

    private func exportReport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "Dictation Practice.md"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = practice.exportReport(to: url)
    }
}
