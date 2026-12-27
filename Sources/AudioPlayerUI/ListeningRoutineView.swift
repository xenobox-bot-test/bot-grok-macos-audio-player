import SwiftUI
import AudioPlayerCore

struct ListeningRoutineLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.listeningRoutines.connect(player: player)
            presented = true
        } label: {
            Label("Listening Routines", systemImage: "calendar.badge.clock")
        }
        .help("Build a listening session for your commute, workout, or focus time")
        .accessibilityIdentifier("openListeningRoutines")
        .sheet(isPresented: $presented) {
            ListeningRoutineView(player: player, model: player.chapterPlaylists.listeningRoutines, close: { presented = false })
        }
    }
}

struct ListeningRoutineView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ListeningRoutineModel
    let close: () -> Void

    @State private var editor: ListeningRoutineEditorRequest?
    @State private var confirmingRecovery = false
    @State private var confirmingDelete = false
    @State private var showingAdd = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Listening Routines").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Menu("New Routine") {
                    ForEach(ListeningRoutineActivity.allCases) { activity in
                        Button {
                            editor = ListeningRoutineEditorRequest(
                                routineID: nil,
                                name: activity.title,
                                settings: activity.defaultSettings,
                                notes: ""
                            )
                        } label: {
                            Label(activity.title, systemImage: activity.systemImage)
                        }
                    }
                }
                .fixedSize()
                .disabled(model.loadFailed)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            messages
            HSplitView {
                sidebar.frame(minWidth: 190, idealWidth: 220, maxWidth: 280)
                Group {
                    if let routine = model.state.selected {
                        details(routine)
                    } else {
                        VStack(spacing: 12) {
                            Text("Create a routine to fill your available time with chapters.")
                                .foregroundStyle(.secondary)
                            ForEach(ListeningRoutineActivity.allCases) { activity in
                                Button {
                                    editor = ListeningRoutineEditorRequest(routineID: nil, name: activity.title, settings: activity.defaultSettings, notes: "")
                                } label: {
                                    Label("\(activity.title), \(Int(activity.defaultSettings.minutes)) minutes", systemImage: activity.systemImage)
                                }
                                .disabled(model.loadFailed)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 540, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 820, idealWidth: 980, minHeight: 560, idealHeight: 700)
        .onAppear {
            model.connect(player: player)
            model.refreshCandidates()
        }
        .task {
            await player.chapterPlaylists.loadEmbeddedChapters(player: player)
            model.refreshCandidates()
        }
        .sheet(item: $editor) { request in
            ListeningRoutineEditor(model: model, request: request, close: { editor = nil })
        }
        .sheet(isPresented: $showingAdd) {
            ListeningRoutineAddView(model: model, close: { showingAdd = false })
        }
        .confirmationDialog("Reset unreadable listening routines?", isPresented: $confirmingRecovery, titleVisibility: .visible) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableData() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this listening routine?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { model.deleteSelected() }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorText {
            HStack {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                Spacer()
                if model.loadFailed {
                    Button("Retry") { model.reload() }
                    Button("Recover") { confirmingRecovery = true }
                } else {
                    Button("Dismiss") { model.dismissError() }
                }
            }
        } else if let status = model.statusText {
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.today.isEmpty {
                Text("Today").font(.headline)
                ForEach(model.today) { routine in
                    Button {
                        model.select(routine.id)
                    } label: {
                        Label(routine.name, systemImage: routine.settings.activity.systemImage)
                    }
                    .buttonStyle(.link)
                }
                Divider()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(model.state.routines) { routine in
                        Button {
                            model.select(routine.id)
                        } label: {
                            HStack {
                                Image(systemName: routine.settings.activity.systemImage)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(routine.name).lineLimit(1)
                                    Text("\(routine.items.count) chapters, \(Int(routine.settings.minutes.rounded())) min")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(7)
                            .contentShape(Rectangle())
                            .background(model.state.selected?.id == routine.id ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if model.deleted != nil {
                Button("Undo Delete") { model.undoDelete() }
            }
        }
        .padding(.trailing, 8)
    }

    private func details(_ routine: ListeningRoutine) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(routine.name).font(.title3.weight(.semibold))
                    Text("\(routine.settings.activity.title) at \(String(format: "%.2fx", Double(routine.settings.rate)))")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Edit") {
                    editor = ListeningRoutineEditorRequest(routineID: routine.id, name: routine.name, settings: routine.settings, notes: routine.notes)
                }
                Menu("More") {
                    Button("Duplicate") { _ = model.duplicateSelected() }
                    Button("Clear Excluded Chapters") { model.clearExclusions() }
                        .disabled(routine.excluded.isEmpty)
                    Button("Remove Unavailable Chapters") { model.removeUnavailable() }
                        .disabled(!routine.items.contains(where: { model.problem(for: $0) != nil }))
                    Divider()
                    Button("Delete Routine", role: .destructive) { confirmingDelete = true }
                }
                .fixedSize()
            }
            ProgressView(value: min(1, max(0, routine.listeningDuration / routine.settings.budget)))
            HStack {
                Text("\(clock(routine.listeningDuration)) of \(clock(routine.settings.budget))")
                Spacer()
                Text("\(clock(max(0, routine.remainingTime))) unused")
            }
            .font(.caption).monospacedDigit().foregroundStyle(.secondary)

            HStack {
                Button {
                    model.play()
                } label: {
                    Label("Play Routine", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(routine.items.isEmpty)
                if model.canResumeSelected && !model.isPlayingSelected {
                    Button("Resume") { model.resume() }
                }
                if model.isPlayingSelected {
                    Button(player.chapterPlaylists.isPlaying ? "Pause" : "Continue") {
                        player.chapterPlaylists.togglePause()
                    }
                    Button("Stop") { player.chapterPlaylists.stop() }
                }
                if routine.items.contains(where: { model.problem(for: $0) != nil }) {
                    Button("Play Available Chapters") { model.play(skipUnavailable: true) }
                }
                Spacer()
                Button("Rebuild") { model.rebuild() }
                    .help("Choose chapters again, keeping pinned chapters")
                Button("Add Chapter") {
                    model.refreshCandidates()
                    showingAdd = true
                }
            }

            if routine.items.isEmpty {
                Text("No chapters are in this routine. Add chapters or change the routine settings.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(routine.items.enumerated()), id: \.element.id) { index, item in
                            row(item, index: index, routine: routine)
                        }
                    }
                }
            }
            if !routine.notes.isEmpty {
                Divider()
                Text(routine.notes).font(.callout).lineLimit(4)
            }
            if let last = routine.lastPlayedAt {
                Text("Played \(routine.playCount) times. Last played \(last.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 12)
        .disabled(model.loadFailed)
    }

    private func row(_ item: ListeningRoutineItem, index: Int, routine: ListeningRoutine) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).fontWeight(.medium)
                Text(item.episodeTitle).font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text("\(PracticeTime.format(item.start)) – \(PracticeTime.format(item.end))")
                    Text("\(clock(item.duration / Double(routine.settings.rate))) listening")
                    if item.isShared { Text("Shared") }
                    if item.isSmart { Text("Smart Playlist") }
                    if item.isTrimmed { Text("Shortened") }
                }
                .font(.caption2).foregroundStyle(.secondary)
                if let problem = model.problem(for: item) {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            Button {
                model.togglePin(item.id)
            } label: {
                Image(systemName: item.pinned ? "pin.fill" : "pin")
            }
            .help(item.pinned ? "Unpin chapter" : "Keep this chapter when rebuilding")
            Menu {
                Button("Play from Here") { model.play(from: item.id) }
                Divider()
                Button("Replace with Another Chapter") { model.replace(item.id) }
                    .disabled(item.pinned)
                let alternatives = Array(model.alternatives(for: item.id).prefix(20))
                if !alternatives.isEmpty {
                    Menu("Replace With") {
                        ForEach(alternatives) { alternative in
                            Button("\(alternative.title), \(alternative.episodeTitle)") {
                                model.replace(item.id, with: alternative.key)
                            }
                        }
                    }
                }
                Divider()
                Button("Move Up") { model.move(item.id, by: -1) }
                    .disabled(index == 0)
                Button("Move Down") { model.move(item.id, by: 1) }
                    .disabled(index == routine.items.count - 1)
                Divider()
                Button("Remove", role: .destructive) { model.remove(item.id) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .fixedSize()
        }
        .padding(8)
        .background(
            player.chapterPlaylists.isActive && player.chapterPlaylists.activeEntryID == item.id
                ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
            in: RoundedRectangle(cornerRadius: 6)
        )
    }

    private func clock(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0, time < 1_000_000_000 else { return "0:00" }
        let seconds = Int(time.rounded())
        if seconds >= 3_600 {
            return String(format: "%d:%02d:%02d", seconds / 3_600, (seconds / 60) % 60, seconds % 60)
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct ListeningRoutineEditorRequest: Identifiable {
    let id = UUID()
    let routineID: UUID?
    let name: String
    let settings: ListeningRoutineSettings
    let notes: String
}

private struct ListeningRoutineEditor: View {
    @ObservedObject var model: ListeningRoutineModel
    let request: ListeningRoutineEditorRequest
    let close: () -> Void

    @State private var name: String
    @State private var settings: ListeningRoutineSettings
    @State private var notes: String
    @State private var rebuild = true

    init(model: ListeningRoutineModel, request: ListeningRoutineEditorRequest, close: @escaping () -> Void) {
        self.model = model
        self.request = request
        self.close = close
        _name = State(initialValue: request.name)
        _settings = State(initialValue: request.settings)
        _notes = State(initialValue: request.notes)
    }

    private var validation: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.count > 120 {
            return "Enter a routine name between 1 and 120 characters"
        }
        do {
            try settings.validate()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(request.routineID == nil ? "New Listening Routine" : "Edit Listening Routine")
                .font(.title2.weight(.semibold))
            Form {
                TextField("Name", text: $name)
                Picker("Activity", selection: $settings.activity) {
                    ForEach(ListeningRoutineActivity.allCases) { activity in
                        Text(activity.title).tag(activity)
                    }
                }
                HStack {
                    TextField("Minutes", value: $settings.minutes, format: .number)
                        .frame(width: 100)
                    Text("minutes")
                    ForEach([25.0, 45.0, 60.0], id: \.self) { minutes in
                        Button("\(Int(minutes))") { settings.minutes = minutes }
                    }
                }
                HStack {
                    Text("Speed")
                    Slider(value: Binding(
                        get: { Double(settings.rate) },
                        set: { settings.rate = Float($0) }
                    ), in: 0.5...2, step: 0.05)
                    Text(String(format: "%.2fx", Double(settings.rate))).monospacedDigit().frame(width: 50)
                }
                HStack {
                    Text("Break between chapters")
                    Slider(value: $settings.breakSeconds, in: 0...120, step: 5)
                    Text("\(Int(settings.breakSeconds)) s").monospacedDigit().frame(width: 50)
                }
                Picker("Priority", selection: $settings.priority) {
                    ForEach(ListeningRoutinePriority.allCases) { priority in
                        Text(priority.title).tag(priority)
                    }
                }
                Picker("Smart Playlist", selection: $settings.smartPlaylistID) {
                    Text("None").tag(UUID?.none)
                    ForEach(model.smartPlaylists) { playlist in
                        Text(playlist.name).tag(Optional(playlist.id))
                    }
                }
                Toggle("Use only chapters from this smart playlist", isOn: $settings.onlySmartPlaylist)
                    .disabled(settings.smartPlaylistID == nil && !settings.onlySmartPlaylist)
                Toggle("Continue partly heard chapters where you left off", isOn: $settings.resumePartial)
                Toggle("Include completed chapters", isOn: $settings.includeCompleted)
                Toggle("Include music", isOn: $settings.includeMusic)
                Toggle("Shorten a final chapter to fill the remaining time", isOn: $settings.allowTrimming)
                Toggle("Keep chapters from the same episode together", isOn: $settings.groupEpisodes)
                Stepper(
                    settings.maximumPerEpisode == 0 ? "No limit per episode" : "Up to \(settings.maximumPerEpisode) chapters per episode",
                    value: $settings.maximumPerEpisode,
                    in: 0...100
                )
                TextField("Exclude words, separated by commas", text: $settings.excludedWords)
                HStack {
                    Text("Days")
                    ForEach(1...7, id: \.self) { day in
                        Toggle(Calendar.current.shortWeekdaySymbols[day - 1], isOn: Binding(
                            get: { settings.weekdays.contains(day) },
                            set: { enabled in
                                if enabled {
                                    settings.weekdays = Array(Set(settings.weekdays + [day])).sorted()
                                } else {
                                    settings.weekdays.removeAll { $0 == day }
                                }
                            }
                        ))
                        .toggleStyle(.button)
                    }
                }
                Text("Notes").font(.headline)
                TextEditor(text: $notes).frame(minHeight: 60)
                if request.routineID != nil {
                    Toggle("Rebuild chapters, keeping pinned chapters", isOn: $rebuild)
                }
            }
            if let validation {
                Text(validation).foregroundStyle(.red).font(.caption)
            } else if let error = model.errorText {
                Text(error).foregroundStyle(.red).font(.caption)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button(request.routineID == nil ? "Create Routine" : "Save") {
                    if request.routineID == nil {
                        if model.create(name: name, settings: settings) != nil {
                            if !notes.isEmpty {
                                _ = model.update(name: name, settings: settings, notes: notes, rebuild: false)
                            }
                            close()
                        }
                    } else if model.state.selected?.id == request.routineID {
                        if model.update(name: name, settings: settings, notes: notes, rebuild: rebuild) {
                            close()
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(validation != nil || model.loadFailed)
            }
        }
        .padding(20)
        .frame(width: 580)
        .onAppear { model.dismissError() }
    }
}

private struct ListeningRoutineAddView: View {
    @ObservedObject var model: ListeningRoutineModel
    let close: () -> Void
    @State private var query = ""

    private var available: [ListeningRoutineCandidate] {
        let used = Set(model.state.selected?.items.map { $0.key } ?? [])
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.candidates.filter { candidate in
            !used.contains(candidate.id) &&
            (text.isEmpty || [candidate.item.title, candidate.item.episodeTitle, candidate.item.show].contains {
                $0.localizedCaseInsensitiveContains(text)
            })
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Add a Chapter").font(.title2.weight(.semibold))
                Spacer()
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            TextField("Search chapters", text: $query).textFieldStyle(.roundedBorder)
            if let error = model.errorText {
                Text(error).foregroundStyle(.red).font(.caption)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if available.isEmpty {
                        Text("No other chapters are available.").foregroundStyle(.secondary)
                    }
                    ForEach(available) { candidate in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.item.title)
                                Text(candidate.item.episodeTitle).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(PracticeTime.format(candidate.item.duration / Double(model.state.selected?.settings.rate ?? 1)))
                                .font(.caption).monospacedDigit()
                            Button("Add and Pin") { model.add(candidate.id) }
                        }
                        Divider()
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 460)
    }
}
