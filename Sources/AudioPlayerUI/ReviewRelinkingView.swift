import SwiftUI
import AudioPlayerCore

struct ReviewRelinkingView: View {
    @ObservedObject var replay: ReviewReplayModel
    @StateObject private var model: ReviewRelinkingModel
    @State private var confirmClear = false
    let onClose: () -> Void

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewRelinkingModel(replay: replay, library: library))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Relink Episodes", systemImage: "link").font(.title3.bold())
                    Text("Connect review clips to a replacement recording and adjust for differences in timing.")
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
                sourcePanel.frame(minWidth: 230, idealWidth: 270, maxWidth: 340)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        targetPanel
                        Divider()
                        previewPanel
                        Divider()
                        historyPanel
                    }
                    .padding(.leading, 10)
                }
                .frame(minWidth: 480)
            }
        }
        .padding()
        .frame(minWidth: 820, minHeight: 620)
        .alert("Clear Relinking History?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { _ = model.clearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your clips will not change, but you will no longer be able to revert relinking from this history.")
        }
    }

    private var sourcePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Episodes in Review Clips").font(.headline)
            Toggle("Only missing or shortened episodes", isOn: $model.unavailableOnly)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if model.sources.isEmpty {
                        Text("No episodes found").foregroundColor(.secondary)
                    }
                    ForEach(model.sources) { source in
                        Button {
                            model.selectSource(source.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    if source.unavailable {
                                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                                    }
                                    Text(source.title).font(.subheadline.bold()).lineLimit(2)
                                }
                                if !source.show.isEmpty {
                                    Text(source.show).font(.caption).foregroundColor(.secondary)
                                }
                                Text("\(source.activeCount) active, \(source.archivedCount) archived")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                            .background(model.sourceID == source.id ? Color.accentColor.opacity(0.15) : Color.clear)
                            .cornerRadius(5)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var targetPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.source.map { "Relink \"" + $0.title + "\"" } ?? "Choose an Episode")
                .font(.headline)
            TextField("Search replacement episodes", text: $model.targetSearch)
                .textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if model.candidates.isEmpty {
                        Text("No replacement episodes found").foregroundColor(.secondary)
                    }
                    ForEach(model.candidates) { candidate in
                        Button {
                            model.selectTarget(candidate.id)
                        } label: {
                            HStack {
                                Image(systemName: model.targetID == candidate.id ? "checkmark.circle.fill" : "circle")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.track.title).lineLimit(1)
                                    Text(candidate.track.url.lastPathComponent)
                                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if candidate.score >= 50 {
                                    Text("Suggested").font(.caption).foregroundColor(.accentColor)
                                }
                                Text(candidate.track.duration > 0 ? ReviewReplayTime.format(candidate.track.duration) : "Unknown duration")
                                    .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                            }
                            .padding(5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 160)
            HStack {
                Text("Time offset")
                TextField("0", text: $model.offsetText)
                    .textFieldStyle(.roundedBorder).frame(width: 90)
                Text("seconds (negative values move clips earlier)")
                    .font(.caption).foregroundColor(.secondary)
            }
            Picker("Clips Outside the Episode", selection: $model.policy) {
                ForEach(ReviewRelinkBoundaryPolicy.allCases) { policy in
                    Text(policy.rawValue).tag(policy)
                }
            }
            HStack {
                Toggle("Include archived clips", isOn: $model.includeArchived)
                Spacer()
                Button("Save as Defaults") { _ = model.savePreferences() }
                    .disabled(!model.canModify)
                Button("Preview") { _ = model.makePreview() }
                    .disabled(model.sourceID == nil || model.targetID == nil || replay.loadFailed)
            }
        }
    }

    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Preview").font(.headline)
            if let preview = model.preview {
                ForEach(preview.changes) { change in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(change.before.title).font(.subheadline.bold())
                            if case .archived = change.location {
                                Text("Archived").font(.caption).foregroundColor(.secondary)
                            }
                            if change.trimmed {
                                Text("Trimmed").font(.caption).foregroundColor(.orange)
                            }
                        }
                        Text(range(change.before) + "  →  " + range(change.after))
                            .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                    }
                }
                ForEach(preview.issues) { issue in
                    Label(issue.title + ": " + issue.message, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundColor(preview.policy == .stop ? .red : .orange)
                }
                if !preview.issues.isEmpty && preview.policy != .stop {
                    Text("Clips listed with warnings will remain linked to the original episode.")
                        .font(.caption).foregroundColor(.secondary)
                }
                Button("Relink \(preview.changes.count) Clips") { _ = model.apply() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canModify || !preview.canApply)
            } else {
                Text("Choose a replacement and preview the changes.").foregroundColor(.secondary)
            }
        }
    }

    private var historyPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Relinking History").font(.headline)
                Spacer()
                Button("Clear History") { confirmClear = true }
                    .disabled(!model.canModify || model.history.isEmpty)
            }
            if model.history.isEmpty {
                Text("No episodes have been relinked.").foregroundColor(.secondary)
            }
            ForEach(model.history) { record in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.sourceTitle + "  →  " + record.targetTitle).lineLimit(2)
                        HStack {
                            Text(record.date, style: .date)
                            Text("\(record.changes.count) clips")
                            Text("Offset: " + String(format: "%g", record.offset) + " s")
                        }
                        .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    if record.reverted {
                        Text("Reverted").font(.caption).foregroundColor(.secondary)
                    } else {
                        Button("Revert") { _ = model.revert(record.id) }
                            .disabled(!model.canModify)
                    }
                }
            }
        }
    }

    private func range(_ clip: ReviewReplayClip) -> String {
        ReviewReplayTime.format(clip.start) + " to " + ReviewReplayTime.format(clip.end)
    }
}
