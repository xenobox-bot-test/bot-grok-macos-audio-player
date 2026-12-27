import AppKit
import SwiftUI
import AudioPlayerCore

public struct MiniPlayerView: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var scrubProgress: Double?
    @State private var showsSleepChoices = false
    @State private var showsChapterPicker = false
    @State private var showsBookmarks = false
    @State private var showsPlaybackSettings = false
    @State private var showsEqualizer = false
    @State private var showsSegmentLoop = false
    @State private var showsShowNotes = false
    @State private var showsSkipTrim = false
    @State private var showsAudioOutputBalance = false
    @State private var showsClipShare = false
    @State private var showsHistory = false
    @State private var showsGoals = false
    @State private var showsReview = false
    @State private var showsSaved = false
    @State private var showsShowPreferences = false
    @State private var showsQuickPicks = false
    @State private var showsJournal = false
    @State private var showsTranscript = false
    @State private var showsFlashcards = false
    @State private var showsLibraryTranscriptSearch = false
    @State private var showsDictationPractice = false
    @State private var showsContentIntegrity = false
    @State private var showsPortableBundle = false

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            HStack(alignment: .center, spacing: 12) {
                if model.miniPlayerShowsArtwork {
                    artwork
                }
                VStack(alignment: .leading, spacing: 6) {
                    trackText
                    if model.miniPlayerShowsProgress {
                        progressSection
                    }
                    transportControls
                }
            }
            if model.miniPlayerShowsVolume {
                volumeRow
            }
            if model.miniPlayerShowsUpNext {
                Divider()
                upNextSection
            }
            if let sleepStatus = model.miniPlayerSleepStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "moon.zzz")
                        .foregroundStyle(.secondary)
                    Text(sleepStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerSleepStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerSleepStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Sleep Timer Status")
                    .accessibilityIdentifier("miniPlayerDismissSleepStatusButton")
                }
            }
            if let chapterStatus = model.miniPlayerChapterStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet.rectangle")
                        .foregroundStyle(.secondary)
                    Text(chapterStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerChapterStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerChapterStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Chapter Status")
                    .accessibilityIdentifier("miniPlayerDismissChapterStatusButton")
                }
            }
            if let bookmarkStatus = model.miniPlayerBookmarkStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "bookmark")
                        .foregroundStyle(.secondary)
                    Text(bookmarkStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerBookmarkStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerBookmarkStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Bookmark Status")
                    .accessibilityIdentifier("miniPlayerDismissBookmarkStatusButton")
                }
            }
            if let playbackStatus = model.miniPlayerPlaybackSettingsStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "speedometer")
                        .foregroundStyle(.secondary)
                    Text(playbackStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerPlaybackSettingsStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerPlaybackSettingsStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Playback Settings Status")
                    .accessibilityIdentifier("miniPlayerDismissPlaybackSettingsStatusButton")
                }
            }
            if let equalizerStatus = model.miniPlayerEqualizerStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "slider.vertical.3")
                        .foregroundStyle(.secondary)
                    Text(equalizerStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerEqualizerStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerEqualizerStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Equalizer Status")
                    .accessibilityIdentifier("miniPlayerDismissEqualizerStatusButton")
                }
            }
            if let showNotesStatus = model.miniPlayerShowNotesStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "note.text")
                        .foregroundStyle(.secondary)
                    Text(showNotesStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerShowNotesStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerShowNotesStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Show Notes Status")
                    .accessibilityIdentifier("miniPlayerDismissShowNotesStatusButton")
                }
            }
            if let skipTrimStatus = model.miniPlayerSkipTrimStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "goforward")
                        .foregroundStyle(.secondary)
                    Text(skipTrimStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerSkipTrimStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerSkipTrimStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Skip and Trim Status")
                    .accessibilityIdentifier("miniPlayerDismissSkipTrimStatusButton")
                }
            }
            if let audioOutputStatus = model.miniPlayerAudioOutputBalanceStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "speaker.wave.2")
                        .foregroundStyle(.secondary)
                    Text(audioOutputStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerAudioOutputBalanceStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerAudioOutputBalanceStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Audio Output and Balance Status")
                    .accessibilityIdentifier("miniPlayerDismissAudioOutputBalanceStatusButton")
                }
            }
            if let clipShareStatus = model.miniPlayerClipShareStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "scissors")
                        .foregroundStyle(.secondary)
                    Text(clipShareStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerClipShareStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerClipShareStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Clip and Share Status")
                    .accessibilityIdentifier("miniPlayerDismissClipShareStatusButton")
                }
            }
            if let goalsStatus = model.miniPlayerGoalsStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "chart.bar")
                        .foregroundStyle(.secondary)
                    Text(goalsStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerGoalsStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerGoalsStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Goals and Stats Status")
                    .accessibilityIdentifier("miniPlayerDismissGoalsStatusButton")
                }
            }
            if let historyStatus = model.miniPlayerHistoryStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(.secondary)
                    Text(historyStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerHistoryStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerHistoryStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Listening History Status")
                    .accessibilityIdentifier("miniPlayerDismissHistoryStatusButton")
                }
            }
            if let reviewStatus = model.miniPlayerReviewStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "star")
                        .foregroundStyle(.secondary)
                    Text(reviewStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerReviewStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerReviewStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Notes, Tags and Rating Status")
                    .accessibilityIdentifier("miniPlayerDismissReviewStatusButton")
                }
            }
            if let loopStatus = model.miniPlayerSegmentLoopStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "repeat")
                        .foregroundStyle(.secondary)
                    Text(loopStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerSegmentLoopStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerSegmentLoopStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss A-B Loop Status")
                    .accessibilityIdentifier("miniPlayerDismissSegmentLoopStatusButton")
                }
            }
            if let warning = model.miniPlayerRecoveryWarningText {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissMiniPlayerRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .accessibilityIdentifier("miniPlayerRecoveryWarning")
            }
        }
        .padding(12)
        .frame(width: CGFloat(model.miniPlayerWidth))
        .background(.regularMaterial)
        .accessibilityIdentifier("miniPlayerWindow")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label("Mini Player", systemImage: "pip")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                showsPlaybackSettings.toggle()
            } label: {
                Text(model.miniPlayerPlaybackSettingsBadgeText)
                    .font(.caption.monospacedDigit())
                    .fontWeight(model.miniPlayerPlaybackSettingsIsHighlighted ? .semibold : .regular)
                    .foregroundStyle(model.miniPlayerPlaybackSettingsIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerPlaybackSettingsButtonHelp)
            .accessibilityIdentifier("miniPlayerRate")
            .popover(isPresented: $showsPlaybackSettings, arrowEdge: .bottom) {
                MiniPlayerPlaybackSettingsView(model: model)
            }
            Button {
                showsEqualizer.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "slider.vertical.3")
                    Text(model.miniPlayerEqualizerBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerEqualizerIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerEqualizerIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerEqualizerButtonHelp)
            .accessibilityIdentifier("miniPlayerEqualizerButton")
            .popover(isPresented: $showsEqualizer, arrowEdge: .bottom) {
                MiniPlayerEqualizerView(model: model)
            }
            Button {
                showsSegmentLoop.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "repeat")
                    Text(model.miniPlayerSegmentLoopBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerSegmentLoopIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerSegmentLoopIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerSegmentLoopButtonHelp)
            .accessibilityIdentifier("miniPlayerSegmentLoopButton")
            .popover(isPresented: $showsSegmentLoop, arrowEdge: .bottom) {
                MiniPlayerSegmentLoopView(model: model)
            }
            Button {
                showsShowNotes.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "note.text")
                    Text(model.miniPlayerShowNotesBadgeText)
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerShowNotesIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerShowNotesIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerShowNotesButtonHelp)
            .accessibilityIdentifier("miniPlayerShowNotesButton")
            .popover(isPresented: $showsShowNotes, arrowEdge: .bottom) {
                MiniPlayerShowNotesView(model: model)
            }
            Button {
                showsSkipTrim.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "goforward")
                    Text(model.miniPlayerSkipTrimBadgeText)
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerSkipTrimIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerSkipTrimIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerSkipTrimButtonHelp)
            .accessibilityIdentifier("miniPlayerSkipTrimButton")
            .popover(isPresented: $showsSkipTrim, arrowEdge: .bottom) {
                MiniPlayerSkipTrimView(model: model)
            }
            Button {
                showsAudioOutputBalance.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: model.miniPlayerAudioOutputBalanceSymbolName)
                    Text(model.miniPlayerAudioOutputBalanceBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerAudioOutputBalanceIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerAudioOutputBalanceIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerAudioOutputBalanceButtonHelp)
            .accessibilityIdentifier("miniPlayerAudioOutputBalanceButton")
            .popover(isPresented: $showsAudioOutputBalance, arrowEdge: .bottom) {
                MiniPlayerAudioOutputBalanceView(model: model)
            }
            Button {
                showsClipShare.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "scissors")
                    Text(model.miniPlayerClipShareBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerClipShareIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerClipShareIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerClipShareButtonHelp)
            .accessibilityIdentifier("miniPlayerClipShareButton")
            .popover(isPresented: $showsClipShare, arrowEdge: .bottom) {
                MiniPlayerClipShareView(model: model)
            }
            Button {
                showsGoals.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: model.miniPlayerGoalsIsReached ? "target" : "chart.bar")
                    Text(model.miniPlayerGoalsBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerGoalsIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerGoalsIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerGoalsButtonHelp)
            .accessibilityIdentifier("miniPlayerGoalsButton")
            .popover(isPresented: $showsGoals, arrowEdge: .bottom) {
                MiniPlayerListeningGoalsView(model: model)
            }
            Button {
                showsHistory.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text(model.miniPlayerHistoryBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerHistoryIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerHistoryIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerHistoryButtonHelp)
            .accessibilityIdentifier("miniPlayerHistoryButton")
            .popover(isPresented: $showsHistory, arrowEdge: .bottom) {
                MiniPlayerListeningHistoryView(model: model)
            }
            Button {
                showsReview.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "star")
                    Text(model.miniPlayerReviewBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerReviewIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerReviewIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerReviewButtonHelp)
            .accessibilityIdentifier("miniPlayerReviewButton")
            .popover(isPresented: $showsReview, arrowEdge: .bottom) {
                MiniPlayerEpisodeReviewView(model: model)
            }
            Button {
                showsSaved.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: model.miniPlayerSavedCurrentIsFavorite ? "heart.fill" : "heart")
                    Text(model.miniPlayerSavedBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerSavedIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerSavedIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerSavedButtonHelp)
            .accessibilityIdentifier("miniPlayerSavedButton")
            .popover(isPresented: $showsSaved, arrowEdge: .bottom) {
                MiniPlayerSavedEpisodesView(model: model)
            }
            Button {
                showsShowPreferences.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "slider.horizontal.3")
                    Text(model.miniPlayerShowPreferencesBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerShowPreferencesIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerShowPreferencesIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerShowPreferencesButtonHelp)
            .accessibilityIdentifier("miniPlayerShowPreferencesButton")
            .popover(isPresented: $showsShowPreferences, arrowEdge: .bottom) {
                MiniPlayerShowPreferencesView(model: model)
            }
            Button {
                showsQuickPicks.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "sparkles.rectangle.stack")
                    Text(model.miniPlayerQuickPickBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerQuickPickIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerQuickPickIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerQuickPickButtonHelp)
            .accessibilityIdentifier("miniPlayerQuickPicksButton")
            .popover(isPresented: $showsQuickPicks, arrowEdge: .bottom) {
                MiniPlayerQuickPicksView(model: model)
            }
            Button {
                showsJournal.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "book.closed")
                    Text(model.miniPlayerListeningJournalBadgeText)
                        .font(.caption)
                        .lineLimit(1)
                        .fontWeight(model.miniPlayerListeningJournalIsHighlighted ? .semibold : .regular)
                }
                .foregroundStyle(model.miniPlayerListeningJournalIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerListeningJournalButtonHelp)
            .accessibilityIdentifier("miniPlayerJournalButton")
            .popover(isPresented: $showsJournal, arrowEdge: .bottom) {
                MiniPlayerListeningJournalView(model: model)
            }
            Button {
                showsTranscript.toggle()
            } label: {
                Image(systemName: model.miniPlayerTranscriptIsHighlighted ? "text.quote" : "text.alignleft")
                    .foregroundStyle(model.miniPlayerTranscriptIsHighlighted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerTranscriptButtonHelp)
            .accessibilityIdentifier("miniPlayerTranscriptButton")
            .popover(isPresented: $showsTranscript, arrowEdge: .bottom) {
                MiniPlayerTranscriptView(model: model)
            }
            Menu {
                Button("Flashcards") {
                    showsFlashcards = true
                }
                .accessibilityIdentifier("miniPlayerFlashcardsButton")
                Button("Search All Transcripts") {
                    showsLibraryTranscriptSearch = true
                }
                .accessibilityIdentifier("miniPlayerLibraryTranscriptSearchOpenButton")
            } label: {
                Image(systemName: "text.magnifyingglass")
                    .foregroundStyle(model.miniPlayerDueFlashcards.isEmpty ? Color.secondary : Color.accentColor)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Search all transcripts or review flashcards")
            .accessibilityIdentifier("miniPlayerTranscriptToolsMenu")
            .popover(isPresented: $showsFlashcards, arrowEdge: .bottom) {
                MiniPlayerFlashcardsView(model: model)
            }
            .popover(isPresented: $showsLibraryTranscriptSearch, arrowEdge: .bottom) {
                MiniPlayerLibraryTranscriptSearchView(model: model)
            }
            Menu {
                Button("Content Integrity") {
                    showsContentIntegrity = true
                }
                .accessibilityIdentifier("miniPlayerContentIntegrityViewButton")
                Button("Dictation Practice") {
                    showsDictationPractice = true
                }
                .accessibilityIdentifier("miniPlayerDictationPracticeViewButton")
                Button("Portable Audio Bundle") {
                    showsPortableBundle = true
                }
                .accessibilityIdentifier("miniPlayerPortableBundleViewButton")
            } label: {
                Image(systemName: "shippingbox")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Portable audio bundles and listening tools")
            .accessibilityIdentifier("miniPlayerListeningToolsMenu")
            .popover(isPresented: $showsPortableBundle, arrowEdge: .bottom) {
                PortableBundleView(model: model) { showsPortableBundle = false }
            }
            .popover(isPresented: $showsContentIntegrity, arrowEdge: .bottom) {
                ContentIntegrityView(model: model) { showsContentIntegrity = false }
            }
            .popover(isPresented: $showsDictationPractice, arrowEdge: .bottom) {
                DictationPracticeView(model: model) { showsDictationPractice = false }
            }
            Button {
                showsSleepChoices.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: model.isMiniPlayerSleepActive ? "moon.fill" : "moon")
                    if let remaining = model.miniPlayerSleepRemainingText {
                        Text(remaining)
                            .font(.caption.monospacedDigit())
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerSleepButtonHelp)
            .accessibilityIdentifier("miniPlayerSleepButton")
            .popover(isPresented: $showsSleepChoices, arrowEdge: .bottom) {
                MiniPlayerSleepChoicesView(model: model)
            }
            Button {
                showsChapterPicker.toggle()
            } label: {
                Image(systemName: "list.bullet.rectangle")
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerChapterButtonHelp)
            .accessibilityIdentifier("miniPlayerChaptersButton")
            .popover(isPresented: $showsChapterPicker, arrowEdge: .bottom) {
                MiniPlayerChapterPickerView(model: model)
            }
            Button {
                showsBookmarks.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: model.miniPlayerBookmarkButtonSymbolName)
                    if model.miniPlayerHasBookmarks {
                        Text("\(model.miniPlayerBookmarkRows.count)")
                            .font(.caption.monospacedDigit())
                    }
                }
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerBookmarkButtonHelp)
            .accessibilityIdentifier("miniPlayerBookmarksButton")
            .popover(isPresented: $showsBookmarks, arrowEdge: .bottom) {
                MiniPlayerBookmarksView(model: model)
            }
            Button {
                _ = model.toggleMiniPlayerStaysOnTop()
            } label: {
                Image(systemName: model.miniPlayerStaysOnTop ? "pin.fill" : "pin")
            }
            .buttonStyle(.plain)
            .help(model.miniPlayerStaysOnTop ? "Stop keeping the Mini Player on top" : "Keep the Mini Player on top")
            .accessibilityIdentifier("miniPlayerPinButton")
            Button {
                model.presentMiniPlayerOptions()
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(.plain)
            .help("Mini Player Options")
            .accessibilityIdentifier("miniPlayerOptionsButton")
            .popover(isPresented: $model.isMiniPlayerOptionsPresented, arrowEdge: .bottom) {
                MiniPlayerOptionsView(model: model)
            }
            Button {
                _ = model.closeMiniPlayer()
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain)
            .help("Close Mini Player")
            .accessibilityIdentifier("miniPlayerCloseButton")
        }
    }

    private var artwork: some View {
        Group {
            if let data = model.displayedCurrentTrackArtwork?.data, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.secondary.opacity(0.18))
                    Image(systemName: model.currentTrack?.kind == .podcast ? "mic.fill" : "music.note")
                        .font(.system(size: CGFloat(model.miniPlayerArtworkSide) * 0.4))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: CGFloat(model.miniPlayerArtworkSide), height: CGFloat(model.miniPlayerArtworkSide))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("miniPlayerArtwork")
    }

    private var trackText: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.miniPlayerTitleText)
                .font(.system(size: CGFloat(model.miniPlayerTitleFontSize), weight: .semibold))
                .lineLimit(1)
                .accessibilityIdentifier("miniPlayerTitle")
            Text(model.miniPlayerSubtitleText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityIdentifier("miniPlayerSubtitle")
        }
    }

    private var progressSection: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { scrubProgress ?? model.miniPlayerProgressFraction },
                    set: { scrubProgress = $0 }
                ),
                in: 0...1,
                onEditingChanged: { editing in
                    guard !editing, let target = scrubProgress else { return }
                    _ = model.miniPlayerSeek(toProgress: target)
                    scrubProgress = nil
                }
            )
            .controlSize(.mini)
            .disabled(!model.miniPlayerCanSeek)
            .accessibilityIdentifier("miniPlayerProgressSlider")
            HStack {
                Text(model.miniPlayerElapsedText)
                    .accessibilityIdentifier("miniPlayerElapsed")
                Spacer()
                Text(model.miniPlayerRemainingText)
                    .accessibilityIdentifier("miniPlayerRemaining")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private var transportControls: some View {
        HStack(spacing: 14) {
            Button {
                _ = model.miniPlayerPreviousTrack()
            } label: {
                Image(systemName: "backward.end.fill")
            }
            .help("Previous Track")
            .accessibilityIdentifier("miniPlayerPreviousButton")
            Button {
                _ = model.miniPlayerSkipBackward()
            } label: {
                Image(systemName: model.miniPlayerBackwardSymbolName)
            }
            .disabled(!model.miniPlayerHasTrack)
            .help("Skip Back \(model.miniPlayerBackwardSkipSeconds) Seconds")
            .accessibilityIdentifier("miniPlayerSkipBackwardButton")
            Button {
                _ = model.miniPlayerTogglePlayPause()
            } label: {
                Image(systemName: model.miniPlayerPlayPauseSymbolName)
                    .font(.system(size: CGFloat(model.miniPlayerControlSymbolSize) + 4))
            }
            .disabled(!model.miniPlayerHasTrack)
            .help(model.miniPlayerPlayPauseTitle)
            .accessibilityIdentifier("miniPlayerPlayPauseButton")
            Button {
                _ = model.miniPlayerSkipForward()
            } label: {
                Image(systemName: model.miniPlayerForwardSymbolName)
            }
            .disabled(!model.miniPlayerHasTrack)
            .help("Skip Forward \(model.miniPlayerForwardSkipSeconds) Seconds")
            .accessibilityIdentifier("miniPlayerSkipForwardButton")
            Button {
                _ = model.miniPlayerNextTrack()
            } label: {
                Image(systemName: "forward.end.fill")
            }
            .help("Next Track")
            .accessibilityIdentifier("miniPlayerNextButton")
            Spacer(minLength: 0)
            Button {
                MenuBarPlayerWindowProbe.bringMainPlayerWindowForward()
            } label: {
                Image(systemName: "macwindow")
            }
            .help("Show Main Player Window")
            .accessibilityIdentifier("miniPlayerShowMainWindowButton")
        }
        .buttonStyle(.plain)
        .font(.system(size: CGFloat(model.miniPlayerControlSymbolSize)))
    }

    private var volumeRow: some View {
        HStack(spacing: 8) {
            Image(systemName: model.miniPlayerVolumeSymbolName)
                .foregroundStyle(.secondary)
            Slider(
                value: Binding(
                    get: { Double(model.volume) },
                    set: { _ = model.miniPlayerSetVolume($0) }
                ),
                in: 0...1
            )
            .controlSize(.mini)
            .accessibilityIdentifier("miniPlayerVolumeSlider")
            Text(model.volumePercentLabel)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
    }

    private var upNextSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.miniPlayerUpNextSummaryText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("miniPlayerUpNextSummary")
            ForEach(model.miniPlayerUpNextTracks) { track in
                HStack(spacing: 6) {
                    Button {
                        _ = model.miniPlayerPlayUpNextTrack(track.id)
                    } label: {
                        HStack(spacing: 6) {
                            if let position = model.miniPlayerUpNextPositionText(for: track.id) {
                                Text(position)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 12, alignment: .trailing)
                            }
                            Image(systemName: "play.circle")
                                .foregroundStyle(.secondary)
                            Text(track.title)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerUpNextRow")
                    ForEach(MiniPlayerUpNextEdit.allCases, id: \.self) { edit in
                        Button {
                            _ = model.editMiniPlayerUpNext(trackID: track.id, edit)
                        } label: {
                            Image(systemName: edit.symbolName)
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .disabled(!model.canEditMiniPlayerUpNext(trackID: track.id, edit))
                        .help("\(edit.actionTitle): \(track.title)")
                        .accessibilityLabel("\(edit.actionTitle): \(track.title)")
                        .accessibilityIdentifier("miniPlayerUpNext\(edit.rawValue)Button")
                    }
                }
                .contextMenu {
                    Button("Play") { _ = model.miniPlayerPlayUpNextTrack(track.id) }
                    Divider()
                    ForEach(MiniPlayerUpNextEdit.allCases, id: \.self) { edit in
                        Button(edit.actionTitle, role: edit == .remove ? .destructive : nil) {
                            _ = model.editMiniPlayerUpNext(trackID: track.id, edit)
                        }
                        .disabled(!model.canEditMiniPlayerUpNext(trackID: track.id, edit))
                    }
                }
            }
            if let status = model.miniPlayerUpNextEditStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("miniPlayerUpNextEditStatus")
                    Spacer(minLength: 0)
                    if model.canUndoMiniPlayerUpNextEdit {
                        Button("Undo") { _ = model.undoMiniPlayerUpNextEdit() }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .accessibilityIdentifier("miniPlayerUndoUpNextEditButton")
                    }
                    Button {
                        model.dismissMiniPlayerUpNextEditStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Up Next change")
                    .accessibilityIdentifier("miniPlayerDismissUpNextEditButton")
                }
            }
        }
    }
}

