import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ToolLauncherModel: ObservableObject {
    @Published public private(set) var saved = ToolLauncherState()
    @Published public private(set) var isPresented = false
    @Published public private(set) var selectedTool: ToolLauncherTool?
    @Published public private(set) var errorText: String?
    @Published public private(set) var loadFailed = false

    @Published public var query = "" {
        didSet { if query != oldValue { resetSelection() } }
    }
    @Published public var category: ToolLauncherCategory? {
        didSet { if category != oldValue { resetSelection() } }
    }
    @Published public var pinnedOnly = false {
        didSet { if pinnedOnly != oldValue { resetSelection() } }
    }

    private var store: StudyFileStore<ToolLauncherState>?
    private var pendingTool: ToolLauncherTool?
    var unavailableReason: ((ToolLauncherTool) -> String?)?

    public init() {}

    public var visibleEntries: [ToolLauncherEntry] {
        ToolLauncher.search(query: query, category: category, pinnedOnly: pinnedOnly, state: saved)
    }

    public var selectedEntry: ToolLauncherEntry? {
        guard let selectedTool else { return nil }
        return visibleEntries.first { $0.tool == selectedTool }
    }

    public func availabilityMessage(for tool: ToolLauncherTool) -> String? {
        unavailableReason?(tool)
    }

    public func attach(_ store: StudyFileStore<ToolLauncherState>) {
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? ToolLauncherState()
            loadFailed = false
            errorText = nil
        } catch {
            if error is DecodingError || error is ToolLauncherError {
                do {
                    try store.save(ToolLauncherState())
                    saved = ToolLauncherState()
                    loadFailed = false
                    errorText = "Saved tool launcher preferences were damaged. A backup was kept and the preferences were reset."
                } catch {
                    saved = ToolLauncherState()
                    loadFailed = true
                    errorText = "Could not recover tool launcher preferences: \(error.localizedDescription)"
                }
            } else {
                saved = ToolLauncherState()
                loadFailed = true
                errorText = "Could not read tool launcher preferences: \(error.localizedDescription)"
            }
        }
        resetSelection()
    }

    public func present() {
        pendingTool = nil
        query = ""
        category = nil
        pinnedOnly = false
        resetSelection()
        isPresented = true
    }

    public func cancel() {
        pendingTool = nil
        isPresented = false
    }

    public func resetFilters() {
        query = ""
        category = nil
        pinnedOnly = false
        resetSelection()
    }

    public func select(_ tool: ToolLauncherTool) {
        guard visibleEntries.contains(where: { $0.tool == tool }) else { return }
        selectedTool = tool
    }

    public func moveSelection(by delta: Int) {
        let entries = visibleEntries
        guard !entries.isEmpty else {
            selectedTool = nil
            return
        }
        guard let current = entries.firstIndex(where: { $0.tool == selectedTool }) else {
            selectedTool = delta < 0 ? entries.last?.tool : entries.first?.tool
            return
        }
        let next = min(max(current + delta, 0), entries.count - 1)
        selectedTool = entries[next].tool
    }

    @discardableResult
    public func togglePin(_ tool: ToolLauncherTool) -> Bool {
        let changed = change { $0.togglePin(tool) }
        if !visibleEntries.contains(where: { $0.tool == selectedTool }) {
            resetSelection()
        }
        return changed
    }

    @discardableResult
    public func togglePinSelected() -> Bool {
        guard let selectedTool, selectedEntry != nil else { return false }
        return togglePin(selectedTool)
    }

    @discardableResult
    public func clearRecent() -> Bool {
        let changed = change { $0.clearRecent() }
        resetSelection()
        return changed
    }

    public func dismissError() {
        guard !loadFailed else { return }
        errorText = nil
    }

    @discardableResult
    public func launchSelected() -> Bool {
        guard let entry = selectedEntry else { return false }
        return requestLaunch(entry.tool)
    }

    @discardableResult
    public func launchVisible(at index: Int) -> Bool {
        let entries = visibleEntries
        guard entries.indices.contains(index) else { return false }
        return requestLaunch(entries[index].tool)
    }

    @discardableResult
    public func requestLaunch(_ tool: ToolLauncherTool) -> Bool {
        guard isPresented, availabilityMessage(for: tool) == nil else { return false }
        recordLaunch(tool)
        pendingTool = tool
        isPresented = false
        return true
    }

    public func takePendingLaunch() -> ToolLauncherTool? {
        let tool = pendingTool
        pendingTool = nil
        return tool
    }

    @discardableResult
    public func prepareDirectLaunch(_ tool: ToolLauncherTool) -> Bool {
        guard !isPresented, availabilityMessage(for: tool) == nil else { return false }
        recordLaunch(tool)
        return true
    }

    private func recordLaunch(_ tool: ToolLauncherTool) {
        _ = change(preservingRecoveryNotice: true) { $0.recordLaunch(tool) }
    }

    private func resetSelection() {
        selectedTool = visibleEntries.first?.tool
    }

    private func change(preservingRecoveryNotice: Bool = false, _ body: (inout ToolLauncherState) -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Tool launcher preferences could not be read. Retry loading them before saving changes."
            return false
        }
        var next = saved
        body(&next)
        guard next != saved else { return true }
        do {
            try store?.save(next)
            saved = next
            if !preservingRecoveryNotice {
                errorText = nil
            }
            return true
        } catch {
            errorText = "Could not save tool launcher preferences: \(error.localizedDescription)"
            return false
        }
    }
}

