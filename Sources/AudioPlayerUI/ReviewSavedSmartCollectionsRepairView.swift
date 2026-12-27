import SwiftUI
import AudioPlayerCore

struct ReviewSavedSmartCollectionsRepairView: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel
    let onClose: () -> Void

    var body: some View {
        let health = library.savedSmartCollectionsHealth
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Smart Collections Health", systemImage: "wrench.and.screwdriver")
                    .font(.title3.bold())
                Spacer()
                Button("Undo Repair") {
                    _ = library.undoSavedSmartCollectionsRepair()
                }
                .disabled(!library.canUndoSavedSmartCollectionsRepair || library.savedSmartCollectionsRepairPreview?.hasRepairs == true)
                .accessibilityIdentifier("reviewSavedSmartCollectionUndoRepair")
                Button("Redo Repair") {
                    _ = library.redoSavedSmartCollectionsRepair()
                }
                .disabled(!library.canRedoSavedSmartCollectionsRepair || library.savedSmartCollectionsRepairPreview?.hasRepairs == true)
                .accessibilityIdentifier("reviewSavedSmartCollectionRedoRepair")
            }

            HStack {
                if health.affected.isEmpty {
                    Label("All \(health.collections.count) saved smart collections are healthy.", systemImage: "checkmark.circle")
                        .foregroundColor(.secondary)
                } else {
                    Label(
                        "\(health.affected.count) of \(health.collections.count) saved smart collections need attention. \(health.issueCount) \(health.issueCount == 1 ? "issue" : "issues") found.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .foregroundColor(.orange)
                }
                Spacer()
            }
            .accessibilityIdentifier("reviewSavedSmartCollectionsHealthSummary")

            if let preview = library.savedSmartCollectionsRepairPreview {
                Picker("Collections to repair", selection: Binding<String>(
                    get: { preview.focusID?.uuidString ?? "all" },
                    set: { value in
                        _ = library.beginSavedSmartCollectionsRepair(focusID: UUID(uuidString: value))
                    }
                )) {
                    Text("All collections needing repair").tag("all")
                    ForEach(health.affected) { item in
                        Text(item.collection.name).tag(item.id.uuidString)
                    }
                    if let focus = preview.focusID,
                       !health.affected.contains(where: { $0.id == focus }) {
                        Text(library.smartCollections.first(where: { $0.id == focus })?.name ?? "Deleted collection")
                            .tag(focus.uuidString)
                    }
                }
                .disabled(preview.hasRepairs)
                if preview.hasRepairs {
                    Text("Apply or reset your selected repairs to switch collections.")
                        .font(.caption).foregroundColor(.secondary)
                }

                if library.savedSmartCollectionsRepairIsStale {
                    HStack {
                        Label("Your smart collections or library changed. Refresh to review the latest filters.", systemImage: "exclamationmark.triangle")
                            .foregroundColor(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Refresh Preview") {
                            _ = library.refreshSavedSmartCollectionsRepair()
                        }
                        .accessibilityIdentifier("reviewSavedSmartCollectionRefreshRepair")
                    }
                }

                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        let shared = preview.tagIssues.filter { $0.collections.count > 1 }
                        if !shared.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Shared Missing Tags").font(.headline)
                                ForEach(shared) { issue in
                                    sharedTagRow(issue, preview: preview)
                                }
                            }
                            .padding(12)
                            .background(Color.secondary.opacity(0.06))
                            .cornerRadius(8)
                        }
                        if preview.entries.isEmpty {
                            Text("There are no broken filters in this selection.")
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 120)
                        }
                        ForEach(preview.entries) { entry in
                            collectionCard(entry, preview: preview)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Divider()
                Text("\(preview.changedEntries.count) \(preview.changedEntries.count == 1 ? "collection" : "collections") will change. \(preview.remainingIssueCount) \(preview.remainingIssueCount == 1 ? "issue remains" : "issues remain"). Repairs are saved together and do not change your clips or playlists.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("reviewSavedSmartCollectionRepairPreviewSummary")
            } else {
                Spacer()
            }

            if let error = library.savedSmartCollectionsRepairError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("reviewSavedSmartCollectionRepairError")
            }
            if let status = library.savedSmartCollectionsRepairStatus {
                Label(status, systemImage: "checkmark.circle")
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("reviewSavedSmartCollectionRepairStatus")
            }
            if !library.canChange && !replay.loadFailed {
                Text("Save or cancel your current edits before applying repairs.")
                    .font(.caption).foregroundColor(.orange)
            }

            HStack {
                if library.savedSmartCollectionsRepairPreview?.hasRepairs == true {
                    Button("Reset Repairs") {
                        _ = library.resetSavedSmartCollectionsRepair()
                    }
                    .disabled(library.savedSmartCollectionsRepairIsStale)
                    .accessibilityIdentifier("reviewSavedSmartCollectionResetRepair")
                }
                Spacer()
                Button(library.savedSmartCollectionsRepairPreview?.hasRepairs == true ? "Cancel" : "Close") {
                    library.closeSavedSmartCollectionsRepair()
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                Button("Apply Repairs") {
                    _ = library.applySavedSmartCollectionsRepair()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!library.canApplySavedSmartCollectionsRepair)
                .accessibilityIdentifier("reviewSavedSmartCollectionApplyRepair")
            }
        }
        .padding(20)
        .frame(minWidth: 640, idealWidth: 700, minHeight: 480, idealHeight: 600)
    }

    private func sharedTagRow(
        _ issue: ReviewSmartCollectionTagIssue,
        preview: ReviewSavedSmartCollectionsRepairPreview
    ) -> some View {
        let repairs = issue.collections.map { preview.tagRepair(issue.tag, collectionID: $0.id) }
        let first = repairs.first ?? .keep
        let uniform = repairs.allSatisfy { $0 == first }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("#" + issue.tag).font(.body.bold())
                Spacer()
                tagPicker(
                    tag: issue.tag,
                    selection: uniform ? tagValue(first) : "mixed",
                    mixed: !uniform
                ) { repair in
                    _ = library.repairSavedSmartCollectionTag(issue.tag, with: repair)
                }
                .accessibilityIdentifier("reviewSavedSmartCollectionSharedTag-" + issue.tag)
            }
            Text("Applies to: " + issue.collections.map(\.name).joined(separator: ", "))
                .font(.caption).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func collectionCard(
        _ entry: ReviewSavedSmartCollectionRepairEntry,
        preview: ReviewSavedSmartCollectionsRepairPreview
    ) -> some View {
        let counts = library.savedSmartCollectionsRepairCounts(entry)
        let tags = preview.tagIssues.filter { issue in
            issue.collections.contains { $0.id == entry.id }
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(entry.original.name).font(.headline)
                Spacer()
                if entry.remainingIssues.isEmpty {
                    Label("Ready", systemImage: "checkmark.circle")
                        .font(.caption).foregroundColor(.green)
                } else {
                    Text("\(entry.remainingIssues.count) \(entry.remainingIssues.count == 1 ? "issue" : "issues") remaining")
                        .font(.caption).foregroundColor(.orange)
                }
            }
            HStack(spacing: 6) {
                Text("Matching clips: \(counts.before)")
                Image(systemName: "arrow.right")
                Text("\(counts.after)").bold()
            }
            .font(.callout)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("reviewSavedSmartCollectionRepairCount-" + entry.id.uuidString)

            Text("Saved filters: " + library.smartCollectionSummary(entry.original))
                .font(.caption).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if entry.hasChanges {
                Text("After repair: " + library.smartCollectionSummary(entry.repaired))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(tags) { issue in
                let repair = preview.tagRepair(issue.tag, collectionID: entry.id)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(library.savedSmartCollectionIssueDescription(
                            entry.original.query.removedTags.contains(issue.tag)
                                ? .removedTag(issue.tag) : .missingTag(issue.tag),
                            collection: entry.original
                        ))
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        tagPicker(tag: issue.tag, selection: tagValue(repair), mixed: false) { selected in
                            _ = library.repairSavedSmartCollectionTag(
                                issue.tag, with: selected, collectionID: entry.id
                            )
                        }
                        .accessibilityIdentifier("reviewSavedSmartCollectionTag-" + entry.id.uuidString + "-" + issue.tag)
                    }
                    if repair == .drop {
                        Text("Removing this filter broadens the collection.")
                            .font(.caption).foregroundColor(.orange)
                    }
                }
            }

            if preview.scopeIssues.contains(where: { $0.id == entry.id }) {
                scopeControls(entry)
            }

            ForEach(Array(entry.remainingIssues.enumerated()), id: \.offset) { _, issue in
                Label(
                    library.savedSmartCollectionIssueDescription(issue, collection: entry.repaired),
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
        .accessibilityElement(children: .contain)
    }

    private func scopeControls(_ entry: ReviewSavedSmartCollectionRepairEntry) -> some View {
        let original = ReviewSmartCollectionScope(playlistID: entry.original.query.playlistID, trackID: entry.original.query.trackID)
        let current = ReviewSmartCollectionScope(playlistID: entry.repaired.query.playlistID, trackID: entry.repaired.query.trackID)
        let playlists = replay.saved.playlists
        let episodes = replay.saved.smartCollectionImportEpisodes()
        let selectedPlaylist = playlists.first { $0.id == current.playlistID }
        let playlistExists = current.playlistID.map { id in playlists.contains { $0.id == id } } ?? true
        let episodeExists = current.trackID.map { id in episodes.contains { $0.id == id } } ?? true
        return VStack(alignment: .leading, spacing: 6) {
            Text("Saved scope: " + library.smartCollectionImportScopeDescription(original))
                .font(.caption).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Playlist", selection: Binding<String>(
                get: { scopeValue(current.playlistID, exists: playlistExists) },
                set: { value in
                    guard let decoded = decode(value, original: current.playlistID) else { return }
                    setScope(entry.id, ReviewSmartCollectionScope(playlistID: decoded.id, trackID: current.trackID), current: current)
                }
            )) {
                if !playlistExists {
                    Text("Keep unavailable playlist").tag("original")
                }
                Text("All playlists").tag("all")
                ForEach(playlists) { playlist in
                    Text(playlistTitle(playlist)).tag(playlist.id.uuidString)
                }
            }
            .accessibilityIdentifier("reviewSavedSmartCollectionPlaylist-" + entry.id.uuidString)

            Picker("Episode", selection: Binding<String>(
                get: { scopeValue(current.trackID, exists: episodeExists) },
                set: { value in
                    guard let decoded = decode(value, original: current.trackID) else { return }
                    setScope(entry.id, ReviewSmartCollectionScope(playlistID: current.playlistID, trackID: decoded.id), current: current)
                }
            )) {
                if !episodeExists {
                    Text("Keep unavailable episode").tag("original")
                }
                Text("All episodes").tag("all")
                ForEach(episodes) { episode in
                    Text(episodeTitle(episode, playlist: selectedPlaylist))
                        .tag(episode.id.uuidString)
                }
            }
            .accessibilityIdentifier("reviewSavedSmartCollectionEpisode-" + entry.id.uuidString)

            HStack {
                Button("Include All Playlists and Episodes") {
                    setScope(entry.id, ReviewSmartCollectionScope(playlistID: nil, trackID: nil), current: current)
                }
                .disabled(current.playlistID == nil && current.trackID == nil)
                .accessibilityIdentifier("reviewSavedSmartCollectionClearScope-" + entry.id.uuidString)

                if replay.saved.smartCollectionScopeNeedsRepair(current) {
                    Menu("Quick Fixes") {
                        if episodeExists, let trackID = current.trackID {
                            Button("Keep Episode in All Playlists") {
                                setScope(entry.id, ReviewSmartCollectionScope(playlistID: nil, trackID: trackID), current: current)
                            }
                            ForEach(playlists.filter { playlist in
                                playlist.clips.contains { $0.source.trackID == trackID }
                            }) { playlist in
                                Button("Use " + playlistTitle(playlist)) {
                                    setScope(entry.id, ReviewSmartCollectionScope(playlistID: playlist.id, trackID: trackID), current: current)
                                }
                            }
                        }
                        if playlistExists, let playlistID = current.playlistID {
                            Button("Keep Playlist and Include All Episodes") {
                                setScope(entry.id, ReviewSmartCollectionScope(playlistID: playlistID, trackID: nil), current: current)
                            }
                        }
                    }
                    .fixedSize()
                }
                Spacer()
                if current != original {
                    Button("Restore Saved Scope") {
                        _ = library.repairSavedSmartCollectionScope(entry.id, with: nil)
                    }
                }
            }
        }
        .disabled(library.savedSmartCollectionsRepairIsStale)
    }

    private func tagPicker(
        tag: String,
        selection: String,
        mixed: Bool,
        onSelect: @escaping (ReviewSmartCollectionTagRepair) -> Void
    ) -> some View {
        let tags = library.smartCollectionImportTags
        return Picker("Repair #" + tag, selection: Binding<String>(
            get: { selection },
            set: { value in
                guard value != selection, value != "mixed" else { return }
                if value == "drop" {
                    onSelect(.drop)
                } else if value.hasPrefix("map:") {
                    onSelect(.map(String(value.dropFirst(4))))
                } else if value == "keep" {
                    onSelect(.keep)
                }
            }
        )) {
            if mixed {
                Text("Different repairs per collection").tag("mixed")
            }
            Text("Keep missing tag").tag("keep")
            Text("Remove this tag filter").tag("drop")
            ForEach(tags, id: \.self) { available in
                Text("Use #" + available).tag("map:" + available)
            }
            if selection.hasPrefix("map:"), !tags.contains(String(selection.dropFirst(4))) {
                Text("Unavailable #" + String(selection.dropFirst(4))).tag(selection)
            }
        }
        .labelsHidden()
        .frame(maxWidth: 260)
        .disabled(library.savedSmartCollectionsRepairIsStale)
    }

    private struct DecodedScope: Sendable {
        let id: UUID?
    }

    private func decode(_ value: String, original: UUID?) -> DecodedScope? {
        switch value {
        case "original": return DecodedScope(id: original)
        case "all": return DecodedScope(id: nil)
        default:
            guard let id = UUID(uuidString: value) else { return nil }
            return DecodedScope(id: id)
        }
    }

    private func scopeValue(_ id: UUID?, exists: Bool) -> String {
        guard let id else { return "all" }
        return exists ? id.uuidString : "original"
    }

    private func setScope(_ id: UUID, _ scope: ReviewSmartCollectionScope, current: ReviewSmartCollectionScope) {
        guard scope != current else { return }
        _ = library.repairSavedSmartCollectionScope(id, with: scope)
    }

    private func tagValue(_ repair: ReviewSmartCollectionTagRepair) -> String {
        switch repair {
        case .keep: return "keep"
        case .drop: return "drop"
        case .map(let tag): return "map:" + tag
        }
    }

    private func playlistTitle(_ playlist: ReviewReplayPlaylist) -> String {
        let duplicates = replay.saved.playlists.filter { $0.title == playlist.title }.count
        let index = replay.saved.playlists.firstIndex { $0.id == playlist.id } ?? 0
        return duplicates > 1 ? "\(playlist.title) (\(index + 1))" : playlist.title
    }

    private func episodeTitle(_ episode: ReviewNotesEpisode, playlist: ReviewReplayPlaylist?) -> String {
        var title = episode.title
        let episodes = replay.saved.smartCollectionImportEpisodes()
        if episodes.filter({ $0.title == episode.title }).count > 1 {
            let index = episodes.firstIndex { $0.id == episode.id } ?? 0
            title += " (\(index + 1))"
        }
        if let playlist, !playlist.clips.contains(where: { $0.source.trackID == episode.id }) {
            title += " — not in selected playlist"
        }
        return title
    }
}
