import AppKit
import SwiftUI
import AudioPlayerCore

struct StorageUsageView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Library Storage")
                    .font(.title2)
                Spacer()
                Text(model.storageUsageSummaryText)
                    .foregroundStyle(model.storageUsageReport.isOverBudget ? Color.orange : Color.secondary)
                    .accessibilityIdentifier("storageUsageSummary")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()

            VStack(spacing: 8) {
                HStack {
                    Picker("Section", selection: $model.storageUsageSection) {
                        ForEach(LibraryStorageSection.allCases) { section in
                            Text(section.title).tag(section)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("storageUsageSectionPicker")

                    Button("Rescan") {
                        model.scanStorageUsage()
                    }
                    .accessibilityIdentifier("storageUsageRescanButton")

                    Button("Copy Markdown") {
                        model.copyStorageUsageMarkdown()
                    }
                    .accessibilityIdentifier("storageUsageCopyMarkdownButton")
                }

                HStack {
                    TextField("Search shows or episodes", text: $model.storageUsageSearchText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("storageUsageSearchField")

                    Picker(
                        "Budget",
                        selection: Binding(
                            get: { model.storageUsagePreferences.budgetPreset },
                            set: { model.setStorageBudgetPreset($0) }
                        )
                    ) {
                        ForEach(LibraryStorageBudgetPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    .frame(width: 150)
                    .accessibilityIdentifier("storageUsageBudgetPicker")

                    if model.storageUsageSection == .byShow {
                        Picker(
                            "Sort",
                            selection: Binding(
                                get: { model.storageUsagePreferences.sortOrder },
                                set: { model.setStorageSortOrder($0) }
                            )
                        ) {
                            ForEach(LibraryStorageSortOrder.allCases) { order in
                                Text(order.title).tag(order)
                            }
                        }
                        .frame(width: 150)
                        .accessibilityIdentifier("storageUsageSortPicker")
                    }
                }

                HStack(spacing: 12) {
                    Toggle(
                        "Keep Pinned",
                        isOn: Binding(
                            get: { model.storageUsagePreferences.keepPinnedEpisodes },
                            set: { model.setStorageKeepPinnedEpisodes($0) }
                        )
                    )
                    .accessibilityIdentifier("storageUsageKeepPinnedToggle")

                    Toggle(
                        "Keep Bookmarked",
                        isOn: Binding(
                            get: { model.storageUsagePreferences.keepBookmarkedEpisodes },
                            set: { model.setStorageKeepBookmarkedEpisodes($0) }
                        )
                    )
                    .accessibilityIdentifier("storageUsageKeepBookmarkedToggle")

                    if model.storageUsageSection == .largestEpisodes {
                        Toggle(
                            "\(model.storageUsagePreferences.largeEpisodeThresholdMB) MB+ Only",
                            isOn: $model.storageUsageLargeOnly
                        )
                        .accessibilityIdentifier("storageUsageLargeOnlyToggle")
                    }

                    Spacer()

                    Button("Remove All Reclaimable Played", role: .destructive) {
                        model.removeAllReclaimablePlayedTracks()
                    }
                    .disabled(!model.canRemoveAllReclaimablePlayedTracks)
                    .accessibilityIdentifier("storageUsageRemoveAllReclaimableButton")
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            if let error = model.storageUsageErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("storageUsageError")
            }

            if let status = model.storageUsageStatusText {
                Text(status)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("storageUsageStatus")
            }

            contentList
        }
        .frame(minWidth: 720, minHeight: 500)
    }

    @ViewBuilder
    private var contentList: some View {
        switch model.storageUsageSection {
        case .byShow:
            List(model.visibleStorageUsageShows) { show in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(show.showName)
                            .lineLimit(1)
                        Text("\(show.episodeCount) ep • \(show.playedCount) played • \(LibraryStorageAnalyzer.formatBytes(show.reclaimableBytes)) reclaimable")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(LibraryStorageAnalyzer.formatBytes(show.totalBytes))
                        .monospacedDigit()
                    if !show.reclaimableTrackIDs.isEmpty {
                        Button("Clean Played", role: .destructive) {
                            model.removeReclaimablePlayedTracks(forShowKey: show.showKey)
                        }
                        .controlSize(.small)
                    }
                }
            }
            .accessibilityIdentifier("storageUsageShowsList")

        case .reclaimablePlayed:
            List(model.visibleStorageUsageReclaimableTracks) { entry in
                trackRow(entry)
            }
            .accessibilityIdentifier("storageUsageReclaimableList")

        case .largestEpisodes:
            List(model.visibleStorageUsageLargestTracks) { entry in
                trackRow(entry)
            }
            .accessibilityIdentifier("storageUsageLargestList")
        }
    }

    private func trackRow(_ entry: LibraryStorageTrackEntry) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.title)
                        .lineLimit(1)
                    Text(entry.showName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 8) {
                    Text(entry.status.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let reason = entry.protectionReason {
                        Text("Protected: \(reason)")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if !entry.isFileAvailable {
                        Text("Missing on disk")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            Spacer()
            Text(LibraryStorageAnalyzer.formatBytes(entry.fileSizeBytes))
                .monospacedDigit()
            if entry.isFileAvailable {
                Button("Finder") {
                    model.revealStorageTrackInFinder(trackID: entry.trackID)
                }
                .controlSize(.small)
            }
            Button("Remove", role: .destructive) {
                model.removeStorageTrack(trackID: entry.trackID)
            }
            .disabled(entry.isCurrentlyPlaying)
            .controlSize(.small)
        }
    }
}