public struct MiniPlayerOptionsView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mini Player Options")
                .font(.headline)
            Picker("Size", selection: Binding(
                get: { model.miniPlayerSettings.size },
                set: { model.setMiniPlayerSize($0) }
            )) {
                ForEach(MiniPlayerSize.allCases) { size in
                    Text(size.title).tag(size)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("miniPlayerSizePicker")
            Picker("Skip Buttons", selection: Binding(
                get: { model.miniPlayerSettings.skipInterval },
                set: { model.setMiniPlayerSkipInterval($0) }
            )) {
                ForEach(MiniPlayerSkipInterval.allCases) { interval in
                    Text(interval.title).tag(interval)
                }
            }
            .accessibilityIdentifier("miniPlayerSkipIntervalPicker")
            Toggle("Keep on Top of Other Windows", isOn: Binding(
                get: { model.miniPlayerStaysOnTop },
                set: { model.setMiniPlayerStaysOnTop($0) }
            ))
            .accessibilityIdentifier("miniPlayerStaysOnTopToggle")
            HStack {
                Text("Opacity")
                Slider(
                    value: Binding(
                        get: { model.miniPlayerOpacity },
                        set: { model.setMiniPlayerOpacity($0) }
                    ),
                    in: MiniPlayerSettings.opacityRange
                )
                .accessibilityIdentifier("miniPlayerOpacitySlider")
                Text(model.miniPlayerOpacityPercentText)
                    .font(.caption.monospacedDigit())
                    .frame(width: 40, alignment: .trailing)
            }
            Toggle("Show Artwork", isOn: Binding(
                get: { model.miniPlayerShowsArtwork },
                set: { model.setMiniPlayerShowsArtwork($0) }
            ))
            Toggle("Show Progress", isOn: Binding(
                get: { model.miniPlayerShowsProgress },
                set: { model.setMiniPlayerShowsProgress($0) }
            ))
            Toggle("Show Volume", isOn: Binding(
                get: { model.miniPlayerShowsVolume },
                set: { model.setMiniPlayerShowsVolume($0) }
            ))
            Toggle("Show Up Next", isOn: Binding(
                get: { model.miniPlayerShowsUpNext },
                set: { model.setMiniPlayerShowsUpNext($0) }
            ))
            .accessibilityIdentifier("miniPlayerShowsUpNextToggle")
            if model.miniPlayerShowsUpNext {
                Stepper(
                    "Up Next Rows: \(model.miniPlayerSettings.upNextLimit)",
                    value: Binding(
                        get: { model.miniPlayerSettings.upNextLimit },
                        set: { model.setMiniPlayerUpNextLimit($0) }
                    ),
                    in: MiniPlayerSettings.upNextLimitRange
                )
                .accessibilityIdentifier("miniPlayerUpNextLimitStepper")
            }
            Divider()
            HStack {
                Text(model.miniPlayerSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerSummary")
                Spacer()
                Button("Reset Options") {
                    _ = model.resetMiniPlayerPreferences()
                }
                .disabled(!model.miniPlayerSettings.hasCustomPreferences)
                Button("Done") {
                    model.closeMiniPlayerOptions()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 340)
        .accessibilityIdentifier("miniPlayerOptions")
    }
}

@MainActor
public final class MiniPlayerPanelController: NSObject, NSWindowDelegate {
    public static let shared = MiniPlayerPanelController()

    public static let panelIdentifier = NSUserInterfaceItemIdentifier("MiniPlayerPanel")

    private var panel: NSPanel?
    private weak var model: PlayerViewModel?
    private var isClosingFromModel = false

    public var isPanelVisible: Bool {
        panel?.isVisible ?? false
    }

    public func sync(with model: PlayerViewModel) {
        self.model = model
        if model.isMiniPlayerOpen {
            show(model: model)
            apply(settings: model.miniPlayerSettings)
        } else {
            hide()
        }
    }

    private func show(model: PlayerViewModel) {
        let panel = panel ?? makePanel(model: model)
        self.panel = panel
        if !panel.isVisible {
            if !panel.setFrameUsingName(Self.panelIdentifier.rawValue) {
                positionAtTopRight(panel)
            }
            panel.orderFrontRegardless()
        }
    }

    private func hide() {
        guard let panel, panel.isVisible else { return }
        isClosingFromModel = true
        panel.orderOut(nil)
        isClosingFromModel = false
    }

    private func apply(settings: MiniPlayerSettings) {
        guard let panel else { return }
        panel.level = settings.staysOnTop ? .floating : .normal
        panel.alphaValue = CGFloat(settings.opacity)
        let fitting = panel.contentView?.fittingSize ?? .zero
        if fitting.width > 0, fitting.height > 0, panel.contentLayoutRect.size != fitting {
            var frame = panel.frame
            let delta = fitting.height - panel.contentLayoutRect.height
            frame.origin.y -= delta
            frame.size = panel.frameRect(forContentRect: NSRect(origin: .zero, size: fitting)).size
            panel.setFrame(frame, display: true, animate: false)
        }
    }

    private func makePanel(model: PlayerViewModel) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: CGFloat(model.miniPlayerWidth), height: 160),
            styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.identifier = Self.panelIdentifier
        panel.title = "Mini Player"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.delegate = self
        panel.setFrameAutosaveName(Self.panelIdentifier.rawValue)
        let hosting = NSHostingView(rootView: MiniPlayerView(model: model))
        panel.contentView = hosting
        return panel
    }

    private func positionAtTopRight(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.maxX - size.width - 24, y: visible.maxY - size.height - 24))
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        if !isClosingFromModel {
            _ = model?.closeMiniPlayer()
        }
        return false
    }
}

