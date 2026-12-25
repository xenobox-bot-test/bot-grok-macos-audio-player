import SwiftUI
import AudioPlayerCore

struct FollowedShowInboxView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("New Episodes")
                    .font(.title2)
                Spacer()
                Text(model.followedShowInboxSummaryText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("followedShowInboxSummary")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            HStack {
                TextField("Search new episodes and shows", text: $model.followedShowInboxSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("followedShowInboxSearchField")
                Picker("Show", selection: Binding(
                    get: { model.followedShowInboxSelectedShowFilter ?? "" },
                    set: { model.setFollowedShowInboxShowFilter($0.isEmpty ? nil : $0) }
                )) {
                    Text("All Followed Shows").tag("")
                    ForEach(model.followedShowInboxShowFilters) { filter in
                        Text(filter.title).tag(filter.showKey)
                    }
                }
                .frame(width: 220)
                .accessibilityIdentifier("followedShowInboxShowFilterPicker")
                Picker("Sort", selection: Binding(
                    get: { model.followedShowInbox.preferences.sort },
                    set: { model.setFollowedShowInboxSort($0) }
                )) {
                    ForEach(FollowedShowInboxSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .frame(width: 180)
                .accessibilityIdentifier("followedShowInboxSortPicker")
            }
            .padding(.horizontal)
            HStack {
                Button("Play Next New") { model.playNextNewFollowedEpisode() }
                    .disabled(!model.canPlayNextNewFollowedEpisode)
                    .accessibilityIdentifier("followedShowInboxPlayNextNewButton")
                Button("Add All New to Up Next") { model.addVisibleNewFollowedEpisodesToQueue() }
                    .disabled(!model.canAddVisibleNewFollowedEpisodesToQueue)
                    .accessibilityIdentifier("followedShowInboxAddAllButton")
                Button("Mark All Seen") { model.markVisibleNewFollowedEpisodesSeen() }
                    .disabled(!model.canMarkVisibleNewFollowedEpisodesSeen)
                    .accessibilityIdentifier("followedShowInboxMarkAllSeenButton")
                Spacer()
                Button("Followed Shows") { model.closeFollowedShowInbox(); model.presentFollowedShows() }
                    .accessibilityIdentifier("followedShowInboxOpenFollowedShowsButton")
            }
            .padding(.horizontal)
            .padding(.top, 8)
            if let error = model.followedShowInboxErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("followedShowInboxErrorText")
            } else if let status = model.followedShowInboxStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("followedShowInboxStatusText")
            }
            List {
                if model.visibleFollowedShowInboxRows.isEmpty {
                    Text(model.followedShowInboxEmptyText)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("followedShowInboxEmptyText")
                } else {
                    ForEach(model.visibleFollowedShowInboxRows) { row in
                        FollowedShowInboxRowView(model: model, row: row)
                    }
                }
            }
        }
        .frame(minWidth: 680, minHeight: 460)
    }
}

struct FollowedShowInboxRowView: View {
    @ObservedObject var model: PlayerViewModel
    let row: FollowedShowInboxRow

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .lineLimit(1)
                Text(FollowedShowInboxLog.detailText(for: row) + ", " + model.followedShowInboxDiscoveredText(for: row))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Play") { model.playNewFollowedEpisode(trackID: row.trackID) }
                .accessibilityIdentifier("followedShowInboxPlayButton")
            Button("Add to Up Next") { model.addNewFollowedEpisodeToQueue(trackID: row.trackID) }
                .accessibilityIdentifier("followedShowInboxAddButton")
            Button("Mark Seen") { model.markNewFollowedEpisodeSeen(trackID: row.trackID) }
                .accessibilityIdentifier("followedShowInboxMarkSeenButton")
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button("Play") { model.playNewFollowedEpisode(trackID: row.trackID) }
            Button("Add to Up Next") { model.addNewFollowedEpisodeToQueue(trackID: row.trackID) }
            Button("Mark Seen") { model.markNewFollowedEpisodeSeen(trackID: row.trackID) }
            Divider()
            Button("Only This Show") { model.setFollowedShowInboxShowFilter(row.showKey) }
            Button("Mark Show Seen") { model.markNewFollowedEpisodesSeen(ofShow: row.showKey) }
        }
        .accessibilityIdentifier("followedShowInboxRow")
    }
}

struct FollowedShowInboxSidebarSection: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Section("New Episodes") {
            Button {
                model.presentFollowedShowInbox()
            } label: {
                HStack {
                    Label("New Episodes", systemImage: "tray.and.arrow.down")
                    Spacer()
                    if model.followedShowInboxCount > 0 {
                        Text("\(model.followedShowInboxCount)")
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Episodes added to shows you follow since you last checked")
            .accessibilityIdentifier("followedShowInboxSidebarRow")
            ForEach(model.followedShowInboxShowFilters) { filter in
                Button {
                    model.setFollowedShowInboxShowFilter(filter.showKey)
                    model.presentFollowedShowInbox()
                } label: {
                    HStack {
                        Text(filter.showName)
                            .lineLimit(1)
                        Spacer()
                        Text("\(filter.newCount)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show new episodes of \(filter.showName)")
                .accessibilityIdentifier("followedShowInboxSidebarShowRow")
            }
        }
    }
}
