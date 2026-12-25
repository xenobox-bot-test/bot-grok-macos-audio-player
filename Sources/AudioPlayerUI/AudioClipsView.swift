import SwiftUI
import AudioPlayerCore

struct AudioClipsSidebarSection: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Section("Clips") {
            Label(model.audioClipsSidebarTitle, systemImage: "scissors")
                .tag(LibrarySidebarSelection.audioClips)
                .help("Shows saved clips from every track")
                .accessibilityIdentifier("audioClipsSidebarRow")
        }
    }
}

struct AudioClipMenuContent: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var editorTarget: AudioClipEditorTarget?

    var body: some View {
        Button("Set Clip Start at Current Time") { model.markAudioClipStart() }
            .disabled(!model.canMarkAudioClip)
        Button("Set Clip End at Current Time") { model.markAudioClipEnd() }
            .disabled(!model.canMarkAudioClip || model.audioClipMarkStart == nil)
        Button("Save Marked Clip…") { editorTarget = .saveMarked }
            .disabled(!model.canSaveMarkedAudioClip)
        Button("Clear Clip Marks") { model.clearAudioClipMarks() }
            .disabled(!model.hasAudioClipMarks)
        if let marks = model.audioClipMarksText {
            Divider()
            Text(marks)
        }
        if !model.currentTrackAudioClips.isEmpty {
            Divider()
            Menu("Play Clip from This Track") {
                ForEach(model.currentTrackAudioClips) { clip in
                    Button("\(clip.title) (\(clip.rangeText))") { model.playAudioClip(id: clip.id) }
                }
            }
        }
        Divider()
        Toggle("Repeat Clips", isOn: Binding(
            get: { model.repeatsAudioClips },
            set: { model.setRepeatsAudioClips($0) }
        ))
        if model.activeAudioClipTitle != nil {
            Button("Stop Clip Playback") { model.stopAudioClipPlayback() }
        }
        Button("Show All Clips") { model.selectAudioClipLibrary() }
    }
}

struct AudioClipEditorView: View {
    @ObservedObject var model: PlayerViewModel
    let target: AudioClipEditorTarget
    let onDismiss: () -> Void
    @State private var title = ""
    @State private var startText = ""
    @State private var endText = ""
    @State private var note = ""
    @State private var problem: String?

    private var editingID: UUID? {
        if case .edit(let id) = target { return id }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editingID == nil ? "Save Clip" : "Edit Clip")
                .font(.headline)
            if let trackTitle = editorTrackTitle {
                Text(trackTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextField("Title (optional)", text: $title)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("audioClipTitleField")
            HStack {
                TextField("Start, like 1:23", text: $startText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("audioClipStartField")
                TextField("End, like 2:05", text: $endText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("audioClipEndField")
            }
            Text("Note")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $note)
                .font(.body)
                .frame(minHeight: 70)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                .accessibilityIdentifier("audioClipNoteEditor")
            if let message = problem ?? liveProblem {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("audioClipEditorProblem")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(liveProblem != nil)
                    .accessibilityIdentifier("audioClipEditorSaveButton")
            }
        }
        .padding(20)
        .frame(minWidth: 400)
        .onAppear(perform: loadDraft)
    }

    private var editorTrackTitle: String? {
        if let editingID, let clip = model.audioClip(id: editingID) {
            return model.audioClipTrackTitle(clip)
        }
        return model.currentTrack?.title
    }

    private var liveProblem: String? {
        guard !startText.isEmpty || !endText.isEmpty else { return nil }
        return model.audioClipDraftProblem(startText: startText, endText: endText, title: title, editing: editingID, trackID: nil)
    }

    private func loadDraft() {
        if let editingID, let clip = model.audioClip(id: editingID) {
            title = clip.title
            startText = AudioClipLog.clockWithFraction(clip.start)
            endText = AudioClipLog.clockWithFraction(clip.end)
            note = clip.note ?? ""
        } else {
            startText = model.markedAudioClipStartText
            endText = model.markedAudioClipEndText
        }
    }

    private func save() {
        let saved = model.saveAudioClip(
            startText: startText,
            endText: endText,
            title: title,
            note: note,
            editing: editingID
        )
        if saved != nil {
            onDismiss()
        } else {
            problem = model.audioClipErrorText
        }
    }
}

struct AudioClipLibraryView: View {
    @ObservedObject var model: PlayerViewModel
    @State private var editorTarget: AudioClipEditorTarget?
    @State private var clipPendingDeletion: UUID?

