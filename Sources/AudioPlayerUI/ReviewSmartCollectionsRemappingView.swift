import SwiftUI
import AudioPlayerCore

struct ReviewSmartCollectionsRemappingView: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel
    let preview: ReviewSmartCollectionImportPreview

    var body: some View {
        let tagIssues = replay.saved.smartCollectionImportTagIssues(preview)
        let scopeIssues = replay.saved.smartCollectionImportScopeIssues(preview)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Repair Imported Filters", systemImage: "wrench.and.screwdriver")
                    .font(.subheadline.bold())
                Spacer()
                if !preview.remapping.isEmpty {
                    Button("Reset Repairs") {
                        _ = library.resetSmartCollectionImportRepairs()
                    }
                    .disabled(library.smartCollectionsImportIsStale)
                    .accessibilityIdentifier("reviewSmartCollectionResetRepairs")
                }
            }
            Text("\(preview.withWarnings.count) of \(preview.entries.count) collections still have missing or mismatched filters. \(preview.remapping.count) repairs selected. Changes are saved only when you import.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("reviewSmartCollectionRepairSummary")

            ForEach(tagIssues) { issue in
                tagRow(issue)
            }
            ForEach(scopeIssues) { collection in
                scopeRow(collection)
            }
            Divider()
        }
        .padding(12)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reviewSmartCollectionRepairs")
    }

    private func tagRow(_ issue: ReviewSmartCollectionTagIssue) -> some View {
        let repair = preview.remapping.tags[issue.tag] ?? .keep
        let tags = library.smartCollectionImportTags
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("#" + issue.tag)
                    .font(.body.bold())
                    .textSelection(.enabled)
                Spacer()
                Picker("Repair #" + issue.tag, selection: Binding<String>(
                    get: { tagValue(repair) },
                    set: { value in
                        let selected = tagRepair(value)
                        if selected != repair {
                            _ = library.repairSmartCollectionImportTag(issue.tag, with: selected)
                        }
                    }
                )) {
                    Text("Keep original tag").tag("keep")
                    Text("Remove this tag filter").tag("drop")
                    ForEach(tags, id: \.self) { tag in
                        Text("Use #" + tag).tag("map:" + tag)
                    }
                    if case .map(let destination) = repair, !tags.contains(destination) {
                        Text("Unavailable #" + destination).tag("map:" + destination)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 280)
                .disabled(library.smartCollectionsImportIsStale)
                .accessibilityIdentifier("reviewSmartCollectionRepairTag-" + issue.tag)
            }
            Text("Used by: " + issue.collections.map(\.name).joined(separator: ", "))
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            keptNotice(issue.collections)
            if repair == .drop {
                Text("Removing this filter broadens the collection. If no filters remain, the collection includes all clips.")
                    .font(.caption)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func scopeRow(_ original: ReviewSmartCollection) -> some View {
        let originalScope = ReviewSmartCollectionScope(playlistID: original.query.playlistID, trackID: original.query.trackID)
        let current = preview.remapping.scopes[original.id] ?? originalScope
        let playlists = replay.saved.playlists
        let episodes = replay.saved.smartCollectionImportEpisodes()
        let selectedPlaylist = playlists.first { $0.id == current.playlistID }
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(original.name).font(.body.bold())
                Spacer()
                if preview.remapping.scopes[original.id] != nil {
                    Button("Restore Original Scope") {
                        _ = library.repairSmartCollectionImportScope(original.id, with: nil)
                    }
                    .disabled(library.smartCollectionsImportIsStale)
                }
            }
            Text("Backup scope: " + library.smartCollectionImportScopeDescription(originalScope))
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            keptNotice([original])

            Picker("Playlist", selection: Binding<String>(
                get: {
                    scopeValue(current.playlistID, exists: current.playlistID.map { id in
                        playlists.contains { $0.id == id }
                    } ?? true)
                },
                set: { value in
                    guard let decoded = decode(value, original: originalScope.playlistID) else { return }
                    setScope(original.id, ReviewSmartCollectionScope(playlistID: decoded.id, trackID: current.trackID), current: current)
                }
            )) {
                if let id = originalScope.playlistID, !playlists.contains(where: { $0.id == id }) {
                    Text("Keep unavailable playlist").tag("original")
                }
                Text("All playlists").tag("all")
                ForEach(playlists) { playlist in
                    Text(playlistTitle(playlist)).tag(playlist.id.uuidString)
                }
            }
            .disabled(library.smartCollectionsImportIsStale)
            .accessibilityIdentifier("reviewSmartCollectionRepairPlaylist-" + original.id.uuidString)

            Picker("Episode", selection: Binding<String>(
                get: {
                    scopeValue(current.trackID, exists: current.trackID.map { id in
                        episodes.contains { $0.id == id }
                    } ?? true)
                },
                set: { value in
                    guard let decoded = decode(value, original: originalScope.trackID) else { return }
                    setScope(original.id, ReviewSmartCollectionScope(playlistID: current.playlistID, trackID: decoded.id), current: current)
                }
            )) {
                if let id = originalScope.trackID, !episodes.contains(where: { $0.id == id }) {
                    Text("Keep unavailable episode").tag("original")
                }
                Text("All episodes").tag("all")
                ForEach(episodes) { episode in
                    Text(episodeTitle(episode, playlist: selectedPlaylist))
                        .tag(episode.id.uuidString)
                }
            }
            .disabled(library.smartCollectionsImportIsStale)
            .accessibilityIdentifier("reviewSmartCollectionRepairEpisode-" + original.id.uuidString)

            if let entry = preview.entries.first(where: { $0.id == original.id }),
               let message = library.smartCollectionImportWarning(entry) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Menu("Fix Playlist and Episode") {
                    Button("Keep Episode in All Playlists") {
                        _ = library.repairSmartCollectionImportScope(
                            original.id,
                            with: ReviewSmartCollectionScope(playlistID: nil, trackID: current.trackID)
                        )
                    }
                    Button("Keep Playlist and Include All Episodes") {
                        _ = library.repairSmartCollectionImportScope(
                            original.id,
                            with: ReviewSmartCollectionScope(playlistID: current.playlistID, trackID: nil)
                        )
                    }
                    Divider()
                    ForEach(playlists.filter { playlist in
                        playlist.clips.contains { $0.source.trackID == current.trackID }
                    }) { playlist in
                        Button("Use " + playlistTitle(playlist)) {
                            _ = library.repairSmartCollectionImportScope(
                                original.id,
                                with: ReviewSmartCollectionScope(playlistID: playlist.id, trackID: current.trackID)
                            )
                        }
                    }
                }
                .fixedSize()
                .disabled(library.smartCollectionsImportIsStale)
            }
        }
    }

    @ViewBuilder
    private func keptNotice(_ collections: [ReviewSmartCollection]) -> some View {
        let kept = collections.filter { collection in
            library.smartCollectionsImportMode == .keepExisting &&
                preview.entries.first(where: { $0.id == collection.id })?.existing != nil
        }
        if !kept.isEmpty {
            Text("This import mode keeps your existing collection for: " + kept.map(\.name).joined(separator: ", ") + ". Choose another import mode to use these repairs.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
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
        _ = library.repairSmartCollectionImportScope(id, with: scope)
    }

    private func tagValue(_ repair: ReviewSmartCollectionTagRepair) -> String {
        switch repair {
        case .keep: return "keep"
        case .drop: return "drop"
        case .map(let tag): return "map:" + tag
        }
    }

    private func tagRepair(_ value: String) -> ReviewSmartCollectionTagRepair {
        if value == "drop" { return .drop }
        if value.hasPrefix("map:") { return .map(String(value.dropFirst(4))) }
        return .keep
    }

    private func playlistTitle(_ playlist: ReviewReplayPlaylist) -> String {
        let duplicates = replay.saved.playlists.filter { $0.title == playlist.title }.count
        let index = replay.saved.playlists.firstIndex { $0.id == playlist.id } ?? 0
        return duplicates > 1 ? "\(playlist.title) (\(index + 1))" : playlist.title
    }

    private func episodeTitle(_ episode: ReviewNotesEpisode, playlist: ReviewReplayPlaylist?) -> String {
        var title = episode.title
        let episodes = replay.saved.smartCollectionImportEpisodes()
        let duplicates = episodes.filter { $0.title == episode.title }.count
        if duplicates > 1 {
            let index = episodes.firstIndex { $0.id == episode.id } ?? 0
            title += " (\(index + 1))"
        }
        if let playlist, !playlist.clips.contains(where: { $0.source.trackID == episode.id }) {
            title += " — not in selected playlist"
        }
        return title
    }
}
