import SwiftUI
import AudioPlayerCore

public struct RemovedTracksView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var isConfirmingClear = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Removed Tracks")
                        .font(.title2.weight(.semibold))
                    Text("Find tracks you removed from the queue or library and put them back")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.removedTracksLog.isRecordingEnabled ? "Recording" : "Paused")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.removedTracksLog.isRecordingEnabled ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("removedTracksStateBadge")
            }

            if let warning = model.removedTracksRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissRemovedTracksRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("removedTracksRecoveryWarning")
            }

            HStack {
                TextField("Search removed tracks", text: $model.removedTracksSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("removedTracksSearchField")
                Picker("Source", selection: $model.removedTracksSourceFilter) {
                    Text("All").tag(RemovedTrackSource?.none)
                    ForEach(RemovedTrackSource.allCases) { source in
                        Text(source.title).tag(RemovedTrackSource?.some(source))
                    }
                }
                .frame(width: 150)
                .accessibilityIdentifier("removedTracksSourcePicker")
            }

            if model.visibleRemovedTrackRecords.isEmpty {
                Text(model.removedTrackRecords.isEmpty ? "No removed tracks yet." : "No removed tracks match this search.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
                    .accessibilityIdentifier("removedTracksEmptyText")
            } else {
                List(model.visibleRemovedTrackRecords) { record in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.title)
                            Text(model.removedTrackRowDetail(record))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Restore") { _ = model.restoreRemovedTrack(record.id) }
                            .disabled(model.removedTrackIsPresent(record))
                        Button("Forget") { _ = model.forgetRemovedTrack(record.id) }
                    }
                    .accessibilityIdentifier("removedTrackRow-\(record.id.uuidString)")
                }
                .frame(minHeight: 160, maxHeight: 280)
                .accessibilityIdentifier("removedTracksList")
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Record removed tracks", isOn: Binding(
                    get: { model.removedTracksLog.isRecordingEnabled },
                    set: { _ = model.setRemovedTracksRecordingEnabled($0) }
                ))
                Toggle("Record queue removals", isOn: Binding(
                    get: { model.removedTracksLog.recordsQueueRemovals },
                    set: { _ = model.setRemovedTracksRecordsQueueRemovals($0) }
                ))
                .disabled(!model.removedTracksLog.isRecordingEnabled)
                Toggle("Record library removals", isOn: Binding(
                    get: { model.removedTracksLog.recordsLibraryRemovals },
                    set: { _ = model.setRemovedTracksRecordsLibraryRemovals($0) }
                ))
                .disabled(!model.removedTracksLog.isRecordingEnabled)
                Toggle("Restore to the original position", isOn: Binding(
                    get: { model.removedTracksLog.restoresToOriginalPosition },
                    set: { _ = model.setRemovedTracksRestoresToOriginalPosition($0) }
                ))
                Picker("Keep up to", selection: Binding(
                    get: { model.removedTracksLog.historyLimit },
                    set: { _ = model.setRemovedTracksHistoryLimit($0) }
                )) {
                    ForEach(RemovedTracksLog.historyLimits, id: \.self) { limit in
                        Text("\(limit) tracks").tag(limit)
                    }
                }
                .frame(width: 220)
            }
            .accessibilityIdentifier("removedTracksOptions")

            if let error = model.removedTracksErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("removedTracksError")
            }
            if let status = model.removedTracksStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("removedTracksStatus")
            }

            Divider()

            HStack {
                Text(model.removedTracksSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Restore Last") { _ = model.restoreLastRemovedTrack() }
                    .disabled(!model.canRestoreLastRemovedTrack)
                    .accessibilityIdentifier("removedTracksRestoreLastButton")
                Button("Restore Shown") { _ = model.restoreVisibleRemovedTracks() }
                    .disabled(model.visibleRemovedTrackRecords.isEmpty)
                    .accessibilityIdentifier("removedTracksRestoreShownButton")
                Button("Clear History", role: .destructive) { isConfirmingClear = true }
                    .disabled(!model.canClearRemovedTracks)
                    .accessibilityIdentifier("removedTracksClearButton")
                Button("Reset") { _ = model.resetRemovedTracksSettings() }
                    .accessibilityIdentifier("removedTracksResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("removedTracksDoneButton")
            }
        }
        .padding(20)
        .frame(width: 580)
        .confirmationDialog("Clear the removed tracks history?", isPresented: $isConfirmingClear) {
            Button("Clear History", role: .destructive) { _ = model.clearRemovedTracks() }
            Button("Cancel", role: .cancel) {}
        }
    }
}