    var body: some View {
        List {
            ForEach(model.visibleAudioClips) { clip in
                AudioClipRowView(model: model, clip: clip, editorTarget: $editorTarget, clipPendingDeletion: $clipPendingDeletion)
            }
        }
        .searchable(text: $model.audioClipSearchText, prompt: "Search clips, notes and tracks")
        .overlay {
            if model.visibleAudioClips.isEmpty {
                Text(model.audioClipLibraryEmptyText)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Text(model.audioClipCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Current Track Only", isOn: $model.audioClipShowsCurrentTrackOnly)
                    .toggleStyle(.button)
                    .accessibilityIdentifier("audioClipCurrentTrackOnlyToggle")
                Picker("Sort", selection: Binding(
                    get: { model.audioClipSortOrder },
                    set: { model.setAudioClipSortOrder($0) }
                )) {
                    ForEach(AudioClipSortOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("audioClipSortPicker")
                Toggle("Repeat Clips", isOn: Binding(
                    get: { model.repeatsAudioClips },
                    set: { model.setRepeatsAudioClips($0) }
                ))
                .toggleStyle(.button)
                .accessibilityIdentifier("audioClipRepeatToggle")
                Spacer()
                Button("Copy Clips") { model.copyVisibleAudioClips() }
                    .disabled(model.visibleAudioClips.isEmpty)
                    .accessibilityIdentifier("copyAudioClipsButton")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
        .safeAreaInset(edge: .bottom) {
            if model.audioClipStatusText != nil || model.audioClipErrorText != nil || model.activeAudioClipTitle != nil {
                HStack {
                    if let active = model.activeAudioClipTitle {
                        Label(active, systemImage: "play.circle")
                            .font(.caption)
                        Button("Stop Clip Playback") { model.stopAudioClipPlayback() }
                    }
                    if let status = model.audioClipStatusText {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("audioClipStatusText")
                        Button {
                            model.clearAudioClipStatus()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.plain)
                    }
                    if let error = model.audioClipErrorText {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("audioClipErrorText")
                        Button {
                            model.clearAudioClipError()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
        .navigationTitle("Clips")
        .sheet(item: $editorTarget) { target in
            AudioClipEditorView(model: model, target: target) { editorTarget = nil }
        }
        .confirmationDialog(
            "Delete this clip?",
            isPresented: Binding(
                get: { clipPendingDeletion != nil },
                set: { if !$0 { clipPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Clip", role: .destructive) {
                if let clipPendingDeletion {
                    model.deleteAudioClip(id: clipPendingDeletion)
                }
                clipPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { clipPendingDeletion = nil }
        }
    }
}

struct AudioClipRowView: View {
    @ObservedObject var model: PlayerViewModel
    let clip: AudioClip
    @Binding var editorTarget: AudioClipEditorTarget?
    @Binding var clipPendingDeletion: UUID?

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.title)
                    .fontWeight(model.activeAudioClipID == clip.id ? .semibold : .regular)
                Text(model.audioClipDetailText(clip))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let note = clip.note {
                    Text(note)
                        .font(.caption)
                        .lineLimit(3)
                }
                if let progress = model.audioClipProgress(for: clip) {
                    ProgressView(value: progress)
                        .accessibilityIdentifier("audioClipProgress")
                }
            }
            Spacer()
            Button {
                model.playAudioClip(id: clip.id)
            } label: {
                Image(systemName: "play.fill")
            }
            .buttonStyle(.borderless)
            .help("Play this clip and pause at its end")
            .accessibilityIdentifier("playAudioClipButton")
            Menu {
                clipActions
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.vertical, 4)
        .contextMenu {
            clipActions
        }
        .accessibilityIdentifier("audioClipRow")
    }

    @ViewBuilder
    private var clipActions: some View {
        Button("Play Clip") { model.playAudioClip(id: clip.id) }
        Button("Edit Clip…") { editorTarget = .edit(clip.id) }
        if model.audioClips(for: clip.trackID).count > 1 {
            Button("Delete All Clips from This Track", role: .destructive) { model.deleteAudioClips(for: clip.trackID) }
        }
        Divider()
        Button("Delete Clip", role: .destructive) { clipPendingDeletion = clip.id }
    }
}
