import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct PodcastSubscriptionRenameTarget: Identifiable, Equatable {
    let id: UUID
    let currentName: String
}

struct PodcastFeedsSidebarSection: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var renameTarget: PodcastSubscriptionRenameTarget?
    @Binding var subscriptionPendingRemoval: UUID?
    @State private var isImportingFeed = false

    var body: some View {
        Section("Podcast Feeds") {
            if !model.podcastSubscriptions.isEmpty {
                Label(model.podcastInboxSidebarTitle, systemImage: "tray")
                    .tag(LibrarySidebarSelection.podcastInbox)
                    .accessibilityIdentifier("podcastInboxSidebarRow")
            }
            ForEach(model.podcastSubscriptions) { subscription in
                Label(model.podcastSubscriptionSidebarTitle(subscription), systemImage: "dot.radiowaves.up.forward")
                    .tag(LibrarySidebarSelection.podcastSubscription(subscription.id))
                    .help(subscription.summary ?? subscription.title)
                    .contextMenu {
                        Button("Refresh from Feed File") { model.refreshPodcastSubscription(id: subscription.id) }
                            .disabled(subscription.sourcePath == nil)
                        Button("Rename Show…") { renameTarget = PodcastSubscriptionRenameTarget(id: subscription.id, currentName: subscription.title) }
                        Button("Archive Inbox Episodes") { model.archiveAllInboxEpisodes(subscriptionID: subscription.id) }
                            .disabled(subscription.inboxCount == 0)
                        Button("Move Up") { model.movePodcastSubscription(id: subscription.id, by: -1) }
                            .disabled(!model.canMovePodcastSubscription(id: subscription.id, by: -1))
                        Button("Move Down") { model.movePodcastSubscription(id: subscription.id, by: 1) }
                            .disabled(!model.canMovePodcastSubscription(id: subscription.id, by: 1))
                        Divider()
                        Button("Unsubscribe", role: .destructive) { subscriptionPendingRemoval = subscription.id }
                    }
                    .accessibilityIdentifier("podcastSubscriptionSidebarRow")
            }
            Button {
                isImportingFeed = true
            } label: {
                Label("Subscribe from Feed File…", systemImage: "plus")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("subscribeFromFeedFileButton")
            .fileImporter(
                isPresented: $isImportingFeed,
                allowedContentTypes: PodcastFeedFileTypes.allowed,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    model.subscribeToPodcastFeeds(at: urls)
                case .failure(let error):
                    model.reportPodcastFeedImportFailure(error)
                }
            }
            if let status = model.podcastFeedStatusText, model.podcastFeedSelection == nil {
                podcastFeedMessage(status, color: .secondary, identifier: "podcastFeedSidebarStatus") {
                    model.clearPodcastFeedStatus()
                }
            }
            if let error = model.podcastFeedErrorText, model.podcastFeedSelection == nil {
                podcastFeedMessage(error, color: .red, identifier: "podcastFeedSidebarError") {
                    model.clearPodcastFeedError()
                }
            }
        }
    }

    private func podcastFeedMessage(_ text: String, color: Color, identifier: String, dismiss: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text)
                .font(.caption)
                .foregroundStyle(color)
                .accessibilityIdentifier(identifier)
            Spacer()
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
    }
}

