import SwiftUI
import AudioPlayerCore

public typealias AudioEscapeRoomModel = AudioProjectModel<AudioEscapeRoomProject>

private struct EscapePuzzleDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let puzzle: EscapePuzzle
    let others: [EscapePuzzle]
}

struct AudioEscapeRoomView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioEscapeRoomModel
    let close: () -> Void

    @State private var draft: EscapePuzzleDraft?
    @State private var pendingDelete: EscapePuzzle?
    @State private var confirmAbandon = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Audio Escape Room",
            introduction: "Build an escape room from an episode. Listen for answers, collect keys, and unlock the next puzzles before running out of attempts.",
            close: close,
            make: { try AudioEscapeRoomProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                status(project)
                AudioProjectTransport(model: model, project: project)
                if project.phase == .authoring {
                    ListenerEpisodeControls(
                        player: player, model: model, project: project,
                        duration: project.audio.end, position: project.position,
                        replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                    )
                }
            }
            Divider()
            puzzles(project)
            Divider()
            history(project)
            Divider()
            if project.phase == .authoring {
                Text("JSON exports include all answers. Use them as backups or share them with other authors.")
                    .font(.caption).foregroundColor(.secondary)
                ListenerDocumentTransfer(
                    model: model, project: project, canExportText: !project.puzzles.isEmpty,
                    importData: { try $0.importDocument($1, replacing: $2) },
                    exportJSON: { try $0.documentData() },
                    exportCSV: { $0.csvData() }
                )
            } else {
                HStack {
                    Text("Return to authoring to import puzzles or export a full backup.")
                        .font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Button("Export Progress CSV…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "csv") {
                            _ = model.export(project.id, to: url) { $0.csvData() }
                        }
                    }
                }
            }
        }
        .sheet(item: $draft) { value in
            EscapePuzzleEditor(draft: value, model: model, close: { draft = nil })
        }
        .confirmationDialog("Delete this puzzle and the puzzles that depend on it?", isPresented: Binding<Bool>(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { puzzle in
            Button("Delete Puzzles", role: .destructive) {
                if let project = model.state.selected {
                    _ = model.edit(project.id) { try $0.remove(puzzle.id, includingDependents: true) }
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
        .confirmationDialog("End this game and return to authoring?", isPresented: $confirmAbandon) {
            Button("End Game", role: .destructive) {
                if let project = model.state.selected {
                    _ = model.edit(project.id) { try $0.returnToAuthoring() }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func status(_ project: AudioEscapeRoomProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(project.phase.title).font(.title3).bold()
                Spacer()
                if project.phase == .authoring {
                    Button("Start Game") {
                        _ = model.edit(project.id, undo: false) { try $0.startGame() }
                    }
                    .disabled(project.puzzles.isEmpty)
                } else {
                    Button(project.phase == .playing ? "End Game…" : "Return to Authoring") {
                        if project.phase == .playing {
                            confirmAbandon = true
                        } else {
                            _ = model.edit(project.id, undo: false) { try $0.returnToAuthoring() }
                        }
                    }
                }
            }
            if project.phase == .authoring {
                Stepper("Mistakes allowed: \(project.mistakeLimit)", value: Binding<Int>(
                    get: { project.mistakeLimit },
                    set: { limit in _ = model.edit(project.id) { try $0.setMistakeLimit(limit) } }
                ), in: 1...20)
                Text("\(project.puzzles.count) puzzles, up to \(project.maximumScore) points")
                    .foregroundColor(.secondary)
            } else {
                let completed = project.progress.filter { $0.outcome != .pending }.count
                ProgressView(value: Double(completed), total: Double(max(1, project.puzzles.count)))
                Text("\(completed) of \(project.puzzles.count) puzzles complete, \(project.score) of \(project.maximumScore) points")
                Text("Mistakes: \(project.mistakes) of \(project.mistakeLimit)")
                    .foregroundColor(project.phase == .lockedOut ? .red : .secondary)
                Text(project.inventory.isEmpty ? "No keys collected yet" :
                        "Keys: " + project.inventory.joined(separator: ", "))
                if project.phase == .escaped {
                    Label("You escaped", systemImage: "checkmark.seal.fill").foregroundColor(.green)
                } else if project.phase == .lockedOut {
                    Label("You ran out of attempts", systemImage: "lock.fill").foregroundColor(.red)
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func puzzles(_ project: AudioEscapeRoomProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Puzzles").font(.headline)
                Spacer()
                if project.phase == .authoring {
                    Button("Add Puzzle") {
                        let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                        draft = EscapePuzzleDraft(
                            projectID: project.id,
                            puzzle: EscapePuzzle(start: start, end: min(project.audio.end, start + 5),
                                                 question: "What did you hear?", answer: ""),
                            others: project.puzzles
                        )
                    }
                    .disabled(project.puzzles.count >= 200)
                }
            }
            if project.puzzles.isEmpty {
                Text("No puzzles yet.").foregroundColor(.secondary)
            }
            ForEach(project.puzzles) { puzzle in
                EscapePuzzleRow(
                    project: project, puzzle: puzzle, model: model,
                    edit: {
                        draft = EscapePuzzleDraft(
                            projectID: project.id, puzzle: puzzle,
                            others: project.puzzles.filter { $0.id != puzzle.id }
                        )
                    },
                    remove: {
                        if project.dependents(of: [puzzle.id]).count > 1 {
                            pendingDelete = puzzle
                        } else {
                            _ = model.edit(project.id) { try $0.remove(puzzle.id) }
                        }
                    }
                )
            }
        }
    }

    private func history(_ project: AudioEscapeRoomProject) -> some View {
        DisclosureGroup("Completed Games (\(project.rounds.count))") {
            VStack(alignment: .leading, spacing: 6) {
                if project.rounds.isEmpty {
                    Text("No completed games yet.").foregroundColor(.secondary)
                }
                ForEach(Array(project.rounds.reversed())) { round in
                    HStack {
                        Text(round.escaped ? "Escaped" : "Locked out")
                        Spacer()
                        Text("\(round.score) / \(round.maximum) points, \(round.mistakes) mistakes")
                            .monospacedDigit()
                    }
                }
                Button("Clear History", role: .destructive) {
                    _ = model.edit(project.id) { try $0.clearHistory() }
                }
                .disabled(project.rounds.isEmpty)
            }
            .padding(.top, 4)
        }
    }
}

private struct EscapePuzzleRow: View {
    let project: AudioEscapeRoomProject
    let puzzle: EscapePuzzle
    @ObservedObject var model: AudioEscapeRoomModel
    let edit: () -> Void
    let remove: () -> Void

    @State private var response = ""

    private var entry: EscapePuzzleProgress { project.state(of: puzzle.id) }
    private var authoring: Bool { project.phase == .authoring }
    private var hidden: Bool {
        !authoring && project.phase != .escaped && !project.isUnlocked(puzzle)
    }
    private var active: Bool {
        project.phase == .playing && project.isUnlocked(puzzle) && entry.outcome == .pending
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if hidden {
                Label("Locked puzzle", systemImage: "lock.fill").foregroundColor(.secondary)
                Text(requirements).font(.caption).foregroundColor(.secondary)
            } else {
                HStack {
                    Text(puzzle.title).font(.headline)
                    Text(puzzle.room).foregroundColor(.secondary)
                    Spacer()
                    Text("\(AudioToolText.format(puzzle.start)) to \(AudioToolText.format(puzzle.end))")
                        .font(.caption).monospacedDigit()
                }
                Text(puzzle.question)
                if authoring {
                    Text("Answer: \(puzzle.answer)").font(.caption)
                    if !puzzle.alternatives.isEmpty {
                        Text("Also accepted: " + puzzle.alternatives.joined(separator: ", "))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if !requirements.isEmpty {
                        Text(requirements).font(.caption).foregroundColor(.secondary)
                    }
                    Text("\(puzzle.points) points").font(.caption).foregroundColor(.secondary)
                } else {
                    switch entry.outcome {
                    case .solved:
                        Label("Solved, \(project.earnedPoints(puzzle)) points", systemImage: "checkmark.circle")
                            .foregroundColor(.green)
                    case .skipped:
                        Label("Skipped, 0 points", systemImage: "forward.circle")
                            .foregroundColor(.orange)
                    case .pending:
                        if entry.wrongAttempts > 0 {
                            Text("Incorrect attempts: \(entry.wrongAttempts)")
                                .font(.caption).foregroundColor(.orange)
                        }
                    }
                    if entry.hintUsed {
                        Text("Hint: \(puzzle.hint)").foregroundColor(.secondary)
                    }
                    if project.phase == .escaped {
                        Text("Answer: \(puzzle.answer)").font(.caption)
                    }
                }
                if !puzzle.grantsKey.isEmpty &&
                    (authoring || entry.outcome != .pending || project.phase == .escaped) {
                    Label("Key: \(puzzle.grantsKey)", systemImage: "key")
                        .font(.caption)
                }
                if active {
                    HStack {
                        TextField("Your answer", text: $response)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { submit() }
                        Button("Submit") { submit() }
                            .disabled(AudioToolText.clean(response).isEmpty)
                    }
                }
                HStack {
                    if authoring || active || project.phase == .escaped {
                        Button("Play") {
                            if model.edit(project.id, undo: false, { try $0.select(puzzle.id) }) {
                                _ = model.play(project.id)
                            }
                        }
                    }
                    if authoring {
                        Button("Edit…") { edit() }
                        Spacer()
                        Button("Delete", role: .destructive) { remove() }
                    }
                    if active {
                        if !puzzle.hint.isEmpty && !entry.hintUsed {
                            Button("Show Hint (-\(puzzle.points / 4))") {
                                _ = model.edit(project.id, undo: false) { try $0.revealHint(for: puzzle.id) }
                            }
                        }
                        Spacer()
                        Button("Skip for 0 Points") {
                            _ = model.edit(project.id, undo: false) { try $0.skip(puzzle.id) }
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private var requirements: String {
        var parts: [String] = []
        let names = puzzle.prerequisites.compactMap { id in
            project.puzzles.first(where: { $0.id == id })?.title
        }
        if !names.isEmpty { parts.append("Complete: " + names.joined(separator: ", ")) }
        if !puzzle.requiredKey.isEmpty { parts.append("Requires key: " + puzzle.requiredKey) }
        return parts.joined(separator: ". ")
    }

    private func submit() {
        let value = response
        if model.edit(project.id, undo: false, { try $0.submit(value, for: puzzle.id) }) {
            response = ""
        }
    }
}

private struct EscapePuzzleEditor: View {
    let draft: EscapePuzzleDraft
    @ObservedObject var model: AudioEscapeRoomModel
    let close: () -> Void

    @State private var puzzle: EscapePuzzle
    @State private var start: String
    @State private var end: String
    @State private var alternatives: String
    @State private var points: String
    @State private var error: String?

    init(draft: EscapePuzzleDraft, model: AudioEscapeRoomModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _puzzle = State(initialValue: draft.puzzle)
        _start = State(initialValue: String(draft.puzzle.start))
        _end = State(initialValue: String(draft.puzzle.end))
        _alternatives = State(initialValue: draft.puzzle.alternatives.joined(separator: "\n"))
        _points = State(initialValue: String(draft.puzzle.points))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Escape Room Puzzle").font(.title2).bold()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Puzzle title", text: $puzzle.title)
                    TextField("Room", text: $puzzle.room)
                    HStack {
                        TextField("Start", text: $start)
                        Text("to")
                        TextField("End", text: $end)
                    }
                    TextField("Question", text: $puzzle.question, axis: .vertical)
                    TextField("Answer", text: $puzzle.answer)
                    Text("Alternative answers, one per line").font(.caption)
                    TextEditor(text: $alternatives).frame(height: 55)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                    TextField("Hint, optional", text: $puzzle.hint)
                    HStack {
                        TextField("Required key, optional", text: $puzzle.requiredKey)
                        TextField("Awarded key, optional", text: $puzzle.grantsKey)
                    }
                    TextField("Points", text: $points)
                    if !draft.others.isEmpty {
                        Text("Puzzles to complete first").font(.headline)
                        ForEach(draft.others) { other in
                            Toggle(other.title, isOn: Binding<Bool>(
                                get: { puzzle.prerequisites.contains(other.id) },
                                set: { enabled in
                                    puzzle.prerequisites.removeAll { $0 == other.id }
                                    if enabled { puzzle.prerequisites.append(other.id) }
                                }
                            ))
                        }
                    }
                }
                .textFieldStyle(.roundedBorder)
            }
            .frame(maxHeight: 520)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func save() {
        do {
            var value = puzzle
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            value.alternatives = alternatives.components(separatedBy: .newlines)
                .map { AudioToolText.clean($0) }.filter { !$0.isEmpty }
            guard let parsed = Int(AudioToolText.clean(points)) else {
                throw AudioToolError.invalid("Enter the points as a whole number")
            }
            value.points = parsed
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the puzzle"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