struct MiniPlayerPanelSync: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                MiniPlayerPanelController.shared.sync(with: model)
            }
            .onChange(of: model.miniPlayerSettings) { _ in
                MiniPlayerPanelController.shared.sync(with: model)
            }
    }
}

public struct MiniPlayerCommands: Commands {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(model.miniPlayerToggleTitle) { _ = model.toggleMiniPlayer() }
                .keyboardShortcut("m", modifiers: [.command, .option])
        }
    }
}

public struct MiniPlayerSleepChoicesView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sleep Timer")
                .font(.headline)
            if let remaining = model.miniPlayerSleepRemainingText {
                Text(remaining)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerSleepRemaining")
            }
            ForEach(model.miniPlayerSleepChoices) { choice in
                Button {
                    _ = model.startMiniPlayerSleep(choice)
                } label: {
                    HStack {
                        Text(choice.title)
                        Spacer(minLength: 12)
                        if model.isMiniPlayerSleepChoiceSelected(choice) {
                            Image(systemName: "checkmark")
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(!model.canStartMiniPlayerSleep(choice))
                .accessibilityIdentifier("miniPlayerSleep\(choice.rawValue)Button")
            }
            Divider()
            Button(MiniPlayerSleepText.extendTitle) {
                _ = model.extendMiniPlayerSleep()
            }
            .buttonStyle(.borderless)
            .disabled(!model.canExtendMiniPlayerSleep)
            .accessibilityIdentifier("miniPlayerSleepExtendButton")
            Button(MiniPlayerSleepText.cancelTitle) {
                _ = model.cancelMiniPlayerSleep()
            }
            .buttonStyle(.borderless)
            .disabled(!model.canCancelMiniPlayerSleep)
            .accessibilityIdentifier("miniPlayerSleepCancelButton")
        }
        .padding(12)
        .frame(width: 220)
        .accessibilityIdentifier("miniPlayerSleepChoices")
    }
}

