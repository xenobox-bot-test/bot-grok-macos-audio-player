import SwiftUI
import AudioPlayerCore

struct ReviewDuplicateClipsView: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel
    @StateObject private var model: ReviewDuplicateClipsModel
    let onClose: () -> Void

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.library = library
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewDuplicateClipsModel(replay: replay, library: library))
    }

    var body: some View {
        let clusters = model.visibleClusters
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Duplicate & Overlapping Clips", systemImage: "square.on.square.intersection.dashed")
                        .font(.title3.bold())
                    Text("Find exact duplicates and overlapping clips across review playlists, then merge notes, tags, and memory cues cleanly.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if !replay.undoStack.isEmpty {
                    Button("Undo") { _ = replay.undo() }
                        .disabled(!model.canResolve)
                }
                Button("Done") { onClose() }
            }

            controlsBar

            if let error = model.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { model.dismissError() }
                }
                .font(.callout)
            }

            if let status = model.statusText {
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityIdentifier("reviewDuplicateStatus")
            }

            if clusters.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.title2)
                        .foregroundColor(.secondary)
                    Text("No duplicate or overlapping clips match the current scan settings.")
                        .foregroundColor(.secondary)
                    if model.dismissedCount > 0 {
                        Button("Restore \(model.dismissedCount) Dismissed \(model.dismissedCount == 1 ? "Group" : "Groups")") {
                            model.restoreDismissed()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(clusters) { cluster in
                            clusterCard(cluster)
                        }
                    }
                    .padding(.trailing, 4)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 720, minHeight: 540)
    }

    private var controlsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("Scope", selection: $model.options.scope) {
                    ForEach(ReviewDuplicateScope.allCases) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }
                .frame(width: 200)

                Toggle("Exact", isOn: $model.options.includeExact)
                Toggle("Overlapping", isOn: $model.options.includeOverlapping)
                Toggle("Nearby", isOn: $model.options.includeNearby)

                if model.options.includeNearby {
                    Stepper(
                        "Gap: \(Int(model.options.gapTolerance))s",
                        value: $model.options.gapTolerance,
                        in: 0...300,
                        step: 5
                    )
                    .frame(width: 140)
                }

                Spacer()
                if model.dismissedCount > 0 {
                    Button("Restore Dismissed (\(model.dismissedCount))") {
                        model.restoreDismissed()
                    }
                }
            }
            HStack(spacing: 12) {
                Toggle("Expand Time Range", isOn: $model.expandTimeRange)
                Toggle("Combine Notes", isOn: $model.combineNotes)
                Toggle("Combine Tags", isOn: $model.combineTags)
                Toggle("Adopt Cue", isOn: $model.adoptMemoryCue)
                Toggle("Keep Max Impact", isOn: $model.keepHighestImpact)
            }
            .font(.caption)
        }
        .controlSize(.small)
    }

    private func clusterCard(_ cluster: ReviewDuplicateCluster) -> some View {
        let selectedPrimary = model.selectedPrimary(for: cluster)
        let preview = model.previewMerge(for: cluster)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(cluster.episodeTitle).font(.headline)
                    HStack(spacing: 8) {
                        if !cluster.show.isEmpty {
                            Text(cluster.show)
                        }
                        Text(cluster.kind.rawValue)
                        Text("\(cluster.clipCount) clips")
                        Text("\(ReviewReplayTime.format(cluster.combinedStart)) - \(ReviewReplayTime.format(cluster.combinedEnd))")
                        if cluster.overlapSeconds > 0 {
                            Text("Overlap \(ReviewReplayTime.format(cluster.overlapSeconds))")
                        }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                Spacer()
                Button("Filter Episode") {
                    model.filterLibraryToEpisode(cluster)
                    onClose()
                }
                Button("Dismiss") {
                    model.dismissCluster(cluster)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(cluster.entries) { entry in
                    let isPrimary = entry.location == selectedPrimary
                    HStack(alignment: .top, spacing: 8) {
                        Button {
                            model.selectPrimary(entry.location, for: cluster)
                        } label: {
                            Image(systemName: isPrimary ? "largecircle.fill.circle" : "circle")
                                .foregroundColor(isPrimary ? .accentColor : .secondary)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(entry.clip.title).font(.subheadline.bold())
                                if isPrimary {
                                    Text("Primary")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.accentColor.opacity(0.15))
                                        .cornerRadius(4)
                                }
                                Text(entry.playlistTitle)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text("\(ReviewReplayTime.format(entry.clip.start)) - \(ReviewReplayTime.format(entry.clip.end))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if !entry.clip.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(entry.clip.notes)
                                    .font(.caption)
                                    .lineLimit(2)
                            }
                            HStack(spacing: 8) {
                                if !entry.cue.isEmpty {
                                    Text("Cue: \(entry.cue)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                if !entry.clip.clipTags.isEmpty {
                                    Text(entry.clip.clipTags.map { "#\($0)" }.joined(separator: " "))
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        Spacer()
                    }
                    .padding(6)
                    .background(isPrimary ? Color.accentColor.opacity(0.08) : Color.secondary.opacity(0.04))
                    .cornerRadius(6)
                }
            }

            if let preview {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Merge Preview: \(ReviewReplayTime.format(preview.mergedStart)) - \(ReviewReplayTime.format(preview.mergedEnd)), removes \(preview.removedLocations.count) duplicate \(preview.removedLocations.count == 1 ? "clip" : "clips")")
                        .font(.caption.bold())
                    if !preview.mergedTags.isEmpty {
                        Text("Tags: " + preview.mergedTags.map { "#\($0)" }.joined(separator: " "))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    if preview.truncatedTagCount > 0 {
                        Text("\(preview.truncatedTagCount) extra tags will be skipped to keep the 20-tag limit.")
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }
                    if preview.notesTruncated {
                        Text("Combined notes will be trimmed to the 10,000-character limit.")
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.06))
                .cornerRadius(6)
            }

            HStack {
                Button("Merge into Primary") {
                    _ = model.applyMerge(for: cluster)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canResolve)
                .accessibilityIdentifier("reviewDuplicateMergeButton")

                Button("Keep Primary Only") {
                    _ = model.keepPrimaryOnly(for: cluster)
                }
                .disabled(!model.canResolve)
                .accessibilityIdentifier("reviewDuplicateKeepPrimaryButton")
            }
            .controlSize(.small)
        }
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
    }
}
