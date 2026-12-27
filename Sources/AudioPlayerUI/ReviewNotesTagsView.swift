import SwiftUI
import AudioPlayerCore

struct ReviewNotesTagFilterBar: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel

    @State private var renaming: String?
    @State private var newName = ""
    @State private var deleting: String?
    @State private var deletionPreview: ReviewDeletionModel?

    var body: some View {
        let summaries = library.tagSummaries
        let untagged = replay.saved.notesLibraryEntries().filter { $0.clip.clipTags.isEmpty }.count
        let missing = library.query.tags.filter { tag in !summaries.contains(where: { $0.name == tag }) }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("Tags", systemImage: "tag").font(.subheadline.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chip("All", active: library.query.tags.isEmpty && !library.query.untaggedOnly && library.query.removedTags.isEmpty) {
                            library.clearTagFilters()
                        }
                        ForEach(summaries) { summary in
                            chip("#\(summary.name) (\(summary.count))", active: library.query.tags.contains(summary.name)) {
                                library.toggleTagFilter(summary.name)
                            }
                            .contextMenu {
                                Button("Play All Clips with This Tag") {
                                    _ = library.createPlaylist(fromTag: summary.name, play: true)
                                }
                                .disabled(!library.canChange)
                                Button("Create Playlist from This Tag") {
                                    _ = library.createPlaylist(fromTag: summary.name)
                                }
                                .disabled(!library.canChange)
                                Divider()
                                Button("Rename or Merge Tag…") {
                                    renaming = summary.name
                                    newName = summary.name
                                }
                                .disabled(!library.canChange)
                                Button("Remove Tag from All Clips…", role: .destructive) {
                                    requestDeletion(summary.name)
                                }
                                .disabled(!library.canChange)
                            }
                            .accessibilityIdentifier("reviewNotesTagFilter-" + summary.name)
                        }
                        ForEach(missing, id: \.self) { tag in
                            chip("#\(tag) (0)", active: true) {
                                library.toggleTagFilter(tag)
                            }
                        }
                        if untagged > 0 || library.query.untaggedOnly {
                            chip("Untagged (\(untagged))", active: library.query.untaggedOnly) {
                                library.toggleUntaggedFilter()
                            }
                        }
                    }
                }
                if replay.saved.hasUnnormalizedClipTags {
                    Button("Normalize Tags") { _ = library.normalizeTags() }
                        .disabled(!library.canChange)
                }
                Button {
                    _ = library.undoChange()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .help("Undo")
                .accessibilityLabel("Undo")
                .disabled(!library.canChange || replay.undoStack.isEmpty)
                .accessibilityIdentifier("reviewNotesUndoButton")
                Button {
                    _ = library.redoChange()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .help("Redo")
                .accessibilityLabel("Redo")
                .disabled(!library.canChange || replay.redoStack.isEmpty)
                .accessibilityIdentifier("reviewNotesRedoButton")
            }
            if summaries.isEmpty {
                Text("Select clips to add tags, then use the tags to filter and listen to them together.")
                    .font(.caption2).foregroundColor(.secondary)
            }
            if !library.query.tags.isEmpty {
                HStack {
                    if library.query.tags.count > 1 {
                        Picker("Tag Matching", selection: $library.query.tagMatch) {
                            ForEach(ReviewTagMatch.allCases) { match in
                                Text(match.rawValue).tag(match)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 160)
                    }
                    if library.query.tags.count == 1, let tag = library.query.tags.first,
                       summaries.contains(where: { $0.name == tag }) {
                        Button {
                            _ = library.createPlaylist(fromTag: tag, play: true)
                        } label: {
                            Label("Play All #\(tag)", systemImage: "play.fill")
                        }
                        .disabled(!library.canChange)
                        .accessibilityIdentifier("reviewNotesPlayTagButton")
                        Button("New Playlist from #\(tag)") {
                            _ = library.createPlaylist(fromTag: tag)
                        }
                        .disabled(!library.canChange)
                        Button("Rename #\(tag)…") {
                            renaming = tag
                            newName = tag
                        }
                        .disabled(!library.canChange)
                        Button("Remove #\(tag)…") { requestDeletion(tag) }
                            .disabled(!library.canChange)
                    }
                    Spacer()
                }
            }
            if let renaming {
                HStack {
                    Text("Rename #\(renaming)")
                    TextField("New tag name", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { saveRename(renaming) }
                    Button("Cancel") { self.renaming = nil }
                    Button("Rename") { saveRename(renaming) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!library.canChange || (try? ReviewClipTags.normalize(newName)) == nil)
                }
                Text("Using an existing tag name merges the two tags across all review playlists.")
                    .font(.caption2).foregroundColor(.secondary)
            }
            if replay.isPlaying {
                HStack {
                    Label("Playing \(replay.currentClip?.title ?? "review playlist")", systemImage: "waveform")
                        .font(.caption).foregroundColor(.secondary)
                    Button("Pause") { replay.pause() }
                    Spacer()
                }
            }
        }
        .controlSize(.small)
        .alert(
            "Remove tag from all clips?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { tag in
            Button("Remove Tag", role: .destructive) {
                _ = library.deleteTag(tag)
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { tag in
            Text("This removes #\(tag) from every clip. The clips themselves will stay.")
        }
        .sheet(item: $deletionPreview) { deletion in
            ReviewDeletionView(model: deletion) { deletionPreview = nil }
        }
    }

    private func requestDeletion(_ tag: String) {
        if replay.saved.smartCollectionsAffected(by: .tag(tag)).isEmpty {
            deleting = tag
        } else {
            deletionPreview = library.makeTagDeletionPreview(tag)
        }
    }

    private func saveRename(_ old: String) {
        if library.renameTag(old, to: newName) {
            renaming = nil
            newName = ""
        }
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .foregroundColor(active ? .white : .primary)
                .background(Capsule().fill(active ? Color.accentColor : Color.secondary.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct ReviewNotesBatchTagBar: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel
    @State private var input = ""

    var body: some View {
        let selected = library.selectedResults
        if !selected.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("Tags separated by commas", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { add() }
                        .accessibilityIdentifier("reviewNotesBatchTagField")
                    Button("Add to \(selected.count) Selected") { add() }
                        .disabled(!library.canChange || (try? ReviewClipTags.parse(input)) == nil)
                        .accessibilityIdentifier("reviewNotesBatchAddTagsButton")
                    Menu("Add Existing") {
                        ForEach(library.tagSummaries) { summary in
                            Button("#" + summary.name) {
                                _ = library.changeSelectedTags(.add([summary.name]))
                            }
                        }
                    }
                    .fixedSize()
                    .disabled(!library.canChange || library.tagSummaries.isEmpty)
                    Menu("Remove Tags") {
                        ForEach(library.selectedTags, id: \.self) { tag in
                            Button("#" + tag) {
                                _ = library.changeSelectedTags(.remove([tag]))
                            }
                        }
                        Divider()
                        Button("Remove All Tags from Selected Clips", role: .destructive) {
                            _ = library.changeSelectedTags(.replace([]))
                        }
                    }
                    .fixedSize()
                    .disabled(!library.canChange || library.selectedTags.isEmpty)
                }
                HStack {
                    let tagged = selected.filter { !$0.clip.clipTags.isEmpty }.count
                    Button {
                        _ = library.createPlaylistFromSelectedTaggedClips(play: true)
                    } label: {
                        Label("Play Selected Tagged Clips", systemImage: "play.fill")
                    }
                    .disabled(!library.canChange || tagged == 0)
                    .accessibilityIdentifier("reviewNotesPlaySelectedTagsButton")
                    Button("New Playlist from Selected Tagged Clips") {
                        _ = library.createPlaylistFromSelectedTaggedClips()
                    }
                    .disabled(!library.canChange || tagged == 0)
                    if tagged < selected.count {
                        Text("\(selected.count - tagged) selected without tags")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                }
            }
            .padding(8)
            .background(Color.accentColor.opacity(0.06))
            .cornerRadius(8)
            .controlSize(.small)
        }
    }

    private func add() {
        if library.addTags(input) { input = "" }
    }
}

struct ReviewNotesClipTagsView: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel
    let entry: ReviewNotesLibraryEntry
    @State private var editing = false
    @State private var input = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(entry.clip.clipTags, id: \.self) { tag in
                            HStack(spacing: 3) {
                                Button("#" + tag) {
                                    if !library.query.tags.contains(tag) {
                                        library.toggleTagFilter(tag)
                                    }
                                }
                                .buttonStyle(.plain)
                                .help("Filter by this tag")
                                Button {
                                    _ = library.changeTags(.remove([tag]), at: [entry.id])
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                                }
                                .buttonStyle(.plain)
                                .disabled(!library.canChange)
                                .accessibilityLabel("Remove tag \(tag) from \(entry.clip.title)")
                            }
                            .font(.caption)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                        }
                    }
                }
                .frame(height: entry.clip.clipTags.isEmpty ? 0 : 22)
                .frame(maxWidth: entry.clip.clipTags.isEmpty ? 0 : .infinity, alignment: .leading)
                Button(entry.clip.clipTags.isEmpty ? "Add Tags…" : "Edit Tags…") {
                    input = entry.clip.clipTags.joined(separator: ", ")
                    editing.toggle()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .disabled(!library.canChange)
                if entry.clip.clipTags.isEmpty { Spacer() }
            }
            if editing {
                HStack {
                    TextField("Tags separated by commas", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { save() }
                    Button("Cancel") { editing = false }
                    Button("Save Tags") { save() }
                        .disabled(!library.canChange)
                }
            }
        }
        .controlSize(.small)
    }

    private func save() {
        if library.replaceTags(input, for: entry.id) {
            editing = false
        }
    }
}
