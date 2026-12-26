import SwiftUI
import AudioPlayerCore

public struct RetentionPolicyView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            policyControls
            Divider()
            sectionControls
            contentArea
            footerBar
        }
        .padding(16)
        .frame(minWidth: 720, minHeight: 540)
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Episode Retention Policy")
                    .font(.title2.bold())
                Text(model.retentionSummaryText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Refresh") {
                model.refreshRetentionReport()
            }
            .accessibilityIdentifier("retentionRefreshButton")
            Button("Copy Report") {
                model.copyRetentionMarkdown()
            }
            .accessibilityIdentifier("retentionCopyButton")
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("retentionDoneButton")
        }
    }

    private var policyControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("Episode Cap", selection: Binding(
                    get: { model.retentionPreferences.defaultMaxEpisodes },
                    set: { model.setRetentionDefaultMaxEpisodes($0) }
                )) {
                    ForEach(RetentionMaxEpisodesLimit.allCases) { limit in
                        Text(limit.title).tag(limit)
                    }
                }
                .frame(maxWidth: 230)

                Picker("Played Age", selection: Binding(
                    get: { model.retentionPreferences.defaultPlayedAgeLimit },
                    set: { model.setRetentionDefaultPlayedAgeLimit($0) }
                )) {
                    ForEach(RetentionPlayedAgeLimit.allCases) { limit in
                        Text(limit.title).tag(limit)
                    }
                }
                .frame(maxWidth: 240)

                Picker("Action", selection: Binding(
                    get: { model.retentionPreferences.archiveAction },
                    set: { model.setRetentionArchiveAction($0) }
                )) {
                    ForEach(RetentionArchiveAction.allCases) { action in
                        Text(action.title).tag(action)
                    }
                }
                .frame(maxWidth: 220)
            }

            HStack(spacing: 16) {
                Toggle("Protect Pinned", isOn: Binding(
                    get: { model.retentionPreferences.protectPinned },
                    set: { model.setRetentionProtectPinned($0) }
                ))
                Toggle("Protect Bookmarked", isOn: Binding(
                    get: { model.retentionPreferences.protectBookmarked },
                    set: { model.setRetentionProtectBookmarked($0) }
                ))
                Toggle("Protect 4+ Stars", isOn: Binding(
                    get: { model.retentionPreferences.protectHighRated },
                    set: { model.setRetentionProtectHighRated($0) }
                ))
                Toggle("Protect In Progress", isOn: Binding(
                    get: { model.retentionPreferences.protectInProgress },
                    set: { model.setRetentionProtectInProgress($0) }
                ))
            }
            .toggleStyle(.checkbox)
            .font(.caption)
        }
    }

    private var sectionControls: some View {
        HStack(spacing: 12) {
            Picker("Section", selection: $model.retentionSection) {
                ForEach(RetentionSection.allCases) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)

            TextField("Filter shows or episodes", text: $model.retentionSearchText)
                .textFieldStyle(.roundedBorder)

            if model.retentionSelectedShowKey != nil {
                Button("All Shows") {
                    model.retentionSelectedShowKey = nil
                }
            }
        }
    }

    @ViewBuilder
    private var contentArea: some View {
        switch model.retentionSection {
        case .preview:
            candidatesList
        case .showRules:
            showRulesList
        case .protectedEpisodes:
            protectedList
        }
    }

    private var candidatesList: some View {
        Group {
            if model.visibleRetentionCandidates.isEmpty {
                VStack(spacing: 6) {
                    Text("No episodes match the current retention rules.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.visibleRetentionCandidates) { candidate in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(candidate.title)
                                .font(.body.weight(.medium))
                            Text("\(candidate.showName) — \(candidate.reasonText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(LibraryShowGrouping.durationText(candidate.duration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button(model.retentionPreferences.archiveAction == .hideFromLibrary ? "Hide" : "Remove") {
                            model.applyRetentionToCandidate(trackID: candidate.trackID)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var showRulesList: some View {
        List(model.visibleRetentionShows) { show in
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(show.showName)
                            .font(.body.weight(.medium))
                        if show.isExempt {
                            Text("Exempt")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15))
                                .clipShape(Capsule())
                        } else if show.hasCustomRule {
                            Text("Custom")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.15))
                                .clipShape(Capsule())
                        }
                    }
                    Text("\(show.candidateCount) of \(show.totalEpisodes) ready (\(show.protectedCount) protected)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Cap", selection: Binding(
                    get: { show.effectiveMaxEpisodes },
                    set: { newCap in
                        model.setShowRetentionRule(
                            showKey: show.showKey,
                            showName: show.showName,
                            maxEpisodes: newCap,
                            playedAgeLimit: show.effectivePlayedAgeLimit,
                            exemptFromGlobalPolicy: false
                        )
                    }
                )) {
                    ForEach(RetentionMaxEpisodesLimit.allCases) { limit in
                        Text(limit.title).tag(limit)
                    }
                }
                .labelsHidden()
                .frame(width: 145)

                Button(show.isExempt ? "Use Default" : "Keep All") {
                    if show.isExempt {
                        model.clearShowRetentionRule(showKey: show.showKey)
                    } else {
                        model.setShowRetentionRule(
                            showKey: show.showKey,
                            showName: show.showName,
                            maxEpisodes: .unlimited,
                            playedAgeLimit: .never,
                            exemptFromGlobalPolicy: true
                        )
                    }
                }

                if show.candidateCount > 0 {
                    Button("Apply") {
                        model.applyRetentionPolicyForShow(showKey: show.showKey)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var protectedList: some View {
        Group {
            if model.visibleRetentionProtectedEntries.isEmpty {
                VStack(spacing: 6) {
                    Text("No episodes are currently protected from retention rules.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.visibleRetentionProtectedEntries) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title)
                                .font(.body.weight(.medium))
                            Text("\(entry.showName) — Protected: \(entry.reasonSummary)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(entry.wouldHaveMatchedReason.shortTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var footerBar: some View {
        HStack {
            if let errorText = model.retentionErrorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let statusText = model.retentionStatusText {
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.canUndoLastHiddenRetentionBatch {
                Button("Undo Last Hide") {
                    model.undoLastHiddenRetentionBatch()
                }
                .accessibilityIdentifier("retentionUndoButton")
            }
            Button(model.retentionPreferences.archiveAction == .hideFromLibrary ? "Hide All Matching" : "Remove All Matching") {
                model.applyRetentionPolicyToAll()
            }
            .disabled(!model.canApplyRetentionPolicyToAll)
            .accessibilityIdentifier("retentionApplyAllButton")
        }
    }
}
