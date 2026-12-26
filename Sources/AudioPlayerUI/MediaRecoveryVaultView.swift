import SwiftUI
import AudioPlayerCore

public struct MediaRecoveryVaultView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    @State private var selectedQuarantinedTrackID: UUID?
    @State private var searchFolderPath: String = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar

            if let errorText = model.mediaRecoveryErrorText {
                Text(errorText)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(6)
            }

            if let statusText = model.mediaRecoveryStatusText {
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 14) {
                leftColumn
                    .frame(width: 360)
                rightColumn
            }
        }
        .padding(18)
        .frame(minWidth: 860, minHeight: 620)
        .onAppear {
            if searchFolderPath.isEmpty {
                searchFolderPath = model.mediaRecoveryPreferences.lastSearchFolderPath ?? ""
            }
            if selectedQuarantinedTrackID == nil {
                selectedQuarantinedTrackID = model.mediaRecoveryPreferences.quarantinedRecords.first?.trackID
            }
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Corrupt Media Quarantine & Recovery Vault")
                    .font(.title2.bold())
                Text("Verify binary audio headers, quarantine broken tracks without losing notes, and relink verified backups.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Auto-Hide on Quarantine", isOn: Binding(
                get: { model.mediaRecoveryPreferences.autoHideOnQuarantine },
                set: { model.setMediaRecoveryAutoHide($0) }
            ))
            .font(.caption)
            Button("Rescan Headers") {
                model.scanMediaRecoveryVault()
            }
            Button("Undo Quarantine") {
                model.undoLastMediaQuarantine()
            }
            .disabled(model.mediaRecoveryPreferences.quarantinedRecords.isEmpty)
            Button("Done") { onClose() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox("Header Scan Findings (\(model.mediaRecoveryFindings.count))") {
                if model.mediaRecoveryFindings.isEmpty {
                    Text("All library audio files passed binary header verification.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(model.mediaRecoveryFindings) { finding in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(finding.trackTitle)
                                            .font(.subheadline.weight(.medium))
                                        Text("\(finding.reason.displayName) — \(finding.detail)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if finding.isQuarantined {
                                        Text("Quarantined")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    } else {
                                        Button("Quarantine") {
                                            if model.quarantineMediaTrack(
                                                trackID: finding.trackID,
                                                reason: finding.reason,
                                                detail: finding.detail
                                            ) {
                                                selectedQuarantinedTrackID = finding.trackID
                                            }
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                }
                                .padding(6)
                                .background(Color.secondary.opacity(0.06))
                                .cornerRadius(6)
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                }
            }

            GroupBox("Quarantine Vault (\(model.mediaRecoveryPreferences.quarantinedRecords.count))") {
                if model.mediaRecoveryPreferences.quarantinedRecords.isEmpty {
                    Text("No quarantined tracks.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(model.mediaRecoveryPreferences.quarantinedRecords) { record in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(record.trackTitle)
                                            .font(.subheadline.weight(.medium))
                                        Text(record.reason.displayName)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Restore") {
                                        model.restoreQuarantinedMediaTrack(trackID: record.trackID)
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                                    Button("Purge", role: .destructive) {
                                        model.purgeQuarantinedMediaRecord(trackID: record.trackID)
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                                }
                                .padding(6)
                                .background(selectedQuarantinedTrackID == record.trackID ? Color.accentColor.opacity(0.14) : Color.clear)
                                .cornerRadius(6)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedQuarantinedTrackID = record.trackID
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
            }
        }
    }

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox("Relink Replacement Scanner") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("Backup folder path (e.g. /Users/you/PodcastsBackup)", text: $searchFolderPath)
                            .textFieldStyle(.roundedBorder)
                        Button("Find Candidates") {
                            if let targetID = selectedQuarantinedTrackID {
                                model.scanRelinkCandidates(
                                    forQuarantinedTrackID: targetID,
                                    in: URL(fileURLWithPath: searchFolderPath)
                                )
                            }
                        }
                        .disabled(selectedQuarantinedTrackID == nil || searchFolderPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if model.mediaRecoveryCandidates.isEmpty {
                        Text("Select a quarantined track and scan a backup folder for header-verified replacement files.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(model.mediaRecoveryCandidates) { candidate in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(candidate.fileName) (\(candidate.confidenceScore)%)")
                                                .font(.subheadline.weight(.medium))
                                            Text("\(candidate.formatName) • \(candidate.matchReason)")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button("Verify & Relink") {
                                            if let targetID = selectedQuarantinedTrackID {
                                                model.applyRelinkReplacement(
                                                    trackID: targetID,
                                                    replacementURL: candidate.url
                                                )
                                            }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                    }
                                    .padding(6)
                                    .background(Color.secondary.opacity(0.06))
                                    .cornerRadius(6)
                                }
                            }
                        }
                        .frame(maxHeight: 200)
                    }
                }
                .padding(.vertical, 4)
            }

            GroupBox("Recovery Audit Log (\(model.mediaRecoveryPreferences.auditLog.count))") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Spacer()
                        Button("Copy Audit Markdown") {
                            model.copyMediaRecoveryAuditMarkdown()
                        }
                        .controlSize(.small)
                        .disabled(model.mediaRecoveryPreferences.auditLog.isEmpty)
                    }
                    if model.mediaRecoveryPreferences.auditLog.isEmpty {
                        Text("No recovery actions recorded yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(model.mediaRecoveryPreferences.auditLog.prefix(25)) { entry in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text(entry.action.displayName)
                                            .font(.caption2.weight(.semibold))
                                            .frame(width: 78, alignment: .leading)
                                        Text("\(entry.trackTitle): \(entry.detail)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 160)
                    }
                }
            }
        }
    }
}
