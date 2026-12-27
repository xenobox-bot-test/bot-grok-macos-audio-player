import SwiftUI
import AudioPlayerCore

struct SoundboardLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.soundboards.connect(player: player)
            presented = true
        } label: {
            Label("Soundboard", systemImage: "square.grid.3x3")
        }
        .help("Trigger audio pads and play queued sound sequences")
        .accessibilityIdentifier("openSoundboards")
        .sheet(isPresented: $presented) {
            SoundboardView(player: player, model: player.chapterPlaylists.soundboards, close: { presented = false })
        }
    }
}

private struct SoundboardPadDraft: Identifiable {
    let id = UUID()
    let boardID: UUID
    var pad: SoundboardPad
}

private extension SoundboardColor {
    var color: Color {
        switch self {
        case .blue: return .blue
        case .green: return .green
        case .orange: return .orange
        case .purple: return .purple
        case .pink: return .pink
        case .gray: return .gray
        }
    }
}

struct SoundboardView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: SoundboardModel
    let close: () -> Void

    @State private var newName = ""
    @State private var name = ""
    @State private var search = ""
    @State private var draft: SoundboardPadDraft?
    @State private var confirmingDelete = false

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Soundboard").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("Import…") {
                    if let url = audioToolOpenJSONPanel() { model.importBoard(from: url) }
                }
                .disabled(model.loadFailed)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            AudioToolMessages(
                error: model.errorText, status: model.statusText, loadFailed: model.loadFailed,
                retry: { model.reload() }, recover: { model.recoverUnreadableData() },
                dismiss: { model.dismissError() }
            )
            HSplitView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("New soundboard", text: $newName)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { create() }
                        Button("Add") { create() }
                            .disabled(model.loadFailed || AudioToolText.clean(newName).isEmpty)
                    }
                    List {
                        ForEach(model.state.boards) { board in
                            Button {
                                model.select(board.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(board.name)
                                        .fontWeight(model.state.selectedID == board.id ? .semibold : .regular)
                                    Text("\(board.pads.count) pads").font(.caption).foregroundColor(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(minWidth: 190, idealWidth: 220, maxWidth: 280)

                Group {
                    if let board = model.state.selected {
                        detail(board)
                    } else {
                        Text("Create a soundboard to collect audio pads")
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
            search = ""
        }
        .onChange(of: model.state.selected?.name) { value in name = value ?? "" }
        .sheet(item: $draft) { value in
            SoundboardPadEditor(player: player, model: model, draft: value, close: { draft = nil })
        }
        .confirmationDialog("Delete this soundboard?", isPresented: $confirmingDelete) {
            Button("Delete Soundboard", role: .destructive) {
                if let id = model.state.selectedID { model.delete(id) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func create() {
        if model.create(name: newName) != nil { newName = "" }
    }

    private func detail(_ board: Soundboard) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TextField("Soundboard name", text: $name).textFieldStyle(.roundedBorder)
                    Button("Rename") { model.rename(board.id, to: name) }
                        .disabled(name == board.name || model.loadFailed)
                    Menu("Board") {
                        Button("Duplicate") { model.duplicate(board.id) }
                        Button("Export…") {
                            if let url = audioToolSavePanel(name: board.name, extension: "json") {
                                model.export(board.id, to: url)
                            }
                        }
                        Button("Reset Usage and Cooldowns") { model.resetUsage(board.id) }
                        Divider()
                        Button("Delete Soundboard…", role: .destructive) { confirmingDelete = true }
                    }
                    .frame(width: 90)
                }
                HStack {
                    Picker("Pressing a playing pad", selection: Binding<SoundboardRetrigger>(
                        get: { model.state.boards.first(where: { $0.id == board.id })?.retrigger ?? .stop },
                        set: { value in
                            let current = model.state.boards.first(where: { $0.id == board.id }) ?? board
                            model.configure(board.id, retrigger: value, skipUnavailable: current.skipUnavailable)
                        }
                    )) {
                        ForEach(SoundboardRetrigger.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Spacer()
                    Button("Add Pad") { addPad(board) }
                        .disabled(player.library.isEmpty || model.loadFailed || board.pads.count >= 100)
                }
                playback(board)
                HStack {
                    TextField("Search pads", text: $search).textFieldStyle(.roundedBorder)
                    Text("Use Option and a number key to trigger a pad")
                        .font(.caption).foregroundColor(.secondary)
                }
                if board.pads.isEmpty {
                    Text("Add a pad and choose the audio segment it should play.")
                        .foregroundColor(.secondary)
                        .padding(.vertical, 20)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(filtered(board)) { pad in
                            padView(pad, board: board)
                        }
                    }
                }
                Divider()
                queue(board)
            }
            .padding(.leading, 8)
        }
    }

    private func filtered(_ board: Soundboard) -> [SoundboardPad] {
        let query = AudioToolText.clean(search)
        guard !query.isEmpty else { return board.pads }
        return board.pads.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.audio.sourceTitle.localizedCaseInsensitiveContains(query)
        }
    }

    @ViewBuilder
    private func playback(_ board: Soundboard) -> some View {
        if let activeBoardID = model.activeBoardID,
           let activeBoard = model.state.boards.first(where: { $0.id == activeBoardID }),
           let padID = model.activePadID,
           let pad = activeBoard.pad(padID) {
            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(pad.name).font(.headline)
                        if activeBoard.id != board.id {
                            Text(activeBoard.name).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(pad.loopsForever && model.activeQueueEntryID == nil
                             ? "Loop \(model.repetition)"
                             : "Play \(model.repetition) of \(max(1, pad.repetitions))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding<Double>(
                            get: { min(max(model.position, pad.audio.start), pad.audio.end) },
                            set: { model.seek(to: min($0, max(pad.audio.start, pad.audio.end - 0.05))) }
                        ),
                        in: pad.audio.start...pad.audio.end
                    )
                    HStack {
                        Text("\(AudioToolText.format(model.position)) / \(AudioToolText.format(pad.audio.end))")
                            .font(.caption).monospacedDigit()
                        Spacer()
                        Button(model.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                        if model.activeQueueEntryID != nil {
                            Button("Skip") { model.skipQueuedPad() }
                        }
                        Button("Stop") { model.stop() }
                    }
                }
                .padding(4)
            }
        }
    }

    @ViewBuilder
    private func padView(_ pad: SoundboardPad, board: Soundboard) -> some View {
        let active = model.activeBoardID == board.id && model.activePadID == pad.id
        let unavailable = model.unavailableReason(pad)
        VStack(alignment: .leading, spacing: 6) {
            triggerButton(pad, board: board, active: active)
                .disabled(model.loadFailed)
            HStack {
                Text(pad.loopsForever ? "Continuous loop" :
                        "\(AudioToolText.format(pad.audio.duration)), \(pad.repetitions)×")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Text("\(pad.triggerCount) triggers").font(.caption).foregroundColor(.secondary)
            }
            if let unavailable {
                Text(unavailable).font(.caption).foregroundColor(.red)
            }
            HStack {
                Button("Queue") { model.enqueue(pad.id, in: board.id) }
                    .disabled(model.loadFailed || board.queue.count >= 200)
                Spacer()
                Button("Edit") { draft = SoundboardPadDraft(boardID: board.id, pad: pad) }
                    .disabled(model.loadFailed)
                Menu {
                    Button("Move Earlier") { model.movePad(pad.id, by: -1, in: board.id) }
                        .disabled(board.pads.first?.id == pad.id)
                    Button("Move Later") { model.movePad(pad.id, by: 1, in: board.id) }
                        .disabled(board.pads.last?.id == pad.id)
                    Button("Duplicate Pad") { model.copyPad(pad.id, from: board.id, to: board.id) }
                    Menu("Copy to Soundboard") {
                        ForEach(model.state.boards.filter { $0.id != board.id }) { other in
                            Button(other.name) { model.copyPad(pad.id, from: board.id, to: other.id) }
                        }
                    }
                    Divider()
                    Button("Delete Pad", role: .destructive) { model.removePad(pad.id, from: board.id) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .frame(width: 40)
                .disabled(model.loadFailed)
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(pad.color.color.opacity(active ? 0.28 : 0.10))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(active ? pad.color.color : Color.clear, lineWidth: 2)
        )
        .cornerRadius(8)
    }

    @ViewBuilder
    private func triggerButton(_ pad: SoundboardPad, board: Soundboard, active: Bool) -> some View {
        let button = Button {
            model.trigger(pad.id, in: board.id)
        } label: {
            HStack {
                Image(systemName: active ? "waveform" : "play.fill")
                Text(pad.name).fontWeight(.semibold).lineLimit(2)
                Spacer()
                if let shortcut = pad.shortcut {
                    Text("⌥\(shortcut)").font(.caption).foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        if let shortcut = pad.shortcut, let character = String(shortcut).first, draft == nil {
            button.keyboardShortcut(KeyEquivalent(character), modifiers: .option)
        } else {
            button
        }
    }

    private func queue(_ board: Soundboard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Queue").font(.headline)
                Text(AudioToolText.format(board.queuedDuration)).font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Play Queue") { model.playQueue(board.id) }
                    .disabled(board.queue.isEmpty || model.loadFailed ||
                              (model.activeBoardID == board.id && model.activeQueueEntryID != nil))
                Button("Clear Queue") { model.clearQueue(board.id) }
                    .disabled(board.queue.isEmpty || model.loadFailed)
            }
            Toggle("Skip unavailable pads in the queue", isOn: Binding<Bool>(
                get: { model.state.boards.first(where: { $0.id == board.id })?.skipUnavailable ?? false },
                set: { value in
                    let current = model.state.boards.first(where: { $0.id == board.id }) ?? board
                    model.configure(board.id, retrigger: current.retrigger, skipUnavailable: value)
                }
            ))
            .disabled(model.loadFailed)
            Text("Continuous-loop pads play once when used in the queue.")
                .font(.caption).foregroundColor(.secondary)
            if board.queue.isEmpty {
                Text("The queue is empty.").foregroundColor(.secondary)
            }
            ForEach(Array(board.queue.enumerated()), id: \.element.id) { index, entry in
                HStack {
                    Text("\(index + 1).").foregroundColor(.secondary)
                    Text(board.pad(entry.padID)?.name ?? "Missing pad")
                    if model.activeQueueEntryID == entry.id {
                        Image(systemName: "speaker.wave.2.fill").foregroundColor(.accentColor)
                    }
                    Spacer()
                    Button {
                        model.moveQueueEntry(entry.id, by: -1, in: board.id)
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .disabled(index == 0 || model.activeQueueEntryID != nil || model.loadFailed)
                    Button {
                        model.moveQueueEntry(entry.id, by: 1, in: board.id)
                    } label: {
                        Image(systemName: "arrow.down")
                    }
                    .disabled(index == board.queue.count - 1 || model.activeQueueEntryID != nil || model.loadFailed)
                    Button {
                        model.removeQueueEntry(entry.id, from: board.id)
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .disabled(model.loadFailed)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func addPad(_ board: Soundboard) {
        let current = player.currentTrack.flatMap { track in player.library.first(where: { $0.id == track.id }) }
        guard let track = current ?? player.library.first else { return }
        var audio = AudioToolSegment(track: track)
        if current != nil {
            let time = player.currentTime
            if time.isFinite, time >= 0, track.duration - time >= 0.1 {
                audio.start = time
                audio.end = min(track.duration, time + 10)
            }
        }
        let pad = SoundboardPad(
            name: String(track.title.prefix(100)),
            audio: audio,
            shortcut: board.nextShortcut()
        )
        draft = SoundboardPadDraft(boardID: board.id, pad: pad)
    }
}

private struct SoundboardPadEditor: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: SoundboardModel
    let draft: SoundboardPadDraft
    let close: () -> Void

    @State private var pad: SoundboardPad
    @State private var trackID: UUID?
    @State private var start: String
    @State private var end: String
    @State private var cooldown: String
    @State private var localError: String?

    init(player: PlayerViewModel, model: SoundboardModel, draft: SoundboardPadDraft, close: @escaping () -> Void) {
        self.player = player
        self.model = model
        self.draft = draft
        self.close = close
        _pad = State(initialValue: draft.pad)
        _trackID = State(initialValue: draft.pad.audio.trackID)
        _start = State(initialValue: audioToolTimeField(draft.pad.audio.start))
        _end = State(initialValue: audioToolTimeField(draft.pad.audio.end))
        _cooldown = State(initialValue: String(draft.pad.cooldown))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Soundboard Pad").font(.title3.weight(.semibold))
            TextField("Pad name", text: $pad.name).textFieldStyle(.roundedBorder)
            AudioToolSegmentFields(player: player, trackID: $trackID, start: $start, end: $end)
            HStack {
                Picker("Color", selection: $pad.color) {
                    ForEach(SoundboardColor.allCases) { color in
                        Text(color.title).tag(color)
                    }
                }
                Picker("Shortcut", selection: $pad.shortcut) {
                    Text("None").tag(Int?.none)
                    ForEach(0..<10, id: \.self) { number in
                        Text("Option \(number)").tag(Optional(number))
                    }
                }
            }
            Toggle("Loop continuously", isOn: Binding<Bool>(
                get: { pad.repetitions == 0 },
                set: { pad.repetitions = $0 ? 0 : 1 }
            ))
            if pad.repetitions != 0 {
                Stepper("Repetitions: \(pad.repetitions)", value: $pad.repetitions, in: 1...50)
            }
            HStack {
                Text("Cooldown in seconds")
                TextField("0", text: $cooldown).textFieldStyle(.roundedBorder).frame(width: 100)
            }
            if let localError {
                Text(localError).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 720)
    }

    private func save() {
        do {
            var value = pad
            value.name = try AudioToolText.name(pad.name, label: "pad name", limit: 100)
            value.audio = try audioToolEditedSegment(player: player, original: draft.pad.audio,
                trackID: trackID, start: start, end: end)
            guard let seconds = Double(AudioToolText.clean(cooldown)), seconds.isFinite else {
                throw AudioToolError.invalid("Enter a valid cooldown in seconds")
            }
            value.cooldown = seconds
            try value.validate()
            if model.savePad(value, in: draft.boardID) {
                close()
            } else {
                localError = model.errorText
            }
        } catch {
            localError = error.localizedDescription
        }
    }
}
