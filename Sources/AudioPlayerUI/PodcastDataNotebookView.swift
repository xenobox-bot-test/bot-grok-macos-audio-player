import SwiftUI
import AudioPlayerCore

public typealias PodcastDataNotebookModel = AudioProjectModel<PodcastDataProject>

struct ListenerDocumentTransfer<Project: AudioProject>: View {
    @ObservedObject var model: AudioProjectModel<Project>
    let project: Project
    let canExportText: Bool
    let importData: (inout Project, Data, Bool) throws -> Void
    let exportJSON: (Project) throws -> Data
    let exportCSV: (Project) -> Data

    @State private var replacing = false
    @State private var pendingImport: Data?

    var body: some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Replace existing entries when importing", isOn: $replacing)
                HStack {
                    Button("Import JSON…") {
                        guard let url = audioProjectOpenPanel(extensions: ["json"]) else { return }
                        do {
                            let data = try readAudioToolImport(url)
                            if replacing {
                                pendingImport = data
                            } else {
                                apply(data, replacing: false)
                            }
                        } catch {
                            model.report(error)
                        }
                    }
                    Spacer()
                    Button("Export JSON…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "json") {
                            _ = model.export(project.id, to: url, data: exportJSON)
                        }
                    }
                    Button("Export CSV…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "csv") {
                            _ = model.export(project.id, to: url) { exportCSV($0) }
                        }
                    }
                    .disabled(!canExportText)
                }
            }
            .padding(4)
        }
        .confirmationDialog("Replace all existing entries with the imported file?", isPresented: Binding<Bool>(
            get: { pendingImport != nil },
            set: { if !$0 { pendingImport = nil } }
        ), presenting: pendingImport) { data in
            Button("Replace Entries", role: .destructive) {
                apply(data, replacing: true)
                pendingImport = nil
            }
            Button("Cancel", role: .cancel) { pendingImport = nil }
        }
    }

    private func apply(_ data: Data, replacing: Bool) {
        if model.edit(project.id, { try importData(&$0, data, replacing) }) {
            model.setStatus("Imported entries")
        }
    }
}

fileprivate struct PodcastDataDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let point: PodcastDataPoint
}

struct PodcastDataNotebookView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastDataNotebookModel
    let close: () -> Void

    @State private var draft: PodcastDataDraft?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Data Notebook",
            introduction: "Collect measurements mentioned in an episode, convert their units, and compare values about the same topic.",
            close: close,
            make: { try PodcastDataProject(name: $0, track: $1) }
        ) { project in
            PodcastDataContent(player: player, model: model, project: project, draft: $draft)
        }
        .sheet(item: $draft) { value in
            PodcastDataEditor(draft: value, model: model, close: { draft = nil })
        }
    }
}