extension PlayerViewModel {
    public func toolLauncherAvailabilityMessage(for tool: ToolLauncherTool) -> String? {
        switch tool {
        case .audioInfo:
            return canInspectCurrentTrackAudio ? nil : "Choose an episode to inspect its audio"
        case .episodeNote:
            return canOpenEpisodeNoteForCurrentTrack ? nil : "Choose an episode to write a note"
        default:
            return nil
        }
    }

    public func presentToolLauncher() {
        toolLauncher.unavailableReason = { [weak self] tool in
            self?.toolLauncherAvailabilityMessage(for: tool)
        }
        toolLauncher.present()
    }

    @discardableResult
    func openPlayerTool(_ tool: ToolLauncherTool) -> Bool {
        guard toolLauncherAvailabilityMessage(for: tool) == nil else { return false }
        switch tool {
        case .portableBundle: return false
        case .contentIntegrity: return false
        case .dictationPractice: return false
        case .dictationReview: return false
        case .weeklyStudyPlan: return false
        case .clipStitcher: return false
        case .podcastGlossary: return false
        case .podcastRecommendations: return false
        case .musicDiscoveries: return false
        case .podcastCookbook: return false
        case .travelPlanner: return false
        case .predictions: return false
        case .podcastQuizzes: return false
        case .podcastDebates: return false
        case .podcastTimelines: return false
        case .podcastPlaceAtlas: return false
        case .speakerMap: return false
        case .speakerSearch: return false
        case .podcastQA: return false
        case .speakerShadowing: return false
        case .podcastReadingList: return false
        case .podcastActions: return false
        case .weeklyActionReview: return false
        case .monthlyActionReview: return false
        case .reviewReplay: return false
        case .statistics: return false
        case .duplicates: isDuplicateTracksPresented = true
        case .journal: isListeningJournalPresented = true
        case .calendar: presentListeningCalendar()
        case .catchUp: presentCatchUpPlanner()
        case .binge: presentBingeBuilder()
        case .bookmarks: presentAllBookmarks()
        case .episodeSpeeds: presentEpisodeSpeedOverrides()
        case .followedShows: presentFollowedShows()
        case .inbox: presentFollowedShowInbox()
        case .autoplay: presentShowAutoplay()
        case .priorities: presentShowPriority()
        case .fileHealth: presentLibraryFileHealth()
        case .recap: presentListeningRecap()
        case .storage: presentStorageUsage()
        case .retention: presentRetentionPolicy()
        case .sessionMix: presentSessionMix()
        case .cadence: presentShowCadence()
        case .sponsorSkip: presentSponsorSkip()
        case .series: presentSeriesTracker()
        case .digest: presentEpisodeDigest()
        case .equalizer: presentAudioEQ()
        case .guests: presentGuestDirectory()
        case .mediaRecovery: presentMediaRecovery()
        case .highlights: presentHighlightReelStudio()
        case .opml: presentOPMLCatalog()
        case .research: presentEpisodeResearch()
        case .focus: presentFocusListening()
        case .bulk: presentLibraryBulkSelection()
        case .playedThreshold: presentPlayedThreshold()
        case .speedTrainer: presentSpeedTrainer()
        case .quietHours: presentQuietHours()
        case .alarm: presentWakeUpAlarm()
        case .appearance: presentPlayerAppearance()
        case .driving: presentDrivingModeSettings()
        case .miniPlayer:
            if !miniPlayerSettings.isOpen { _ = openMiniPlayer() }
        case .ambient: presentAmbientSound()
        case .fadeIn: presentPlaybackFadeIn()
        case .fadeOut: presentPauseFadeOut()
        case .previousRestart: presentPreviousTrackRestart()
        case .audioInfo: return presentCurrentTrackAudioInspector()
        case .dockBadge: presentDockBadge()
        case .notifications: presentFinishNotifications()
        case .volumeStep: presentVolumeStep()
        case .launchVolume: presentLaunchVolume()
        case .followCurrent: presentFollowCurrentTrack()
        case .continuousPlay: presentContinuousPlay()
        case .speedPresets: presentSpeedPresets()
        case .launchPlayback: presentLaunchPlayback()
        case .removedTracks: presentRemovedTracks()
        case .trackGap: presentTrackGap()
        case .keepAwake: presentKeepAwake()
        case .queueSnapshots: presentQueueSnapshots()
        case .commands: presentCommandPalette()
        case .episodeNote: return presentEpisodeNoteEditorForCurrentTrack()
        case .transcript: isTranscriptPanelPresented = true
        case .lyrics: setLyricsPanelPresented(true)
        case .shortcuts: isShortcutListPresented = true
        case .showVolumes: isShowVolumeListPresented = true
        }
        return true
    }
}
