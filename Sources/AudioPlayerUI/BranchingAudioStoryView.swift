import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct BranchingAudioStoryLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.branchingStories.connect(player: player)
            presented = true
        } label: {
            Label("Audio Stories", systemImage: "book")
        }
        .help("Create and listen to audio stories with branching choices")
        .accessibilityIdentifier("openBranchingAudioStories")
        .sheet(isPresented: $presented) {
            BranchingAudioStoryView(
                player: player,
                model: player.chapterPlaylists.branchingStories,
                close: { presented = false }
            )
        }
    }
}

struct AudioToolMessages: View {
    let error: String?
    let status: String?
    let loadFailed: Bool
    let retry: () -> Void
    let recover: () -> Void
    let dismiss: () -> Void
    @State private var confirmingRecovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if loadFailed {
                        Button("Retry", action: retry)
                        Button("Recover…") { confirmingRecovery = true }
                    } else {
                        Button("Dismiss", action: dismiss)
                    }
                }
            }
            if let status {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .confirmationDialog("Reset unreadable saved data?", isPresented: $confirmingRecovery) {
            Button("Back Up and Reset", role: .destructive, action: recover)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The unreadable file will be kept as a backup.")
        }
    }
}

struct AudioToolSegmentFields: View {
    @ObservedObject var player: PlayerViewModel
    @Binding var trackID: UUID?
    @Binding var start: String
    @Binding var end: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Audio", selection: Binding<UUID?>(
                get: { trackID },
                set: { value in
                    guard value != trackID else { return }
                    trackID = value
                    if let track = player.library.first(where: { $0.id == value }) {
                        start = "0"
                        end = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), track.duration)
                    }
                }
            )) {
                Text("Choose Audio").tag(UUID?.none)
                if let trackID, !player.library.contains(where: { $0.id == trackID }) {
                    Text("Missing Audio").tag(Optional(trackID))
                }
                ForEach(player.library) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
                Button("Use Current Time as Start") {
                    useCurrent(asStart: true)
                }
                .disabled(player.currentTrack == nil || player.currentTrack?.id != trackID)
                Button("Use Current Time as End") {
                    useCurrent(asStart: false)
                }
                .disabled(player.currentTrack == nil || player.currentTrack?.id != trackID)
            }
        }
    }

    private func useCurrent(asStart: Bool) {
        let time = player.currentTime
        guard time.isFinite, time >= 0 else { return }
        let value = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), time)
        if asStart { start = value } else { end = value }
    }
}

@MainActor
func audioToolSegment(player: PlayerViewModel, trackID: UUID?, start: String, end: String) throws -> AudioToolSegment {
    guard let track = player.library.first(where: { $0.id == trackID }) else {
        throw AudioToolError.invalid("Choose audio from the library")
    }
    let lower = try AudioToolText.parse(start)
    var upper = try AudioToolText.parse(end)
    if upper > track.duration && upper - track.duration <= 0.001 {
        upper = track.duration
    }
    let segment = AudioToolSegment(track: track, start: lower, end: upper)
    _ = try segment.validate(in: player.library)
    return segment
}

func audioToolTimeField(_ time: TimeInterval) -> String {
    String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), time)
}

func audioToolEditedTime(_ text: String, original: TimeInterval) throws -> TimeInterval {
    if text == audioToolTimeField(original) { return original }
    return try AudioToolText.parse(text)
}

@MainActor
func audioToolEditedSegment(player: PlayerViewModel, original: AudioToolSegment, trackID: UUID?,
                            start: String, end: String) throws -> AudioToolSegment {
    guard trackID == original.trackID else {
        return try audioToolSegment(player: player, trackID: trackID, start: start, end: end)
    }
    let keepStart = start == audioToolTimeField(original.start)
    let keepEnd = end == audioToolTimeField(original.end)
    if keepStart && keepEnd {
        _ = try original.validate(in: player.library)
        return original
    }
    var segment = try audioToolSegment(player: player, trackID: trackID, start: start, end: end)
    if keepStart { segment.start = original.start }
    if keepEnd { segment.end = original.end }
    _ = try segment.validate(in: player.library)
    return segment
}

