import SwiftUI
import AudioPlayerCore

struct HiddenTracksSidebarSection: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var unhideAllPending: Bool

    var body: some View {
        Section("Hidden") {
            Label(model.hiddenTracksSidebarTitle, systemImage: "eye.slash")
                .tag(LibrarySidebarSelection.hiddenTracks)
                .help("Tracks you hid from the library lists")
                .contextMenu {
                    Button("Hide Played Tracks") { model.hidePlayedTracks() }
                        .disabled(!model.canHidePlayedTracks)
                    Button("Unhide All Tracks") { unhideAllPending = true }
                        .disabled(model.hiddenTrackCount == 0)
                }
                .accessibilityIdentifier("hiddenTracksSidebarRow")
        }
    }
}

struct HiddenTracksActionBar: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var unhideAllPending: Bool

    var body: some View {
        HStack {
            Text(model.hiddenTracksSummaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("hiddenTracksSummaryText")
            Picker("Sort Hidden Tracks", selection: Binding(
                get: { model.hiddenTrackSortOrder },
                set: { model.setHiddenTrackSortOrder($0) }
            )) {
                ForEach(HiddenTrackSortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .fixedSize()
            .accessibilityIdentifier("hiddenTrackSortPicker")
            Spacer()
            if let status = model.hiddenTrackStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("hiddenTrackStatusText")
                Button {
                    model.clearHiddenTrackStatus()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
            Button("Unhide Shown") { model.unhideVisibleHiddenTracks() }
                .disabled(model.visibleTracks.isEmpty)
                .help("Unhides the hidden tracks shown in this list")
                .accessibilityIdentifier("unhideShownTracksButton")
            Button("Unhide All") { unhideAllPending = true }
                .disabled(model.hiddenTrackCount == 0)
                .accessibilityIdentifier("unhideAllTracksButton")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct HiddenTrackMenuButtons: View {
    @ObservedObject var model: PlayerViewModel
    let trackID: UUID

    var body: some View {
        Button(model.hiddenTrackToggleTitle(for: trackID)) { model.toggleTrackHidden(trackID) }
            .accessibilityIdentifier("toggleTrackHiddenButton")
        if !model.isHiddenTracksSelected {
            Button("Hide Shown Tracks") { model.hideVisibleTracks() }
                .disabled(!model.canHideVisibleTracks)
        }
    }
}
