import SwiftUI
import AudioPlayerCore

struct AudacityLabelsLauncherButton: View {
    @ObservedObject var player: PlayerViewModel

    var body: some View {
        AudioProjectLauncherButton(
            player: player,
            model: player.audacityLabels,
            title: "Audacity Labels",
            systemImage: "tag",
            identifier: "openAudacityLabels"
        ) { close in
            AudacityLabelsView(player: player, model: player.audacityLabels, close: close)
        }
    }
}

private struct AudacityLabelDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    var label: AudacityLabel
}

struct AudacityLabelsView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudacityLabelsModel
    let close: () -> Void

    @State private var newName = ""
    @State private var newTrackID: UUID?
    @State private var draft: AudacityLabelDraft?
    @State private var search = ""
    @State private var shiftText = "0"
    @State private var splitText = ""
    @State private var replacementID: UUID?
    @State private var trimReplacement = false
    @State private var replaceOnImport = false
    @State private var includeCategories = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AudioProjectHeader(model: model, title: "Audacity Labels", close: close)
            creation
            Divider()
            if let project = model.state.selected {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        playback(project)
                        Divider()
                        labelList(project)
                        Divider()
                        tools(project)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(model.loadFailed)
            } else {
                Text("Create a label track to mark regions and points in a recording, or import labels exported by Audacity.")
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
        .padding(20)
        .frame(minWidth: 760, minHeight: 600)
        .sheet(item: $draft) { value in
            AudacityLabelEditor(draft: value, model: model, close: { draft = nil })
        }
        .onAppear {
            if newTrackID == nil { newTrackID = player.currentTrack?.id ?? player.library.first?.id }
        }
    }

    private var creation: some View {
        HStack {
            TextField("New label track name", text: $newName)
                .textFieldStyle(.roundedBorder)
            AudioProjectTrackPicker(player: player, trackID: $newTrackID)
                .frame(maxWidth: 320)
            Button("Create") {
                do {
                    let track = try audioProjectTrack(player, newTrackID)
                    let project = try AudacityLabelProject(name: newName, track: track)
                    if model.add(project) != nil { newName = "" }
                } catch {
                    model.report(error)
                }
            }
        }
        .disabled(model.loadFailed)
    }

    @ViewBuilder
    private func playback(_ project: AudacityLabelProject) -> some View {
        Text(project.audio.sourceTitle).font(.headline)
        Text("\(project.labels.count) labels, \(project.labels.filter(\.heard).count) heard, \(AudioToolText.format(project.labeledDuration)) covered by regions")
            .font(.caption)
            .foregroundColor(.secondary)
        AudioProjectTransport(model: model, project: project)
        HStack {
            Button("Previous Label") { move(project, forward: false) }
            Button("Next Label") { move(project, forward: true) }
            Toggle("Play Next Label Automatically", isOn: Binding(
                get: { project.autoAdvance },
                set: { value in _ = model.edit(project.id) { $0.autoAdvance = value } }
            ))
            Spacer()
            Button("Reset Progress") { _ = model.edit(project.id) { $0.resetHeard() } }
        }
        Picker("Play Category", selection: Binding<AudacityLabelCategory?>(
            get: { project.playbackCategory },
            set: { value in _ = model.edit(project.id) { $0.setCategoryFilter(value) } }
        )) {
            Text("All Categories").tag(AudacityLabelCategory?.none)
            ForEach(AudacityLabelCategory.allCases) { category in
                Text(category.title).tag(Optional(category))
            }
        }
        .frame(maxWidth: 360)
    }

    @ViewBuilder
    private func labelList(_ project: AudacityLabelProject) -> some View {
        HStack {
            TextField("Search labels", text: $search).textFieldStyle(.roundedBorder)
            Button("Add Region") { addDraft(project, point: false) }
            Button("Add Point") { addDraft(project, point: true) }
        }
        let overlaps = project.overlappingLabelIDs
        if !overlaps.isEmpty {
            Label("\(overlaps.count) labels overlap other labels", systemImage: "square.on.square")
                .font(.caption)
                .foregroundColor(.orange)
        }
        let visible = project.labels.filter {
            search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                $0.text.localizedCaseInsensitiveContains(search.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if visible.isEmpty {
            Text(project.labels.isEmpty ? "No labels yet" : "No labels match your search")
                .foregroundColor(.secondary)
        }
        ForEach(visible) { label in
            HStack {
                Image(systemName: label.heard ? "checkmark.circle.fill" :
                        (label.isPoint ? "mappin.circle" : "waveform"))
                    .foregroundColor(project.currentLabelID == label.id ? .accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label.text).bold(project.currentLabelID == label.id)
                    Text(label.isPoint
                         ? "Point at \(AudioToolText.format(label.start)), \(label.category.title)"
                         : "\(AudioToolText.format(label.start)) to \(AudioToolText.format(label.end)), \(label.category.title)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(label.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit") { draft = AudacityLabelDraft(projectID: project.id, label: label) }
                Menu("More") {
                    Button("Merge with Next Label") {
                        _ = model.edit(project.id) { try $0.mergeWithNext(label.id) }
                    }
                    .disabled(project.labels.last?.id == label.id)
                    Button(label.heard ? "Mark as Not Heard" : "Mark as Heard") {
                        _ = model.edit(project.id) { value in
                            guard let index = value.labels.firstIndex(where: { $0.id == label.id }) else {
                                throw AudioToolError.invalid("This label no longer exists")
                            }
                            value.labels[index].heard.toggle()
                        }
                    }
                    Button("Delete Label", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeLabel(label.id) }
                    }
                }
                .frame(width: 80)
            }
            .padding(6)
            .background(project.currentLabelID == label.id ? Color.accentColor.opacity(0.08) : Color.clear)
        }
    }

    @ViewBuilder
    private func tools(_ project: AudacityLabelProject) -> some View {
        GroupBox("Edit Label Track") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Offset in seconds", text: $shiftText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                    Button("Shift All Labels") {
                        do {
                            let text = shiftText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let offset = Double(text), offset.isFinite else {
                                throw AudioToolError.invalid("Enter an offset in seconds, such as 2.5 or -2.5")
                            }
                            _ = model.edit(project.id) { try $0.shift(by: offset) }
                        } catch {
                            model.report(error)
                        }
                    }
                    .disabled(project.labels.isEmpty)
                    Spacer()
                    Button("Label Unmarked Gaps") {
                        _ = model.edit(project.id) { _ = try $0.fillGaps(minimum: 1) }
                    }
                }
                HStack {
                    TextField("Split current region at", text: $splitText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                    Button("Use Current Position") {
                        if let cursor = try? project.playbackCursor() {
                            splitText = audioToolTimeField(cursor.position)
                        }
                    }
                    .disabled(project.currentLabel == nil)
                    Button("Split") {
                        do {
                            guard let id = project.currentLabelID else {
                                throw AudioToolError.invalid("Choose a region to split")
                            }
                            let time = try AudioToolText.parse(splitText)
                            _ = model.edit(project.id) { try $0.split(id, at: time) }
                        } catch {
                            model.report(error)
                        }
                    }
                    .disabled(project.currentLabel == nil || project.currentLabel?.isPoint == true)
                }
            }
            .padding(4)
        }
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing labels when importing", isOn: $replaceOnImport)
                    Spacer()
                    Button("Import Audacity Labels…") { importLabels(project) }
                }
                HStack {
                    Toggle("Include categories in exported labels", isOn: $includeCategories)
                    Spacer()
                    Button("Export Audacity Labels…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "txt") {
                            let categories = includeCategories
                            _ = model.export(project.id, to: url) {
                                AudacityLabelCodec.export($0.labels, includeCategories: categories)
                            }
                        }
                    }
                    .disabled(project.labels.isEmpty)
                }
            }
            .padding(4)
        }
        GroupBox("Replace Audio") {
            HStack {
                AudioProjectTrackPicker(player: player, trackID: $replacementID, title: "Replacement")
                Toggle("Remove or trim labels beyond the end", isOn: $trimReplacement)
                Button("Replace") {
                    do {
                        let track = try audioProjectTrack(player, replacementID)
                        let trim = trimReplacement
                        _ = model.edit(project.id) { try $0.replaceAudio(with: track, trim: trim) }
                    } catch {
                        model.report(error)
                    }
                }
                .disabled(replacementID == nil)
            }
            .padding(4)
        }
    }

    private func move(_ project: AudacityLabelProject, forward: Bool) {
        let wasActive = model.activeID == project.id
        if model.edit(project.id, undo: false, { try $0.skip(forward: forward) }), wasActive {
            _ = model.play(project.id)
        }
    }

    private func addDraft(_ project: AudacityLabelProject, point: Bool) {
        var start = project.audio.start
        if player.currentTrack?.id == project.audio.trackID, player.currentTime.isFinite {
            start = min(max(project.audio.start, player.currentTime), project.audio.end - 0.1)
        }
        let end = point ? start : min(project.audio.end, start + 10)
        draft = AudacityLabelDraft(
            projectID: project.id,
            label: AudacityLabel(start: start, end: end, text: "Label \(project.labels.count + 1)")
        )
    }

    private func importLabels(_ project: AudacityLabelProject) {
        guard let url = audioProjectOpenPanel(extensions: ["txt"]) else { return }
        do {
            let imported = try AudacityLabelCodec.parse(readAudioToolImport(url), duration: project.audio.end)
            let replacing = replaceOnImport
            if model.edit(project.id, { try $0.importLabels(imported.labels, replacing: replacing) }) {
                var message = "Imported \(imported.labels.count) labels"
                if imported.ignoredSpectralLines > 0 {
                    message += ". Ignored \(imported.ignoredSpectralLines) spectral selection lines"
                }
                model.setStatus(message)
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import Audacity labels: \(error.localizedDescription)"))
        }
    }
}

