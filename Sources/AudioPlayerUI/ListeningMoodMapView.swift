import SwiftUI
import AudioPlayerCore

public typealias ListeningMoodMapModel = AudioProjectModel<ListeningMoodProject>

struct ListeningMoodMapLauncherButton: View {
    @ObservedObject var player: PlayerViewModel

    var body: some View {
        AudioProjectLauncherButton(
            player: player,
            model: player.listeningMoodMaps,
            title: "Listening Mood Map",
            systemImage: "heart.text.square",
            identifier: "openListeningMoodMap"
        ) { close in
            ListeningMoodMapView(player: player, model: player.listeningMoodMaps, close: close)
        }
    }
}

private struct ListeningMoodDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let moment: ListeningMoodMoment
}

private func listeningMoodColor(_ mood: ListeningMood) -> Color {
    switch mood {
    case .joyful: return .yellow
    case .calm: return .green
    case .inspired: return .purple
    case .curious: return .blue
    case .sad: return .indigo
    case .tense: return .red
    case .bored: return .gray
    }
}

struct ListeningMoodMapView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ListeningMoodMapModel
    let close: () -> Void

    @State private var draft: ListeningMoodDraft?
    @State private var filter: ListeningMood?
    @State private var replaceOnImport = false

    var body: some View {
        ListenerToolShell(
            player: player,
            model: model,
            title: "Listening Mood Map",
            introduction: "Record how different parts of an episode make you feel, see how your mood changes, and replay the moments you want to hear again.",
            close: close,
            make: { try ListeningMoodProject(name: $0, track: $1) }
        ) { project in
            listening(project)
            Divider()
            summary(project)
            Divider()
            moments(project)
            Divider()
            transfer(project)
        }
        .sheet(item: $draft) { value in
            ListeningMoodEditor(draft: value, model: model, close: { draft = nil })
        }
    }

    private func currentPosition(_ project: ListeningMoodProject) -> TimeInterval {
        if model.activeID == project.id {
            model.check()
        }
        return model.project(project.id)?.position ?? project.position
    }

    private func addMoment(_ project: ListeningMoodProject, mood: ListeningMood = .calm) {
        let time = currentPosition(project)
        let end = min(project.audio.end, max(time, 0.1))
        let start = max(project.audio.start, min(time, end - 0.1))
        let proposedEnd = min(project.audio.end, start + 10)
        draft = ListeningMoodDraft(
            projectID: project.id,
            moment: ListeningMoodMoment(start: start, end: proposedEnd, mood: mood)
        )
    }

    @ViewBuilder
    private func listening(_ project: ListeningMoodProject) -> some View {
        Text(project.audio.sourceTitle).font(.headline)
        AudioProjectTransport(model: model, project: project)
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )

        if project.pendingCheckIn {
            GroupBox("Mood Check-In") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("How did the last part of the episode make you feel?")
                    HStack {
                        ForEach(ListeningMood.allCases) { mood in
                            Button(mood.title) {
                                let end = project.position
                                let start = max(project.audio.start, end - min(project.checkInInterval, 30))
                                draft = ListeningMoodDraft(
                                    projectID: project.id,
                                    moment: ListeningMoodMoment(start: start, end: end, mood: mood)
                                )
                            }
                        }
                    }
                    HStack {
                        Button("Continue Listening") { _ = model.play(project.id) }
                        Button("Dismiss") {
                            _ = model.edit(project.id, undo: false) { $0.dismissCheckIn() }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
        }

        HStack {
            Picker("Playback", selection: Binding<MoodPlaybackMode>(
                get: { model.project(project.id)?.mode ?? .episode },
                set: { value in configure(project, mode: value) }
            )) {
                ForEach(MoodPlaybackMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .frame(maxWidth: 300)
            Picker("Check-In", selection: Binding<TimeInterval>(
                get: { model.project(project.id)?.checkInInterval ?? 0 },
                set: { value in _ = model.edit(project.id) { try $0.setCheckInInterval(value) } }
            )) {
                Text("Off").tag(0.0)
                Text("Every 30 Seconds").tag(30.0)
                Text("Every Minute").tag(60.0)
                Text("Every 5 Minutes").tag(300.0)
                Text("Every 10 Minutes").tag(600.0)
                Text("Every 30 Minutes").tag(1800.0)
            }
            .disabled(project.mode != .episode)
            .frame(maxWidth: 280)
        }

        if project.mode == .selectedMoments {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ForEach(ListeningMood.allCases) { mood in
                        Toggle(mood.title, isOn: Binding<Bool>(
                            get: { model.project(project.id)?.selectedMoods.contains(mood) ?? false },
                            set: { enabled in
                                guard let current = model.project(project.id) else { return }
                                var moods = current.selectedMoods.filter { $0 != mood }
                                if enabled { moods.append(mood) }
                                configure(current, moods: moods)
                            }
                        ))
                        .toggleStyle(.checkbox)
                    }
                }
                HStack {
                    Picker("Order", selection: Binding<MoodPlaybackOrder>(
                        get: { model.project(project.id)?.order ?? .chronological },
                        set: { value in configure(project, order: value) }
                    )) {
                        ForEach(MoodPlaybackOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    }
                    .frame(maxWidth: 280)
                    Stepper("Minimum intensity \(project.minimumIntensity)", value: Binding<Int>(
                        get: { model.project(project.id)?.minimumIntensity ?? 1 },
                        set: { value in configure(project, minimum: value) }
                    ), in: 1...5)
                    Spacer()
                    Button("Next Moment") {
                        let wasPlaying = model.activeID == project.id && model.isPlaying
                        model.stop()
                        if model.edit(project.id, undo: false, { try $0.moveToNextMoment() }),
                           wasPlaying, model.project(project.id)?.finished == false {
                            _ = model.play(project.id)
                        }
                    }
                    .disabled(project.currentMomentID == nil || project.finished)
                }
                Text("\(project.queue.count) moments match this selection")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        HStack {
            Spacer()
            Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
        }
    }

    private func configure(_ project: ListeningMoodProject, mode: MoodPlaybackMode? = nil,
                           moods: [ListeningMood]? = nil, minimum: Int? = nil,
                           order: MoodPlaybackOrder? = nil) {
        _ = model.edit(project.id) { value in
            let snapshot = value
            try value.configure(mode: mode ?? snapshot.mode,
                                moods: moods ?? snapshot.selectedMoods,
                                minimumIntensity: minimum ?? snapshot.minimumIntensity,
                                order: order ?? snapshot.order)
        }
    }

    @ViewBuilder
    private func summary(_ project: ListeningMoodProject) -> some View {
        HStack {
            Text("Mood Overview").font(.headline)
            Spacer()
            if let dominant = project.dominantMood {
                Text("Most heard mood: \(dominant.title)").foregroundColor(.secondary)
            }
        }
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.1))
                ForEach(project.moments) { moment in
                    Rectangle()
                        .fill(listeningMoodColor(moment.mood).opacity(0.35 + Double(moment.intensity) * 0.12))
                        .frame(width: max(2, geometry.size.width * CGFloat((moment.end - moment.start) / project.audio.duration)))
                        .offset(x: geometry.size.width * CGFloat((moment.start - project.audio.start) / project.audio.duration))
                        .help("\(moment.mood.title), \(AudioToolText.format(moment.start))")
                }
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 1)
                    .offset(x: geometry.size.width * CGFloat(project.position / project.audio.duration))
            }
        }
        .frame(height: 28)
        .accessibilityLabel("Mood timeline")

        ForEach(project.summaries) { item in
            HStack {
                Circle().fill(listeningMoodColor(item.mood)).frame(width: 9, height: 9)
                Text(item.mood.title).frame(width: 80, alignment: .leading)
                ProgressView(value: min(1, item.duration / project.audio.duration))
                Text("\(item.count) moments, \(AudioToolText.format(item.duration)), average \(String(format: "%.1f", item.averageIntensity))")
                    .font(.caption).foregroundColor(.secondary)
                    .frame(width: 230, alignment: .trailing)
            }
        }
        if !project.transitions.isEmpty {
            DisclosureGroup("Mood Changes (\(project.transitions.count))") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(project.transitions.enumerated()), id: \.offset) { _, transition in
                        HStack {
                            Text(AudioToolText.format(transition.time)).monospacedDigit()
                            Text("\(transition.from.title) to \(transition.to.title)")
                            Spacer()
                            Button("Go") {
                                if project.mode == .selectedMoments {
                                    _ = model.edit(project.id, undo: false) { value in
                                        let snapshot = value
                                        try value.configure(mode: .episode, moods: snapshot.selectedMoods,
                                                            minimumIntensity: snapshot.minimumIntensity,
                                                            order: snapshot.order)
                                        try value.seekPlayback(to: transition.time)
                                    }
                                } else {
                                    _ = model.seek(project.id, to: transition.time)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func moments(_ project: ListeningMoodProject) -> some View {
        HStack {
            Picker("Show", selection: $filter) {
                Text("All Moods").tag(ListeningMood?.none)
                ForEach(ListeningMood.allCases) { mood in
                    Text(mood.title).tag(Optional(mood))
                }
            }
            .frame(maxWidth: 260)
            Spacer()
            Button("Add Mood Moment") { addMoment(project, mood: filter ?? .calm) }
        }
        let visible = project.moments.filter { filter == nil || $0.mood == filter }
        if visible.isEmpty {
            Text("No mood moments to show").foregroundColor(.secondary)
        }
        ForEach(visible) { moment in
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Circle().fill(listeningMoodColor(moment.mood)).frame(width: 9, height: 9)
                    Text("\(AudioToolText.format(moment.start)) to \(AudioToolText.format(moment.end))")
                        .monospacedDigit().bold()
                    Text(moment.mood.title)
                    Text("Intensity \(moment.intensity)/5").foregroundColor(.secondary)
                    Spacer()
                    Button("Play") {
                        if model.edit(project.id, undo: false, { try $0.selectMoment(moment.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Button("Edit") {
                        draft = ListeningMoodDraft(projectID: project.id, moment: moment)
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.remove(moment.id) }
                    }
                }
                if !moment.note.isEmpty {
                    Text(moment.note).textSelection(.enabled)
                }
            }
            .padding(8)
            .background(project.currentMomentID == moment.id
                        ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
    }

    private func transfer(_ project: ListeningMoodProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing moments when importing", isOn: $replaceOnImport)
                    Spacer()
                    Button("Import…") { importFile(project) }
                }
                HStack {
                    Spacer()
                    Button("Export JSON…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "json") {
                            _ = model.export(project.id, to: url) { try $0.documentData() }
                        }
                    }
                    Button("Export Text…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "txt") {
                            _ = model.export(project.id, to: url) { $0.textData() }
                        }
                    }
                    Button("Export CSV…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "csv") {
                            _ = model.export(project.id, to: url) { $0.csvData() }
                        }
                    }
                }
                .disabled(project.moments.isEmpty)
                Text("Text format: start - end | mood | intensity | note, one moment per line.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(4)
        }
    }

    private func importFile(_ project: ListeningMoodProject) {
        guard let url = audioProjectOpenPanel(extensions: ["json", "txt"]) else { return }
        do {
            let data = try readAudioToolImport(url)
            let replacing = replaceOnImport
            let isText = url.pathExtension.lowercased() == "txt"
            if model.edit(project.id, {
                if isText {
                    try $0.importText(data, replacing: replacing)
                } else {
                    try $0.importDocument(data, replacing: replacing)
                }
            }) {
                model.setStatus("Imported mood moments")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import mood moments: \(error.localizedDescription)"))
        }
    }
}

private struct ListeningMoodEditor: View {
    let draft: ListeningMoodDraft
    @ObservedObject var model: ListeningMoodMapModel
    let close: () -> Void
    @State private var start: String
    @State private var end: String
    @State private var mood: ListeningMood
    @State private var intensity: Int
    @State private var note: String
    @State private var error: String?

    init(draft: ListeningMoodDraft, model: ListeningMoodMapModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _start = State(initialValue: audioToolTimeField(draft.moment.start))
        _end = State(initialValue: audioToolTimeField(draft.moment.end))
        _mood = State(initialValue: draft.moment.mood)
        _intensity = State(initialValue: draft.moment.intensity)
        _note = State(initialValue: draft.moment.note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mood Moment").font(.headline)
            HStack {
                Text("Start")
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("End")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Picker("Mood", selection: $mood) {
                ForEach(ListeningMood.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            Stepper("Intensity \(intensity) of 5", value: $intensity, in: 1...5)
            Text("Note (optional)")
            TextEditor(text: $note).frame(height: 100).border(Color.secondary.opacity(0.3))
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func save() {
        do {
            var moment = draft.moment
            moment.start = try audioToolEditedTime(start, original: draft.moment.start)
            moment.end = try audioToolEditedTime(end, original: draft.moment.end)
            moment.mood = mood
            moment.intensity = intensity
            moment.note = note
            let value = moment
            if model.edit(draft.projectID, {
                try $0.save(value)
                $0.dismissCheckIn()
            }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the mood moment"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
