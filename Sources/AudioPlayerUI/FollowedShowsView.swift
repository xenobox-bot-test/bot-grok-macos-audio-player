import SwiftUI
import AudioPlayerCore

struct FollowedShowsView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Followed Shows")
                    .font(.title2)
                Spacer()
                Text(model.followedShowsSummaryText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("followedShowsSummary")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            HStack {
                TextField("Search shows and next episodes", text: $model.followedShowsSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("followedShowsSearchField")
                Picker("Sort", selection: Binding(
                    get: { model.followedShowsPreferences.sort },
                    set: { model.setFollowedShowsSort($0) }
                )) {
                    ForEach(FollowedShowSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .frame(width: 190)
                .accessibilityIdentifier("followedShowsSortPicker")
                Toggle("Only With Unplayed", isOn: Binding(
                    get: { model.followedShowsPreferences.showsOnlyWithUnfinished },
                    set: { model.setFollowedShowsOnlyWithUnfinished($0) }
                ))
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("followedShowsOnlyUnfinishedToggle")
            }
            .padding(.horizontal)
            HStack {
                Button(model.currentShowFollowToggleTitle ?? "Follow Current Show") { model.toggleFollowCurrentShow() }
                    .disabled(!model.canFollowCurrentShow)
                    .accessibilityIdentifier("followedShowsFollowCurrentButton")
                Button("Follow Shows with Unplayed Episodes") { model.followShowsWithUnfinishedEpisodes() }
                    .disabled(!model.canFollowShowsWithUnfinishedEpisodes)
                    .accessibilityIdentifier("followedShowsFollowUnfinishedButton")
                Button("Play All Unplayed") { model.playAllUnfinishedFollowedEpisodes() }
                    .disabled(!model.canPlayAllUnfinishedFollowedEpisodes)
                    .accessibilityIdentifier("followedShowsPlayAllButton")
                Spacer()
                Button("Unfollow All", role: .destructive) { model.unfollowAllShows() }
                    .disabled(model.followedShowRows.isEmpty)
                    .accessibilityIdentifier("followedShowsUnfollowAllButton")
            }
            .padding(.horizontal)
            .padding(.top, 8)
            if let error = model.followedShowErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("followedShowsErrorText")
            } else if let status = model.followedShowStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("followedShowsStatusText")
            }
            List {
                Section("Followed") {
                    if model.visibleFollowedShowRows.isEmpty {
                        Text(model.followedShowsEmptyText)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("followedShowsEmptyText")
                    } else {
                        ForEach(model.visibleFollowedShowRows) { row in
                            FollowedShowRowView(model: model, row: row)
                        }
                    }
                }
                if !model.followedShowCandidates.isEmpty {
                    Section("Other Shows in the Library") {
                        ForEach(model.followedShowCandidates) { candidate in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.showName)
                                        .lineLimit(1)
                                    Text(FollowedShowLog.countText(candidate.episodeCount, singular: "episode", plural: "episodes") + ", \(candidate.unfinishedCount) unplayed")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Follow") { model.followShowCandidate(candidate.showKey) }
                                    .accessibilityIdentifier("followedShowCandidateFollowButton")
                            }
                        }
                    }
                }
            }
        }
        .frame(minWidth: 640, minHeight: 460)
    }
}

struct FollowedShowRowView: View {
    @ObservedObject var model: PlayerViewModel
    let row: FollowedShowRow

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: row.isCaughtUp ? "checkmark.circle" : "heart.fill")
                .foregroundStyle(row.isCaughtUp ? Color.secondary : Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.showName)
                    .lineLimit(1)
                Text(FollowedShowLog.detailText(for: row))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let next = FollowedShowLog.nextEpisodeText(for: row) {
                    Text(next)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button(model.nextEpisodeButtonTitle(forShow: row.showKey)) { model.playNextEpisode(ofShow: row.showKey) }
                .disabled(!model.canPlayNextEpisode(ofShow: row.showKey))
                .accessibilityIdentifier("followedShowPlayNextButton")
            Button("Add Unplayed to Up Next") { model.addUnfinishedEpisodesToQueue(ofShow: row.showKey) }
                .disabled(row.unfinishedCount == 0)
                .accessibilityIdentifier("followedShowAddUnplayedButton")
            Button("Unfollow") { model.unfollowShow(showKey: row.showKey) }
                .accessibilityIdentifier("followedShowUnfollowButton")
        }
        .padding(.vertical, 2)
        .accessibilityIdentifier("followedShowRow")
    }
}

struct FollowedShowsSidebarSection: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Section("Followed Shows") {
            Button {
                model.presentFollowedShows()
            } label: {
                Label(model.followedShowsButtonTitle, systemImage: "heart")
            }
            .buttonStyle(.plain)
            .help("Shows you follow, with the next episode to hear")
            .accessibilityIdentifier("followedShowsSidebarRow")
            ForEach(model.followedShowsSidebarRows) { row in
                HStack {
                    Button {
                        model.playNextEpisode(ofShow: row.showKey)
                    } label: {
                        HStack {
                            Text(row.showName)
                                .lineLimit(1)
                            Spacer()
                            if let badge = model.followedShowBadgeText(forShow: row.showKey) {
                                Text(badge)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canPlayNextEpisode(ofShow: row.showKey))
                    .help(FollowedShowLog.nextEpisodeText(for: row) ?? FollowedShowLog.detailText(for: row))
                    .accessibilityIdentifier("followedShowSidebarShowRow")
                }
                .contextMenu {
                    Button(model.nextEpisodeButtonTitle(forShow: row.showKey)) { model.playNextEpisode(ofShow: row.showKey) }
                        .disabled(!model.canPlayNextEpisode(ofShow: row.showKey))
                    Button("Add Unplayed to Up Next") { model.addUnfinishedEpisodesToQueue(ofShow: row.showKey) }
                        .disabled(row.unfinishedCount == 0)
                    Button("Open Followed Shows") { model.presentFollowedShows() }
                    Divider()
                    Button("Unfollow") { model.unfollowShow(showKey: row.showKey) }
                }
            }
        }
    }
}
