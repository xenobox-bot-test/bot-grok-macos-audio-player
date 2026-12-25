import SwiftUI
import AudioPlayerCore

struct ListenLaterSidebarSection: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var clearPending: Bool

    var body: some View {
        Section("Listen Later") {
            Label(model.listenLaterSidebarTitle, systemImage: "clock")
                .tag(LibrarySidebarSelection.listenLater)
                .help("Tracks you saved to listen to later, in the order you arranged")
                .contextMenu {
                    Button("Play Listen Later") { model.playListenLater() }
                        .disabled(model.listenLaterCount == 0)
                    Button("Add Listen Later to Up Next") { model.addListenLaterToQueue() }
                        .disabled(model.listenLaterCount == 0)
                    Button("Remove Played Tracks") { model.removePlayedTracksFromListenLater() }
                        .disabled(!model.canRemovePlayedTracksFromListenLater)
                    Divider()
                    Button("Clear Listen Later", role: .destructive) { clearPending = true }
                        .disabled(model.listenLaterCount == 0)
                }
                .accessibilityIdentifier("listenLaterSidebarRow")
        }
    }
}

struct ListenLaterActionBar: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var clearPending: Bool

    var body: some View {
        HStack {
            Text(model.listenLaterSummaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("listenLaterSummaryText")
            if !model.canReorderListenLaterByDragging, model.listenLaterCount > 1 {
                Text("Clear the search and filters to drag tracks into a new order")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let error = model.listenLaterErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("listenLaterErrorText")
            } else if let status = model.listenLaterStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("listenLaterStatusText")
            }
            if model.listenLaterErrorText != nil || model.listenLaterStatusText != nil {
                Button {
                    model.clearListenLaterStatus()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
            Button("Play Listen Later") { model.playListenLater() }
                .disabled(model.listenLaterCount == 0)
                .accessibilityIdentifier("playListenLaterButton")
            Button("Add to Up Next") { model.addListenLaterToQueue() }
                .disabled(model.listenLaterCount == 0)
                .accessibilityIdentifier("addListenLaterToQueueButton")
            Button("Remove Shown") { model.removeVisibleTracksFromListenLater() }
                .disabled(model.visibleTracks.isEmpty)
                .help("Removes the tracks shown in this list from Listen Later")
                .accessibilityIdentifier("removeShownListenLaterButton")
            Button("Remove Played") { model.removePlayedTracksFromListenLater() }
                .disabled(!model.canRemovePlayedTracksFromListenLater)
                .accessibilityIdentifier("removePlayedListenLaterButton")
            Button("Clear") { clearPending = true }
                .disabled(model.listenLaterCount == 0)
                .accessibilityIdentifier("clearListenLaterButton")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct ListenLaterMenuButtons: View {
    @ObservedObject var model: PlayerViewModel
    let trackID: UUID

    var body: some View {
        Button(model.listenLaterToggleTitle(for: trackID)) { model.toggleListenLater(trackID) }
            .accessibilityIdentifier("toggleListenLaterButton")
        if model.isListenLaterSelected, model.isInListenLater(trackID) {
            Menu("Move in Listen Later") {
                Button("Move to Top") { model.moveInListenLater(trackID: trackID, .top) }
                    .disabled(!model.canMoveInListenLater(trackID: trackID, .top))
                Button("Move Up") { model.moveInListenLater(trackID: trackID, .up) }
                    .disabled(!model.canMoveInListenLater(trackID: trackID, .up))
                Button("Move Down") { model.moveInListenLater(trackID: trackID, .down) }
                    .disabled(!model.canMoveInListenLater(trackID: trackID, .down))
                Button("Move to Bottom") { model.moveInListenLater(trackID: trackID, .bottom) }
                    .disabled(!model.canMoveInListenLater(trackID: trackID, .bottom))
            }
        } else if !model.isListenLaterSelected {
            Button("Add Shown Tracks to Listen Later") { model.addVisibleTracksToListenLater() }
                .disabled(!model.canAddVisibleTracksToListenLater)
        }
    }
}
