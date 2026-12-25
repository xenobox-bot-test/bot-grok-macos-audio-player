import SwiftUI
import AudioPlayerCore

struct ShowAutoplayView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Show Autoplay")
                    .font(.title2)
                Spacer()
                Text(model.showAutoplaySummaryText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("showAutoplaySummary")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            HStack {
                TextField("Search shows", text: $model.showAutoplaySearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("showAutoplaySearchField")
                Toggle("When a show is caught up, continue with the next followed show", isOn: Binding(
                    get: { model.showAutoplay.continuesAcrossFollowedShows },
                    set: { model.setShowAutoplayContinuesAcrossFollowedShows($0) }
                ))
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("showAutoplayAcrossShowsToggle")
            }
            .padding(.horizontal)
            HStack {
                Button(model.currentShowAutoplayToggleTitle) { model.toggleCurrentShowAutoplay() }
                    .disabled(!model.canToggleCurrentShowAutoplay)
                    .accessibilityIdentifier("showAutoplayCurrentShowButton")
                Button("Autoplay Followed Shows") { model.enableShowAutoplayForFollowedShows() }
                    .disabled(!model.canEnableShowAutoplayForFollowedShows)
                    .accessibilityIdentifier("showAutoplayFollowedShowsButton")
                Spacer()
                Button("Turn Off All", role: .destructive) { model.disableAllShowAutoplay() }
                    .disabled(!model.canDisableAllShowAutoplay)
                    .accessibilityIdentifier("showAutoplayTurnOffAllButton")
            }
            .padding(.horizontal)
            .padding(.top, 8)
            if let error = model.showAutoplayErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .accessibilityIdentifier("showAutoplayError")
            }
            if let status = model.showAutoplayStatusText {
                Text(status)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .accessibilityIdentifier("showAutoplayStatus")
            }
            List(model.visibleShowAutoplayRows) { row in
                HStack {
                    Toggle("", isOn: Binding(
                        get: { row.isEnabled },
                        set: { model.setShowAutoplay($0, forShow: row.showKey, showName: row.showName) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("showAutoplayToggle-\(row.showKey)")
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(row.showName)
                            if row.isFollowed {
                                Image(systemName: "heart.fill")
                                    .foregroundStyle(.secondary)
                                    .help("Followed show")
                            }
                        }
                        Text(ShowAutoplayLog.detailText(for: row))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Order", selection: Binding(
                        get: { row.order },
                        set: { model.setShowAutoplayOrder($0, forShow: row.showKey) }
                    )) {
                        ForEach(ShowAutoplayOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                    .disabled(!row.isEnabled)
                    .accessibilityIdentifier("showAutoplayOrder-\(row.showKey)")
                    if row.isMissingFromLibrary {
                        Button("Remove") { model.removeShowAutoplay(forShow: row.showKey) }
                            .accessibilityIdentifier("showAutoplayRemove-\(row.showKey)")
                    }
                }
                .padding(.vertical, 2)
            }
            .accessibilityIdentifier("showAutoplayList")
            Text("When an episode of an autoplay show finishes and nothing is waiting in Up Next, the next episode starts. Sleep timers that stop at the end of a track or queue keep playback stopped.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .frame(minWidth: 640, minHeight: 460)
    }
}
