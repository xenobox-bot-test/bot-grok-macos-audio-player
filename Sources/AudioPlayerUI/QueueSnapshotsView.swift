import SwiftUI
import AudioPlayerCore

public struct QueueSnapshotsView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var draftName = ""
    @State private var draftNote = ""
    @State private var editingSnapshotID: UUID?
    @State private var editName = ""
    @State private var editNote = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Queue Snapshots")
                        .font(.title2.bold())
                    Text("Save your Up Next queue and listening position to switch back anytime")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeQueueSnapshotsButton")
            }

            if let warning = model.queueSnapshotRecoveryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissQueueSnapshotRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("queueSnapshotRecoveryBanner")
            }

            GroupBox("Save Current Queue") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("Snapshot name (e.g. Commute Mix)", text: $draftName)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityIdentifier("queueSnapshotNameField")
                        Button("Save Queue") {
                            if model.captureQueueSnapshot(name: draftName, note: draftNote) != nil {
                                draftName = ""
                                draftNote = ""
                            }
                        }
                        .disabled(!model.canCaptureQueueSnapshot)
                        .accessibilityIdentifier("saveQueueSnapshotButton")
                    }
                    TextField("Optional note", text: $draftNote)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("queueSnapshotNoteField")
                }
                .padding(.top, 4)
            }

            if let error = model.queueSnapshotErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("queueSnapshotErrorText")
            } else if let status = model.queueSnapshotStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("queueSnapshotStatusText")
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Filter snapshots by name, note, or track", text: $model.queueSnapshotSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("queueSnapshotSearchField")
                if !model.queueSnapshotSearchText.isEmpty {
                    Button("Clear") { model.queueSnapshotSearchText = "" }
                        .buttonStyle(.borderless)
                }
            }

            if model.visibleQueueSnapshots.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "tray.2")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(model.queueSnapshots.isEmpty ? "No queue snapshots saved yet" : "No snapshots match your search")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                List(model.visibleQueueSnapshots) { snapshot in
                    VStack(alignment: .leading, spacing: 6) {
                        if editingSnapshotID == snapshot.id {
                            HStack(spacing: 8) {
                                TextField("Snapshot name", text: $editName)
                                    .textFieldStyle(.roundedBorder)
                                Button("Save") {
                                    if model.updateQueueSnapshot(id: snapshot.id, name: editName, note: editNote) {
                                        editingSnapshotID = nil
                                    }
                                }
                                Button("Cancel") {
                                    editingSnapshotID = nil
                                }
                            }
                            TextField("Optional note", text: $editNote)
                                .textFieldStyle(.roundedBorder)
                        } else {
                            HStack(alignment: .firstTextBaseline) {
                                Text(snapshot.name)
                                    .font(.headline)
                                Spacer()
                                Text(model.queueSnapshotSummaryText(for: snapshot))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if !snapshot.note.isEmpty {
                                Text(snapshot.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 8) {
                                Button("Restore") {
                                    _ = model.restoreQueueSnapshot(id: snapshot.id, mode: .replaceQueue)
                                }
                                .accessibilityIdentifier("restoreQueueSnapshotButton")
                                Button("Append") {
                                    _ = model.restoreQueueSnapshot(id: snapshot.id, mode: .appendToQueue)
                                }
                                .accessibilityIdentifier("appendQueueSnapshotButton")
                                Button("Rename") {
                                    editingSnapshotID = snapshot.id
                                    editName = snapshot.name
                                    editNote = snapshot.note
                                }
                                Button("Copy") {
                                    _ = model.copyQueueSnapshotSummary(id: snapshot.id)
                                }
                                Spacer()
                                Button("Delete", role: .destructive) {
                                    _ = model.deleteQueueSnapshot(id: snapshot.id)
                                }
                                .accessibilityIdentifier("deleteQueueSnapshotButton")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset)
            }
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 460)
        .accessibilityIdentifier("queueSnapshotsSheet")
    }
}
