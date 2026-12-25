import SwiftUI
import AudioPlayerCore

public struct PlaybackQueueView: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var nameEditor: UserPlaylistNameEditorTarget?

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        List {
            ForEach(model.queue) { track in
                TrackRowView(track: track, isCurrent: track.id == model.currentTrack?.id, isFailed: model.isFailedTrack(track.id), failureReason: model.failedTrackReason(for: track.id), isFavorite: model.isFavorite(track.id), listeningStatusText: model.listeningStatusBadgeText(for: track.id), listeningStatusSystemImage: model.listeningStatusBadgeSystemImage(for: track.id))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.selectQueueTrack(id: track.id)
                    }
                    .overlay(alignment: .trailing) {
                        if let positionText = model.upNextPositionText(for: track.id) {
                            Text(positionText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.trailing, 8)
                                .accessibilityIdentifier("upNextPositionText")
                        }
                    }
                    .contextMenu {
                        Button("Play") { model.selectQueueTrack(id: track.id) }
                        Button(model.playNextMenuTitle(for: track.id)) { model.playNextFromLibrary(trackID: track.id) }
                            .disabled(!model.canPlayNext(trackID: track.id))
                        Button(model.playLastMenuTitle(for: track.id)) { model.playLastFromLibrary(trackID: track.id) }
                            .disabled(!model.canPlayLast(trackID: track.id))
                        if model.upNextPosition(of: track.id) != nil {
                            Divider()
                            Button("Move to Top of Up Next") { model.moveInUpNext(trackID: track.id, .top) }
                                .disabled(!model.canMoveInUpNext(trackID: track.id, .top))
                            Button("Move Up in Up Next") { model.moveInUpNext(trackID: track.id, .up) }
                                .disabled(!model.canMoveInUpNext(trackID: track.id, .up))
                            Button("Move Down in Up Next") { model.moveInUpNext(trackID: track.id, .down) }
                                .disabled(!model.canMoveInUpNext(trackID: track.id, .down))
                        }
                        Button(model.favoriteToggleTitle(for: track.id)) { model.toggleFavorite(trackID: track.id) }
                        AddToUserPlaylistMenu(model: model, trackID: track.id, nameEditor: $nameEditor)
                        ListeningStatusMenuButtons(model: model, trackID: track.id)
                        if model.isFailedTrack(track.id) {
                            Button("Retry") { model.retryFailedTrack(id: track.id) }
                            Button("Clear Failure") { model.clearFailedMark(id: track.id) }
                            Button("Remove", role: .destructive) { model.removeFailedTrack(id: track.id) }
                        }
                    }
            }
            .onMove { offsets, destination in
                model.moveInQueue(fromOffsets: offsets, toOffset: destination)
            }
            .onDelete { offsets in
                let ids = offsets.compactMap { index in
                    model.queue.indices.contains(index) ? model.queue[index].id : nil
                }
                for id in ids {
                    model.removeFromQueue(trackID: id)
                }
            }
        }
        .overlay {
            if model.queue.isEmpty {
                Text("Queue is empty")
                    .foregroundStyle(.secondary)
            }
        }
        .safeAreaInset(edge: .top) {
            HStack(spacing: 8) {
                Text(model.upNextSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("upNextSummaryText")
                Spacer()
                if model.canUndoClearUpNext {
                    Button(model.undoClearUpNextButtonTitle) { model.undoClearUpNext() }
                        .accessibilityIdentifier("undoClearUpNextButton")
                }
                if model.canUndoUpNextMove {
                    Button("Undo Move") { model.undoUpNextMove() }
                        .accessibilityIdentifier("undoUpNextMoveButton")
                }
                Button(model.clearUpNextButtonTitle) { model.clearUpNext() }
                    .disabled(!model.canClearUpNext)
                    .accessibilityIdentifier("clearUpNextButton")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
        .navigationTitle("Playback Queue")
        .sheet(item: $nameEditor) { target in
            UserPlaylistNameForm(model: model, target: target) { nameEditor = nil }
        }
    }
}
