import SwiftUI
import AudioPlayerCore

public typealias PodcastVideoShotsModel = AudioProjectModel<PodcastVideoShotsProject>

private struct VideoShotDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let shot: PodcastVideoShot
}

private struct VideoCameraDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let camera: PodcastVideoCamera
}

struct PodcastVideoShotsView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastVideoShotsModel
    let close: () -> Void

    @State private var shotDraft: VideoShotDraft?
    @State private var cameraDraft: VideoCameraDraft?
    @State private var deletionDraft: VideoShotDraft?
    @State private var maximumText = ""
    @State private var searchText = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Video Shots",
            introduction: "Plan camera shots for a video podcast, balance camera use, find gaps and jump cuts, and approve filmed shots.",
            close: close,
            make: { try PodcastVideoShotsProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                Text("\(project.shots.count) shots, \(project.shots.filter { $0.status == .approved }.count) approved, \(project.gaps.count) uncovered gaps")
                Picker("Show and play", selection: Binding<PodcastShotFilter>(
                    get: { project.filter },
                    set: { value in _ = model.edit(project.id) { try $0.setFilter(value) } }
                )) {
                    ForEach(PodcastShotFilter.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                if project.playbackSegments.isEmpty {
                    Label("No shots are available with this filter", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
            }
            Divider()
            cameraList(project)
            Divider()
            shotList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.visibleShots.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $shotDraft) { value in
            VideoShotEditor(draft: value, model: model, close: { shotDraft = nil })
        }
        .sheet(item: $cameraDraft) { value in
            VideoCameraEditor(draft: value, model: model, close: { cameraDraft = nil })
        }
        .confirmationDialog("Delete this shot?", isPresented: Binding<Bool>(
            get: { deletionDraft != nil },
            set: { if !$0 { deletionDraft = nil } }
        ), presenting: deletionDraft) { value in
            Button("Delete Shot", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.shot.id) }
                deletionDraft = nil
            }
            Button("Cancel", role: .cancel) { deletionDraft = nil }
        } message: { _ in
            Text("This part of the episode will become an uncovered gap.")
        }
    }

    private func cameraList(_ project: PodcastVideoShotsProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Cameras").font(.headline)
                Spacer()
                Button("Add Camera") {
                    cameraDraft = VideoCameraDraft(projectID: project.id, camera: PodcastVideoCamera())
                }
                .disabled(project.cameras.count >= 30)
            }
            if project.cameras.isEmpty {
                Text("Add cameras and choose the framings each camera supports.").foregroundColor(.secondary)
            }
            ForEach(project.cameras) { camera in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(camera.name + (camera.enabled ? "" : " (unavailable)"))
                        Text("\(camera.framings.map { $0.title }.joined(separator: ", ")), used for \(AudioToolText.format(project.usage(of: camera.id)))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Edit…") {
                        cameraDraft = VideoCameraDraft(projectID: project.id, camera: camera)
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeCamera(camera.id) }
                    }
                    .help("Delete this camera and unassign its shots")
                }
            }
            HStack {
                Text("Maximum shot length: \(AudioToolText.format(project.maximumShotLength))")
                TextField("New maximum", text: $maximumText)
                    .textFieldStyle(.roundedBorder).frame(width: 120)
                Button("Apply") {
                    do {
                        let length = try AudioToolText.parse(maximumText)
                        if model.edit(project.id, { try $0.setMaximumShotLength(length) }) {
                            maximumText = ""
                        }
                    } catch {
                        model.report(error)
                    }
                }
            }
        }
    }

    private func shotList(_ project: PodcastVideoShotsProject) -> some View {
        let query = AudioToolText.clean(searchText)
        let visible = project.visibleShots.filter { shot in
            query.isEmpty || shot.title.localizedCaseInsensitiveContains(query) ||
                shot.notes.localizedCaseInsensitiveContains(query) ||
                (project.camera(shot.cameraID)?.name.localizedCaseInsensitiveContains(query) ?? false)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Shots").font(.headline)
                TextField("Search shots", text: $searchText).textFieldStyle(.roundedBorder)
                Button("Fill Gaps") {
                    _ = model.edit(project.id) { try $0.fillGaps() }
                }
                .disabled(project.gaps.isEmpty)
                Button("Auto-Assign Cameras") {
                    _ = model.edit(project.id) { try $0.autoAssign() }
                }
                .disabled(project.shots.isEmpty || !project.cameras.contains { $0.enabled })
                Button("Add Shot") {
                    let start = project.position <= project.audio.end - 0.1 ? project.position : project.audio.start
                    shotDraft = VideoShotDraft(
                        projectID: project.id,
                        shot: PodcastVideoShot(start: start, end: min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.shots.count >= 300)
            }
            if visible.isEmpty {
                Text("No shots to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { shot in
                shotRow(shot, project: project)
            }
        }
    }

    private func shotRow(_ shot: PodcastVideoShot, project: PodcastVideoShotsProject) -> some View {
        let problems = project.issues(for: shot)
        let approved = shot.status == .approved
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(shot.title).font(.headline)
                Text(shot.status.title).font(.caption)
                    .foregroundColor(approved ? .green : .secondary)
                Spacer()
                Text("\(AudioToolText.format(shot.start)) to \(AudioToolText.format(shot.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(project.camera(shot.cameraID)?.name ?? "No camera"), \(shot.framing.title), \(shot.transition.title)")
                .font(.callout)
            if !shot.notes.isEmpty {
                Text(shot.notes).font(.caption).foregroundColor(.secondary)
            }
            ForEach(problems, id: \.self) { problem in
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundColor(.orange)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(shot.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    shotDraft = VideoShotDraft(projectID: project.id, shot: shot)
                }
                .disabled(approved)
                Button("Split at Current Position") {
                    _ = model.edit(project.id) { next in
                        let position = next.position
                        try next.split(shot.id, at: position)
                    }
                }
                .disabled(approved || project.position <= shot.start || project.position >= shot.end)
                statusButtons(shot, project: project, problems: problems)
                Spacer()
                Button("Delete", role: .destructive) {
                    deletionDraft = VideoShotDraft(projectID: project.id, shot: shot)
                }
                .disabled(approved)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    @ViewBuilder
    private func statusButtons(_ shot: PodcastVideoShot, project: PodcastVideoShotsProject,
                               problems: [String]) -> some View {
        switch shot.status {
        case .planned:
            Button("Mark Filmed") {
                _ = model.edit(project.id) { try $0.setStatus(shot.id, status: .filmed) }
            }
            .disabled(shot.cameraID == nil)
        case .filmed:
            Button("Approve") {
                _ = model.edit(project.id) { try $0.setStatus(shot.id, status: .approved) }
            }
            .disabled(!problems.isEmpty)
            Button("Mark Planned") {
                _ = model.edit(project.id) { try $0.setStatus(shot.id, status: .planned) }
            }
        case .approved:
            Button("Reopen") {
                _ = model.edit(project.id) { try $0.setStatus(shot.id, status: .filmed) }
            }
        }
    }
}

private struct VideoShotEditor: View {
    let draft: VideoShotDraft
    @ObservedObject var model: PodcastVideoShotsModel
    let close: () -> Void
    @State private var shotValue: PodcastVideoShot
    @State private var startText: String
    @State private var endText: String
    @State private var failureText: String?

    init(draft: VideoShotDraft, model: PodcastVideoShotsModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _shotValue = State(initialValue: draft.shot)
        _startText = State(initialValue: String(draft.shot.start))
        _endText = State(initialValue: String(draft.shot.end))
    }

    var body: some View {
        let cameras = (model.project(draft.projectID)?.cameras ?? []).filter {
            ($0.enabled && $0.framings.contains(shotValue.framing)) || $0.id == shotValue.cameraID
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Video Shot").font(.title2).bold()
            TextField("Title", text: $shotValue.title)
            HStack {
                TextField("Start", text: $startText)
                Text("to")
                TextField("End", text: $endText)
            }
            Picker("Framing", selection: $shotValue.framing) {
                ForEach(PodcastShotFraming.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            Picker("Camera", selection: $shotValue.cameraID) {
                Text("No camera").tag(UUID?.none)
                ForEach(cameras) { camera in
                    Text(camera.name).tag(Optional(camera.id))
                }
            }
            Picker("Transition", selection: $shotValue.transition) {
                ForEach(PodcastShotTransition.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            TextField("Notes", text: $shotValue.notes)
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        var value = shotValue
                        value.start = try AudioToolText.parse(startText)
                        value.end = try AudioToolText.parse(endText)
                        let saved = value
                        if model.edit(draft.projectID, { try $0.save(saved) }) {
                            close()
                        } else {
                            failureText = model.errorText ?? "Could not save the shot"
                        }
                    } catch {
                        failureText = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 500)
    }
}

private struct VideoCameraEditor: View {
    let draft: VideoCameraDraft
    @ObservedObject var model: PodcastVideoShotsModel
    let close: () -> Void
    @State private var cameraValue: PodcastVideoCamera
    @State private var failureText: String?

    init(draft: VideoCameraDraft, model: PodcastVideoShotsModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _cameraValue = State(initialValue: draft.camera)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Camera").font(.title2).bold()
            TextField("Name", text: $cameraValue.name).textFieldStyle(.roundedBorder)
            Toggle("Available", isOn: $cameraValue.enabled)
            Text("Supported Framings").font(.headline)
            ForEach(PodcastShotFraming.allCases) { framing in
                Toggle(framing.title, isOn: Binding<Bool>(
                    get: { cameraValue.framings.contains(framing) },
                    set: { enabled in
                        cameraValue.framings.removeAll { $0 == framing }
                        if enabled {
                            let selected = Set(cameraValue.framings + [framing])
                            cameraValue.framings = PodcastShotFraming.allCases.filter { selected.contains($0) }
                        }
                    }
                ))
            }
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let saved = cameraValue
                    if model.edit(draft.projectID, { try $0.saveCamera(saved) }) {
                        close()
                    } else {
                        failureText = model.errorText ?? "Could not save the camera"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
