import SwiftUI
import AudioPlayerCore

enum TrackTagEditorTarget: Identifiable, Equatable {
    case rename(key: String, name: String)

    var id: String {
        switch self {
        case .rename(let key, _): return "rename-\(key)"
        }
    }

    var name: String {
        switch self {
        case .rename(_, let name): return name
        }
    }
}

struct TrackTagsSidebarSection: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var renameTarget: TrackTagEditorTarget?
    @Binding var tagPendingDeletion: String?

    var body: some View {
        Section("Tags") {
            ForEach(model.trackTagSummaries) { summary in
                Label(model.trackTagSidebarTitle(summary), systemImage: "tag")
                    .tag(LibrarySidebarSelection.trackTag(summary.key))
                    .contextMenu {
                        Button("Rename Tag…") { renameTarget = .rename(key: summary.key, name: summary.name) }
                        Button("Delete Tag", role: .destructive) { tagPendingDeletion = summary.name }
                    }
                    .accessibilityIdentifier("trackTagSidebarRow")
            }
            if !model.hasAnyTrackTags {
                Text("Right-click a track to add tags")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("trackTagsEmptyHint")
            }
            if model.canDeleteAllTrackTags {
                Button(role: .destructive) {
                    model.deleteAllTrackTags()
                } label: {
                    Label("Delete All Tags", systemImage: "trash")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("deleteAllTrackTagsButton")
            }
            if let error = model.trackTagErrorText, model.trackTagEditorTrackID == nil {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("trackTagSidebarError")
            }
        }
    }
}

struct TrackTagRenameForm: View {
    @ObservedObject var model: PlayerViewModel
    let target: TrackTagEditorTarget
    let onFinished: () -> Void
    @State private var nameText: String

    init(model: PlayerViewModel, target: TrackTagEditorTarget, onFinished: @escaping () -> Void) {
        self.model = model
        self.target = target
        self.onFinished = onFinished
        _nameText = State(initialValue: target.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Rename Tag")
                .font(.headline)
            TextField("Tag name", text: $nameText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
                .accessibilityIdentifier("trackTagRenameField")
            if let problem = model.trackTagRenameProblemText(from: target.name, to: nameText) {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let merge = model.trackTagRenameMergeText(from: target.name, to: nameText) {
                Text(merge)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("trackTagRenameMergeText")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onFinished)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canRenameTrackTag(target.name, to: nameText))
            }
        }
        .padding(16)
        .frame(minWidth: 320)
    }

    private func save() {
        guard model.canRenameTrackTag(target.name, to: nameText) else { return }
        model.renameTrackTag(target.name, to: nameText)
        onFinished()
    }
}

public struct TrackTagEditorView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.trackTagEditorTitle)
                .font(.headline)
                .lineLimit(2)
                .accessibilityIdentifier("trackTagEditorTitle")
            if model.trackTagEditorTags.isEmpty {
                Text("No tags yet")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("trackTagEditorEmptyText")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.trackTagEditorTags, id: \.self) { tag in
                        HStack {
                            Label(tag, systemImage: "tag.fill")
                            Spacer()
                            Button {
                                if let trackID = model.trackTagEditorTrackID {
                                    model.removeTrackTag(tag, from: trackID)
                                }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Remove \(tag)")
                            .accessibilityLabel("Remove \(tag)")
                            .accessibilityIdentifier("removeTrackTagButton")
                        }
                    }
                }
            }
            HStack {
                TextField("New tag", text: $model.trackTagDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        model.addTrackTagDraft()
                    }
                    .accessibilityIdentifier("trackTagDraftField")
                Button("Add Tag") {
                    model.addTrackTagDraft()
                }
                .disabled(!model.canAddTrackTagDraft)
                .accessibilityIdentifier("addTrackTagButton")
            }
            if let problem = model.trackTagDraftProblemText {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("trackTagDraftProblem")
            }
            if let error = model.trackTagErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("trackTagEditorError")
            }
            if !model.trackTagEditorSuggestions.isEmpty {
                Text("Other tags")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.trackTagEditorSuggestions) { summary in
                            Button(summary.name) {
                                if let trackID = model.trackTagEditorTrackID {
                                    model.addTrackTag(summary.name, to: trackID)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("trackTagSuggestionButton")
                        }
                    }
                }
            }
            HStack {
                Button("Remove All Tags", role: .destructive) {
                    if let trackID = model.trackTagEditorTrackID {
                        model.removeAllTrackTags(from: trackID)
                    }
                }
                .disabled(!model.canRemoveAllTagsFromEditedTrack)
                .accessibilityIdentifier("removeAllTagsFromTrackButton")
                Spacer()
                Button("Done") {
                    model.dismissTrackTagEditor()
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("trackTagDoneButton")
            }
        }
        .padding(16)
        .frame(minWidth: 380)
    }
}

struct TrackTagsMenu: View {
    @ObservedObject var model: PlayerViewModel
    let trackID: UUID

    var body: some View {
        Menu("Tags") {
            ForEach(model.trackTagSummaries) { summary in
                Button(model.trackTagToggleTitle(summary.name, trackID: trackID)) {
                    model.toggleTrackTag(summary.name, for: trackID)
                }
            }
            if model.hasAnyTrackTags {
                Divider()
            }
            Button("Edit Tags…") { model.presentTrackTagEditor(for: trackID) }
            Button("Remove All Tags", role: .destructive) { model.removeAllTrackTags(from: trackID) }
                .disabled(!model.canRemoveAllTrackTags(from: trackID))
        }
    }
}
