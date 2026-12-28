import SwiftUI
import AudioPlayerCore

public typealias SportsMatchModel = AudioProjectModel<SportsMatchProject>

private struct SportsMatchDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let event: SportsMatchEvent
    let homeTeam: String
    let awayTeam: String
}

struct SportsMatchLogView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: SportsMatchModel
    let close: () -> Void

    @State private var draft: SportsMatchDraft?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Sports Match Log",
            introduction: "Log scoring, fouls, and substitutions in a recorded match, follow the score by period, and replay highlights and changes in the lead.",
            close: close,
            make: { try SportsMatchProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                SportsMatchTeams(project: project, model: model)
                scoreboard(project)
                controls(project)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            statistics(project)
            Divider()
            eventsSection(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.events.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            SportsMatchEventEditor(draft: value, model: model, close: { draft = nil })
        }
    }

    private func scoreboard(_ project: SportsMatchProject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(project.homeTeam).font(.title3).bold()
                Text("\(project.homeScore) – \(project.awayScore)")
                    .font(.title2).monospacedDigit()
                Text(project.awayTeam).font(.title3).bold()
                Spacer()
                if project.finalized {
                    Label("Final", systemImage: "lock.fill").foregroundColor(.secondary)
                    Button("Reopen Match") {
                        _ = model.edit(project.id) { try $0.setFinalized(false) }
                    }
                } else {
                    Button("Finalize Match") {
                        _ = model.edit(project.id) { try $0.setFinalized(true) }
                    }
                    .disabled(project.events.isEmpty)
                }
            }
            Text(project.resultText).foregroundColor(.secondary)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func controls(_ project: SportsMatchProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Show and play", selection: Binding<SportsMatchMode>(
                get: { project.mode },
                set: { mode in
                    _ = model.edit(project.id) {
                        try $0.configure(mode: mode, period: $0.periodFilter, side: $0.sideFilter,
                                         contextSeconds: $0.contextSeconds)
                    }
                }
            )) {
                ForEach(SportsMatchMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("Period", selection: Binding<Int?>(
                    get: { project.periodFilter },
                    set: { period in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: $0.mode, period: period, side: $0.sideFilter,
                                             contextSeconds: $0.contextSeconds)
                        }
                    }
                )) {
                    Text("All Periods").tag(Int?.none)
                    ForEach(1...12, id: \.self) { period in
                        Text("Period \(period)").tag(Optional(period))
                    }
                }
                Picker("Team", selection: Binding<SportsSide?>(
                    get: { project.sideFilter },
                    set: { side in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: $0.mode, period: $0.periodFilter, side: side,
                                             contextSeconds: $0.contextSeconds)
                        }
                    }
                )) {
                    Text("Both Teams").tag(SportsSide?.none)
                    ForEach(SportsSide.allCases) { side in
                        Text(project.team(side)).tag(Optional(side))
                    }
                }
            }
            HStack {
                Stepper("Replay context: \(String(format: "%.0f", project.contextSeconds)) s", value: Binding<Double>(
                    get: { project.contextSeconds },
                    set: { seconds in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: $0.mode, period: $0.periodFilter, side: $0.sideFilter,
                                             contextSeconds: seconds)
                        }
                    }
                ), in: 0...30, step: 1)
                Spacer()
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches these filters", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func statistics(_ project: SportsMatchProject) -> some View {
        DisclosureGroup("Periods and Player Statistics") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(project.periods) { period in
                    HStack {
                        Text("Period \(period.period)").bold()
                        Spacer()
                        Text("\(project.homeTeam) \(period.home), \(project.awayTeam) \(period.away)")
                            .monospacedDigit()
                    }
                }
                if !project.playerStats.isEmpty { Divider() }
                ForEach(project.playerStats) { stats in
                    HStack {
                        Text(stats.player)
                        Text(project.team(stats.side)).foregroundColor(.secondary)
                        Spacer()
                        Text("\(stats.points) points, \(stats.fouls) fouls, \(stats.penalties) penalties")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                if project.events.isEmpty {
                    Text("No match events yet.").foregroundColor(.secondary)
                }
                Button("Mark Lead Changes as Highlights") {
                    _ = model.edit(project.id) { try $0.markLeadChangesAsHighlights() }
                }
                .disabled(!project.scoreLines.contains(where: { $0.leadChange }))
            }
            .padding(.top, 4)
        }
    }

    private func eventsSection(_ project: SportsMatchProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Match Events").font(.headline)
                Spacer()
                Button("Add Event") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    let period = project.events.last(where: { $0.start <= start })?.period
                        ?? project.events.first?.period ?? 1
                    draft = SportsMatchDraft(
                        projectID: project.id,
                        event: SportsMatchEvent(start: start, end: min(project.audio.end, start + 5),
                                                period: project.periodFilter ?? period,
                                                side: project.sideFilter ?? .home),
                        homeTeam: project.homeTeam, awayTeam: project.awayTeam
                    )
                }
                .disabled(project.finalized || project.events.count >= 300)
            }
            if project.visibleEvents.isEmpty {
                Text("No match events to show.").foregroundColor(.secondary)
            }
            let lines = project.scoreLines
            ForEach(project.visibleEvents) { event in
                row(event, project: project, line: lines.first(where: { $0.eventID == event.id }))
            }
        }
    }

    private func row(_ event: SportsMatchEvent, project: SportsMatchProject,
                     line: SportsScoreLine?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                if event.highlight {
                    Image(systemName: "star.fill").foregroundColor(.yellow)
                }
                Text(event.title).font(.headline).strikethrough(event.overturned)
                Spacer()
                Text("\(AudioToolText.format(event.start)) to \(AudioToolText.format(event.end))")
                    .font(.caption).monospacedDigit()
            }
            Text(details(event, project: project)).font(.caption).foregroundColor(.secondary)
            if let line {
                HStack {
                    Text("Score: \(line.home) – \(line.away)").monospacedDigit()
                    if line.leadChange {
                        Label("\(project.team(event.side)) takes the lead", systemImage: "arrow.up.circle")
                            .foregroundColor(.blue)
                    }
                    if event.overturned {
                        Text("Overturned").foregroundColor(.orange)
                    }
                }
                .font(.caption)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(event.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = SportsMatchDraft(projectID: project.id, event: event,
                                             homeTeam: project.homeTeam, awayTeam: project.awayTeam)
                }
                .disabled(project.finalized)
                Button(event.highlight ? "Remove Highlight" : "Highlight") {
                    _ = model.edit(project.id) { try $0.setHighlight(!event.highlight, for: event.id) }
                }
                if event.kind != .commentary {
                    Button(event.overturned ? "Restore Call" : "Overturn Call") {
                        _ = model.edit(project.id) { try $0.setOverturned(!event.overturned, for: event.id) }
                    }
                    .disabled(project.finalized)
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(event.id) }
                }
                .disabled(project.finalized)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func details(_ event: SportsMatchEvent, project: SportsMatchProject) -> String {
        var parts = ["Period \(event.period)", project.team(event.side), event.kind.title]
        if event.kind == .score { parts.append("+\(event.points)") }
        if event.kind == .substitution {
            parts.append("\(event.player) out, \(event.replacement) in")
        } else if !event.player.isEmpty {
            parts.append(event.player)
        }
        return parts.joined(separator: ", ")
    }
}

