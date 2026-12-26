import AppKit
import UniformTypeIdentifiers
import Combine
import SwiftUI
import AudioPlayerCore

public struct AudioPlayerRootView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onRequestImportFolder: (() -> Void)?
    private let onRequestImportFiles: (() -> Void)?
    @State private var isShowingListeningStatistics = false

    public init(
        model: PlayerViewModel,
        onRequestImportFolder: (() -> Void)? = nil,
        onRequestImportFiles: (() -> Void)? = nil
    ) {
        self.model = model
        self.onRequestImportFolder = onRequestImportFolder
        self.onRequestImportFiles = onRequestImportFiles
    }

    public var body: some View {
        NavigationSplitView {
            LibrarySidebarView(model: model, onRequestAddFolder: onRequestImportFolder)
        } content: {
            LibraryTrackListView(model: model)
        } detail: {
            HSplitView {
                PlaybackQueueView(model: model)
                ChaptersAndBookmarksView(model: model)
                if model.isTranscriptPanelPresented {
                    TranscriptView(model: model)
                }
            }
        }
        .safeAreaInset(edge: .top) {
            VStack(spacing: 0) {
                if let warning = model.libraryRecoveryWarningText, !model.isLibraryRecoveryWarningDismissed {
                    LibraryRecoveryWarningBanner(model: model, warning: warning)
                }
                if let warning = model.resumeRecoveryWarningText, !model.isResumeRecoveryWarningDismissed {
                    ResumeRecoveryWarningBanner(model: model, warning: warning)
                }
                if let warning = model.preferencesRecoveryWarningText, !model.isPreferencesRecoveryWarningDismissed {
                    PreferencesRecoveryWarningBanner(model: model, warning: warning)
                }
                if let summary = model.importSummaryText {
                    ImportSummaryBanner(model: model, summary: summary)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            PlayerControlBar(model: model)
        }
        .sheet(isPresented: $isShowingListeningStatistics) {
            ListeningStatisticsView(model: model) { isShowingListeningStatistics = false }
        }
        .sheet(isPresented: $model.isShortcutListPresented) {
            KeyboardShortcutListView(model: model) { model.isShortcutListPresented = false }
        }
        .sheet(isPresented: $model.isShowVolumeListPresented) {
            ShowVolumesView(model: model) { model.isShowVolumeListPresented = false }
        }
        .sheet(isPresented: $model.isDuplicateTracksPresented) {
            DuplicateTracksView(model: model) { model.isDuplicateTracksPresented = false }
        }
        .sheet(isPresented: $model.isListeningJournalPresented) {
            ListeningJournalView(model: model) { model.isListeningJournalPresented = false }
        }
        .sheet(isPresented: $model.isListeningCalendarPresented) {
            ListeningCalendarView(model: model) { model.isListeningCalendarPresented = false }
        }
        .sheet(isPresented: $model.isCatchUpPlannerPresented) {
            CatchUpPlannerView(model: model) { model.closeCatchUpPlanner() }
        }
        .sheet(isPresented: $model.isBingeBuilderPresented) {
            BingeBuilderView(model: model) { model.closeBingeBuilder() }
        }
        .sheet(isPresented: $model.isAllBookmarksPresented) {
            AllBookmarksView(model: model) { model.closeAllBookmarks() }
        }
        .sheet(isPresented: $model.isEpisodeSpeedOverridesPresented) {
            EpisodeSpeedOverridesView(model: model) { model.closeEpisodeSpeedOverrides() }
        }
        .sheet(isPresented: $model.isFollowedShowsPresented) {
            FollowedShowsView(model: model) { model.closeFollowedShows() }
        }
        .sheet(isPresented: $model.isFollowedShowInboxPresented) {
            FollowedShowInboxView(model: model) { model.closeFollowedShowInbox() }
        }
        .sheet(isPresented: $model.isShowAutoplayPresented) {
            ShowAutoplayView(model: model) { model.closeShowAutoplay() }
        }
        .sheet(isPresented: $model.isShowPriorityPresented) {
            ShowPriorityView(model: model) { model.closeShowPriority() }
        }
        .sheet(isPresented: $model.isLibraryFileHealthPresented) {
            LibraryFileHealthView(model: model) { model.closeLibraryFileHealth() }
        }
        .sheet(isPresented: $model.isListeningRecapPresented) {
            ListeningRecapView(model: model) { model.closeListeningRecap() }
        }
        .sheet(isPresented: $model.isStorageUsagePresented) {
            StorageUsageView(model: model) { model.closeStorageUsage() }
        }
        .toolbar {
            ToolbarItemGroup {
                Button { onRequestImportFolder?() } label: { Label("Import Folder", systemImage: "folder.badge.plus") }
                    .disabled(onRequestImportFolder == nil)
                Button { onRequestImportFiles?() } label: { Label("Import Files", systemImage: "doc.badge.plus") }
                    .disabled(onRequestImportFiles == nil)
                Button { model.pruneMissingLibraryTracks() } label: { Label("Remove Missing", systemImage: "trash") }
                    .disabled(model.missingLibraryTrackCount == 0)
                Button {
                    Task { await model.refreshLibrary() }
                } label: { Label("Refresh Library", systemImage: "arrow.clockwise") }
                Button { isShowingListeningStatistics = true } label: { Label("Statistics", systemImage: "chart.bar.xaxis") }
                Button { model.isDuplicateTracksPresented = true } label: { Label(model.duplicateTracksButtonTitle, systemImage: "doc.on.doc") }
                    .help("Find duplicate tracks")
                    .accessibilityIdentifier("duplicateTracksButton")
                Button { model.isListeningJournalPresented = true } label: { Label(model.listeningJournalButtonTitle, systemImage: "book") }
                    .help("Listening Journal")
                    .accessibilityIdentifier("listeningJournalButton")
                Button { model.presentListeningCalendar() } label: { Label(model.listeningCalendarButtonTitle, systemImage: "calendar") }
                    .help("Listening Calendar")
                    .accessibilityIdentifier("listeningCalendarButton")
                Button { model.presentCatchUpPlanner() } label: { Label(model.catchUpPlannerButtonTitle, systemImage: "calendar.badge.clock") }
                    .help("Catch-Up Planner")
                    .accessibilityIdentifier("catchUpPlannerButton")
                Button { model.presentBingeBuilder() } label: { Label(model.bingeBuilderButtonTitle, systemImage: "play.rectangle.on.rectangle") }
                    .help("Show Binge Builder")
                    .accessibilityIdentifier("bingeBuilderButton")
                Button { model.presentAllBookmarks() } label: { Label(model.allBookmarksButtonTitle, systemImage: "bookmark.square") }
                    .help("All Bookmarks")
                    .accessibilityIdentifier("allBookmarksButton")
                Button { model.presentEpisodeSpeedOverrides() } label: { Label(model.episodeSpeedOverridesButtonTitle, systemImage: "speedometer") }
                    .help("Episode Speeds")
                    .accessibilityIdentifier("episodeSpeedOverridesButton")
                Button { model.presentFollowedShows() } label: { Label(model.followedShowsButtonTitle, systemImage: "heart") }
                    .help("Followed Shows")
                    .accessibilityIdentifier("followedShowsButton")
                Button { model.presentFollowedShowInbox() } label: { Label(model.followedShowInboxSidebarTitle, systemImage: "tray.and.arrow.down") }
                    .help("New Episodes from Followed Shows")
                    .accessibilityIdentifier("followedShowInboxButton")
                Button { model.presentShowAutoplay() } label: { Label(model.showAutoplayButtonTitle, systemImage: "play.circle") }
                    .help("Show Autoplay")
                    .accessibilityIdentifier("showAutoplayButton")
                Button { model.presentShowPriority() } label: { Label(model.showPriorityButtonTitle, systemImage: "line.3.horizontal.decrease.circle") }
                    .help("Show Priorities")
                    .accessibilityIdentifier("showPriorityButton")
                Button { model.presentLibraryFileHealth() } label: { Label(model.libraryFileHealthButtonTitle, systemImage: "stethoscope") }
                    .help("Library File Health")
                    .accessibilityIdentifier("libraryFileHealthButton")
                Button { model.presentListeningRecap() } label: { Label("Recap", systemImage: "chart.bar.doc.horizontal") }
                    .help("Listening Recap")
                    .accessibilityIdentifier("listeningRecapButton")
                Button { model.presentStorageUsage() } label: { Label(model.storageUsageButtonTitle, systemImage: "internaldrive") }
                    .help("Library Storage")
                    .accessibilityIdentifier("storageUsageButton")
                Button { model.presentEpisodeNoteEditorForCurrentTrack() } label: { Label("Note", systemImage: "note.text") }
                    .disabled(!model.canOpenEpisodeNoteForCurrentTrack)
                    .help("Episode Note")
                    .accessibilityIdentifier("episodeNoteButton")
                Button { model.toggleTranscriptPanel() } label: { Label("Transcript", systemImage: "text.quote") }
                    .help(model.isTranscriptPanelPresented ? "Hide Transcript" : "Show Transcript")
                    .accessibilityIdentifier("transcriptToggleButton")
                Button { model.isShortcutListPresented = true } label: { Label("Shortcuts", systemImage: "keyboard") }
                    .help("Keyboard Shortcuts")
                    .accessibilityIdentifier("keyboardShortcutsButton")
                    .help(model.listeningStatisticsButtonHelp)
            }
        }
    }
}

public struct ImportSummaryBanner: View {
    @ObservedObject private var model: PlayerViewModel
    private let summary: String

    public init(model: PlayerViewModel, summary: String) {
        self.model = model
        self.summary = summary
    }

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "tray.and.arrow.down")
            Text(summary)
                .font(.callout)
            if let rejected = model.lastImportResult?.rejections, !rejected.isEmpty {
                Text(rejected.map { $0.url.lastPathComponent }.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Add to Queue") { model.enqueueImportedTracks() }
                .disabled(model.lastImportResult?.tracks.isEmpty ?? true)
            Button { model.clearImportSummary() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

public struct PlayerControlBar: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var scrubProgress: Double?
    @State private var isShowingCustomSleepTimer = false
    @State private var isShowingErrorHistory = false
    @State private var customSleepMinutesText = ""
    @State private var isShowingClockSleepTimer = false
    @State private var clockSleepTimeText = ""
    @State private var isShowingGoToTime = false
    @State private var goToTimeText = ""
    @State private var audioClipEditorTarget: AudioClipEditorTarget?

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 6) {
            if let message = model.errorBannerMessage {
                PlaybackErrorBanner(model: model, message: message)
            }
            SegmentLoopRangeIndicator(model: model)
            LiveTranscriptCaption(model: model)
            if let dueText = model.dueReminderBannerText {
                HStack {
                    Label(dueText, systemImage: "bell.badge")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("dueReminderBannerText")
                    Button("Show Reminders") { model.selectListeningReminders() }
                        .font(.caption)
                    Button("Play First Due") { model.playFirstDueReminder() }
                        .font(.caption)
                }
            }
            if let clipStatus = model.activeAudioClipTitle ?? model.audioClipMarksText ?? model.audioClipStatusText {
                HStack {
                    Label(clipStatus, systemImage: "scissors")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("audioClipPlayerBarStatus")
                    if let error = model.audioClipErrorText {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            } else if let error = model.audioClipErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("audioClipPlayerBarError")
            }
            HStack {
                Text(TimeFormatting.clock(model.currentTime))
                Slider(
                    value: Binding(
                        get: { scrubProgress ?? model.progress },
                        set: { scrubProgress = $0 }
                    ),
                    in: 0...1,
                    onEditingChanged: { editing in
                        if !editing, let scrubProgress {
                            model.seek(toProgress: scrubProgress)
                            self.scrubProgress = nil
                        }
                    }
                )
                .disabled(model.duration <= 0)
                Button {
                    model.cycleTrackTimeDisplayMode()
                } label: {
                    Text(model.trailingTimeText(scrubProgress: scrubProgress))
                        .monospacedDigit()
                }
                .buttonStyle(.plain)
                .help(model.trackTimeDisplayHelp)
                .accessibilityLabel(model.trackTimeDisplayAccessibilityLabel)
                .accessibilityIdentifier("trailingTimeLabel")
                .contextMenu {
                    ForEach(model.trackTimeDisplayModes, id: \.self) { mode in
                        Button {
                            model.setTrackTimeDisplayMode(mode)
                        } label: {
                            if model.isTrackTimeDisplayModeSelected(mode) {
                                Label(mode.title, systemImage: "checkmark")
                            } else {
                                Text(mode.title)
                            }
                        }
                    }
                }
                if let title = model.returnToPreviousSeekPositionTitle {
                    Button(title) { model.returnToPreviousSeekPosition() }
                        .buttonStyle(.borderless)
                        .help(model.returnToPreviousSeekPositionHelp)
                        .accessibilityIdentifier("returnToPreviousSeekPositionButton")
                        .contextMenu {