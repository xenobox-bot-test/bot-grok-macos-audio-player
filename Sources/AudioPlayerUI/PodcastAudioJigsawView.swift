import SwiftUI
import AudioPlayerCore

public typealias PodcastAudioJigsawModel = AudioProjectModel<PodcastAudioJigsawProject>

private struct JigsawPieceDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let piece: PodcastJigsawPiece
}

struct PodcastAudioJigsawView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastAudioJigsawModel
    let close: () -> Void

    @State private var pieceDraft: JigsawPieceDraft?
    @State private var deletionDraft: JigsawPieceDraft?
    @State private var listenerName = "Listener"
    @State private var generatedCount = 4
    @State private var confirmLeave = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Audio Jigsaw",
            introduction: "Shuffle pieces of an episode, listen to them, and put them back in their original order. Use hints and keep a record of your scores.",
            close: close,
            make: { try PodcastAudioJigsawProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                if project.playbackSegments.isEmpty {
                    Label("Add puzzle pieces to start listening", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
            }
            Divider()
            controls(project)
            Divider()
            pieceList(project)
            Divider()
            results(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.pieces.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $pieceDraft) { value in
            JigsawPieceEditor(draft: value, model: model, close: { pieceDraft = nil })
        }
        .confirmationDialog("Delete this puzzle piece?", isPresented: Binding<Bool>(
            get: { deletionDraft != nil },
            set: { if !$0 { deletionDraft = nil } }
        ), presenting: deletionDraft) { value in
            Button("Delete Piece", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.piece.id) }
                deletionDraft = nil
            }
            Button("Cancel", role: .cancel) { deletionDraft = nil }
        } message: { _ in
            Text("The piece will be removed from this puzzle.")
        }
        .confirmationDialog("Leave this puzzle round?", isPresented: $confirmLeave) {
            Button("Leave Round", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.returnToEditing() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current round will be discarded. Pieces and previous scores will remain.")
        }
    }

    private func controls(_ project: PodcastAudioJigsawProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch project.phase {
            case .preparing:
                HStack {
                    TextField("Player name", text: $listenerName)
                        .textFieldStyle(.roundedBorder).frame(width: 180)
                    Button("Shuffle and Start") {
                        start(project)
                    }
                    .disabled(project.pieces.count < 2)
                    Spacer()
                    if project.pieces.isEmpty {
                        Stepper("\(generatedCount) pieces", value: $generatedCount, in: 2...20)
                        Button("Divide Episode") {
                            let count = generatedCount
                            _ = model.edit(project.id) { try $0.generatePieces(count: count) }
                        }
                    }
                }
            case .playing:
                HStack {
                    Text("\(project.playerName): \(project.round.moves) moves, \(project.round.failedChecks) incorrect checks, \(project.round.hints) hints")
                    Spacer()
                    Text("Possible score: \(project.round.score)").monospacedDigit()
                }
                HStack {
                    Button("Check Order") {
                        _ = model.edit(project.id) { try $0.checkOrder() }
                    }
                    Button("Use Hint") {
                        _ = model.edit(project.id) { try $0.useHint() }
                    }
                    .disabled(project.correctCount == project.pieces.count)
                    Spacer()
                    Button("Return to Editing") { confirmLeave = true }
                }
                if project.round.checked {
                    Text("\(project.correctCount) of \(project.pieces.count) pieces are in the correct position.")
                        .foregroundColor(.orange)
                }
            case .solved:
                HStack {
                    Label("Solved by \(project.playerName) with a score of \(project.round.score)",
                          systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Spacer()
                    Button("Play Again") { start(project) }
                    Button("Return to Editing") {
                        _ = model.edit(project.id) { try $0.returnToEditing() }
                    }
                }
            }
        }
    }

    private func start(_ project: PodcastAudioJigsawProject) {
        let name = project.phase == .solved ? project.playerName : listenerName
        let seed = UInt64.random(in: UInt64.min...UInt64.max)
        _ = model.edit(project.id) { try $0.startRound(player: name, seed: seed) }
    }

    private func pieceList(_ project: PodcastAudioJigsawProject) -> some View {
        let displayed = project.displayedPieces
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(project.phase == .preparing ? "Puzzle Pieces" : "Your Order").font(.headline)
                Spacer()
                if project.phase == .preparing {
                    Button("Add Piece") {
                        let start = project.position <= project.audio.end - 0.1 ? project.position : project.audio.start
                        pieceDraft = JigsawPieceDraft(
                            projectID: project.id,
                            piece: PodcastJigsawPiece(start: start, end: min(project.audio.end, start + 5))
                        )
                    }
                    .disabled(project.pieces.count >= 100)
                }
            }
            if displayed.isEmpty {
                Text("Add pieces or divide the episode into equal pieces.").foregroundColor(.secondary)
            }
            ForEach(displayed.indices, id: \.self) { index in
                pieceRow(displayed[index], index: index, project: project)
            }
        }
    }

    private func pieceRow(_ value: PodcastJigsawPiece, index: Int,
                          project: PodcastAudioJigsawProject) -> some View {
        let locked = project.round.locked.contains(value.id)
        let correct = project.pieces.indices.contains(index) && project.pieces[index].id == value.id
        return HStack(alignment: .center, spacing: 8) {
            Text("\(index + 1)").font(.headline).monospacedDigit().frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(value.title).font(.headline)
                    if locked {
                        Image(systemName: "lock.fill").help("Placed by a hint")
                    }
                    if project.phase != .preparing && project.round.checked {
                        Image(systemName: correct ? "checkmark.circle" : "xmark.circle")
                            .foregroundColor(correct ? .green : .orange)
                    }
                }
                if project.phase == .playing {
                    Text("Length \(AudioToolText.format(value.end - value.start))")
                        .font(.caption).foregroundColor(.secondary)
                } else {
                    Text("\(AudioToolText.format(value.start)) to \(AudioToolText.format(value.end))")
                        .font(.caption).foregroundColor(.secondary)
                }
                if !value.clue.isEmpty {
                    Text(value.clue).font(.callout)
                }
            }
            Spacer()
            Button("Play") {
                if model.edit(project.id, undo: false, { try $0.select(value.id) }) {
                    _ = model.play(project.id)
                }
            }
            if project.phase == .preparing {
                Button("Edit…") {
                    pieceDraft = JigsawPieceDraft(projectID: project.id, piece: value)
                }
                Button("Delete", role: .destructive) {
                    deletionDraft = JigsawPieceDraft(projectID: project.id, piece: value)
                }
            } else if project.phase == .playing {
                Button {
                    _ = model.edit(project.id) { try $0.move(value.id, by: -1) }
                } label: {
                    Image(systemName: "arrow.up")
                }
                .help("Move piece up")
                .disabled(locked || index == 0 || isLocked(index - 1, project: project))
                Button {
                    _ = model.edit(project.id) { try $0.move(value.id, by: 1) }
                } label: {
                    Image(systemName: "arrow.down")
                }
                .help("Move piece down")
                .disabled(locked || index == project.round.order.count - 1 ||
                          isLocked(index + 1, project: project))
                Menu("Swap With") {
                    ForEach(project.displayedPieces.filter {
                        $0.id != value.id && !project.round.locked.contains($0.id)
                    }) { other in
                        Button(other.title) {
                            _ = model.edit(project.id) { try $0.swap(value.id, with: other.id) }
                        }
                    }
                }
                .fixedSize()
                .disabled(locked)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func isLocked(_ index: Int, project: PodcastAudioJigsawProject) -> Bool {
        guard project.round.order.indices.contains(index) else { return false }
        return project.round.locked.contains(project.round.order[index])
    }

    private func results(_ project: PodcastAudioJigsawProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Scores").font(.headline)
                if let best = project.bestScore {
                    Text("Best: \(best)").foregroundColor(.secondary)
                }
                Spacer()
                Button("Clear Scores", role: .destructive) {
                    _ = model.edit(project.id) { try $0.clearResults() }
                }
                .disabled(project.results.isEmpty)
            }
            if project.results.isEmpty {
                Text("Solve the puzzle to record a score.").foregroundColor(.secondary)
            }
            ForEach(project.leaderboard) { result in
                HStack {
                    Text(result.player)
                    Spacer()
                    Text("\(result.pieceCount) pieces, \(result.moves) moves, \(result.hints) hints")
                        .foregroundColor(.secondary)
                    Text("\(result.score)").bold().monospacedDigit().frame(width: 40, alignment: .trailing)
                }
                .font(.callout)
            }
        }
    }
}

private struct JigsawPieceEditor: View {
    let draft: JigsawPieceDraft
    @ObservedObject var model: PodcastAudioJigsawModel
    let close: () -> Void
    @State private var pieceValue: PodcastJigsawPiece
    @State private var startText: String
    @State private var endText: String
    @State private var failureText: String?

    init(draft: JigsawPieceDraft, model: PodcastAudioJigsawModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _pieceValue = State(initialValue: draft.piece)
        _startText = State(initialValue: String(draft.piece.start))
        _endText = State(initialValue: String(draft.piece.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Puzzle Piece").font(.title2).bold()
            TextField("Title", text: $pieceValue.title)
            TextField("Clue (optional)", text: $pieceValue.clue)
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
                        var value = pieceValue
                        value.start = try AudioToolText.parse(startText)
                        value.end = try AudioToolText.parse(endText)
                        let saved = value
                        if model.edit(draft.projectID, { try $0.save(saved) }) {
                            close()
                        } else {
                            failureText = model.errorText ?? "Could not save the puzzle piece"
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
