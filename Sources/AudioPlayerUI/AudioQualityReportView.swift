import SwiftUI
import AudioPlayerCore

public typealias AudioQualityReportModel = AudioProjectModel<AudioQualityProject>

fileprivate struct AudioQualityDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let issue: AudioQualityIssue
}

struct AudioQualityReportView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioQualityReportModel
    let close: () -> Void

    @State private var draft: AudioQualityDraft?
    @State private var filter = AudioQualityFilter.all
    @State private var resolution = ""
    @State private var splitTime = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Audio Quality Report",
            introduction: "Record dropouts, clipping, noise, and other problems in an episode. Skip unresolved problems or review them and record how they were fixed.",
            close: close,
            make: { try AudioQualityProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                controls(project)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            summary(project)
            Divider()
            issueList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.issues.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            AudioQualityEditor(draft: value, model: model, close: { draft = nil })
        }
    }

    private func configure(_ project: AudioQualityProject, mode: AudioQualityMode? = nil,
                           severity: AudioQualitySeverity? = nil, padding: Double? = nil) {
        _ = model.edit(project.id) { value in
            try value.configure(mode: mode ?? value.mode,
                                minimumSeverity: severity ?? value.minimumSeverity,
                                padding: padding ?? value.padding)
        }
    }

    private func controls(_ project: AudioQualityProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Playback", selection: Binding<AudioQualityMode>(
                get: { project.mode },
                set: { configure(project, mode: $0) }
            )) {
                ForEach(AudioQualityMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("Minimum severity", selection: Binding<AudioQualitySeverity>(
                    get: { project.minimumSeverity },
                    set: { configure(project, severity: $0) }
                )) {
                    ForEach(AudioQualitySeverity.allCases) { severity in
                        Text(severity.title).tag(severity)
                    }
                }
                .frame(maxWidth: 280)
                Stepper("Padding \(Int(project.padding)) s", value: Binding<Double>(
                    get: { project.padding },
                    set: { configure(project, padding: $0) }
                ), in: 0...10, step: 1)
                .disabled(project.mode == .entireEpisode)
            }
            HStack {
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
                Spacer()
                Text("Listening time \(AudioToolText.format(project.playbackDuration))")
                    .foregroundColor(.secondary)
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches this playback mode", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func summary(_ project: AudioQualityProject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Quality Summary").font(.headline)
            Text("Unresolved issues affect \(AudioToolText.format(project.unresolvedDuration)) of \(AudioToolText.format(project.audio.duration)) (\(String(format: "%.1f", project.affectedFraction * 100))%). Overlapping issues are counted once.")
                .foregroundColor(.secondary)
            ProgressView(value: project.affectedFraction)
                .accessibilityLabel("Fraction of episode with unresolved audio issues")
            ForEach(project.summaries) { item in
                HStack {
                    Text(item.kind.title)
                    Spacer()
                    Text("\(item.unresolved) unresolved of \(item.count)")
                    Text(AudioToolText.format(item.duration)).monospacedDigit()
                }
                .font(.caption)
            }
        }
    }

    private func visible(_ project: AudioQualityProject) -> [AudioQualityIssue] {
        switch filter {
        case .all: return project.issues
        case .unresolved: return project.issues.filter { !$0.resolved }
        case .resolved: return project.issues.filter { $0.resolved }
        }
    }

    @ViewBuilder
    private func issueList(_ project: AudioQualityProject) -> some View {
        HStack {
            Text("Audio Issues").font(.headline)
            Picker("Show", selection: $filter) {
                ForEach(AudioQualityFilter.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .frame(maxWidth: 230)
            Spacer()
            Button("Merge Overlapping") {
                var removed = 0
                if model.edit(project.id, { removed = try $0.mergeOverlapping() }) {
                    model.setStatus("Merged \(removed) overlapping issues")
                }
            }
            .disabled(project.issues.filter { !$0.resolved }.count < 2)
            Button("Add Issue") {
                let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                draft = AudioQualityDraft(
                    projectID: project.id,
                    issue: AudioQualityIssue(start: start, end: min(project.audio.end, start + 5))
                )
            }
        }
        HStack {
            TextField("Resolution for marking issues resolved", text: $resolution)
                .textFieldStyle(.roundedBorder)
            TextField("Split at time", text: $splitTime)
                .textFieldStyle(.roundedBorder)
                .frame(width: 120)
        }
        let items = visible(project)
        if items.isEmpty {
            Text(project.issues.isEmpty ? "No audio issues recorded." : "No audio issues match this filter.")
                .foregroundColor(.secondary)
        }
        ForEach(items) { issue in
            row(issue, project: project)
        }
    }

    private func row(_ issue: AudioQualityIssue, project: AudioQualityProject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(issue.kind.title).bold()
                Text(issue.severity.title)
                    .foregroundColor(issue.severity == .severe ? .red : .secondary)
                Spacer()
                Label(issue.resolved ? "Resolved" : "Unresolved",
                      systemImage: issue.resolved ? "checkmark.circle" : "waveform.badge.exclamationmark")
                    .foregroundColor(.secondary)
            }
            Text("\(AudioToolText.format(issue.start)) to \(AudioToolText.format(issue.end))")
                .font(.caption).monospacedDigit()
            if !issue.note.isEmpty {
                Text(issue.note).textSelection(.enabled)
            }
            if issue.resolved {
                Text("Resolution: \(issue.resolution)").foregroundColor(.secondary)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(issue.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = AudioQualityDraft(projectID: project.id, issue: issue)
                }
                Button("Split") {
                    do {
                        let time = try AudioToolText.parse(splitTime)
                        if model.edit(project.id, { try $0.split(issue.id, at: time) }) {
                            splitTime = ""
                        }
                    } catch {
                        model.report(error)
                    }
                }
                if issue.resolved {
                    Button("Reopen") {
                        _ = model.edit(project.id) { try $0.reopen(issue.id) }
                    }
                } else {
                    Button("Mark Resolved") {
                        let text = resolution
                        _ = model.edit(project.id) { try $0.resolve(issue.id, resolution: text) }
                    }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(issue.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private enum AudioQualityFilter: String, CaseIterable, Identifiable {
    case all = "All Issues"
    case unresolved = "Unresolved"
    case resolved = "Resolved"

    var id: String { rawValue }
}

private struct AudioQualityEditor: View {
    let draft: AudioQualityDraft
    @ObservedObject var model: AudioQualityReportModel
    let close: () -> Void

    @State private var issue: AudioQualityIssue
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: AudioQualityDraft, model: AudioQualityReportModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _issue = State(initialValue: draft.issue)
        _start = State(initialValue: String(draft.issue.start))
        _end = State(initialValue: String(draft.issue.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Audio Quality Issue").font(.title2).bold()
            Picker("Type", selection: $issue.kind) {
                ForEach(AudioQualityIssueKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            Picker("Severity", selection: $issue.severity) {
                ForEach(AudioQualitySeverity.allCases) { severity in
                    Text(severity.title).tag(severity)
                }
            }
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text("Note")
                TextEditor(text: $issue.note)
                    .frame(minHeight: 100)
                    .border(Color.secondary.opacity(0.3))
            }
            Toggle("Resolved", isOn: Binding<Bool>(
                get: { issue.resolved },
                set: { value in
                    issue.resolved = value
                    if !value { issue.resolution = "" }
                }
            ))
            if issue.resolved {
                TextField("How was this issue resolved?", text: $issue.resolution)
                    .textFieldStyle(.roundedBorder)
            }
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540)
    }

    private func save() {
        do {
            var value = issue
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the audio issue"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