@MainActor
func audioToolSavePanel(name: String, extension ext: String) -> URL? {
    let panel = NSSavePanel()
    if let type = UTType(filenameExtension: ext) {
        panel.allowedContentTypes = [type]
    }
    let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
    panel.nameFieldStringValue = "\(safe).\(ext)"
    return panel.runModal() == .OK ? panel.url : nil
}

@MainActor
func audioToolOpenJSONPanel() -> URL? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    return panel.runModal() == .OK ? panel.url : nil
}

private struct BranchingSceneDraft: Identifiable {
    let id = UUID()
    let storyID: UUID
    var scene: BranchingStoryScene
}

private struct BranchingChoiceDraft: Identifiable {
    let id = UUID()
    let storyID: UUID
    let sceneID: UUID
    var choice: BranchingStoryChoice
}

struct BranchingAudioStoryView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: BranchingAudioStoryModel
    let close: () -> Void

    @State private var showingCreate = false
    @State private var newName = ""
    @State private var newTrack: UUID?
    @State private var editing = false
    @State private var sceneDraft: BranchingSceneDraft?
    @State private var choiceDraft: BranchingChoiceDraft?
    @State private var confirmingDelete = false
    @State private var sceneToDelete: BranchingStoryScene?
    @State private var name = ""
    @State private var summary = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Audio Stories").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("Import…") {
                    if let url = audioToolOpenJSONPanel() { model.importStory(from: url) }
                }
                .disabled(model.loadFailed)
                Button("New Story") {
                    newTrack = player.currentTrack?.id ?? player.library.first?.id
                    showingCreate.toggle()
                }
                .disabled(model.loadFailed || player.library.isEmpty)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            AudioToolMessages(
                error: model.errorText,
                status: model.statusText,
                loadFailed: model.loadFailed,
                retry: { model.reload() },
                recover: { model.recoverUnreadableData() },
                dismiss: { model.dismissError() }
            )
            if showingCreate { creationPanel }
            HSplitView {
                List {
                    ForEach(model.state.stories) { story in
                        Button {
                            model.select(story.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(story.name)
                                    .fontWeight(model.state.selectedID == story.id ? .semibold : .regular)
                                Text("\(story.scenes.count) scenes, \(story.discoveredEndings.count) of \(story.scenes.filter(\.isEnding).count) endings discovered")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(minWidth: 190, idealWidth: 220, maxWidth: 280)

                Group {
                    if let story = model.state.selected {
                        detail(story)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "book.closed").font(.largeTitle)
                            Text("Create an audio story and connect its scenes with choices")
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 500, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 820, idealWidth: 940, minHeight: 580, idealHeight: 680)
        .onAppear { loadDetails() }
        .onChange(of: model.state.selectedID) { _ in loadDetails() }
        .onChange(of: model.state.selected?.name) { _ in loadDetails() }
        .onChange(of: model.state.selected?.summary) { _ in loadDetails() }
        .sheet(item: $sceneDraft) { draft in
            BranchingSceneEditor(player: player, model: model, draft: draft, close: { sceneDraft = nil })
        }
        .sheet(item: $choiceDraft) { draft in
            BranchingChoiceEditor(model: model, draft: draft, close: { choiceDraft = nil })
        }
        .confirmationDialog("Delete this story?", isPresented: $confirmingDelete) {
            Button("Delete Story", role: .destructive) {
                if let id = model.state.selectedID { model.delete(id) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete this scene?",
            isPresented: Binding<Bool>(
                get: { sceneToDelete != nil },
                set: { if !$0 { sceneToDelete = nil } }
            ),
            presenting: sceneToDelete
        ) { scene in
            Button("Delete Scene", role: .destructive) {
                if let id = model.state.selectedID { model.removeScene(scene.id, from: id) }
                sceneToDelete = nil
            }
            Button("Cancel", role: .cancel) { sceneToDelete = nil }
        } message: { _ in
            Text("Choices leading to this scene will also be removed, and listening progress will restart.")
        }
    }

    private func loadDetails() {
        name = model.state.selected?.name ?? ""
        summary = model.state.selected?.summary ?? ""
    }

    private var creationPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Story name", text: $newName).textFieldStyle(.roundedBorder)
            Picker("Opening audio", selection: $newTrack) {
                Text("Choose Audio").tag(UUID?.none)
                ForEach(player.library) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { showingCreate = false }
                Button("Create") {
                    if let newTrack, model.create(name: newName, openingTrackID: newTrack) != nil {
                        showingCreate = false
                        newName = ""
                        editing = true
                    }
                }
                .disabled(newTrack == nil || AudioToolText.clean(newName).isEmpty || model.loadFailed)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func detail(_ story: BranchingStory) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TextField("Story name", text: $name).textFieldStyle(.roundedBorder)
                    Button("Save Details") { model.updateDetails(story.id, name: name, summary: summary) }
                        .disabled(name == story.name && summary == story.summary)
                    Menu("Story") {
                        Button("Duplicate") { model.duplicate(story.id) }
                        Button("Export Story File…") { export(story, portable: true) }
                        Button("Export Report…") { export(story, portable: false) }
                        Divider()
                        Button("Delete Story…", role: .destructive) { confirmingDelete = true }
                    }
                    .frame(width: 90)
                }
                TextField("Summary", text: $summary, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                Picker("Mode", selection: $editing) {
                    Text("Listen").tag(false)
                    Text("Edit Story").tag(true)
                }
                .pickerStyle(.segmented)
                missingAudio(story)
                if editing {
                    editor(story)
                } else {
                    listener(story)
                }
            }
            .padding(.leading, 8)
        }
    }

    @ViewBuilder
    private func missingAudio(_ story: BranchingStory) -> some View {
        let missing = missingSegments(story)
        if !missing.isEmpty {
            GroupBox("Missing Audio") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(missing, id: \.trackID) { audio in
                        HStack {
                            Text(audio.sourceTitle).foregroundColor(.red)
                            Spacer()
                            Menu("Replace Audio") {
                                ForEach(player.library) { track in
                                    Button(track.title) {
                                        model.replaceMissingAudio(audio.trackID, with: track.id, in: story.id)
                                    }
                                }
                            }
                            .frame(width: 150)
                        }
                    }
                }
                .padding(4)
            }
        }
    }

    private func missingSegments(_ story: BranchingStory) -> [AudioToolSegment] {
        let available = Set(player.library.map(\.id))
        var seen = Set<UUID>()
        var result: [AudioToolSegment] = []
        for scene in story.scenes where !available.contains(scene.audio.trackID) {
            if seen.insert(scene.audio.trackID).inserted {
                result.append(scene.audio)
            }
        }
        return result
    }

    @ViewBuilder
    private func listener(_ story: BranchingStory) -> some View {
        if let scene = story.currentScene, let visit = story.currentVisit {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(scene.title).font(.title3.weight(.semibold))
                    if scene.isEnding {
                        Text("Ending").font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text("Step \(story.path.count)").foregroundColor(.secondary)
                }
                if !scene.narration.isEmpty {
                    Text(scene.narration).textSelection(.enabled)
                }
                Text("\(scene.audio.sourceTitle), \(AudioToolText.format(scene.audio.start)) to \(AudioToolText.format(scene.audio.end))")
                    .font(.caption).foregroundColor(.secondary)

                if model.activeID == story.id {
                    let activeScene = model.activeSceneID.flatMap { story.scene($0) } ?? scene
                    if model.isPreviewing {
                        Text("Previewing \(activeScene.title)").font(.caption)
                    }
                    Slider(
                        value: Binding<Double>(
                            get: { min(max(model.position, activeScene.audio.start), activeScene.audio.end) },
                            set: { value in
                                model.seek(to: min(value, max(activeScene.audio.start, activeScene.audio.end - 0.05)))
                            }
                        ),
                        in: activeScene.audio.start...activeScene.audio.end
                    )
                    HStack {
                        Text(AudioToolText.format(model.position)).monospacedDigit()
                        Spacer()
                        Button(model.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                        Button("Stop") { model.stop() }
                    }
                } else {
                    HStack {
                        Text("Saved at \(AudioToolText.format(visit.position))").monospacedDigit()
                        Spacer()
                        Button(visit.position > scene.audio.start ? "Continue" : "Play Scene") {
                            model.resume(story.id)
                        }
                        .disabled(visit.completed || model.loadFailed)
                        Button("Replay Scene") { model.replay(story.id) }
                            .disabled(model.loadFailed)
                    }
                }

                Divider()
                if scene.isEnding {
                    Text(visit.completed ? "You reached this ending." : "This scene is an ending.")
                        .font(.headline)
                } else {
                    Text("Choices").font(.headline)
                    if !visit.completed && !scene.allowsEarlyChoice {
                        Text("Finish this scene to make a choice.").foregroundColor(.secondary)
                    }
                    ForEach(scene.choices) { choice in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Button(choice.label) { model.choose(choice.id, in: story.id) }
                                Button("Choose Without Playing") {
                                    model.choose(choice.id, in: story.id, autoplay: false)
                                }
                                .buttonStyle(.link)
                            }
                            .disabled(
                                model.loadFailed ||
                                (!visit.completed && !scene.allowsEarlyChoice) ||
                                !choice.available(with: visit.inventory)
                            )
                            if !choice.requiredItem.isEmpty {
                                Text("\(choice.consumesItem ? "Uses" : "Requires") \(choice.requiredItem)")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }
                HStack {
                    Button("Previous Scene") { model.goBack(story.id) }
                        .disabled(story.path.count <= 1 || model.loadFailed)
                    Button("Restart Story") { model.restart(story.id) }
                        .disabled(model.loadFailed)
                }
                Divider()
                Text("Items").font(.headline)
                Text(visit.inventory.isEmpty ? "No items collected" : visit.inventory.joined(separator: ", "))
                    .foregroundColor(.secondary)
                Text("Your Path").font(.headline)
                ForEach(Array(story.path.enumerated()), id: \.offset) { index, entry in
                    HStack {
                        Text("\(index + 1).").foregroundColor(.secondary)
                        Text(story.scene(entry.sceneID)?.title ?? "Missing scene")
                        if !entry.arrivedBy.isEmpty {
                            Text(entry.arrivedBy).font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func editor(_ story: BranchingStory) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Changing scenes or choices restarts listening progress.")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                if model.activeID == story.id {
                    Button("Stop Playback") { model.stop() }
                }
                Button("Add Scene") {
                    let track = player.currentTrack ?? player.library.first
                    guard let track else { return }
                    let scene = BranchingStoryScene(
                        title: "Scene \(story.scenes.count + 1)",
                        audio: AudioToolSegment(track: track)
                    )
                    sceneDraft = BranchingSceneDraft(storyID: story.id, scene: scene)
                }
                .disabled(player.library.isEmpty || model.loadFailed)
            }
            if !story.diagnostics.isEmpty {
                GroupBox("Story Checks") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(story.diagnostics.enumerated()), id: \.offset) { _, message in
                            Label(message, systemImage: "exclamationmark.circle")
                                .font(.caption).foregroundColor(.orange)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
            }
            ForEach(story.scenes) { scene in
                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(scene.title).font(.headline)
                            if scene.id == story.startSceneID {
                                Text("Opening").font(.caption).foregroundColor(.accentColor)
                            }
                            if scene.isEnding {
                                Text("Ending").font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Preview") { model.preview(scene.id, in: story.id) }
                            Button("Edit") {
                                sceneDraft = BranchingSceneDraft(storyID: story.id, scene: scene)
                            }
                            Menu {
                                Button("Set as Opening") { model.setOpening(scene.id, in: story.id) }
                                    .disabled(scene.id == story.startSceneID)
                                Button("Delete Scene…", role: .destructive) { sceneToDelete = scene }
                                    .disabled(story.scenes.count <= 1)
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                            .frame(width: 44)
                        }
                        Text("\(scene.audio.sourceTitle), \(AudioToolText.format(scene.audio.start)) to \(AudioToolText.format(scene.audio.end))")
                            .font(.caption).foregroundColor(.secondary)
                        ForEach(scene.choices) { choice in
                            HStack {
                                Image(systemName: "arrow.turn.down.right")
                                Text(choice.label)
                                Text(story.scene(choice.destination)?.title ?? "Missing scene")
                                    .foregroundColor(.secondary)
                                Spacer()
                                Button("Edit") {
                                    choiceDraft = BranchingChoiceDraft(storyID: story.id, sceneID: scene.id, choice: choice)
                                }
                                Button {
                                    model.removeChoice(choice.id, sceneID: scene.id, from: story.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .help("Remove choice")
                            }
                        }
                        if !scene.isEnding {
                            Button("Add Choice") {
                                let destination = story.scenes.first(where: { $0.id != scene.id })?.id ?? scene.id
                                choiceDraft = BranchingChoiceDraft(
                                    storyID: story.id,
                                    sceneID: scene.id,
                                    choice: BranchingStoryChoice(label: "", destination: destination)
                                )
                            }
                            .disabled(scene.choices.count >= 12 || model.loadFailed)
                        }
                    }
                    .padding(4)
                }
            }
        }
    }

    private func export(_ story: BranchingStory, portable: Bool) {
        if let url = audioToolSavePanel(name: story.name, extension: portable ? "json" : "md") {
            model.export(story.id, to: url, portable: portable)
        }
    }
}

private struct BranchingSceneEditor: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: BranchingAudioStoryModel
    let draft: BranchingSceneDraft
    let close: () -> Void

    @State private var title: String
    @State private var narration: String
    @State private var trackID: UUID?
    @State private var start: String
    @State private var end: String
    @State private var isEnding: Bool
    @State private var early: Bool
    @State private var localError: String?

    init(player: PlayerViewModel, model: BranchingAudioStoryModel, draft: BranchingSceneDraft, close: @escaping () -> Void) {
        self.player = player
        self.model = model
        self.draft = draft
        self.close = close
        _title = State(initialValue: draft.scene.title)
        _narration = State(initialValue: draft.scene.narration)
        _trackID = State(initialValue: draft.scene.audio.trackID)
        _start = State(initialValue: audioToolTimeField(draft.scene.audio.start))
        _end = State(initialValue: audioToolTimeField(draft.scene.audio.end))
        _isEnding = State(initialValue: draft.scene.isEnding)
        _early = State(initialValue: draft.scene.allowsEarlyChoice)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Scene").font(.title3.weight(.semibold))
            TextField("Scene title", text: $title).textFieldStyle(.roundedBorder)
            AudioToolSegmentFields(player: player, trackID: $trackID, start: $start, end: $end)
            Text("Narration or description").font(.headline)
            TextEditor(text: $narration).frame(minHeight: 100).border(Color.secondary.opacity(0.3))
            Toggle("This scene is an ending", isOn: $isEnding)
            if isEnding && !draft.scene.choices.isEmpty {
                Text("Saving this scene as an ending removes its outgoing choices.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Toggle("Allow choices before the scene finishes", isOn: $early)
                .disabled(isEnding)
            if let message = localError ?? model.errorText {
                Text(message).foregroundColor(.red)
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
            var scene = draft.scene
            scene.title = try AudioToolText.name(title, label: "scene title")
            scene.narration = narration
            scene.audio = try audioToolEditedSegment(player: player, original: draft.scene.audio,
                trackID: trackID, start: start, end: end)
            scene.isEnding = isEnding
            scene.allowsEarlyChoice = early
            if model.saveScene(scene, in: draft.storyID) {
                close()
            } else {
                localError = model.errorText
            }
        } catch {
            localError = error.localizedDescription
        }
    }
}

private struct BranchingChoiceEditor: View {
    @ObservedObject var model: BranchingAudioStoryModel
    let draft: BranchingChoiceDraft
    let close: () -> Void
    @State private var choice: BranchingStoryChoice
    @State private var localError: String?

    init(model: BranchingAudioStoryModel, draft: BranchingChoiceDraft, close: @escaping () -> Void) {
        self.model = model
        self.draft = draft
        self.close = close
        _choice = State(initialValue: draft.choice)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Choice").font(.title3.weight(.semibold))
            TextField("Choice shown to the listener", text: $choice.label)
                .textFieldStyle(.roundedBorder)
            Picker("Leads to", selection: $choice.destination) {
                ForEach(model.state.stories.first(where: { $0.id == draft.storyID })?.scenes ?? []) { scene in
                    Text(scene.title).tag(scene.id)
                }
            }
            TextField("Required item (optional)", text: $choice.requiredItem)
                .textFieldStyle(.roundedBorder)
            Toggle("Consume the required item", isOn: $choice.consumesItem)
                .disabled(AudioToolText.clean(choice.requiredItem).isEmpty)
            TextField("Item granted (optional)", text: $choice.grantsItem)
                .textFieldStyle(.roundedBorder)
            if let localError {
                Text(localError).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    var value = choice
                    if AudioToolText.clean(value.requiredItem).isEmpty { value.consumesItem = false }
                    if model.saveChoice(value, sceneID: draft.sceneID, in: draft.storyID) {
                        close()
                    } else {
                        localError = model.errorText
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 480)
    }
}