private struct PodcastDataContent: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastDataNotebookModel
    let project: PodcastDataProject
    @Binding var draft: PodcastDataDraft?

    @State private var search = ""
    @State private var differencesOnly = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                settings
                AudioProjectTransport(model: model, project: project)
            }
            ListenerEpisodeControls(
                player: player, model: model, project: project,
                duration: project.audio.end, position: project.position,
                replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
            )
            HStack {
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
                Spacer()
                Text("Listening time \(AudioToolText.format(project.playbackDuration))")
                    .foregroundColor(.secondary)
            }
            Group {
                Divider()
                summaryList
                Divider()
                pointList
                Divider()
            }
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.points.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
    }

    private func configure(mode: PodcastDataMode? = nil, group: String?? = nil,
                           verifiedOnly: Bool? = nil, context: Double? = nil, tolerance: Double? = nil) {
        let id = project.id
        _ = model.edit(id) { value in
            let resolvedGroup: String?
            if let group {
                resolvedGroup = group
            } else {
                resolvedGroup = value.playbackGroup
            }
            try value.configure(
                mode: mode ?? value.mode,
                group: resolvedGroup,
                verifiedOnly: verifiedOnly ?? value.verifiedOnly,
                contextSeconds: context ?? value.contextSeconds,
                tolerance: tolerance ?? value.tolerance
            )
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Playback", selection: Binding<PodcastDataMode>(
                get: { project.mode },
                set: { configure(mode: $0) }
            )) {
                ForEach(PodcastDataMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Picker("Topic", selection: Binding<String?>(
                get: { project.playbackGroup },
                set: { configure(group: .some($0)) }
            )) {
                Text("All Topics").tag(String?.none)
                ForEach(project.summaries) { summary in
                    Text("\(summary.topic) (\(summary.dimension.title))").tag(Optional(summary.id))
                }
            }
            .disabled(project.mode != .dataOnly)

            HStack {
                Toggle("Verified values only", isOn: Binding<Bool>(
                    get: { project.verifiedOnly },
                    set: { configure(verifiedOnly: $0) }
                ))
                .disabled(project.mode != .dataOnly)
                Spacer()
                Stepper("Context \(Int(project.contextSeconds)) s", value: Binding<Double>(
                    get: { project.contextSeconds },
                    set: { configure(context: $0) }
                ), in: 0...30, step: 1)
                .disabled(project.mode != .dataOnly)
            }
            Stepper("Difference threshold \(Int(project.tolerance))", value: Binding<Double>(
                get: { project.tolerance },
                set: { configure(tolerance: $0) }
            ), in: 1...100, step: 1)
            Text("Values are compared with the median of the same topic and type. The threshold is a percentage, or degrees Celsius for temperatures.")
                .font(.caption).foregroundColor(.secondary)
            if project.playbackSegments.isEmpty {
                Label("No data points match the playback filters", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    @ViewBuilder
    private var summaryList: some View {
        Text("Comparison").font(.headline)
        if project.summaries.isEmpty {
            Text("Add measurements to compare values mentioned in this episode.")
                .foregroundColor(.secondary)
        }
        ForEach(project.summaries) { summary in
            let unit = summary.dimension.baseUnit.symbol
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(summary.topic).bold()
                    Text(summary.dimension.title).foregroundColor(.secondary)
                    Spacer()
                    Text("\(summary.count) values").foregroundColor(.secondary)
                    Button("Listen to Topic") {
                        configure(mode: .dataOnly, group: .some(summary.id))
                        if model.project(project.id)?.mode == .dataOnly,
                           model.project(project.id)?.playbackGroup == summary.id {
                            _ = model.play(project.id)
                        }
                    }
                }
                Text("Minimum \(PodcastDataUnit.format(summary.minimum)) \(unit), maximum \(PodcastDataUnit.format(summary.maximum)) \(unit), average \(PodcastDataUnit.format(summary.average)) \(unit), median \(PodcastDataUnit.format(summary.median)) \(unit)")
                    .font(.caption)
                if !summary.outliers.isEmpty {
                    Label("\(summary.outliers.count) values differ from the median", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundColor(.orange)
                }
            }
            .padding(10)
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(6)
        }
    }

    private var outliers: Set<UUID> {
        project.summaries.reduce(into: Set<UUID>()) { $0.formUnion($1.outliers) }
    }

    private var visible: [PodcastDataPoint] {
        let query = AudioToolText.clean(search)
        let different = outliers
        return project.points.filter { point in
            let matches = query.isEmpty || point.topic.localizedCaseInsensitiveContains(query) ||
                point.source.localizedCaseInsensitiveContains(query) ||
                point.note.localizedCaseInsensitiveContains(query)
            return matches && (!differencesOnly || different.contains(point.id))
        }
    }

    @ViewBuilder
    private var pointList: some View {
        HStack {
            Text("Data Points").font(.headline)
            TextField("Search", text: $search).textFieldStyle(.roundedBorder)
            Toggle("Differences only", isOn: $differencesOnly)
            Button("Add Data Point") {
                let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                draft = PodcastDataDraft(
                    projectID: project.id,
                    point: PodcastDataPoint(topic: "", start: start, end: min(project.audio.end, start + 15), value: 0)
                )
            }
        }
        if visible.isEmpty {
            Text(project.points.isEmpty ? "No data points yet." : "No data points match this search.")
                .foregroundColor(.secondary)
        }
        ForEach(visible) { point in
            pointRow(point)
        }
    }

    private func pointRow(_ point: PodcastDataPoint) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(point.topic).bold()
                Text("\(PodcastDataUnit.format(point.value)) \(point.unit.symbol)").monospacedDigit()
                Spacer()
                if outliers.contains(point.id) {
                    Image(systemName: "exclamationmark.triangle").foregroundColor(.orange)
                        .help("Differs from the median")
                }
                Label(point.verified ? "Verified" : "Unverified",
                      systemImage: point.verified ? "checkmark.seal" : "questionmark.circle")
                    .foregroundColor(.secondary)
            }
            HStack {
                Text("\(AudioToolText.format(point.start)) to \(AudioToolText.format(point.end))").monospacedDigit()
                if point.unit != point.unit.dimension.baseUnit {
                    Text("Equals \(PodcastDataUnit.format(point.baseValue)) \(point.unit.dimension.baseUnit.symbol)")
                }
                if !point.source.isEmpty {
                    Text(point.source).lineLimit(2)
                }
            }
            .font(.caption).foregroundColor(.secondary)
            if !point.note.isEmpty {
                Text(point.note).textSelection(.enabled)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(point.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = PodcastDataDraft(projectID: project.id, point: point)
                }
                Menu("Convert") {
                    ForEach(PodcastDataUnit.allCases.filter { $0.dimension == point.unit.dimension && $0 != point.unit }) { unit in
                        Button(unit.symbol) {
                            _ = model.edit(project.id) { try $0.convert(point.id, to: unit) }
                        }
                    }
                }
                .disabled(!PodcastDataUnit.allCases.contains { $0.dimension == point.unit.dimension && $0 != point.unit })
                .fixedSize()
                Button(point.verified ? "Mark Unverified" : "Mark Verified") {
                    _ = model.edit(project.id) { try $0.setVerified(point.id, !point.verified) }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(point.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct PodcastDataEditor: View {
    let draft: PodcastDataDraft
    @ObservedObject var model: PodcastDataNotebookModel
    let close: () -> Void

    @State private var point: PodcastDataPoint
    @State private var start: String
    @State private var end: String
    @State private var value: String
    @State private var error: String?

    init(draft: PodcastDataDraft, model: PodcastDataNotebookModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _point = State(initialValue: draft.point)
        _start = State(initialValue: String(draft.point.start))
        _end = State(initialValue: String(draft.point.end))
        _value = State(initialValue: draft.point.topic.isEmpty ? "" : String(draft.point.value))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Podcast Data Point").font(.title2).bold()
            TextField("Topic", text: $point.topic).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                TextField("Value", text: $value).textFieldStyle(.roundedBorder)
                Picker("Unit", selection: $point.unit) {
                    ForEach(PodcastDataUnit.allCases) { unit in
                        Text("\(unit.dimension.title) (\(unit.symbol))").tag(unit)
                    }
                }
            }
            TextField("Source", text: $point.source).textFieldStyle(.roundedBorder)
            Toggle("Verified against the source", isOn: $point.verified)
            VStack(alignment: .leading, spacing: 4) {
                Text("Note")
                TextEditor(text: $point.note)
                    .frame(minHeight: 90)
                    .border(Color.secondary.opacity(0.3))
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
            var result = point
            result.start = try AudioToolText.parse(start)
            result.end = try AudioToolText.parse(end)
            result.value = try PodcastDataPoint.parseValue(value)
            let saved = result
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the data point"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