private struct SportsMatchTeams: View {
    let project: SportsMatchProject
    @ObservedObject var model: SportsMatchModel

    @State private var home: String
    @State private var away: String

    init(project: SportsMatchProject, model: SportsMatchModel) {
        self.project = project
        self.model = model
        _home = State(initialValue: project.homeTeam)
        _away = State(initialValue: project.awayTeam)
    }

    var body: some View {
        HStack {
            TextField("Home team", text: $home).textFieldStyle(.roundedBorder)
            TextField("Away team", text: $away).textFieldStyle(.roundedBorder)
            Button("Save Teams") {
                let homeName = home
                let awayName = away
                _ = model.edit(project.id) { try $0.setTeams(home: homeName, away: awayName) }
            }
            .disabled(AudioToolText.clean(home) == project.homeTeam &&
                      AudioToolText.clean(away) == project.awayTeam)
            Button("Swap Sides") {
                _ = model.edit(project.id) { try $0.swapSides() }
            }
        }
        .disabled(project.finalized)
        .onChange(of: project.homeTeam) { home = $0 }
        .onChange(of: project.awayTeam) { away = $0 }
    }
}

private struct SportsMatchEventEditor: View {
    let draft: SportsMatchDraft
    @ObservedObject var model: SportsMatchModel
    let close: () -> Void

    @State private var event: SportsMatchEvent
    @State private var start: String
    @State private var end: String
    @State private var points: String
    @State private var error: String?

    init(draft: SportsMatchDraft, model: SportsMatchModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _event = State(initialValue: draft.event)
        _start = State(initialValue: String(draft.event.start))
        _end = State(initialValue: String(draft.event.end))
        _points = State(initialValue: String(draft.event.kind == .score ? draft.event.points : 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Match Event").font(.title2).bold()
            TextField("Description", text: $event.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            HStack {
                Stepper("Period \(event.period)", value: $event.period, in: 1...12)
                Picker("Team", selection: $event.side) {
                    Text(draft.homeTeam).tag(SportsSide.home)
                    Text(draft.awayTeam).tag(SportsSide.away)
                }
            }
            Picker("Event", selection: $event.kind) {
                ForEach(SportsEventKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            TextField(event.kind == .substitution ? "Player leaving" : "Player, optional", text: $event.player)
                .textFieldStyle(.roundedBorder)
            if event.kind == .score {
                TextField("Points", text: $points).textFieldStyle(.roundedBorder)
            }
            if event.kind == .substitution {
                TextField("Player entering", text: $event.replacement).textFieldStyle(.roundedBorder)
            }
            Toggle("Highlight", isOn: $event.highlight)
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
            var value = event
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            if value.kind == .score {
                guard let parsed = Int(AudioToolText.clean(points)) else {
                    throw AudioToolError.invalid("Enter the points as a whole number")
                }
                value.points = parsed
            } else {
                value.points = 0
            }
            if value.kind != .substitution { value.replacement = "" }
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the match event"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
