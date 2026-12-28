import SwiftUI
import AudioPlayerCore

public typealias PodcastLectureOutlineModel = AudioProjectModel<PodcastLectureOutlineProject>

fileprivate struct LectureOutlineDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let node: LectureOutlineNode
}

struct PodcastLectureOutlineView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastLectureOutlineModel
    let close: () -> Void

    @State private var draft: LectureOutlineDraft?
    @State private var divisions = 4
    @State private var splitTime = ""
    @State private var splitTitle = ""
    @State private var pendingDelete: LectureOutlineNode?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Lecture Outline",
            introduction: "Organize a lecture into nested sections and subsections. Track what you understand, find gaps in the outline, and listen to a single branch or the sections you need to review.",
            close: close,
            make: { try PodcastLectureOutlineProject(name: $0, track: $1) }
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
            coverage(project)
            Divider()
            outline(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.nodes.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
            HStack {
                Spacer()
                Button("Export Outline…") {
                    if let url = audioToolSavePanel(name: project.name, extension: "md") {
                        _ = model.export(project.id, to: url) { try $0.outlineData() }
                    }
                }
                .disabled(project.nodes.isEmpty)
            }
        }
        .sheet(item: $draft) { value in
            LectureOutlineEditor(draft: value, model: model, close: { draft = nil })
        }
        .confirmationDialog("Delete this outline section?", isPresented: Binding<Bool>(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { node in
            Button("Delete Section and Subsections", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.remove(node.id) }
                }
                pendingDelete = nil
            }
            Button("Delete Section and Keep Subsections") {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.remove(node.id, keepChildren: true) }
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    private func controls(_ project: PodcastLectureOutlineProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Playback", selection: Binding<LecturePlaybackMode>(
                get: { project.mode },
                set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
            )) {
                ForEach(LecturePlaybackMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            if project.mode == .focusedBranch, let focused = project.focusedID {
                Text("Focused on: " + project.path(to: focused).map(\.title).joined(separator: " > "))
                    .foregroundColor(.secondary)
            }
            HStack {
                Text("\(project.nodes.count) sections, \(Int((project.understoodFraction * 100).rounded()))% understood")
                Spacer()
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            ProgressView(value: project.understoodFraction)
                .accessibilityLabel("Understood lecture sections")
            if project.playbackSegments.isEmpty {
                Label("No audio matches this playback mode", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    @ViewBuilder
    private func coverage(_ project: PodcastLectureOutlineProject) -> some View {
        let gaps = project.uncoveredRanges
        DisclosureGroup("Parts of the episode without an outline section (\(gaps.count))") {
            if gaps.isEmpty {
                Text("The outline covers the entire episode.").foregroundColor(.secondary)
            }
            ForEach(Array(gaps.enumerated()), id: \.offset) { gap in
                HStack {
                    Text("\(AudioToolText.format(gap.element.start)) to \(AudioToolText.format(gap.element.end))")
                        .monospacedDigit()
                    Spacer()
                    Button("Add Section Here") {
                        draft = LectureOutlineDraft(
                            projectID: project.id,
                            node: LectureOutlineNode(title: "", start: gap.element.start, end: gap.element.end)
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func outline(_ project: PodcastLectureOutlineProject) -> some View {
        HStack {
            Text("Lecture Outline").font(.headline)
            Spacer()
            Button("Expand All") { _ = model.edit(project.id) { try $0.setAllCollapsed(false) } }
                .disabled(project.nodes.isEmpty)
            Button("Collapse All") { _ = model.edit(project.id) { try $0.setAllCollapsed(true) } }
                .disabled(project.nodes.isEmpty)
            Button("Add Section") {
                let start = project.position < project.audio.end - 0.1 ? project.position : 0
                draft = LectureOutlineDraft(
                    projectID: project.id,
                    node: LectureOutlineNode(title: "", start: start, end: min(project.audio.end, start + 10))
                )
            }
        }
        if project.nodes.isEmpty {
            HStack {
                Stepper("Sections: \(divisions)", value: $divisions, in: 2...20)
                    .frame(maxWidth: 200)
                Button("Divide Episode") {
                    let count = divisions
                    _ = model.edit(project.id) { try $0.divideEpisode(into: count) }
                }
                Spacer()
            }
            Text("No outline sections yet.").foregroundColor(.secondary)
        } else {
            HStack {
                TextField("Split at time", text: $splitTime)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                TextField("Title of the second section", text: $splitTitle)
                    .textFieldStyle(.roundedBorder)
                Button("Use Current Position") {
                    splitTime = String(project.position)
                }
            }
        }
        ForEach(project.visibleRows) { row in
            section(row, project: project)
        }
    }

    private func section(_ row: LectureOutlineRow, project: PodcastLectureOutlineProject) -> some View {
        let node = row.node
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                if row.hasChildren {
                    Button {
                        _ = model.edit(project.id) { try $0.setCollapsed(node.id, collapsed: !node.collapsed) }
                    } label: {
                        Image(systemName: node.collapsed ? "chevron.right" : "chevron.down")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(node.collapsed ? "Expand section" : "Collapse section")
                }
                Text("\(row.number)  \(node.title)").bold()
                Spacer()
                Text("\(AudioToolText.format(node.start)) to \(AudioToolText.format(node.end))")
                    .font(.caption).monospacedDigit()
            }
            if !node.summary.isEmpty {
                Text(node.summary).textSelection(.enabled)
            }
            HStack {
                Picker("Understanding", selection: Binding<LectureUnderstanding>(
                    get: { node.understanding },
                    set: { value in
                        var updated = node
                        updated.understanding = value
                        let saved = updated
                        _ = model.edit(project.id) { try $0.save(saved) }
                    }
                )) {
                    ForEach(LectureUnderstanding.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 160)
                Spacer()
                Button("Listen") {
                    if model.edit(project.id, undo: false, { try $0.select(node.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Focus") {
                    if model.edit(project.id, { try $0.focus(node.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = LectureOutlineDraft(projectID: project.id, node: node)
                }
                Menu("More") {
                    Button("Add Subsection…") {
                        draft = LectureOutlineDraft(
                            projectID: project.id,
                            node: LectureOutlineNode(parentID: node.id, title: "", start: node.start,
                                                     end: min(node.end, node.start + 10))
                        )
                    }
                    Button("Make Subsection of Previous Section") {
                        _ = model.edit(project.id) { try $0.indent(node.id) }
                    }
                    .disabled(row.depth >= 7)
                    Button("Move Up One Level") {
                        _ = model.edit(project.id) { try $0.promote(node.id) }
                    }
                    .disabled(node.parentID == nil)
                    Button("Split Using Time and Title Above") {
                        do {
                            let time = try AudioToolText.parse(splitTime)
                            let title = splitTitle
                            if model.edit(project.id, { try $0.split(node.id, at: time, secondTitle: title) }) {
                                splitTime = ""
                                splitTitle = ""
                            }
                        } catch {
                            model.report(error)
                        }
                    }
                    Divider()
                    ForEach(LectureUnderstanding.allCases) { value in
                        Button("Mark Branch as \(value.title)") {
                            _ = model.edit(project.id) { try $0.markBranch(node.id, as: value) }
                        }
                    }
                    Divider()
                    Button("Delete…", role: .destructive) { pendingDelete = node }
                }
                .fixedSize()
            }
        }
        .padding(10)
        .background(project.focusedID == node.id && project.mode == .focusedBranch
                    ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.08))
        .cornerRadius(6)
        .padding(.leading, CGFloat(row.depth) * 18)
    }
}

private struct LectureOutlineEditor: View {
    let draft: LectureOutlineDraft
    @ObservedObject var model: PodcastLectureOutlineModel
    let close: () -> Void

    @State private var node: LectureOutlineNode
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: LectureOutlineDraft, model: PodcastLectureOutlineModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _node = State(initialValue: draft.node)
        _start = State(initialValue: String(draft.node.start))
        _end = State(initialValue: String(draft.node.end))
    }

    private var parents: [LectureOutlineRow] {
        guard let project = model.project(draft.projectID) else { return [] }
        let excluded = project.descendants(of: draft.node.id).union([draft.node.id])
        return project.rows.filter { !excluded.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lecture Outline Section").font(.title2).bold()
            TextField("Title", text: $node.title).textFieldStyle(.roundedBorder)
            Picker("Parent section", selection: $node.parentID) {
                Text("None").tag(UUID?.none)
                ForEach(parents) { row in
                    Text("\(row.number)  \(row.node.title)").tag(Optional(row.id))
                }
            }
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds. A subsection must be inside its parent.")
                .font(.caption).foregroundColor(.secondary)
            Picker("Understanding", selection: $node.understanding) {
                ForEach(LectureUnderstanding.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            Text("Summary")
            TextEditor(text: $node.summary)
                .frame(height: 140)
                .border(Color.secondary.opacity(0.3))
            if let error { Text(error).foregroundColor(.red) }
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
            var value = node
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the outline section"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
