import SwiftUI
import AudioPlayerCore

public struct PlaybackQueueView: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var nameEditor: UserPlaylistNameEditorTarget?

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        ScrollViewReader { proxy in
        List {
            ForEach(model.queue) { track in
                TrackRowView(track: track, isCurrent: track.id == model.currentTrack?.id, isFailed: model.isFailedTrack(track.id), failureReason: model.failedTrackReason(for: track.id), isFavorite: model.isFavorite(track.id), listeningStatusText: model.listeningStatusBadgeText(for: track.id), listeningStatusSystemImage: model.listeningStatusBadgeSystemImage(for: track.id), ratingBadgeText: model.trackRatingBadgeText(for: track.id), ratingHelp: model.trackRatingHelp(for: track.id), tagBadgeText: model.trackTagBadgeText(for: track.id), tagHelp: model.trackTagHelp(for: track.id), upNextPositionText: model.upNextPositionText(for: track.id), displayTitle: model.displayTitle(for: track), displayArtist: model.displayArtist(for: track), renamedBadgeText: model.customTrackNameBadgeText(for: track.id), renamedHelp: model.customTrackNameHelp(for: track.id), colorLabelColor: model.trackColorLabelDisplayColor(for: track.id), colorLabelHelp: model.trackColorLabelHelp(for: track.id), model: model)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.selectQueueTrack(id: track.id)
                    }
                    .contextMenu {
                        Button("Play") { model.selectQueueTrack(id: track.id) }
                        Button("Audio Info…") { model.presentTrackAudioInspector(for: track.id) }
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
                        Menu("Rate") {
                            ForEach(model.trackRatingChoices, id: \.self) { stars in
                                Button(model.trackRatingChoiceTitle(stars: stars, for: track.id)) { model.setTrackRating(stars, for: track.id) }
                            }
                            Divider()
                            Button("Clear Rating") { model.clearTrackRating(for: track.id) }
                                .disabled(!model.canClearTrackRating(for: track.id))
                        }
                        TrackColorLabelMenu(model: model, trackID: track.id)
                        TrackTagsMenu(model: model, trackID: track.id)
                        ListenLaterMenuButtons(model: model, trackID: track.id)
                        CustomTrackNameMenuButtons(model: model, trackID: track.id)
                        ListeningReminderMenuButtons(model: model, trackID: track.id, editorTarget: $model.listeningReminderEditorTarget)
                Button("Add Link…") {
                    model.openEpisodeLinkEditor(for: track.id)
                }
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
                Text(model.upNextSummaryWithTimeLeftText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(model.upNextTimeLeftDetailText ?? model.upNextSummaryText)
                    .accessibilityIdentifier("upNextSummaryText")
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if let queueFinish = model.queueFinishTimeText(at: context.date) ?? model.currentTrackFinishTimeText(at: context.date) {
                        Text(queueFinish)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .help(model.finishTimeDetailText(at: context.date) ?? queueFinish)
                            .accessibilityIdentifier("queueHeaderFinishTimeText")
                    }
                }
                Spacer()
                if model.canUndoClearUpNext {
                    Button(model.undoClearUpNextButtonTitle) { model.undoClearUpNext() }
                        .accessibilityIdentifier("undoClearUpNextButton")
                }
                if model.canUndoUpNextMove {
                    Button("Undo Move") { model.undoUpNextMove() }
                        .accessibilityIdentifier("undoUpNextMoveButton")
                }
                if model.canUndoLoadPlaylistIntoQueue {
                    Button("Undo Load") { model.undoLoadPlaylistIntoQueue() }
                        .accessibilityIdentifier("undoLoadPlaylistIntoQueueButton")
                }
                Button("Save Queue as Playlist") { nameEditor = .saveQueue }
                    .disabled(!model.canSaveQueueAsPlaylist)
                    .accessibilityIdentifier("saveQueueAsPlaylistButton")
                Menu("Load Playlist") {
                    ForEach(model.userPlaylists) { playlist in
                        Button(playlist.name) { model.loadUserPlaylistIntoQueue(playlist.id) }
                            .disabled(!model.canLoadUserPlaylistIntoQueue(playlist.id))
                    }
                }
                .disabled(model.userPlaylists.isEmpty)
                .fixedSize()
                .accessibilityIdentifier("loadPlaylistIntoQueueMenu")
                Menu("Sort Up Next") {
                    ForEach(model.upNextSortOrders, id: \.self) { order in
                        Button(model.upNextSortTitle(for: order)) { model.sortUpNext(by: order) }
                            .disabled(!model.canSortUpNext(by: order))
                    }
                }
                .disabled(!model.canSortUpNext)
                .fixedSize()
                .help(model.sortUpNextMenuHelp)
                .accessibilityIdentifier("sortUpNextMenu")
                if model.canUndoUpNextSort {
                    Button("Undo Sort") { model.undoUpNextSort() }
                        .accessibilityIdentifier("undoUpNextSortButton")
                }
                Button("Shuffle Up Next") { model.shuffleUpNext() }
                    .disabled(!model.canShuffleUpNext)
                    .help(model.shuffleUpNextHelp)
                    .accessibilityIdentifier("shuffleUpNextButton")
                if model.canUndoUpNextShuffle {
                    Button("Undo Shuffle") { model.undoUpNextShuffle() }
                        .accessibilityIdentifier("undoUpNextShuffleButton")
                }
                Button(model.removePlayedFromQueueButtonTitle) { model.removePlayedTracksFromQueue() }
                    .disabled(!model.canRemovePlayedTracksFromQueue)
                    .help(model.removePlayedFromQueueHelp)
                    .accessibilityIdentifier("removePlayedFromQueueButton")
                if model.canUndoRemovePlayedTracksFromQueue {
                    Button(model.undoRemovePlayedFromQueueButtonTitle) { model.undoRemovePlayedTracksFromQueue() }
                        .accessibilityIdentifier("undoRemovePlayedFromQueueButton")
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
        .safeAreaInset(edge: .bottom) {
            if let status = model.upNextShuffleStatusText ?? model.upNextSortStatusText ?? model.queuePlayedRemovalStatusText ?? model.queuePlaylistStatusText {
                HStack {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("queuePlaylistStatusText")
                    Spacer()
                    Button {
                        if model.upNextShuffleStatusText != nil {
                            model.upNextShuffleStatusText = nil
                        } else if model.upNextSortStatusText != nil {
                            model.upNextSortStatusText = nil
                        } else if model.queuePlayedRemovalStatusText != nil {
                            model.queuePlayedRemovalStatusText = nil
                        } else {
                            model.clearQueuePlaylistStatus()
                        }
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss queue status")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
            }
        }
        .sheet(item: $nameEditor) { target in
            UserPlaylistNameForm(model: model, target: target) { nameEditor = nil }
        }
        .followsCurrentTrack(model: model, proxy: proxy, list: .queue)
        }
    }
}
