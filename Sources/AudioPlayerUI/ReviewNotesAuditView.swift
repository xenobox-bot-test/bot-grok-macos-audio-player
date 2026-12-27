import SwiftUI
import AudioPlayerCore

struct ReviewNotesAuditView: View {
    @ObservedObject var replay: ReviewReplayModel
    @StateObject private var model: ReviewNotesAuditModel
    let onClose: () -> Void

    @State private var showingSettings = false

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewNotesAuditModel(replay: replay, library: library))
    }

    var body: some View {
        let report = model.report
        let findings = model.filteredFindings
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Library Audit & Health", systemImage: "checkmark.shield")
                        .font(.title3.bold())
                    Text("Find clips missing notes, cues, tags, or ratings and fix them in bulk.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Toggle("Filtered Results Only", isOn: $model.scopeToFilteredResults)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                Button(showingSettings ? "Hide Settings" : "Settings") {
                    showingSettings.toggle()
                }
                Button("Done") { onClose() }
            }

            summaryCards(report)

            if showingSettings {
                settingsPanel
            }

            if let error = model.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { model.dismissError() }
                }
                .font(.caption)
            }
            if let status = model.statusText {
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityIdentifier("reviewNotesAuditStatus")
            }

            kindFilterBar(report)

            remediationBar(findings)

            if findings.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.largeTitle)
                        .foregroundColor(.green)
                    Text(report.totalClips == 0
                         ? "No review clips to audit yet."
                         : "No matching audit issues found.")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(findings) { finding in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: finding.severity == .warning ? "exclamationmark.triangle.fill" : "lightbulb.fill")
                            .foregroundColor(finding.severity == .warning ? .orange : .blue)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(finding.clipTitle).font(.headline)
                                Spacer()
                                Text(finding.kind.rawValue)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.15))
                                    .clipShape(Capsule())
                            }
                            Text("\(finding.episodeTitle) | \(finding.playlistTitle)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(finding.detail)
                                .font(.callout)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding()
        .frame(minWidth: 760, minHeight: 560)
    }

    private func summaryCards(_ report: ReviewAuditReport) -> some View {
        HStack(spacing: 10) {
            metricCard(title: "Health Score", value: "\(report.healthScore)%", tint: report.healthScore >= 80 ? .green : .orange)
            metricCard(title: "Healthy Clips", value: "\(report.healthyClips) / \(report.totalClips)", tint: .primary)
            metricCard(title: "Warnings", value: "\(report.warningCount)", tint: .orange)
            metricCard(title: "Suggestions", value: "\(report.suggestionCount)", tint: .blue)
        }
    }

    private func metricCard(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title3.bold()).foregroundColor(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func kindFilterBar(_ report: ReviewAuditReport) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                filterChip("All (\(report.findings.count))", active: model.selectedKind == nil) {
                    model.selectedKind = nil
                }
                ForEach(report.summaries) { summary in
                    if model.draftPreferences.isEnabled(summary.kind) {
                        filterChip("\(summary.kind.rawValue) (\(summary.count))", active: model.selectedKind == summary.kind) {
                            model.selectedKind = summary.kind
                        }
                    }
                }
            }
        }
    }

    private func filterChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .tint(active ? .accentColor : .secondary)
            .controlSize(.small)
    }

    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Stepper("Min length: \(model.minimumClipSeconds)s", value: $model.minimumClipSeconds, in: ReviewAuditPreferences.minimumSecondsRange)
                Stepper("Max length: \(model.maximumClipSeconds)s", value: $model.maximumClipSeconds, in: ReviewAuditPreferences.maximumSecondsRange, step: 15)
                Spacer()
                Button("Reset Defaults") { _ = model.resetPreferences() }
                    .disabled(!model.canModify)
                Button("Save Settings") { _ = model.savePreferences() }
                    .disabled(!model.canModify || !model.hasUnsavedPreferenceChanges)
            }
            HStack(spacing: 10) {
                ForEach(ReviewAuditIssueKind.allCases) { kind in
                    Toggle(
                        kind.rawValue,
                        isOn: Binding(
                            get: { !model.disabledKinds.contains(kind) },
                            set: { _ in model.toggleKindEnabled(kind) }
                        )
                    )
                    .toggleStyle(.checkbox)
                }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func remediationBar(_ findings: [ReviewAuditFinding]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button("Select in Library") {
                    model.selectFindingsInLibrary()
                }
                .disabled(findings.isEmpty)

                Stepper("Impact: \(model.defaultImpact)", value: $model.defaultImpact, in: 1...5)
                    .frame(width: 130)
                Button("Rate Unrated") {
                    _ = model.applyDefaultImpactToUnrated()
                }
                .disabled(!model.canModify || findings.isEmpty)

                TextField("Triage tag", text: $model.triageTagInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                Button("Tag Flagged") {
                    _ = model.applyTriageTagToFiltered()
                }
                .disabled(!model.canModify || findings.isEmpty)

                Spacer()

                TextField("Playlist title", text: $model.cleanupPlaylistTitle)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                Button("Create Cleanup Playlist") {
                    _ = model.createCleanupPlaylist()
                }
                .disabled(!model.canModify || findings.isEmpty)
            }
            .controlSize(.small)
        }
    }
}
