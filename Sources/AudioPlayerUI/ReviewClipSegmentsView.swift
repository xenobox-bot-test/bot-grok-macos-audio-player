import SwiftUI
import AudioPlayerCore

struct ReviewClipSegmentsView: View {
    @ObservedObject var replay: ReviewReplayModel
    @StateObject private var model: ReviewClipSegmentsModel
    let onClose: () -> Void

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewClipSegmentsModel(replay: replay, library: library))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Edit and Split Clips", systemImage: "scissors").font(.title3.bold())
                    Text("Adjust clip boundaries or divide long clips while keeping their notes, tags, and memory cues.")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("Undo") { model.undo() }
                    .disabled(!model.canModify || replay.undoStack.isEmpty)
                Button("Redo") { model.redo() }
                    .disabled(!model.canModify || replay.redoStack.isEmpty)
                Button("Done") { onClose() }
            }
            if let error = model.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { model.dismissError() }
                }
            }
            if let status = model.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
            HSplitView {
                clipList.frame(minWidth: 220, idealWidth: 260, maxWidth: 320)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        editor
                        Divider()
                        presetPanel
                        Divider()
                        previewPanel
                    }
                    .padding(.leading, 10)
                }
                .frame(minWidth: 460)
            }
        }
        .padding()
        .frame(minWidth: 800, minHeight: 600)
    }

    private var clipList: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search clips", text: $model.search).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if model.entries.isEmpty {
                        Text("No clips found").foregroundColor(.secondary)
                    }
                    ForEach(model.entries) { entry in
                        Button {
                            model.select(entry.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.clip.title).font(.subheadline.bold()).lineLimit(2)
                                Text(entry.playlistTitle + " / " + entry.clip.source.episodeTitle)
                                    .font(.caption).foregroundColor(.secondary).lineLimit(1)
                                Text(ReviewReplayTime.format(entry.clip.start) + " to " + ReviewReplayTime.format(entry.clip.end))
                                    .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                            .background(model.location == entry.id ? Color.accentColor.opacity(0.15) : Color.clear)
                            .cornerRadius(5)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Apply To", selection: $model.batch) {
                Text("One Clip").tag(false)
                Text("Library Selection or Results").tag(true)
            }
            .pickerStyle(.segmented)
            if model.batch {
                Text("\(model.batchEntries.count) clips from the review notes library will be checked.")
                    .font(.callout)
                expansionControls
            } else if let clip = model.clip {
                HStack {
                    Text(clip.title).font(.headline)
                    Spacer()
                    Button(replay.isPlaying && replay.currentClip?.id == clip.id ? "Pause" : "Play Clip") {
                        model.playSelected()
                    }
                }
                HStack {
                    TextField("Start", text: $model.startText).textFieldStyle(.roundedBorder)
                    Button("Use Player Position") { model.useCurrentPosition(asStart: true) }
                    Text("to")
                    TextField("End", text: $model.endText).textFieldStyle(.roundedBorder)
                    Button("Use Player Position") { model.useCurrentPosition(asStart: false) }
                }
            } else {
                Text("Choose a clip to edit.").foregroundColor(.secondary)
            }
            Picker("Split", selection: $model.mode) {
                ForEach(ReviewSegmentMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            switch model.mode {
            case .single:
                EmptyView()
            case .equal:
                Stepper("Number of parts: \(model.parts)", value: $model.parts, in: 2...20)
            case .maximumDuration:
                HStack {
                    Text("Maximum duration")
                    TextField("Seconds", value: $model.maximumSeconds, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 90)
                    Text("seconds")
                }
            case .custom:
                TextField("Split points, separated by commas (for example 0:30, 0:45)", text: $model.splitText)
                    .textFieldStyle(.roundedBorder)
            }
            Toggle("Copy the existing recall schedule to changed clips", isOn: $model.preserveRecall)
            Button("Preview Changes") { _ = model.makePreview() }
                .disabled(replay.loadFailed)
        }
    }

    private var expansionControls: some View {
        HStack {
            Text("Add before")
            TextField("Seconds", value: $model.expandBefore, format: .number)
                .textFieldStyle(.roundedBorder).frame(width: 70)
            Text("seconds, after")
            TextField("Seconds", value: $model.expandAfter, format: .number)
                .textFieldStyle(.roundedBorder).frame(width: 70)
            Text("seconds")
        }
    }

    private var presetPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Saved Presets").font(.headline)
            if !model.batch { expansionControls }
            HStack {
                TextField("Preset name", text: $model.presetName).textFieldStyle(.roundedBorder)
                Button("Save New Preset") { _ = model.savePreset() }
                    .disabled(!model.canModify || model.mode == .custom)
                if let id = model.selectedPresetID, model.presets.contains(where: { $0.id == id }) {
                    Button("Update Preset") { _ = model.savePreset(updateExisting: true) }
                        .disabled(!model.canModify || model.mode == .custom)
                }
            }
            ForEach(model.presets) { preset in
                HStack {
                    VStack(alignment: .leading) {
                        Text(preset.name)
                        Text(preset.mode.rawValue).font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Load") { _ = model.loadPreset(preset.id) }
                    Button("Delete", role: .destructive) { _ = model.deletePreset(preset.id) }
                        .disabled(!model.canModify)
                }
            }
        }
    }

    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Preview").font(.headline)
            if let preview = model.preview {
                ForEach(preview.changes) { change in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(change.original.title).font(.subheadline.bold())
                        ForEach(change.segments) { segment in
                            HStack {
                                Text(segment.title).lineLimit(1)
                                Spacer()
                                Text(ReviewReplayTime.format(segment.start) + " to " + ReviewReplayTime.format(segment.end))
                                    .monospacedDigit()
                                Text(ReviewReplayTime.format(segment.duration)).foregroundColor(.secondary)
                            }
                            .font(.caption)
                        }
                    }
                    .padding(8)
                    .background(Color.secondary.opacity(0.05))
                    .cornerRadius(6)
                }
                if preview.unchanged > 0 {
                    Text("\(preview.unchanged) unchanged clips").font(.caption).foregroundColor(.secondary)
                }
                Text("Changed clips restart from the beginning. Applying stops review playback.")
                    .font(.caption).foregroundColor(.secondary)
                Button("Apply Changes") { _ = model.apply() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canModify || preview.changes.isEmpty)
            } else {
                Text("Preview the clip boundaries and segments before saving.")
                    .foregroundColor(.secondary)
            }
        }
    }
}
