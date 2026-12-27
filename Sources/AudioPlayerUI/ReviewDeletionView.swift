import SwiftUI
import AudioPlayerCore

struct ReviewDeletionView: View {
    @ObservedObject var model: ReviewDeletionModel
    @ObservedObject var replay: ReviewReplayModel
    let onClose: () -> Void

    init(model: ReviewDeletionModel, onClose: @escaping () -> Void) {
        self.model = model
        self.replay = model.replay
        self.onClose = onClose
    }

    private var preview: ReviewDeletionPreview { model.preview }

    private var filters: [ReviewDeletionFilter] {
        var result: [ReviewDeletionFilter] = []
        for entry in preview.entries {
            for change in entry.filters where !result.contains(change.filter) {
                result.append(change.filter)
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.isApplied ? "Deletion of \(preview.title)" : "Delete \(preview.title)?")
                .font(.title2.bold())
            Text(explanation)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !model.isApplied {
                Label(
                    "\(preview.entries.count) saved smart \(preview.entries.count == 1 ? "collection is" : "collections are") affected",
                    systemImage: "line.3.horizontal.decrease.circle"
                )
                .font(.headline)
                .accessibilityIdentifier("reviewDeletionAffectedCount")
            }

            if model.isStale {
                HStack {
                    Label("Your library or smart collections changed. Refresh to review the current impact.", systemImage: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                    Spacer()
                    Button("Refresh Preview") { _ = model.refresh() }
                        .accessibilityIdentifier("reviewDeletionRefreshButton")
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !model.isApplied && preview.entries.count > 1 {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Apply to All Affected Collections").font(.headline)
                                ForEach(filters, id: \.self) { filter in
                                    picker(filter, collectionID: nil)
                                }
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    ForEach(preview.entries) { entry in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(entry.original.name).font(.headline)
                                    Spacer()
                                    Text("\(entry.beforeCount) clips now, \(entry.afterCount) after deletion")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Text("Before: " + model.description(of: entry.original.query))
                                    .font(.caption)
                                Text("After: " + afterDescription(entry))
                                    .font(.caption)
                                if !model.isApplied {
                                    ForEach(entry.filters) { change in
                                        picker(change.filter, collectionID: entry.id)
                                    }
                                }
                                ForEach(Array(entry.issues.enumerated()), id: \.offset) { item in
                                    Label(model.issueDescription(item.element), systemImage: "exclamationmark.triangle")
                                        .font(.caption)
                                        .foregroundColor(.orange)
                                }
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if preview.entries.isEmpty {
                        Text("No saved smart collections are affected by this deletion.")
                            .foregroundColor(.secondary)
                    }
                }
            }

            if !model.canEdit {
                Label("Save or cancel your current edits before making changes.", systemImage: "exclamationmark.triangle")
                    .foregroundColor(.orange)
            }
            if let error = model.errorText {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundColor(.red)
                    .accessibilityIdentifier("reviewDeletionError")
            }
            if let status = model.statusText {
                Text(status).foregroundColor(.secondary)
                    .accessibilityIdentifier("reviewDeletionStatus")
            }

            Divider()
            HStack {
                if model.isApplied {
                    Button("Undo Deletion") { _ = model.undo() }
                        .disabled(!model.canUndo)
                        .accessibilityIdentifier("reviewDeletionUndoButton")
                    Button("Redo Deletion") { _ = model.redo() }
                        .disabled(!model.canRedo)
                        .accessibilityIdentifier("reviewDeletionRedoButton")
                    Spacer()
                    Button("Done", action: onClose)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Reset Choices") { _ = model.reset() }
                        .disabled(model.isStale)
                    Spacer()
                    Button("Cancel", action: onClose)
                        .keyboardShortcut(.cancelAction)
                    Button(deleteTitle, role: .destructive) { _ = model.apply() }
                        .disabled(!model.canApply)
                        .accessibilityIdentifier("reviewDeletionConfirmButton")
                }
            }
        }
        .padding(20)
        .frame(minWidth: 620, idealWidth: 700, minHeight: 460, idealHeight: 580)
    }

    private var explanation: String {
        let clips = "\(preview.affectedClipCount) \(preview.affectedClipCount == 1 ? "clip" : "clips")"
        switch preview.target {
        case .tag:
            return "This removes \(preview.title) from \(clips). The clips themselves will stay. Choose how to update the saved smart collections that use this tag."
        case .playlist:
            return "This deletes the review playlist and its \(clips). The original audio stays in your library. Collections may also lose tags or episodes that exist only in this playlist."
        }
    }

    private var deleteTitle: String {
        switch preview.target {
        case .tag: return "Remove Tag"
        case .playlist: return "Delete Playlist"
        }
    }

    private func afterDescription(_ entry: ReviewDeletionImpactEntry) -> String {
        let query = entry.updated.query
        var description = model.description(of: query)
        if case .playlist(let id) = preview.target, query.playlistID == id {
            description = description.replacingOccurrences(of: preview.title, with: preview.title + " (deleted)", options: [.anchored])
        }
        return description
    }

    private func filterTitle(_ filter: ReviewDeletionFilter) -> String {
        switch filter {
        case .tag(let tag): return "Tag #\(tag)"
        case .playlist: return "Playlist"
        case .episode: return "Episode"
        }
    }

    private func picker(_ filter: ReviewDeletionFilter, collectionID: UUID?) -> some View {
        let current: ReviewDeletionAction?
        if let collectionID {
            current = preview.entries.first { $0.id == collectionID }?.action(for: filter) ?? .keep
        } else {
            current = preview.commonAction(for: filter)
        }
        let binding = Binding<String>(
            get: { current.map(encode) ?? "mixed" },
            set: { value in
                guard let action = decode(value) else { return }
                _ = model.choose(action, for: filter, collectionID: collectionID)
            }
        )
        return Picker(filterTitle(filter), selection: binding) {
            if current == nil {
                Text("Different choices for each collection").tag("mixed")
            }
            Text(keepTitle(filter)).tag("keep")
            Text(dropTitle(filter)).tag("drop")
            switch filter {
            case .tag:
                ForEach(preview.replacementTags, id: \.self) { tag in
                    Text("Replace with #\(tag)").tag("tag:" + tag)
                }
            case .playlist:
                ForEach(preview.replacementPlaylists) { playlist in
                    Text("Move to \(model.playlistLabel(playlist))")
                        .tag("playlist:" + playlist.id.uuidString)
                }
            case .episode:
                EmptyView()
            }
        }
        .disabled(model.isStale || !model.canEdit)
    }

    private func keepTitle(_ filter: ReviewDeletionFilter) -> String {
        switch filter {
        case .tag: return "Keep as a removed filter to repair later"
        case .playlist: return "Keep the deleted playlist reference"
        case .episode: return "Keep the episode filter"
        }
    }

    private func dropTitle(_ filter: ReviewDeletionFilter) -> String {
        switch filter {
        case .tag: return "Remove this tag from the filter"
        case .playlist: return "Include all playlists"
        case .episode: return "Include all episodes"
        }
    }

    private func encode(_ action: ReviewDeletionAction) -> String {
        switch action {
        case .keep: return "keep"
        case .drop: return "drop"
        case .replaceTag(let tag): return "tag:" + tag
        case .replacePlaylist(let id): return "playlist:" + id.uuidString
        }
    }

    private func decode(_ value: String) -> ReviewDeletionAction? {
        if value == "keep" { return .keep }
        if value == "drop" { return .drop }
        if value.hasPrefix("tag:") { return .replaceTag(String(value.dropFirst(4))) }
        if value.hasPrefix("playlist:"), let id = UUID(uuidString: String(value.dropFirst(9))) {
            return .replacePlaylist(id)
        }
        return nil
    }
}
