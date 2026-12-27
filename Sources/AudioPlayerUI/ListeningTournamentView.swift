import SwiftUI
import AudioPlayerCore

struct ListeningTournamentLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.listeningTournaments.connect(player: player)
            presented = true
        } label: {
            Label("Listening Tournament", systemImage: "trophy")
        }
        .help("Find a favorite recording through blind listening rounds")
        .accessibilityIdentifier("openListeningTournaments")
        .sheet(isPresented: $presented) {
            ListeningTournamentView(
                player: player,
                model: player.chapterPlaylists.listeningTournaments,
                close: { presented = false }
            )
        }
    }
}

struct ListeningTournamentView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ListeningTournamentModel
    let close: () -> Void

    @State private var showingCreate = false
    @State private var selectedMatchID: UUID?
    @State private var showingBracket = false
    @State private var name = ""
    @State private var note = ""
    @State private var confirmingDelete = false
    @State private var confirmingReset = false
    @State private var resetShuffles = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Listening Tournament").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("New Tournament") { showingCreate = true }
                    .disabled(model.loadFailed || player.library.count < 2)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            AudioToolMessages(
                error: model.errorText, status: model.statusText, loadFailed: model.loadFailed,
                retry: { model.reload() }, recover: { model.recoverUnreadableData() },
                dismiss: { model.dismissError() }
            )
            HSplitView {
                List {
                    ForEach(model.state.tournaments) { tournament in
                        Button {
                            model.select(tournament.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tournament.name)
                                    .fontWeight(model.state.selectedID == tournament.id ? .semibold : .regular)
                                Text("\(tournament.decidedCount) of \(tournament.requiredDecisionCount) decisions")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(minWidth: 190, idealWidth: 220, maxWidth: 280)

                Group {
                    if let tournament = model.state.selected {
                        detail(tournament)
                    } else {
                        Text("Create a tournament to compare recordings in knockout rounds")
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 820, idealWidth: 940, minHeight: 560, idealHeight: 660)
        .onAppear { name = model.state.selected?.name ?? "" }
        .onChange(of: model.state.selectedID) { _ in
            name = model.state.selected?.name ?? ""
            selectedMatchID = nil
            note = ""
        }
        .onChange(of: model.state.selected?.name) { value in name = value ?? "" }
        .onChange(of: selectedMatchID) { _ in note = "" }
        .sheet(isPresented: $showingCreate) {
            ListeningTournamentCreator(player: player, model: model, close: { showingCreate = false })
        }
        .confirmationDialog("Delete this tournament?", isPresented: $confirmingDelete) {
            Button("Delete Tournament", role: .destructive) {
                if let id = model.state.selectedID { model.delete(id) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Reset this tournament?", isPresented: $confirmingReset) {
            Button("Reset Tournament", role: .destructive) {
                if let id = model.state.selectedID {
                    model.reset(id, shuffle: resetShuffles)
                    selectedMatchID = nil
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All decisions will be cleared. You can undo this change.")
        }
    }

    private func detail(_ tournament: ListeningTournament) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TextField("Tournament name", text: $name).textFieldStyle(.roundedBorder)
                    Button("Rename") { model.rename(tournament.id, to: name) }
                        .disabled(name == tournament.name || model.loadFailed)
                    Menu("Tournament") {
                        if tournament.blind {
                            if tournament.revealed {
                                Button("Hide Recording Names") { model.hide(tournament.id) }
                            } else {
                                Button("Reveal Recording Names") { model.reveal(tournament.id) }
                            }
                        }
                        Button("Export Report…") {
                            if let url = audioToolSavePanel(name: tournament.name, extension: "md") {
                                model.exportReport(tournament.id, to: url)
                            }
                        }
                        Divider()
                        Button("Reset…") {
                            resetShuffles = false
                            confirmingReset = true
                        }
                        Button("Reset and Shuffle…") {
                            resetShuffles = true
                            confirmingReset = true
                        }
                        Divider()
                        Button("Delete Tournament…", role: .destructive) { confirmingDelete = true }
                    }
                    .frame(width: 120)
                }

                ProgressView(
                    value: Double(tournament.decidedCount),
                    total: Double(max(1, tournament.requiredDecisionCount))
                )
                settings(tournament)
                missing(tournament)

                if let champion = tournament.champion {
                    GroupBox {
                        HStack {
                            Image(systemName: "trophy.fill").foregroundColor(.orange)
                            VStack(alignment: .leading) {
                                Text("Winner").font(.caption).foregroundColor(.secondary)
                                Text(tournament.displayName(champion.id)).font(.title3.weight(.semibold))
                            }
                            Spacer()
                            if tournament.hidesIdentities {
                                Button("Reveal Names") { model.reveal(tournament.id) }
                            }
                        }
                        .padding(4)
                    }
                }

                Picker("View", selection: $showingBracket) {
                    Text("Match").tag(false)
                    Text("Bracket").tag(true)
                }
                .pickerStyle(.segmented)

                if showingBracket {
                    bracket(tournament)
                } else if let match = currentMatch(tournament) {
                    matchPanel(tournament, match: match)
                } else {
                    Text("Open the bracket to listen to any match again.")
                        .foregroundColor(.secondary)
                }
            }
            .padding(.leading, 8)
        }
    }

    private func currentMatch(_ tournament: ListeningTournament) -> ListeningTournamentMatch? {
        if let selectedMatchID, let match = tournament.match(selectedMatchID) {
            return match
        }
        return tournament.nextMatch
    }

    private func settings(_ tournament: ListeningTournament) -> some View {
        HStack {
            Picker("Excerpt", selection: Binding<ListeningExcerptPlacement>(
                get: { current(tournament).placement },
                set: { value in
                    let item = current(tournament)
                    model.configure(item.id, excerptLength: item.excerptLength, placement: value,
                                    requireListening: item.requireListening)
                }
            )) {
                ForEach(ListeningExcerptPlacement.allCases) { placement in
                    Text(placement.title).tag(placement)
                }
            }
            Stepper(
                "\(Int(tournament.excerptLength)) seconds",
                value: Binding<Double>(
                    get: { current(tournament).excerptLength },
                    set: { value in
                        let item = current(tournament)
                        model.configure(item.id, excerptLength: value, placement: item.placement,
                                        requireListening: item.requireListening)
                    }
                ),
                in: 1...600,
                step: 5
            )
            Toggle("Require both sides", isOn: Binding<Bool>(
                get: { current(tournament).requireListening },
                set: { value in
                    let item = current(tournament)
                    model.configure(item.id, excerptLength: item.excerptLength, placement: item.placement,
                                    requireListening: value)
                }
            ))
            .help("Play both recordings before choosing a winner")
        }
        .disabled(model.loadFailed)
    }

    private func current(_ tournament: ListeningTournament) -> ListeningTournament {
        model.state.tournaments.first(where: { $0.id == tournament.id }) ?? tournament
    }

    @ViewBuilder
    private func missing(_ tournament: ListeningTournament) -> some View {
        let entries = tournament.entries.filter { model.isMissing($0) }
        if !entries.isEmpty {
            GroupBox("Unavailable Audio") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(entries) { entry in
                        HStack {
                            Text(tournament.displayName(entry.id)).foregroundColor(.red)
                            Spacer()
                            Menu("Replace Audio") {
                                ForEach(player.library.filter { track in
                                    !tournament.entries.contains(where: { $0.id != entry.id && $0.trackID == track.id })
                                }) { track in
                                    Button(track.title) {
                                        model.replaceAudio(entry.id, with: track.id, in: tournament.id)
                                    }
                                }
                            }
                            .frame(width: 150)
                            .disabled(model.loadFailed)
                        }
                    }
                }
                .padding(4)
            }
        }
    }

    private func matchPanel(_ tournament: ListeningTournament, match: ListeningTournamentMatch) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tournament.location(of: match.id).map { tournament.roundTitle($0.round) } ?? "Match")
                    .font(.title3.weight(.semibold))
                Spacer()
                if tournament.hidesIdentities {
                    Label("Blind listening", systemImage: "eye.slash").foregroundColor(.secondary)
                }
                if selectedMatchID != nil, tournament.nextMatch != nil {
                    Button("Next Undecided Match") { selectedMatchID = nil }
                }
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach(ListeningTournamentSide.allCases) { side in
                    sidePanel(tournament, match: match, side: side)
                }
            }
            if match.isReady {
                TextField("Decision note (optional)", text: $note, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                HStack {
                    if tournament.requireListening && !match.heardBoth {
                        Text("Play both recordings before choosing a winner.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    ForEach(ListeningTournamentSide.allCases) { side in
                        Button("Choose \(side.title)") {
                            if model.vote(tournament.id, matchID: match.id, side: side, note: note) {
                                selectedMatchID = nil
                                note = ""
                            }
                        }
                        .disabled(model.loadFailed || (tournament.requireListening && !match.heardBoth))
                    }
                }
            } else if let winner = match.winner {
                Text("Winner: \(tournament.displayName(winner))").font(.headline)
                if !match.note.isEmpty {
                    Text(match.note).textSelection(.enabled)
                }
            } else {
                Text("This match is waiting for winners from the previous round.")
                    .foregroundColor(.secondary)
            }
        }
    }

    private func sidePanel(_ tournament: ListeningTournament, match: ListeningTournamentMatch,
                           side: ListeningTournamentSide) -> some View {
        let entry = tournament.entry(match.entryID(side))
        let active = model.activeID == tournament.id && model.activeMatchID == match.id && model.activeSide == side
        return GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(side.title).font(.title2.weight(.bold))
                    Spacer()
                    if let entry, match.listened.contains(entry.id) {
                        Label("Played", systemImage: "checkmark.circle")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Text(tournament.displayName(entry?.id)).font(.headline)
                if let entry, !tournament.hidesIdentities {
                    Text(entry.artist).font(.caption).foregroundColor(.secondary)
                }
                if active, let segment = model.activeSegment {
                    Slider(
                        value: Binding<Double>(
                            get: { min(max(model.position, segment.start), segment.end) },
                            set: { model.seek(to: min($0, max(segment.start, segment.end - 0.05))) }
                        ),
                        in: segment.start...segment.end
                    )
                    Text("\(AudioToolText.format(model.position - segment.start)) / \(AudioToolText.format(segment.duration))")
                        .font(.caption).monospacedDigit()
                    HStack {
                        Button(model.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                        Button("Stop") { model.stop() }
                    }
                } else {
                    Button("Play \(side.title)") {
                        model.play(tournament.id, matchID: match.id, side: side)
                    }
                    .disabled(entry == nil || model.loadFailed)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
            .padding(4)
        }
    }

    private func bracket(_ tournament: ListeningTournament) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(tournament.rounds.enumerated()), id: \.offset) { roundIndex, round in
                VStack(alignment: .leading, spacing: 6) {
                    Text(tournament.roundTitle(roundIndex)).font(.headline)
                    ForEach(round) { match in
                        Button {
                            selectedMatchID = match.id
                            showingBracket = false
                        } label: {
                            HStack {
                                Text(tournament.displayName(match.first))
                                    .fontWeight(match.winner != nil && match.winner == match.first ? .bold : .regular)
                                Spacer()
                                Text(match.isBye ? "Advanced without a match" : "versus")
                                    .font(.caption).foregroundColor(.secondary)
                                Spacer()
                                Text(match.isBye ? "" : tournament.displayName(match.second))
                                    .fontWeight(match.winner != nil && match.winner == match.second ? .bold : .regular)
                                Image(systemName: "chevron.right").foregroundColor(.secondary)
                            }
                            .padding(8)
                            .background(Color.secondary.opacity(0.08))
                            .cornerRadius(6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct ListeningTournamentCreator: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ListeningTournamentModel
    let close: () -> Void

    @State private var name = ""
    @State private var selected: [UUID] = []
    @State private var search = ""
    @State private var blind = true
    @State private var requireListening = true
    @State private var shuffle = true
    @State private var length = 30.0
    @State private var placement: ListeningExcerptPlacement = .beginning
    @State private var localError: String?

    private var filtered: [AudioTrack] {
        let query = AudioToolText.clean(search)
        return player.library.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
                $0.displayArtist.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Listening Tournament").font(.title3.weight(.semibold))
            TextField("Tournament name", text: $name).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Search library", text: $search).textFieldStyle(.roundedBorder)
                Text("\(selected.count) selected").foregroundColor(.secondary)
                Button("Clear") { selected.removeAll() }.disabled(selected.isEmpty)
            }
            List {
                ForEach(filtered) { track in
                    Toggle(isOn: Binding<Bool>(
                        get: { selected.contains(track.id) },
                        set: { value in
                            if value {
                                if !selected.contains(track.id) && selected.count < 32 {
                                    selected.append(track.id)
                                }
                            } else {
                                selected.removeAll { $0 == track.id }
                            }
                        }
                    )) {
                        HStack {
                            Text(track.title)
                            Text(track.displayArtist).foregroundColor(.secondary)
                            Spacer()
                            Text(AudioToolText.format(track.duration)).font(.caption).monospacedDigit()
                        }
                    }
                    .disabled(track.duration < 0.1 || (!selected.contains(track.id) && selected.count >= 32))
                }
            }
            .frame(minHeight: 220)
            HStack {
                Picker("Excerpt", selection: $placement) {
                    ForEach(ListeningExcerptPlacement.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                Stepper("\(Int(length)) seconds", value: $length, in: 1...600, step: 5)
            }
            Toggle("Hide recording names during the tournament", isOn: $blind)
            Toggle("Play both recordings before choosing a winner", isOn: $requireListening)
            Toggle("Shuffle the starting bracket", isOn: $shuffle)
            Text("Choose 2 to 32 recordings. If the number is not a power of two, some recordings advance automatically.")
                .font(.caption).foregroundColor(.secondary)
            if let localError {
                Text(localError).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Create") {
                    if model.create(
                        name: name, trackIDs: selected, blind: blind, requireListening: requireListening,
                        excerptLength: length, placement: placement, shuffle: shuffle
                    ) != nil {
                        close()
                    } else {
                        localError = model.errorText
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.count < 2 || AudioToolText.clean(name).isEmpty || model.loadFailed)
            }
        }
        .padding(18)
        .frame(width: 640, height: 620)
    }
}