public struct MiniPlayerChapterPickerView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(MiniPlayerChapterText.buttonTitle)
                    .font(.headline)
                Spacer(minLength: 8)
                if let position = model.miniPlayerChapterPositionText {
                    Text(position)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("miniPlayerChapterPosition")
                }
            }
            if let empty = model.miniPlayerChapterEmptyText {
                Text(empty)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerChapterEmpty")
            } else {
                if let headline = model.miniPlayerChapterHeadlineText {
                    Text(headline)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerCurrentChapterTitle")
                }
                if let current = model.miniPlayerCurrentChapterRow, let fraction = current.progressFraction {
                    ProgressView(value: fraction)
                        .accessibilityIdentifier("miniPlayerChapterProgress")
                    if let progressText = current.progressText {
                        Text(progressText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("miniPlayerChapterProgressText")
                    }
                }
                HStack {
                    Button(MiniPlayerChapterText.previousTitle) {
                        _ = model.jumpToPreviousChapterFromMiniPlayer()
                    }
                    .disabled(!model.canJumpToPreviousChapterFromMiniPlayer)
                    .accessibilityIdentifier("miniPlayerPreviousChapterButton")
                    Spacer()
                    Button(MiniPlayerChapterText.nextTitle) {
                        _ = model.jumpToNextChapterFromMiniPlayer()
                    }
                    .disabled(!model.canJumpToNextChapterFromMiniPlayer)
                    .accessibilityIdentifier("miniPlayerNextChapterButton")
                }
                .buttonStyle(.borderless)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(model.miniPlayerChapterRows) { row in
                            Button {
                                _ = model.jumpToMiniPlayerChapter(row.id)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: row.isCurrent ? "smallcircle.filled.circle" : "circle")
                                        .foregroundStyle(row.isCurrent ? Color.accentColor : Color.secondary)
                                    Text(row.title)
                                        .lineLimit(1)
                                        .strikethrough(row.isSkipped)
                                        .foregroundStyle(row.isSkipped ? Color.secondary : Color.primary)
                                    if row.isSkipped {
                                        Text("Skipped")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    Text(row.startText)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!model.canJumpToMiniPlayerChapter(row.id))
                            .help(row.title)
                            .accessibilityIdentifier("miniPlayerChapterRow")
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .padding(12)
        .frame(width: 260)
        .accessibilityIdentifier("miniPlayerChapterPicker")
    }
}
