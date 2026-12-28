import SwiftUI
import AudioPlayerCore

public typealias PodcastListeningBingoModel = AudioProjectModel<PodcastListeningBingoProject>

private struct BingoClueDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let clue: PodcastBingoClue
}

struct PodcastListeningBingoView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastListeningBingoModel
    let close: () -> Void

    @State private var clueDraft: BingoClueDraft?
    @State private var deletionDraft: BingoClueDraft?
    @State private var participantName = ""
    @State private var selectedParticipant: UUID?
    @State private var searchText = ""
    @State private var confirmReset = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Listening Bingo",
            introduction: "Turn moments in an episode into bingo clues, deal cards to listeners, and call clues as the episode plays.",
            close: close,
            make: { try PodcastListeningBingoProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                Text("\(project.clues.count) clues, \(project.participants.count) participants, \(project.called.count) called")
                Picker("Show and play", selection: Binding<PodcastBingoFilter>(
                    get: { project.filter },
                    set: { value in _ = model.edit(project.id) { try $0.setFilter(value) } }
                )) {
                    ForEach(PodcastBingoFilter.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                if project.playbackSegments.isEmpty {
                    Label("No bingo clues are available with this filter", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
            }
            Divider()
            gameControls(project)
            Divider()
            participants(project)
            Divider()
            clueList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.visibleClues.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $clueDraft) { value in
            BingoClueEditor(draft: value, model: model, close: { clueDraft = nil })
        }
        .confirmationDialog("Delete this bingo clue?", isPresented: Binding<Bool>(
            get: { deletionDraft != nil },
            set: { if !$0 { deletionDraft = nil } }
        ), presenting: deletionDraft) { value in
            Button("Delete Clue", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.clue.id) }
                deletionDraft = nil
            }
            Button("Cancel", role: .cancel) { deletionDraft = nil }
        }
        .confirmationDialog("Reset this bingo game?", isPresented: $confirmReset) {
            Button("Reset Game", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.resetGame() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Called clues and marked squares will be cleared. Clues and participants will remain.")
        }
    }

    private func gameControls(_ project: PodcastListeningBingoProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Game").font(.headline)
            HStack {
                Picker("Card size", selection: Binding<Int>(
                    get: { project.size },
                    set: { value in
                        _ = model.edit(project.id) { next in
                            let free = value % 2 == 1 ? next.freeCenter : false
                            let pattern = next.pattern
                            try next.configure(size: value, freeCenter: free, pattern: pattern)
                        }
                    }
                )) {
                    ForEach(3...5, id: \.self) { size in
                        Text("\(size) by \(size)").tag(size)
                    }
                }
                .frame(width: 200)
                Toggle("Free center", isOn: Binding<Bool>(
                    get: { project.freeCenter },
                    set: { value in
                        _ = model.edit(project.id) { next in
                            let size = next.size
                            let pattern = next.pattern
                            try next.configure(size: size, freeCenter: value, pattern: pattern)
                        }
                    }
                ))
                .disabled(project.size % 2 == 0)
                Picker("Win with", selection: Binding<PodcastBingoPattern>(
                    get: { project.pattern },
                    set: { value in
                        _ = model.edit(project.id) { next in
                            let size = next.size
                            let free = next.freeCenter
                            try next.configure(size: size, freeCenter: free, pattern: value)
                        }
                    }
                )) {
                    ForEach(PodcastBingoPattern.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
            }
            .disabled(project.started)

            if project.started {
                HStack {
                    Button("Call Next Clue") {
                        var calledID: UUID?
                        if model.edit(project.id, { calledID = try $0.callNext() }), let calledID {
                            if model.edit(project.id, undo: false, { next in
                                if next.filter == .uncalled { try next.setFilter(.all) }
                                try next.select(calledID)
                            }) {
                                _ = model.play(project.id)
                            }
                        }
                    }
                    .disabled(project.called.count == project.clues.count)
                    Button("Call Clues Up to Current Position") {
                        _ = model.edit(project.id) { next in
                            let position = next.position
                            try next.callThrough(position)
                        }
                    }
                    Button("Undo Last Call") {
                        _ = model.edit(project.id) { try $0.undoLastCall() }
                    }
                    .disabled(project.called.isEmpty)
                    Spacer()
                    Button("Reset Game", role: .destructive) { confirmReset = true }
                }
                if let last = project.called.last, let value = project.clue(last) {
                    Text("Last called: \(value.title)").foregroundColor(.secondary)
                }
                if !project.winners.isEmpty {
                    Label("Bingo: \(project.winners.map { $0.name }.joined(separator: ", "))",
                          systemImage: "star.fill")
                        .foregroundColor(.green)
                }
            } else {
                HStack {
                    Text("Each card needs \(project.requiredClues) different clues.").foregroundColor(.secondary)
                    Spacer()
                    Button("Deal Cards and Start") {
                        let seed = UInt64.random(in: UInt64.min...UInt64.max)
                        _ = model.edit(project.id) { try $0.startGame(seed: seed) }
                    }
                    .disabled(project.participants.isEmpty || project.clues.count < project.requiredClues)
                }
            }
        }
    }

    private func participants(_ project: PodcastListeningBingoProject) -> some View {
        let current = project.participants.first { $0.id == selectedParticipant } ?? project.participants.first
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Participants and Cards").font(.headline)
                Spacer()
                TextField("Participant name", text: $participantName)
                    .textFieldStyle(.roundedBorder).frame(width: 180)
                    .disabled(project.started)
                Button("Add Participant") {
                    let name = participantName
                    if model.edit(project.id, { try $0.addParticipant(name) }) {
                        participantName = ""
                    }
                }
                .disabled(project.started || project.participants.count >= 20)
            }
            if let current {
                HStack {
                    Picker("Card", selection: Binding<UUID>(
                        get: { current.id },
                        set: { selectedParticipant = $0 }
                    )) {
                        ForEach(project.participants) { participant in
                            Text(participant.name).tag(participant.id)
                        }
                    }
                    .frame(maxWidth: 280)
                    if project.started {
                        Button("Mark All Called Clues") {
                            _ = model.edit(project.id) { try $0.markAllCalled(for: current.id) }
                        }
                    } else {
                        Button("Remove Participant", role: .destructive) {
                            _ = model.edit(project.id) { try $0.removeParticipant(current.id) }
                        }
                    }
                }
                if project.started {
                    card(current, project: project)
                } else {
                    Text("Deal cards to see this participant's squares.").foregroundColor(.secondary)
                }
            } else {
                Text("Add participants to deal bingo cards.").foregroundColor(.secondary)
            }
        }
    }

    private func card(_ participant: PodcastBingoParticipant, project: PodcastListeningBingoProject) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: project.size)
        let lines = project.completedLines(for: participant)
        return VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(participant.cells.indices, id: \.self) { index in
                    square(index, participant: participant, project: project)
                }
            }
            if !lines.isEmpty {
                Text("Completed: \(lines.joined(separator: ", "))")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    @ViewBuilder
    private func square(_ index: Int, participant: PodcastBingoParticipant,
                        project: PodcastListeningBingoProject) -> some View {
        if participant.cells.indices.contains(index), let id = participant.cells[index],
           let value = project.clue(id) {
            let marked = participant.marked.contains(id)
            let called = project.called.contains(id)
            Button {
                _ = model.edit(project.id) { try $0.toggleMark(id, participant: participant.id) }
            } label: {
                VStack(spacing: 3) {
                    Text(value.title).lineLimit(3).multilineTextAlignment(.center)
                    Text(marked ? "Marked" : (called ? "Called" : value.category))
                        .font(.caption).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 64)
                .padding(4)
                .background(marked ? Color.green.opacity(0.22) :
                            (called ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08)))
                .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(called ? "Mark or unmark this clue" : "This clue has not been called")
        } else {
            Text("Free")
                .frame(maxWidth: .infinity, minHeight: 64)
                .padding(4)
                .background(Color.green.opacity(0.22))
                .cornerRadius(6)
        }
    }

    private func clueList(_ project: PodcastListeningBingoProject) -> some View {
        let query = AudioToolText.clean(searchText)
        let visible = project.visibleClues.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
                $0.category.localizedCaseInsensitiveContains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Clues").font(.headline)
                TextField("Search clues", text: $searchText).textFieldStyle(.roundedBorder)
                Button("Add Clue") {
                    let start = project.position <= project.audio.end - 0.1 ? project.position : project.audio.start
                    clueDraft = BingoClueDraft(
                        projectID: project.id,
                        clue: PodcastBingoClue(start: start, end: min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.started || project.clues.count >= 300)
            }
            if visible.isEmpty {
                Text("No bingo clues to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { value in
                clueRow(value, project: project)
            }
        }
    }

    private func clueRow(_ value: PodcastBingoClue, project: PodcastListeningBingoProject) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(value.title)
                Text("\(value.category), \(AudioToolText.format(value.start)) to \(AudioToolText.format(value.end))")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Button("Play") {
                if model.edit(project.id, undo: false, { try $0.select(value.id) }) {
                    _ = model.play(project.id)
                }
            }
            if project.started {
                if let order = project.called.firstIndex(of: value.id) {
                    Text("Called \(order + 1)").font(.caption).foregroundColor(.secondary)
                } else {
                    Button("Call") {
                        _ = model.edit(project.id) { try $0.call(value.id) }
                    }
                }
            } else {
                Button("Edit…") {
                    clueDraft = BingoClueDraft(projectID: project.id, clue: value)
                }
                Button("Delete", role: .destructive) {
                    deletionDraft = BingoClueDraft(projectID: project.id, clue: value)
                }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct BingoClueEditor: View {
    let draft: BingoClueDraft
    @ObservedObject var model: PodcastListeningBingoModel
    let close: () -> Void
    @State private var clueValue: PodcastBingoClue
    @State private var startText: String
    @State private var endText: String
    @State private var failureText: String?

    init(draft: BingoClueDraft, model: PodcastListeningBingoModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _clueValue = State(initialValue: draft.clue)
        _startText = State(initialValue: String(draft.clue.start))
        _endText = State(initialValue: String(draft.clue.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bingo Clue").font(.title2).bold()
            TextField("Clue", text: $clueValue.title)
            TextField("Category", text: $clueValue.category)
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
                        var value = clueValue
                        value.start = try AudioToolText.parse(startText)
                        value.end = try AudioToolText.parse(endText)
                        let saved = value
                        if model.edit(draft.projectID, { try $0.save(saved) }) {
                            close()
                        } else {
                            failureText = model.errorText ?? "Could not save the clue"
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