enum PodcastFeedFileTypes {
    static var allowed: [UTType] {
        var types: [UTType] = [.xml]
        for ext in ["rss", "atom"] {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }
}

extension PlayerViewModel {
    public func reportPodcastFeedImportFailure(_ error: Error) {
        podcastFeedErrorText = "Could not open the feed file. \(error.localizedDescription)"
        touch()
    }
}

struct PodcastSubscriptionRenameForm: View {
    @ObservedObject var model: PlayerViewModel
    let target: PodcastSubscriptionRenameTarget
    let onClose: () -> Void
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename Show")
                .font(.headline)
            TextField("Show Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 280)
                .onSubmit(save)
                .accessibilityIdentifier("podcastSubscriptionRenameField")
            if let error = model.podcastFeedErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    model.clearPodcastFeedError()
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                Button("Rename", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .onAppear {
            name = target.currentName
            model.clearPodcastFeedError()
        }
    }

    private func save() {
        if model.renamePodcastSubscription(id: target.id, to: name) {
            onClose()
        }
    }
}

struct PodcastFeedEpisodeListView: View {
    @ObservedObject var model: PlayerViewModel
    @State private var isRefreshingFromFile = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.visiblePodcastEpisodeRows.isEmpty {
                Spacer()
                Text(model.podcastFeedEmptyText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("podcastFeedEmptyText")
                Spacer()
            } else {
                List(model.visiblePodcastEpisodeRows) { row in
                    PodcastFeedEpisodeRowView(model: model, row: row)
                }
            }
        }
        .navigationTitle(model.podcastFeedContentTitle)
        .fileImporter(
            isPresented: $isRefreshingFromFile,
            allowedContentTypes: PodcastFeedFileTypes.allowed,
            allowsMultipleSelection: false
        ) { result in
            guard let subscription = model.selectedPodcastSubscription else { return }
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    model.refreshPodcastSubscription(id: subscription.id, from: url)
                }
            case .failure(let error):
                model.reportPodcastFeedImportFailure(error)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.podcastFeedSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .accessibilityIdentifier("podcastFeedSummaryText")
                Spacer()
                TextField("Search episodes", text: $model.podcastEpisodeSearchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .accessibilityIdentifier("podcastEpisodeSearchField")
            }
            HStack {
                if model.podcastFeedSelection != .inbox {
                    Picker("Episodes", selection: $model.podcastEpisodeFilter) {
                        ForEach(PodcastEpisodeFilter.allCases) { filter in
                            Text(filter.title).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityIdentifier("podcastEpisodeFilterPicker")
                }
                Spacer()
                if model.podcastFeedSelection == .inbox {
                    Button("Add Inbox to Queue") { model.addPodcastInboxToQueue() }
                        .disabled(!model.canAddPodcastInboxToQueue)
                        .accessibilityIdentifier("addPodcastInboxToQueueButton")
                    Button("Archive All Inbox") { model.archiveAllInboxEpisodes() }
                        .disabled(!model.canArchiveVisibleInboxEpisodes)
                        .accessibilityIdentifier("archiveAllPodcastInboxButton")
                    Button("Refresh All") { model.refreshAllPodcastSubscriptions() }
                        .accessibilityIdentifier("refreshAllPodcastSubscriptionsButton")
                } else if let subscription = model.selectedPodcastSubscription {
                    Button("Refresh") { model.refreshPodcastSubscription(id: subscription.id) }
                        .disabled(subscription.sourcePath == nil)
                        .help("Reads the saved feed file again and adds new episodes to the inbox")
                        .accessibilityIdentifier("refreshPodcastSubscriptionButton")
                    Button("Refresh from File…") { isRefreshingFromFile = true }
                        .accessibilityIdentifier("refreshPodcastSubscriptionFromFileButton")
                    Button("Archive Inbox") { model.archiveAllInboxEpisodes(subscriptionID: subscription.id) }
                        .disabled(subscription.inboxCount == 0)
                        .accessibilityIdentifier("archivePodcastSubscriptionInboxButton")
                }
            }
            if let status = model.podcastFeedStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("podcastFeedStatusText")
            }
            if let error = model.podcastFeedErrorText {
                HStack {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("podcastFeedErrorText")
                    Button("Dismiss") { model.clearPodcastFeedError() }
                        .buttonStyle(.link)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct PodcastFeedEpisodeRowView: View {
    @ObservedObject var model: PlayerViewModel
    let row: PodcastEpisodeRow

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: stateImage)
                .foregroundStyle(row.episode.inboxState == .inbox ? Color.accentColor : Color.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.episode.title)
                    .fontWeight(row.episode.inboxState == .inbox ? .semibold : .regular)
                    .lineLimit(2)
                Text(model.podcastEpisodeDetailText(row))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let summary = row.episode.summary {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            if row.isInLibrary {
                Button {
                    model.playPodcastEpisode(subscriptionID: row.subscriptionID, episodeID: row.episode.id)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(.borderless)
                .help("Play this episode")
                .accessibilityIdentifier("playPodcastEpisodeButton")
            }
            Menu {
                episodeActions
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityIdentifier("podcastEpisodeMenu")
        }
        .padding(.vertical, 4)
        .contextMenu {
            episodeActions
        }
        .accessibilityIdentifier("podcastEpisodeRow")
    }

    private var stateImage: String {
        switch row.episode.inboxState {
        case .inbox: return "circle.fill"
        case .queued: return "text.line.first.and.arrowtriangle.forward"
        case .archived: return "archivebox"
        }
    }

    @ViewBuilder
    private var episodeActions: some View {
        Button("Play") { model.playPodcastEpisode(subscriptionID: row.subscriptionID, episodeID: row.episode.id) }
            .disabled(!row.isInLibrary)
        Button("Add to Queue") { model.addPodcastEpisodeToQueue(subscriptionID: row.subscriptionID, episodeID: row.episode.id) }
            .disabled(!row.isInLibrary)
        Divider()
        if row.episode.inboxState != .queued {
            Button("Mark as Queued") { model.setPodcastEpisodeState(subscriptionID: row.subscriptionID, episodeID: row.episode.id, .queued) }
        }
        if row.episode.inboxState != .archived {
            Button("Archive") { model.setPodcastEpisodeState(subscriptionID: row.subscriptionID, episodeID: row.episode.id, .archived) }
        }
        if row.episode.inboxState != .inbox {
            Button("Move Back to Inbox") { model.setPodcastEpisodeState(subscriptionID: row.subscriptionID, episodeID: row.episode.id, .inbox) }
        }
        if model.podcastFeedSelection == .inbox {
            Divider()
            Button("Show \(row.showTitle)") { model.selectPodcastSubscription(id: row.subscriptionID) }
        }
    }
}