private struct AudacityLabelEditor: View {
    let draft: AudacityLabelDraft
    @ObservedObject var model: AudacityLabelsModel
    let close: () -> Void
    @State private var text: String
    @State private var start: String
    @State private var end: String
    @State private var point: Bool
    @State private var category: AudacityLabelCategory
    @State private var error: String?

    init(draft: AudacityLabelDraft, model: AudacityLabelsModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _text = State(initialValue: draft.label.text)
        _start = State(initialValue: audioToolTimeField(draft.label.start))
        _end = State(initialValue: audioToolTimeField(draft.label.end))
        _point = State(initialValue: draft.label.isPoint)
        _category = State(initialValue: draft.label.category)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Label").font(.headline)
            TextField("Label", text: $text).textFieldStyle(.roundedBorder)
            Toggle("Single point", isOn: $point)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                if !point {
                    Text("to")
                    TextField("End", text: $end).textFieldStyle(.roundedBorder)
                }
            }
            Picker("Category", selection: $category) {
                ForEach(AudacityLabelCategory.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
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
        .frame(width: 460)
    }

    private func save() {
        do {
            guard let project = model.project(draft.projectID) else {
                throw AudioToolError.invalid("This label track no longer exists")
            }
            var label = draft.label
            label.text = text
            label.start = try audioToolEditedTime(start, original: draft.label.start)
            if point {
                label.end = label.start
            } else {
                label.end = try audioToolEditedTime(end, original: draft.label.end)
            }
            if label.end > project.audio.end && label.end - project.audio.end <= 0.001 {
                label.end = project.audio.end
            }
            label.category = category
            let value = label
            if model.edit(project.id, { try $0.saveLabel(value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the label"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
