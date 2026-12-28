import SwiftUI
import AudioPlayerCore

public typealias DramaGuideModel = AudioProjectModel<DramaGuideProject>

private enum DramaGuideTab: String, CaseIterable, Identifiable {
    case characters
    case scenes
    case relationships

    var id: String { rawValue }

    var title: String {
        switch self {
        case .characters: return "Characters"
        case .scenes: return "Scenes"
        case .relationships: return "Relationships"
        }
    }
}

private struct DramaCharacterDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let character: DramaCharacter
}

private struct DramaSceneDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let scene: DramaScene
}

private struct DramaRelationshipDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let relationship: DramaRelationship
}

struct DramaGuideView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: DramaGuideModel
    let close: () -> Void

    @State private var tab = DramaGuideTab.characters
    @State private var search = ""
    @State private var characterDraft: DramaCharacterDraft?
    @State private var sceneDraft: DramaSceneDraft?
    @State private var relationshipDraft: DramaRelationshipDraft?
    @State private var replaceOnImport = false
    @State private var deletingCharacter: DramaCharacter?

    var body: some View {
        ListenerToolShell(
            player: player,
            model: model,
            title: "Audio Drama Guide",
            introduction: "Keep track of characters, scenes, and changing relationships in an audio drama without revealing later parts of the story.",
            close: close,
            make: { try DramaGuideProject(name: $0, track: $1) }
        ) { project in
            playback(project)
            Divider()
            Picker("View", selection: $tab) {
                ForEach(DramaGuideTab.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            .pickerStyle(.segmented)
            switch tab {
            case .characters:
                characterList(project)
            case .scenes:
                sceneList(project)
            case .relationships:
                relationshipList(project)
            }
            Divider()
            transfer(project)
        }
        .sheet(item: $characterDraft) { value in
            DramaCharacterEditor(draft: value, model: model, close: { characterDraft = nil })
        }
        .sheet(item: $sceneDraft) { value in
            DramaSceneEditor(draft: value, model: model, close: { sceneDraft = nil })
        }
        .sheet(item: $relationshipDraft) { value in
            DramaRelationshipEditor(draft: value, model: model, close: { relationshipDraft = nil })
        }
        .confirmationDialog(
            "Delete this character?",
            isPresented: Binding<Bool>(
                get: { deletingCharacter != nil },
                set: { if !$0 { deletingCharacter = nil } }
            ),
            presenting: deletingCharacter
        ) { character in
            Button("Delete \(character.name)", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.removeCharacter(character.id) }
                }
                deletingCharacter = nil
            }
        } message: { _ in
            Text("The character's relationships and scenes containing only this character will also be deleted.")
        }
    }

    private func livePosition(_ project: DramaGuideProject) -> TimeInterval {
        model.check()
        return model.project(project.id)?.position ?? project.position
    }

    @ViewBuilder
    private func playback(_ project: DramaGuideProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            Text("Reached \(AudioToolText.format(project.furthestPosition))").foregroundColor(.secondary)
        }
        Picker("Playback", selection: Binding<DramaPlaybackMode>(
            get: { model.project(project.id)?.mode ?? .fullEpisode },
            set: { mode in
                _ = model.edit(project.id) {
                    if mode == .fullEpisode {
                        let current = $0.position
                        try $0.showFullEpisode(from: current >= $0.audio.end ? $0.audio.start : current)
                    } else if let first = $0.visibleCharacters.first {
                        try $0.followCharacter(first.id)
                    } else {
                        throw AudioToolError.invalid("Add a character before playing character scenes")
                    }
                }
            }
        )) {
            ForEach(DramaPlaybackMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)

        AudioProjectTransport(model: model, project: project)
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )

        if project.mode == .characterScenes, let selected = project.character(project.selectedCharacterID),
           project.isRevealed(selected.introducedAt) {
            HStack {
                Text("Following \(selected.name)").bold()
                Picker("With", selection: Binding<UUID?>(
                    get: {
                        guard let current = model.project(project.id),
                              let companion = current.character(current.companionID),
                              current.isRevealed(companion.introducedAt) else { return nil }
                        return companion.id
                    },
                    set: { value in
                        _ = model.edit(project.id) { try $0.followCharacter(selected.id, companion: value) }
                    }
                )) {
                    Text("Any Character").tag(UUID?.none)
                    ForEach(project.visibleCharacters.filter { $0.id != selected.id }) { character in
                        Text(character.name).tag(Optional(character.id))
                    }
                }
                .frame(maxWidth: 300)
                Spacer()
                Text("\(project.queue.count) scenes").foregroundColor(.secondary)
            }
        } else if !project.currentScenes.isEmpty {
            ForEach(project.currentScenes) { scene in
                Text("Now: \(scene.title) (\(names(scene.characterIDs, in: project)))")
                    .foregroundColor(.secondary)
            }
        }

        HStack {
            Toggle("Hide spoilers", isOn: Binding<Bool>(
                get: { model.project(project.id)?.hideSpoilers ?? true },
                set: { value in _ = model.edit(project.id) { try $0.setHideSpoilers(value) } }
            ))
            Toggle("Pause after each scene", isOn: Binding<Bool>(
                get: { model.project(project.id)?.pauseAfterScene ?? false },
                set: { value in _ = model.edit(project.id) { $0.setPauseAfterScene(value) } }
            ))
            Spacer()
            Button("Restart with Spoilers Hidden") {
                _ = model.edit(project.id) { try $0.resetSpoilerProgress() }
            }
        }
        if project.hideSpoilers {
            let hidden = project.characters.count - project.visibleCharacters.count
            if hidden > 0 {
                Text("\(hidden) later characters are hidden until you reach their introduction.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func names(_ ids: [UUID], in project: DramaGuideProject) -> String {
        let visible = Set(project.visibleCharacters.map(\.id))
        return ids.filter { visible.contains($0) }
            .compactMap { project.character($0)?.name }.joined(separator: ", ")
    }

    @ViewBuilder
    private func characterList(_ project: DramaGuideProject) -> some View {
        HStack {
            TextField("Search characters", text: $search).textFieldStyle(.roundedBorder)
            Button("Add Character") {
                let time = livePosition(project)
                characterDraft = DramaCharacterDraft(
                    projectID: project.id,
                    character: DramaCharacter(name: "", introducedAt: time)
                )
            }
        }
        let visible = project.search(search)
        if visible.isEmpty {
            Text(project.visibleCharacters.isEmpty ? "No characters have been introduced yet." : "No characters match this search.")
                .foregroundColor(.secondary)
        }
        ForEach(visible) { character in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(character.name).bold()
                    Text(character.role.title).foregroundColor(.secondary)
                    Spacer()
                    Text("Introduced at \(AudioToolText.format(character.introducedAt))")
                        .monospacedDigit().foregroundColor(.secondary)
                }
                if !character.aliases.isEmpty {
                    Text("Also known as \(character.aliases.joined(separator: ", "))")
                        .font(.caption).foregroundColor(.secondary)
                }
                if !character.summary.isEmpty {
                    Text(character.summary).textSelection(.enabled)
                }
                Text("Time in available scenes: \(AudioToolText.format(project.screenTime(for: character.id)))")
                    .font(.caption).foregroundColor(.secondary)
                HStack {
                    Button("Play Character Scenes") {
                        if model.edit(project.id, undo: false, { try $0.followCharacter(character.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Menu("Merge Into") {
                        ForEach(project.visibleCharacters.filter { $0.id != character.id }) { target in
                            Button(target.name) {
                                _ = model.edit(project.id) { try $0.mergeCharacter(character.id, into: target.id) }
                            }
                        }
                    }
                    .fixedSize()
                    .disabled(project.visibleCharacters.count < 2)
                    Spacer()
                    Button("Edit") {
                        characterDraft = DramaCharacterDraft(projectID: project.id, character: character)
                    }
                    Button("Delete", role: .destructive) {
                        deletingCharacter = character
                    }
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
    }

    @ViewBuilder
    private func sceneList(_ project: DramaGuideProject) -> some View {
        HStack {
            Text("Scenes").font(.headline)
            Spacer()
            Button("Add Scene") {
                let time = livePosition(project)
                let start = min(time, max(project.audio.start, project.audio.end - 0.1))
                let candidates = project.visibleCharacters.filter { $0.introducedAt <= start }
                guard !candidates.isEmpty else {
                    model.report(AudioToolError.invalid("Add a character introduced before this scene"))
                    return
                }
                sceneDraft = DramaSceneDraft(
                    projectID: project.id,
                    scene: DramaScene(title: "", start: start, end: min(project.audio.end, start + 15),
                                      characterIDs: [])
                )
            }
        }
        if project.visibleScenes.isEmpty {
            Text("No scenes are available yet.").foregroundColor(.secondary)
        }
        ForEach(project.visibleScenes) { scene in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(scene.title).bold()
                    if project.mode == .characterScenes && project.currentSceneID == scene.id {
                        Text("Current").foregroundColor(.accentColor)
                    }
                    Spacer()
                    Text("\(AudioToolText.format(scene.start)) to \(AudioToolText.format(scene.end))")
                        .monospacedDigit()
                }
                Text(names(scene.characterIDs, in: project)).foregroundColor(.secondary)
                HStack {
                    Button("Play Scene") {
                        if model.edit(project.id, undo: false, { try $0.selectScene(scene.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Button("Continue Episode from Here") {
                        if model.edit(project.id, undo: false, { try $0.showFullEpisode(from: scene.start) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Spacer()
                    Button("Edit") {
                        sceneDraft = DramaSceneDraft(projectID: project.id, scene: scene)
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeScene(scene.id) }
                    }
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
    }

    @ViewBuilder
    private func relationshipList(_ project: DramaGuideProject) -> some View {
        HStack {
            Text("Relationships").font(.headline)
            Spacer()
            Button("Add Relationship") {
                let characters = project.visibleCharacters
                guard characters.count >= 2 else {
                    model.report(AudioToolError.invalid("Add at least two characters before adding a relationship"))
                    return
                }
                let time = max(livePosition(project), characters[0].introducedAt, characters[1].introducedAt)
                relationshipDraft = DramaRelationshipDraft(
                    projectID: project.id,
                    relationship: DramaRelationship(firstID: characters[0].id, secondID: characters[1].id,
                                                    kind: .unknown, revealedAt: time)
                )
            }
        }
        if project.latestRelationships.isEmpty {
            Text("No relationships have been revealed yet.").foregroundColor(.secondary)
        }
        ForEach(project.latestRelationships) { relationship in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(project.character(relationship.firstID)?.name ?? "") and \(project.character(relationship.secondID)?.name ?? "")")
                        .bold()
                    Text(relationship.kind.title).foregroundColor(.accentColor)
                    Spacer()
                    Text(AudioToolText.format(relationship.revealedAt)).monospacedDigit()
                }
                if !relationship.note.isEmpty {
                    Text(relationship.note).textSelection(.enabled)
                }
                DisclosureGroup("History") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(project.relationshipHistory(between: relationship.firstID,
                                                            and: relationship.secondID)) { entry in
                            HStack {
                                Text("\(AudioToolText.format(entry.revealedAt)): \(entry.kind.title)")
                                if !entry.note.isEmpty {
                                    Text(entry.note).foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("Edit") {
                                    relationshipDraft = DramaRelationshipDraft(projectID: project.id, relationship: entry)
                                }
                                Button("Delete", role: .destructive) {
                                    _ = model.edit(project.id) { try $0.removeRelationship(entry.id) }
                                }
                            }
                            .font(.caption)
                        }
                    }
                    .padding(.top, 4)
                }
                HStack {
                    Button("Play Shared Scenes") {
                        if model.edit(project.id, undo: false, {
                            try $0.followCharacter(relationship.firstID, companion: relationship.secondID)
                        }) {
                            _ = model.play(project.id)
                        }
                    }
                    Button("Add Change") {
                        let time = max(livePosition(project), relationship.revealedAt)
                        relationshipDraft = DramaRelationshipDraft(
                            projectID: project.id,
                            relationship: DramaRelationship(firstID: relationship.firstID,
                                                            secondID: relationship.secondID,
                                                            kind: relationship.kind, revealedAt: time)
                        )
                    }
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
        if project.visibleCharacters.count >= 2 {
            DramaConnectionPanel(project: project)
        }
    }

    private func transfer(_ project: DramaGuideProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing guide when importing", isOn: $replaceOnImport)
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
                    .disabled(project.characters.isEmpty)
                    Button("Export Visible Guide…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "md") {
                            _ = model.export(project.id, to: url) { $0.markdownData() }
                        }
                    }
                    .disabled(project.visibleCharacters.isEmpty)
                }
                Text("Text lines: character | name | introduced | role | aliases; scene | title | start - end | | characters; relationship | time | first; second | type | note. Separate character lists with semicolons. JSON and text include the entire guide; the visible guide respects spoiler protection.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(4)
        }
    }

    private func importFile(_ project: DramaGuideProject) {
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
                model.setStatus("Imported audio drama guide")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import the audio drama guide: \(error.localizedDescription)"))
        }
    }
}

private struct DramaConnectionPanel: View {
    let project: DramaGuideProject
    @State private var first: UUID?
    @State private var second: UUID?

    var body: some View {
        GroupBox("Find a Connection") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Picker("From", selection: $first) {
                        Text("Choose Character").tag(UUID?.none)
                        ForEach(project.visibleCharacters) { character in
                            Text(character.name).tag(Optional(character.id))
                        }
                    }
                    Picker("To", selection: $second) {
                        Text("Choose Character").tag(UUID?.none)
                        ForEach(project.visibleCharacters) { character in
                            Text(character.name).tag(Optional(character.id))
                        }
                    }
                }
                if let first, let second {
                    let path = project.connection(from: first, to: second)
                    if path.isEmpty {
                        Text("No known connection between these characters.").foregroundColor(.secondary)
                    } else {
                        Text(path.compactMap { project.character($0)?.name }.joined(separator: " → "))
                    }
                }
            }
            .padding(4)
        }
    }
}

private struct DramaCharacterEditor: View {
    let draft: DramaCharacterDraft
    @ObservedObject var model: DramaGuideModel
    let close: () -> Void
    @State private var name: String
    @State private var aliases: String
    @State private var role: DramaCharacterRole
    @State private var introduced: String
    @State private var summary: String
    @State private var error: String?

    init(draft: DramaCharacterDraft, model: DramaGuideModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _name = State(initialValue: draft.character.name)
        _aliases = State(initialValue: draft.character.aliases.joined(separator: "; "))
        _role = State(initialValue: draft.character.role)
        _introduced = State(initialValue: audioToolTimeField(draft.character.introducedAt))
        _summary = State(initialValue: draft.character.summary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Character").font(.headline)
            TextField("Name", text: $name).textFieldStyle(.roundedBorder)
            TextField("Aliases separated by semicolons", text: $aliases).textFieldStyle(.roundedBorder)
            HStack {
                Picker("Role", selection: $role) {
                    ForEach(DramaCharacterRole.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                Text("Introduced at")
                TextField("Time", text: $introduced).textFieldStyle(.roundedBorder).frame(width: 120)
            }
            Text("Summary")
            TextEditor(text: $summary).frame(height: 100).border(Color.secondary.opacity(0.3))
            if let error { Text(error).foregroundColor(.red) }
            DramaEditorButtons(close: close, save: save)
        }
        .padding(20)
        .frame(width: 540)
    }

    private func save() {
        do {
            var value = draft.character
            value.name = try AudioToolText.name(name, label: "character name", limit: 100)
            value.aliases = aliases.components(separatedBy: ";")
            value.role = role
            value.introducedAt = try audioToolEditedTime(introduced, original: draft.character.introducedAt)
            value.summary = summary
            let character = value
            if model.edit(draft.projectID, { try $0.saveCharacter(character) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the character"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct DramaSceneEditor: View {
    let draft: DramaSceneDraft
    @ObservedObject var model: DramaGuideModel
    let close: () -> Void
    @State private var title: String
    @State private var start: String
    @State private var end: String
    @State private var selected: Set<UUID>
    @State private var error: String?

    init(draft: DramaSceneDraft, model: DramaGuideModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _title = State(initialValue: draft.scene.title)
        _start = State(initialValue: audioToolTimeField(draft.scene.start))
        _end = State(initialValue: audioToolTimeField(draft.scene.end))
        _selected = State(initialValue: Set(draft.scene.characterIDs))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Scene").font(.headline)
            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            HStack {
                Text("Start")
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("End")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Characters")
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.project(draft.projectID)?.visibleCharacters ?? []) { character in
                        Toggle(character.name, isOn: Binding<Bool>(
                            get: { selected.contains(character.id) },
                            set: { value in
                                if value { selected.insert(character.id) } else { selected.remove(character.id) }
                            }
                        ))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 180)
            if let error { Text(error).foregroundColor(.red) }
            DramaEditorButtons(close: close, save: save)
        }
        .padding(20)
        .frame(width: 540)
    }

    private func save() {
        do {
            var value = draft.scene
            value.title = try AudioToolText.name(title, label: "scene title", limit: 120)
            value.start = try audioToolEditedTime(start, original: draft.scene.start)
            value.end = try audioToolEditedTime(end, original: draft.scene.end)
            let all = model.project(draft.projectID)?.characters ?? []
            value.characterIDs = all.map(\.id).filter { selected.contains($0) }
            let scene = value
            if model.edit(draft.projectID, { try $0.saveScene(scene) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the scene"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct DramaRelationshipEditor: View {
    let draft: DramaRelationshipDraft
    @ObservedObject var model: DramaGuideModel
    let close: () -> Void
    @State private var first: UUID
    @State private var second: UUID
    @State private var kind: DramaRelationshipKind
    @State private var revealed: String
    @State private var note: String
    @State private var error: String?

    init(draft: DramaRelationshipDraft, model: DramaGuideModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _first = State(initialValue: draft.relationship.firstID)
        _second = State(initialValue: draft.relationship.secondID)
        _kind = State(initialValue: draft.relationship.kind)
        _revealed = State(initialValue: audioToolTimeField(draft.relationship.revealedAt))
        _note = State(initialValue: draft.relationship.note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Relationship").font(.headline)
            let characters = model.project(draft.projectID)?.visibleCharacters ?? []
            Picker("First character", selection: $first) {
                ForEach(characters) { character in
                    Text(character.name).tag(character.id)
                }
            }
            Picker("Second character", selection: $second) {
                ForEach(characters) { character in
                    Text(character.name).tag(character.id)
                }
            }
            Picker("Relationship", selection: $kind) {
                ForEach(DramaRelationshipKind.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            HStack {
                Text("Revealed at")
                TextField("Time", text: $revealed).textFieldStyle(.roundedBorder).frame(width: 120)
            }
            Text("Note")
            TextEditor(text: $note).frame(height: 80).border(Color.secondary.opacity(0.3))
            if let error { Text(error).foregroundColor(.red) }
            DramaEditorButtons(close: close, save: save)
        }
        .padding(20)
        .frame(width: 540)
    }

    private func save() {
        do {
            var value = draft.relationship
            value.firstID = first
            value.secondID = second
            value.kind = kind
            value.revealedAt = try audioToolEditedTime(revealed, original: draft.relationship.revealedAt)
            value.note = note
            let relationship = value
            if model.edit(draft.projectID, { try $0.saveRelationship(relationship) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the relationship"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct DramaEditorButtons: View {
    let close: () -> Void
    let save: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            Button("Save", action: save).keyboardShortcut(.defaultAction)
        }
    }
}
