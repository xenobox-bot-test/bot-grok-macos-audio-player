import SwiftUI
import AudioPlayerCore

public typealias PodcastWordSearchModel = AudioProjectModel<PodcastWordSearchProject>

struct PodcastWordSearchView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastWordSearchModel
    let close: () -> Void

    @State private var wordDraft: WordSearchDraft?
    @State private var selectedCell: Int?
    @State private var feedback: String?
    @State private var transcriptText = ""
    @State private var extractLimit = 10
    @State private var confirmLeave = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Word Search",
            introduction: "Create a letter grid from words in an episode, find the hidden words, and listen to the segments where they appear.",
            close: close,
            make: { try PodcastWordSearchProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            controls(project)
            if project.isPlaying {
                Divider()
                board(project)
            }
            Divider()
            wordList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: project.hasEntries,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $wordDraft) { value in
            WordSearchEditor(draft: value, model: model, close: { wordDraft = nil })
        }
        .confirmationDialog("Return to editing?", isPresented: $confirmLeave) {
            Button("Return to Editing", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.returnToEditing() }
                }
                selectedCell = nil
                feedback = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current grid and progress will be discarded. Your words will remain.")
        }
        .onChange(of: model.state.selectedID) { _ in
            selectedCell = nil
            feedback = nil
        }
    }

    private func controls(_ project: PodcastWordSearchProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if project.isPlaying {
                HStack {
                    Text("\(project.found.count) of \(project.entries.count) words found").font(.headline)
                    Text("\(project.mistakes) mistakes, \(project.hints.count) hints").foregroundColor(.secondary)
                    Spacer()
                    Text("Score: \(project.score)").bold().monospacedDigit()
                }
                HStack {
                    Button("Show Hint") {
                        _ = model.edit(project.id) { try $0.useHint() }
                    }
                    .disabled(!project.entries.contains { !project.found.contains($0.id) && !project.hints.contains($0.id) })
                    Button("Restart Game") {
                        selectedCell = nil
                        feedback = nil
                        _ = model.edit(project.id) { try $0.restartGame() }
                    }
                    Spacer()
                    Button("Return to Editing") { confirmLeave = true }
                }
                if project.isComplete {
                    Label("You found every word", systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                }
            } else {
                HStack {
                    Stepper("Grid: \(project.gridSize) by \(project.gridSize)", value: Binding<Int>(
                        get: { project.gridSize },
                        set: { size in
                            _ = model.edit(project.id) { try $0.configure(size: size, reversed: project.allowReversed) }
                        }
                    ), in: 6...16)
                    .frame(width: 230)
                    Toggle("Include reversed words", isOn: Binding<Bool>(
                        get: { project.allowReversed },
                        set: { reversed in
                            _ = model.edit(project.id) { try $0.configure(size: project.gridSize, reversed: reversed) }
                        }
                    ))
                    Spacer()
                    Button("Generate Grid") {
                        selectedCell = nil
                        feedback = nil
                        let seed = UInt64.random(in: UInt64.min...UInt64.max)
                        _ = model.edit(project.id) { try $0.generate(seed: seed) }
                    }
                    .disabled(project.entries.isEmpty)
                }
            }
        }
    }

    private func board(_ project: PodcastWordSearchProject) -> some View {
        let found = project.foundCells
        let hinted = project.hintedCells
        return VStack(alignment: .leading, spacing: 8) {
            Text("Select the first and last letters of a word.").foregroundColor(.secondary)
            ScrollView(.horizontal) {
                VStack(spacing: 3) {
                    ForEach(0..<project.gridSize, id: \.self) { row in
                        HStack(spacing: 3) {
                            ForEach(0..<project.gridSize, id: \.self) { column in
                                cell(row * project.gridSize + column, project: project, found: found, hinted: hinted)
                            }
                        }
                    }
                }
                .padding(4)
            }
            HStack {
                if let feedback {
                    Text(feedback).foregroundColor(.secondary)
                }
                if selectedCell != nil {
                    Button("Clear Selection") { selectedCell = nil }
                }
            }
        }
    }

    private func cell(_ index: Int, project: PodcastWordSearchProject,
                      found: Set<Int>, hinted: Set<Int>) -> some View {
        let letter = project.grid.indices.contains(index) ? project.grid[index] : ""
        let color: Color = selectedCell == index ? Color.accentColor.opacity(0.35) :
            found.contains(index) ? Color.green.opacity(0.3) :
            hinted.contains(index) ? Color.orange.opacity(0.35) : Color.secondary.opacity(0.08)
        return Button {
            choose(index, project: project)
        } label: {
            Text(letter)
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .frame(width: 30, height: 30)
                .background(color)
                .cornerRadius(4)
        }
        .buttonStyle(.plain)
        .disabled(project.isComplete)
        .accessibilityLabel("Row \(index / project.gridSize + 1), column \(index % project.gridSize + 1), \(letter)")
    }

    private func choose(_ index: Int, project: PodcastWordSearchProject) {
        guard let first = selectedCell else {
            selectedCell = index
            feedback = nil
            return
        }
        if first == index {
            selectedCell = nil
            return
        }
        selectedCell = nil
        var match: UUID?
        let success = model.edit(project.id) { value in
            match = try value.choose(from: first, to: index)
        }
        if success {
            if let match, let value = project.entry(match) {
                feedback = "Found \(value.word)"
            } else {
                feedback = "Those letters do not match a remaining word"
            }
        } else {
            feedback = model.errorText ?? "Could not save this selection"
        }
    }

    private func wordList(_ project: PodcastWordSearchProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Words").font(.headline)
                Spacer()
                if !project.isPlaying {
                    Button("Add Word") {
                        let start = min(project.position, max(0, project.audio.end - 0.1))
                        wordDraft = WordSearchDraft(
                            projectID: project.id,
                            entry: PodcastWordSearchEntry(start: start, end: min(project.audio.end, start + 5))
                        )
                    }
                    .disabled(project.entries.count >= 30)
                }
            }
            if project.entries.isEmpty {
                Text("Add words or extract them from a transcript.").foregroundColor(.secondary)
            }
            ForEach(project.entries) { value in
                HStack(alignment: .center, spacing: 8) {
                    if project.isPlaying {
                        Image(systemName: project.found.contains(value.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(project.found.contains(value.id) ? .green : .secondary)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(displayWord(value, project: project)).font(.headline)
                        if !value.clue.isEmpty {
                            Text(value.clue).font(.callout)
                        }
                        Text("\(AudioToolText.format(value.start)) to \(AudioToolText.format(value.end))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Play") {
                        if model.edit(project.id, undo: false, { try $0.select(value.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    if !project.isPlaying {
                        Button("Edit…") {
                            wordDraft = WordSearchDraft(projectID: project.id, entry: value)
                        }
                        Button("Delete", role: .destructive) {
                            _ = model.edit(project.id) { try $0.remove(value.id) }
                        }
                    }
                }
                .padding(8)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(6)
            }
            if !project.isPlaying {
                DisclosureGroup("Extract Words from a Transcript") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Paste transcript text to extract distinct words. Extracted words are distributed across the episode, and you can edit their audio ranges afterward.")
                            .font(.caption).foregroundColor(.secondary)
                        TextEditor(text: $transcriptText).frame(minHeight: 90)
                        HStack {
                            Stepper("Up to \(extractLimit) words", value: $extractLimit, in: 1...30)
                            Spacer()
                            Button("Extract Words") {
                                let text = transcriptText
                                let limit = extractLimit
                                if model.edit(project.id, { try $0.extractWords(from: text, limit: limit) }) {
                                    transcriptText = ""
                                }
                            }
                            .disabled(AudioToolText.clean(transcriptText).isEmpty || project.entries.count >= 30)
                        }
                    }
                }
            }
        }
    }

    private func displayWord(_ value: PodcastWordSearchEntry, project: PodcastWordSearchProject) -> String {
        if !project.isPlaying || project.found.contains(value.id) || value.clue.isEmpty {
            return value.word
        }
        return "\(value.word.count) letters"
    }
}

private struct WordSearchDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let entry: PodcastWordSearchEntry
}

private struct WordSearchEditor: View {
    let draft: WordSearchDraft
    @ObservedObject var model: PodcastWordSearchModel
    let close: () -> Void
    @State private var entryValue: PodcastWordSearchEntry
    @State private var startText: String
    @State private var endText: String
    @State private var failureText: String?

    init(draft: WordSearchDraft, model: PodcastWordSearchModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _entryValue = State(initialValue: draft.entry)
        _startText = State(initialValue: String(draft.entry.start))
        _endText = State(initialValue: String(draft.entry.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Word Search Entry").font(.title2).bold()
            TextField("Word", text: $entryValue.word)
            TextField("Clue (optional)", text: $entryValue.clue)
            HStack {
                TextField("Start", text: $startText)
                Text("to")
                TextField("End", text: $endText)
            }
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        var value = entryValue
                        value.start = try AudioToolText.parse(startText)
                        value.end = try AudioToolText.parse(endText)
                        let saved = value
                        if model.edit(draft.projectID, { try $0.save(saved) }) {
                            close()
                        } else {
                            failureText = model.errorText ?? "Could not save the word"
                        }
                    } catch {
                        failureText = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 480)
    }
}
