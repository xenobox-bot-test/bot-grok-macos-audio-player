import SwiftUI
import AudioPlayerCore

public typealias ListeningCoverageModel = AudioProjectModel<ListeningCoverageProject>

struct ListeningCoverageView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ListeningCoverageModel
    let close: () -> Void

    @State private var startText = ""
    @State private var endText = ""
    @State private var showHeard = false
    @State private var replaceOnImport = false
    @State private var confirmReset = false

    var body: some View {
        ListenerToolShell(
            player: player,
            model: model,
            title: "Listening Coverage",
            introduction: "See which parts of an episode you have actually heard and listen only to the sections you skipped.",
            close: close,
            make: { try ListeningCoverageProject(name: $0, track: $1) }
        ) { project in
            overview(project)
            Divider()
            manual(project)
            Divider()
            ranges(project)
            Divider()
            transfer(project)
        }
        .confirmationDialog("Reset all listening coverage for this episode?", isPresented: $confirmReset) {
            Button("Reset Coverage", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { $0.reset() }
                }
            }
        }
    }

    @ViewBuilder
    private func overview(_ project: ListeningCoverageProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            Text("\(Int((project.fraction * 100).rounded(.down)))% heard")
                .monospacedDigit()
        }
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.secondary.opacity(0.18))
                ForEach(project.heard) { range in
                    Rectangle()
                        .fill(Color.accentColor)
                        .frame(width: max(0, geometry.size.width * CGFloat(range.duration / project.audio.duration)))
                        .offset(x: geometry.size.width * CGFloat((range.start - project.audio.start) / project.audio.duration))
                }
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 2)
                    .offset(x: min(max(0, geometry.size.width - 2),
                                   geometry.size.width * CGFloat((project.position - project.audio.start) / project.audio.duration)))
            }
            .cornerRadius(4)
        }
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Listening coverage")
        .accessibilityValue("\(Int((project.fraction * 100).rounded(.down))) percent heard")

        Text("Heard \(AudioToolText.format(project.heardDuration)) of \(AudioToolText.format(project.audio.duration)). Remaining \(AudioToolText.format(max(0, project.audio.duration - project.heardDuration))).")
            .foregroundColor(.secondary)

        HStack {
            Picker("Playback", selection: Binding<ListeningCoverageMode>(
                get: { model.project(project.id)?.mode ?? .wholeEpisode },
                set: { mode in _ = model.edit(project.id) { $0.setMode(mode) } }
            )) {
                ForEach(ListeningCoverageMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            if project.mode == .unheardOnly {
                Button("Next Unheard Section") {
                    let wasPlaying = model.activeID == project.id && model.isPlaying
                    if model.edit(project.id, undo: false, { try $0.skipToNextUnheard() }),
                       wasPlaying, model.project(project.id)?.finished == false {
                        _ = model.play(project.id)
                    }
                }
            }
        }
        AudioProjectTransport(model: model, project: project)
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )
        if project.isComplete {
            Label("You have heard the entire episode", systemImage: "checkmark.circle")
                .foregroundColor(.green)
        }
    }

    private func manual(_ project: ListeningCoverageProject) -> some View {
        GroupBox("Mark a Section") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Start", text: $startText)
                        .textFieldStyle(.roundedBorder)
                    Button("Use Current Position") {
                        startText = String(model.project(project.id)?.position ?? project.position)
                    }
                    TextField("End", text: $endText)
                        .textFieldStyle(.roundedBorder)
                    Button("Use Current Position") {
                        endText = String(model.project(project.id)?.position ?? project.position)
                    }
                }
                HStack {
                    Button("Mark as Heard") { mark(project, heard: true) }
                    Button("Mark as Unheard") { mark(project, heard: false) }
                    Spacer()
                    Button("Mark Entire Episode as Heard") {
                        _ = model.edit(project.id) {
                            try $0.markHeard(from: project.audio.start, to: project.audio.end)
                        }
                    }
                    .disabled(project.isComplete)
                    Button("Reset…", role: .destructive) { confirmReset = true }
                        .disabled(project.heard.isEmpty)
                }
                Text("Moving to another time does not mark the skipped audio as heard. Unheard gaps shorter than 0.1 seconds next to newly heard audio are filled automatically.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(4)
        }
    }

    @ViewBuilder
    private func ranges(_ project: ListeningCoverageProject) -> some View {
        Picker("Show", selection: $showHeard) {
            Text("Unheard Sections (\(project.unheard.count))").tag(false)
            Text("Heard Sections (\(project.heard.count))").tag(true)
        }
        .pickerStyle(.segmented)
        let visible = showHeard ? project.heard : project.unheard
        if visible.isEmpty {
            Text(showHeard ? "No sections have been heard yet" : "No unheard sections remain")
                .foregroundColor(.secondary)
        }
        ForEach(visible) { range in
            HStack {
                Text("\(AudioToolText.format(range.start)) to \(AudioToolText.format(range.end))")
                    .monospacedDigit()
                Text(AudioToolText.format(range.duration))
                    .foregroundColor(.secondary)
                Spacer()
                Button("Listen") {
                    let ok = model.edit(project.id, undo: false) {
                        $0.setMode(showHeard ? .wholeEpisode : .unheardOnly)
                        try $0.seekPlayback(to: range.start)
                    }
                    if ok { _ = model.play(project.id) }
                }
                .disabled(!showHeard && range.duration < ListeningCoverageProject.minimumGap - 0.000001)
                Button(showHeard ? "Mark as Unheard" : "Mark as Heard") {
                    _ = model.edit(project.id) {
                        if showHeard {
                            try $0.markUnheard(from: range.start, to: range.end)
                        } else {
                            try $0.markHeard(from: range.start, to: range.end)
                        }
                    }
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
    }

    private func transfer(_ project: ListeningCoverageProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing coverage when importing", isOn: $replaceOnImport)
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
                    .disabled(project.heard.isEmpty)
                    Button("Export CSV…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "csv") {
                            _ = model.export(project.id, to: url) { $0.csvData() }
                        }
                    }
                }
                Text("Text format: start - end, one heard section per line. CSV includes both heard and unheard sections.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(4)
        }
    }

    private func mark(_ project: ListeningCoverageProject, heard: Bool) {
        do {
            let start = try AudioToolText.parse(startText)
            let end = try AudioToolText.parse(endText)
            if model.edit(project.id, {
                if heard {
                    try $0.markHeard(from: start, to: end)
                } else {
                    try $0.markUnheard(from: start, to: end)
                }
            }) {
                startText = ""
                endText = ""
            }
        } catch {
            model.report(error)
        }
    }

    private func importFile(_ project: ListeningCoverageProject) {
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
                model.setStatus("Imported listening coverage")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import listening coverage: \(error.localizedDescription)"))
        }
    }
}
