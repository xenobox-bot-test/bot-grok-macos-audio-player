import SwiftUI
import AudioPlayerCore

struct SmartPlaylistsSidebarSection: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var editorTarget: SmartPlaylistEditorTarget?
    @Binding var smartPlaylistPendingDeletion: UUID?

    var body: some View {
        Section("Smart Playlists") {
            ForEach(model.smartPlaylists) { playlist in
                Label(model.smartPlaylistSidebarTitle(playlist), systemImage: "gearshape")
                    .tag(LibrarySidebarSelection.smartPlaylist(playlist.id))
                    .help(playlist.rulesSummaryText)
                    .contextMenu {
                        Button("Play Smart Playlist") { model.playSmartPlaylist(id: playlist.id) }
                            .disabled(model.smartPlaylistTrackCount(playlist) == 0)
                        Button("Add Matching Tracks to Queue") { model.addSmartPlaylistToQueue(id: playlist.id) }
                            .disabled(model.smartPlaylistTrackCount(playlist) == 0)
                        Button("Save Matches as Playlist") { model.saveSmartPlaylistAsPlaylist(id: playlist.id) }
                            .disabled(model.smartPlaylistTrackCount(playlist) == 0)
                        Divider()
                        Button("Edit Rules…") { editorTarget = .edit(playlist.id) }
                        Button("Duplicate Smart Playlist") { model.duplicateSmartPlaylist(id: playlist.id) }
                        Button("Move Up") { model.moveSmartPlaylist(id: playlist.id, .up) }
                            .disabled(!model.canMoveSmartPlaylist(id: playlist.id, .up))
                        Button("Move Down") { model.moveSmartPlaylist(id: playlist.id, .down) }
                            .disabled(!model.canMoveSmartPlaylist(id: playlist.id, .down))
                        Divider()
                        Button("Delete Smart Playlist", role: .destructive) { smartPlaylistPendingDeletion = playlist.id }
                    }
                    .accessibilityIdentifier("smartPlaylistSidebarRow")
            }
            Button {
                editorTarget = .create
            } label: {
                Label("New Smart Playlist", systemImage: "plus")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("newSmartPlaylistButton")
            if let error = model.smartPlaylistErrorText {
                HStack(alignment: .firstTextBaseline) {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("smartPlaylistSidebarError")
                    Spacer()
                    Button {
                        model.clearSmartPlaylistError()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss smart playlist error")
                }
            }
        }
    }
}

struct SmartPlaylistActionBar: View {
    @ObservedObject var model: PlayerViewModel
    let playlist: SmartPlaylist
    @Binding var editorTarget: SmartPlaylistEditorTarget?
    @Binding var smartPlaylistPendingDeletion: UUID?

    var body: some View {
        HStack {
            Text(playlist.rulesSummaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .accessibilityIdentifier("smartPlaylistRulesText")
            Spacer()
            Button("Play") { model.playSmartPlaylist(id: playlist.id) }
                .disabled(model.smartPlaylistTrackCount(playlist) == 0)
                .accessibilityIdentifier("playSmartPlaylistButton")
            Button("Add to Queue") { model.addSmartPlaylistToQueue(id: playlist.id) }
                .disabled(model.smartPlaylistTrackCount(playlist) == 0)
                .accessibilityIdentifier("addSmartPlaylistToQueueButton")
            Button("Save as Playlist") { model.saveSmartPlaylistAsPlaylist(id: playlist.id) }
                .disabled(model.smartPlaylistTrackCount(playlist) == 0)
                .accessibilityIdentifier("saveSmartPlaylistAsPlaylistButton")
            Button("Edit Rules…") { editorTarget = .edit(playlist.id) }
                .accessibilityIdentifier("editSmartPlaylistButton")
            Button("Delete", role: .destructive) { smartPlaylistPendingDeletion = playlist.id }
                .accessibilityIdentifier("deleteSmartPlaylistButton")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct SmartPlaylistEditorView: View {
    @ObservedObject var model: PlayerViewModel
    let target: SmartPlaylistEditorTarget
    let onFinished: () -> Void
    @State private var name: String
    @State private var matchMode: SmartPlaylistMatchMode
    @State private var rules: [SmartPlaylistRuleDraft]
    @State private var saveError: String?

    init(model: PlayerViewModel, target: SmartPlaylistEditorTarget, onFinished: @escaping () -> Void) {
        self.model = model
        self.target = target
        self.onFinished = onFinished
        let draft = model.smartPlaylistEditorDrafts(for: target)
        _name = State(initialValue: draft.name)
        _matchMode = State(initialValue: draft.matchMode)
        _rules = State(initialValue: draft.rules)
    }

    private var editedID: UUID? { target.editedPlaylistID }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editedID == nil ? "New Smart Playlist" : "Edit Smart Playlist")
                .font(.headline)
                .accessibilityIdentifier("smartPlaylistEditorTitle")
            TextField("Smart playlist name", text: $name)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("smartPlaylistNameField")
            Picker("Match", selection: $matchMode) {
                ForEach(SmartPlaylistMatchMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("smartPlaylistMatchModePicker")
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach($rules) { $rule in
                        SmartPlaylistRuleRow(
                            model: model,
                            rule: $rule,
                            canRemove: rules.count > 1,
                            onRemove: { rules.removeAll { $0.id == rule.id } }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(minHeight: 120, maxHeight: 320)
            HStack {
                Button {
                    rules.append(SmartPlaylistRuleDraft())
                } label: {
                    Label("Add Rule", systemImage: "plus")
                }
                .disabled(rules.count >= SmartPlaylistCollection.maximumRules)
                .accessibilityIdentifier("addSmartPlaylistRuleButton")
                Spacer()
                Text(model.smartPlaylistDraftPreviewText(name: name, matchMode: matchMode, rules: rules))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("smartPlaylistPreviewText")
            }
            if let problem = model.smartPlaylistDraftProblemText(name: name, rules: rules, editing: editedID),
               !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || editedID != nil {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("smartPlaylistDraftProblem")
            }
            if let saveError {
                Text(saveError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("smartPlaylistSaveError")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onFinished)
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSaveSmartPlaylistDraft(name: name, rules: rules, editing: editedID))
                    .accessibilityIdentifier("saveSmartPlaylistButton")
            }
        }
        .padding(16)
        .frame(minWidth: 560)
    }

    private func save() {
        if let editedID {
            guard model.updateSmartPlaylist(id: editedID, name: name, matchMode: matchMode, rules: rules) else {
                saveError = model.smartPlaylistErrorText
                return
            }
        } else {
            guard let created = model.createSmartPlaylist(named: name, matchMode: matchMode, rules: rules) else {
                saveError = model.smartPlaylistErrorText
                return
            }
            model.selectSmartPlaylist(id: created)
        }
        onFinished()
    }
}

struct SmartPlaylistRuleRow: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var rule: SmartPlaylistRuleDraft
    let canRemove: Bool
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Picker("Rule", selection: $rule.field) {
                ForEach(SmartPlaylistRuleField.allCases) { field in
                    Text(field.title).tag(field)
                }
            }
            .labelsHidden()
            .frame(width: 150)
            .accessibilityIdentifier("smartPlaylistRuleFieldPicker")
            ruleValue
            Spacer(minLength: 0)
            Button(action: onRemove) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .disabled(!canRemove)
            .help("Remove Rule")
            .accessibilityLabel("Remove Rule")
            .accessibilityIdentifier("removeSmartPlaylistRuleButton")
        }
    }

    @ViewBuilder
    private var ruleValue: some View {
        switch rule.field {
        case .tag, .withoutTag:
            let choices = model.smartPlaylistTagChoices(including: rule.text)
            if choices.isEmpty {
                TextField("Tag name", text: $rule.text)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            } else {
                Picker("Tag", selection: $rule.text) {
                    if rule.text.isEmpty {
                        Text("Choose a tag").tag("")
                    }
                    ForEach(choices, id: \.self) { tag in
                        Text(tag).tag(tag)
                    }
                }
                .labelsHidden()
                .frame(width: 180)
            }
        case .show, .title:
            Picker("Comparison", selection: $rule.comparison) {
                ForEach(SmartPlaylistTextComparison.allCases) { comparison in
                    Text(comparison.title).tag(comparison)
                }
            }
            .labelsHidden()
            .frame(width: 140)
            TextField(rule.field == .show ? "Show or artist" : "Title text", text: $rule.text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
        case .minimumRating:
            Picker("Stars", selection: $rule.minimumStars) {
                ForEach(TrackRatingLog.starChoices, id: \.self) { stars in
                    Text(stars == 1 ? "1 star" : "\(stars) stars").tag(stars)
                }
            }
            .labelsHidden()
            .frame(width: 120)
        case .listeningStatus:
            Picker("Status", selection: $rule.status) {
                ForEach(ListeningStatus.allCases) { status in
                    Text(status.title).tag(status)
                }
            }
            .labelsHidden()
            .frame(width: 140)
        case .duration:
            TextField("Shortest", text: $rule.minimumMinutesText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
            Text("to")
                .foregroundStyle(.secondary)
            TextField("Longest", text: $rule.maximumMinutesText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
            Text("min")
                .foregroundStyle(.secondary)
        case .kind:
            Picker("Kind", selection: $rule.kind) {
                Text("Podcasts").tag(MediaKind.podcast)
                Text("Music").tag(MediaKind.music)
            }
            .labelsHidden()
            .frame(width: 120)
        case .favorite:
            Picker("Favorite", selection: $rule.flag) {
                Text("Is a favorite").tag(true)
                Text("Is not a favorite").tag(false)
            }
            .labelsHidden()
            .frame(width: 160)
        case .hasNote:
            Picker("Note", selection: $rule.flag) {
                Text("Has a note").tag(true)
                Text("Has no note").tag(false)
            }
            .labelsHidden()
            .frame(width: 150)
        case .unrated:
            EmptyView()
        }
    }
}
