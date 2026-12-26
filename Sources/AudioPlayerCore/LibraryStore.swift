import Foundation

public struct StoredTrack: Codable, Equatable, Sendable {
    public var id: UUID
    public var url: URL
    public var title: String
    public var artist: String?
    public var album: String?
    public var duration: TimeInterval
    public var kind: String

    public init(_ track: AudioTrack) {
        id = track.id
        url = track.url
        title = track.title
        artist = track.artist
        album = track.album
        duration = track.duration
        kind = track.kind.rawValue
    }

    public var track: AudioTrack {
        AudioTrack(
            id: id,
            url: url,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            kind: MediaKind(rawValue: kind) ?? .music
        )
    }
}

public struct LibrarySnapshot: Codable, Equatable, Sendable {
    public var version: Int
    public var tracks: [StoredTrack]
    public var sourceFolders: [URL]
    public var favoriteTrackIDs: [UUID]
    public var listeningHistory: [ListeningHistoryEntry]
    public var listeningStatuses: [ListeningStatusRecord]
    public var showPlaybackSpeeds: [ShowPlaybackSpeed]
    public var showTrims: [ShowTrim]
    public var listeningStatistics: ListeningStatistics
    public var userPlaylists: [UserPlaylist]
    public var episodeNotes: [EpisodeNote]
    public var pinnedTrackIDs: [UUID]
    public var userChapters: [Chapter]
    public var skippedChapters: [SkippedChapterMark]
    public var showSilenceSettings: [ShowSilenceSkipping]
    public var showSkipIntervals: [ShowSkipInterval]
    public var trackRatings: [TrackRating]
    public var trackTags: [TrackTagAssignment]
    public var smartPlaylists: [SmartPlaylist]
    public var podcastSubscriptions: [PodcastSubscription]
    public var savedLibrarySearches: [SavedLibrarySearch]
    public var audioClips: [AudioClip]
    public var hiddenTracks: [HiddenTrackRecord]
    public var listenLater: [ListenLaterEntry]
    public var customTrackNames: [CustomTrackName]
    public var listeningReminders: [ListeningReminder]
    public var episodeLinks: [EpisodeLink]
    public var listeningProfiles: [ListeningProfile]
    public var timeBudgetPresets: [TimeBudgetPreset]
    public var showPlaybackVolumes: [ShowPlaybackVolume]
    public var ignoredDuplicateGroupIDs: [String]
    public var listeningJournal: [ListeningJournalEntry]
    public var listeningCalendarPreferences: ListeningCalendarPreferences
    public var catchUpPlannerPreferences: CatchUpPlannerPreferences
    public var bingeBuilderPreferences: BingeBuilderPreferences
    public var weeklyListeningTargetPreferences: WeeklyListeningTargetPreferences
    public var allBookmarksPreferences: AllBookmarksPreferences
    public var episodeSpeedOverrides: [EpisodeSpeedOverride]
    public var followedShows: [FollowedShow]
    public var followedShowsPreferences: FollowedShowsPreferences
    public var followedShowInbox: FollowedShowInboxState
    public var showAutoplay: ShowAutoplaySettings
    public var showPriorities: ShowPrioritySettings
    public var fileHealthSettings: LibraryFileHealthSettings
    public var listeningRecapPreferences: ListeningRecapPreferences
    public var storageUsagePreferences: LibraryStoragePreferences
    public var retentionPreferences: EpisodeRetentionPreferences
    public var sessionMixPreferences: SessionMixPreferences
    public var showCadencePreferences: ShowCadencePreferences
    public var sponsorSkipPreferences: SponsorSkipPreferences
    public var seriesTrackerPreferences: SeriesTrackerPreferences
    public var episodeDigestPreferences: EpisodeDigestPreferences
    public var audioEQPreferences: AudioEQPreferences
    public var guestDirectoryPreferences: GuestDirectoryPreferences
    public var mediaRecoveryPreferences: MediaRecoveryPreferences
    public var highlightReelPreferences: HighlightReelPreferences
    public var opmlCatalogPreferences: OPMLCatalogPreferences
    public var episodeResearchPreferences: EpisodeResearchPreferences
    public var commandPalettePreferences: CommandPalettePreferences

    public init(
        tracks: [AudioTrack],
        version: Int = 1,
        sourceFolders: [URL] = [],
        favoriteTrackIDs: [UUID] = [],
        listeningHistory: [ListeningHistoryEntry] = [],
        listeningStatuses: [ListeningStatusRecord] = [],
        showPlaybackSpeeds: [ShowPlaybackSpeed] = [],
        showTrims: [ShowTrim] = [],
        listeningStatistics: ListeningStatistics = .empty,
        userPlaylists: [UserPlaylist] = [],
        episodeNotes: [EpisodeNote] = [],
        pinnedTrackIDs: [UUID] = [],
        userChapters: [Chapter] = [],
        skippedChapters: [SkippedChapterMark] = [],
        showSilenceSettings: [ShowSilenceSkipping] = [],
        showSkipIntervals: [ShowSkipInterval] = [],
        trackRatings: [TrackRating] = [],
        trackTags: [TrackTagAssignment] = [],
        smartPlaylists: [SmartPlaylist] = [],
        podcastSubscriptions: [PodcastSubscription] = [],
        savedLibrarySearches: [SavedLibrarySearch] = [],
        audioClips: [AudioClip] = [],
        hiddenTracks: [HiddenTrackRecord] = [],
        listenLater: [ListenLaterEntry] = [],
        customTrackNames: [CustomTrackName] = [],
        listeningReminders: [ListeningReminder] = [],
        episodeLinks: [EpisodeLink] = [],
        listeningProfiles: [ListeningProfile] = [],
        timeBudgetPresets: [TimeBudgetPreset] = [],
        showPlaybackVolumes: [ShowPlaybackVolume] = [],
        ignoredDuplicateGroupIDs: [String] = [],
        listeningJournal: [ListeningJournalEntry] = [],
        listeningCalendarPreferences: ListeningCalendarPreferences = .standard,
        catchUpPlannerPreferences: CatchUpPlannerPreferences = .standard,
        bingeBuilderPreferences: BingeBuilderPreferences = .standard,
        weeklyListeningTargetPreferences: WeeklyListeningTargetPreferences = .standard,
        allBookmarksPreferences: AllBookmarksPreferences = .standard,
        episodeSpeedOverrides: [EpisodeSpeedOverride] = [],
        followedShows: [FollowedShow] = [],
        followedShowsPreferences: FollowedShowsPreferences = .standard,
        followedShowInbox: FollowedShowInboxState = .empty,
        showAutoplay: ShowAutoplaySettings = .empty,
        showPriorities: ShowPrioritySettings = .empty,
        fileHealthSettings: LibraryFileHealthSettings = .empty,
        listeningRecapPreferences: ListeningRecapPreferences = .standard,
        storageUsagePreferences: LibraryStoragePreferences = .standard,
        retentionPreferences: EpisodeRetentionPreferences = .standard,
        sessionMixPreferences: SessionMixPreferences = .standard,
        showCadencePreferences: ShowCadencePreferences = .standard,
        sponsorSkipPreferences: SponsorSkipPreferences = .standard,
        seriesTrackerPreferences: SeriesTrackerPreferences = .standard,
        episodeDigestPreferences: EpisodeDigestPreferences = .standard,
        audioEQPreferences: AudioEQPreferences = .standard,
        guestDirectoryPreferences: GuestDirectoryPreferences = .standard,
        mediaRecoveryPreferences: MediaRecoveryPreferences = .standard,
        highlightReelPreferences: HighlightReelPreferences = .standard,
        opmlCatalogPreferences: OPMLCatalogPreferences = .standard,
        episodeResearchPreferences: EpisodeResearchPreferences = .standard,
        commandPalettePreferences: CommandPalettePreferences = .standard
    ) {
        self.version = version
        self.tracks = tracks.map(StoredTrack.init)
        self.sourceFolders = sourceFolders
        self.favoriteTrackIDs = FavoriteTrackIDs.deduplicated(favoriteTrackIDs)
        self.listeningHistory = ListeningHistory.normalized(listeningHistory)
        self.listeningStatuses = ListeningStatusLog.normalized(listeningStatuses)
        self.showPlaybackSpeeds = ShowPlaybackSpeedLog.normalized(showPlaybackSpeeds)
        self.showTrims = ShowTrimLog.normalized(showTrims)
        self.listeningStatistics = listeningStatistics
        self.userPlaylists = UserPlaylistCollection.normalized(userPlaylists)
        self.episodeNotes = EpisodeNoteLog.normalized(episodeNotes)
        self.pinnedTrackIDs = PinnedTrackIDs.deduplicated(pinnedTrackIDs)
        self.userChapters = UserChapterLog.normalized(userChapters)
        self.skippedChapters = SkippedChapterLog.normalized(skippedChapters)
        self.showSilenceSettings = ShowSilenceSkippingLog.normalized(showSilenceSettings)
        self.showSkipIntervals = ShowSkipIntervalLog.normalized(showSkipIntervals)
        self.trackRatings = TrackRatingLog.normalized(trackRatings)
        self.trackTags = TrackTagLog.normalized(trackTags)
        self.smartPlaylists = SmartPlaylistCollection.normalized(smartPlaylists)
        self.podcastSubscriptions = PodcastSubscriptionCollection.normalized(podcastSubscriptions)
        self.savedLibrarySearches = SavedLibrarySearchCollection.normalized(savedLibrarySearches)
        self.audioClips = AudioClipLog.normalized(audioClips)
        self.hiddenTracks = HiddenTrackLog.normalized(hiddenTracks)
        self.listenLater = ListenLaterLog.normalized(listenLater)
        self.customTrackNames = CustomTrackNameLog.normalized(customTrackNames)
        self.listeningReminders = ListeningReminderLog.normalized(listeningReminders)
        self.episodeLinks = EpisodeLinkLog.normalized(episodeLinks)
        self.listeningProfiles = ListeningProfileLog.normalized(listeningProfiles)
        self.timeBudgetPresets = TimeBudgetPresetLog.normalized(timeBudgetPresets)
        self.showPlaybackVolumes = ShowPlaybackVolumeLog.normalized(showPlaybackVolumes)
        self.ignoredDuplicateGroupIDs = DuplicateTrackLog.normalizedIgnored(ignoredDuplicateGroupIDs)
        self.listeningJournal = ListeningJournalLog.normalized(listeningJournal)
        self.listeningCalendarPreferences = listeningCalendarPreferences
        self.catchUpPlannerPreferences = catchUpPlannerPreferences
        self.bingeBuilderPreferences = bingeBuilderPreferences
        self.weeklyListeningTargetPreferences = weeklyListeningTargetPreferences
        self.allBookmarksPreferences = allBookmarksPreferences
        self.episodeSpeedOverrides = EpisodeSpeedOverrideLog.normalized(episodeSpeedOverrides)
        self.followedShows = FollowedShowLog.normalized(followedShows)
        self.followedShowsPreferences = followedShowsPreferences
        self.followedShowInbox = followedShowInbox
        self.showAutoplay = showAutoplay
        self.showPriorities = showPriorities
        self.fileHealthSettings = fileHealthSettings
        self.listeningRecapPreferences = listeningRecapPreferences
        self.storageUsagePreferences = storageUsagePreferences
        self.retentionPreferences = retentionPreferences
        self.sessionMixPreferences = sessionMixPreferences
        self.showCadencePreferences = showCadencePreferences
        self.sponsorSkipPreferences = sponsorSkipPreferences
        self.seriesTrackerPreferences = seriesTrackerPreferences
        self.episodeDigestPreferences = episodeDigestPreferences
        self.audioEQPreferences = audioEQPreferences
        self.guestDirectoryPreferences = guestDirectoryPreferences
        self.mediaRecoveryPreferences = mediaRecoveryPreferences
        self.highlightReelPreferences = highlightReelPreferences
        self.opmlCatalogPreferences = opmlCatalogPreferences
        self.episodeResearchPreferences = episodeResearchPreferences
        self.commandPalettePreferences = commandPalettePreferences
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case tracks
        case sourceFolders
        case favoriteTrackIDs
        case listeningHistory
        case listeningStatuses
        case showPlaybackSpeeds
        case showTrims
        case listeningStatistics
        case userPlaylists
        case episodeNotes
        case pinnedTrackIDs
        case userChapters
        case skippedChapters
        case showSilenceSettings
        case showSkipIntervals
        case trackRatings
        case trackTags
        case smartPlaylists
        case podcastSubscriptions
        case savedLibrarySearches
        case audioClips
        case hiddenTracks
        case listenLater
        case customTrackNames
        case listeningReminders
        case episodeLinks
        case listeningProfiles
        case timeBudgetPresets
        case showPlaybackVolumes
        case ignoredDuplicateGroupIDs
        case listeningJournal
        case listeningCalendarPreferences
        case catchUpPlannerPreferences
        case bingeBuilderPreferences
        case weeklyListeningTargetPreferences
        case allBookmarksPreferences
        case episodeSpeedOverrides
        case followedShows
        case followedShowsPreferences
        case followedShowInbox
        case showAutoplay
        case showPriorities
        case fileHealthSettings
        case listeningRecapPreferences
        case storageUsagePreferences
        case retentionPreferences
        case sessionMixPreferences
        case showCadencePreferences
        case sponsorSkipPreferences
        case seriesTrackerPreferences
        case episodeDigestPreferences
        case audioEQPreferences
        case guestDirectoryPreferences
        case mediaRecoveryPreferences
        case highlightReelPreferences
        case opmlCatalogPreferences
        case episodeResearchPreferences
        case commandPalettePreferences
    }

    public init(from decoder: Decoder) throws {
        if let legacyTracks = try? decoder.singleValueContainer().decode([StoredTrack].self) {
            version = 1
            tracks = legacyTracks
            sourceFolders = []
            favoriteTrackIDs = []
            listeningHistory = []
            listeningStatuses = []
            showPlaybackSpeeds = []
            showTrims = []
            listeningStatistics = .empty
            userPlaylists = []
            episodeNotes = []
            pinnedTrackIDs = []
            userChapters = []
            skippedChapters = []
            showSilenceSettings = []
            showSkipIntervals = []
            trackRatings = []
            trackTags = []
            smartPlaylists = []
            podcastSubscriptions = []
            savedLibrarySearches = []
            audioClips = []
            hiddenTracks = []
            listenLater = []
            customTrackNames = []
            listeningReminders = []
            episodeLinks = []
            listeningProfiles = []
            timeBudgetPresets = []
            showPlaybackVolumes = []
            ignoredDuplicateGroupIDs = []
            listeningJournal = []
            listeningCalendarPreferences = .standard
            catchUpPlannerPreferences = .standard
            bingeBuilderPreferences = .standard
            weeklyListeningTargetPreferences = .standard
            allBookmarksPreferences = .standard
            episodeSpeedOverrides = []
            followedShows = []
            followedShowsPreferences = .standard
            followedShowInbox = .empty
            showAutoplay = .empty
            showPriorities = .empty
            fileHealthSettings = .empty
            listeningRecapPreferences = .standard
            storageUsagePreferences = .standard
            retentionPreferences = .standard
            sessionMixPreferences = .standard
            showCadencePreferences = .standard
            sponsorSkipPreferences = .standard
            seriesTrackerPreferences = .standard
            episodeDigestPreferences = .standard
            audioEQPreferences = .standard
            guestDirectoryPreferences = .standard
            mediaRecoveryPreferences = .standard
            highlightReelPreferences = .standard
            opmlCatalogPreferences = .standard
            episodeResearchPreferences = .standard
            commandPalettePreferences = .standard
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        tracks = try container.decode([StoredTrack].self, forKey: .tracks)
        sourceFolders = try container.decodeIfPresent([URL].self, forKey: .sourceFolders) ?? []
        favoriteTrackIDs = FavoriteTrackIDs.deduplicated(try container.decodeIfPresent([UUID].self, forKey: .favoriteTrackIDs) ?? [])
        listeningHistory = ListeningHistory.normalized((try? container.decodeIfPresent([ListeningHistoryEntry].self, forKey: .listeningHistory)) ?? [])
        listeningStatuses = ListeningStatusLog.normalized((try? container.decodeIfPresent([ListeningStatusRecord].self, forKey: .listeningStatuses)) ?? [])
        showPlaybackSpeeds = ShowPlaybackSpeedLog.normalized((try? container.decodeIfPresent([ShowPlaybackSpeed].self, forKey: .showPlaybackSpeeds)) ?? [])
        showTrims = ShowTrimLog.normalized((try? container.decodeIfPresent([ShowTrim].self, forKey: .showTrims)) ?? [])
        listeningStatistics = ((try? container.decodeIfPresent(ListeningStatistics.self, forKey: .listeningStatistics)) ?? nil) ?? .empty
        userPlaylists = UserPlaylistCollection.normalized(((try? container.decodeIfPresent([UserPlaylist].self, forKey: .userPlaylists)) ?? nil) ?? [])
        episodeNotes = LibrarySnapshot.decodeEpisodeNotes(from: decoder)
        pinnedTrackIDs = PinnedTrackIDs.deduplicated(((try? container.decodeIfPresent([UUID].self, forKey: .pinnedTrackIDs)) ?? nil) ?? [])
        userChapters = UserChapterLog.normalized(((try? container.decodeIfPresent([Chapter].self, forKey: .userChapters)) ?? nil) ?? [])
        skippedChapters = SkippedChapterLog.normalized(((try? container.decodeIfPresent([SkippedChapterMark].self, forKey: .skippedChapters)) ?? nil) ?? [])
        showSilenceSettings = ShowSilenceSkippingLog.normalized(((try? container.decodeIfPresent([ShowSilenceSkipping].self, forKey: .showSilenceSettings)) ?? nil) ?? [])
        showSkipIntervals = ShowSkipIntervalLog.normalized(((try? container.decodeIfPresent([ShowSkipInterval].self, forKey: .showSkipIntervals)) ?? nil) ?? [])
        trackRatings = TrackRatingLog.normalized(((try? container.decodeIfPresent([TrackRating].self, forKey: .trackRatings)) ?? nil) ?? [])
        trackTags = LibrarySnapshot.decodeTrackTags(from: decoder)
        smartPlaylists = LibrarySnapshot.decodeSmartPlaylists(from: decoder)
        podcastSubscriptions = LibrarySnapshot.decodePodcastSubscriptions(from: decoder)
        savedLibrarySearches = LibrarySnapshot.decodeSavedLibrarySearches(from: decoder)
        audioClips = LibrarySnapshot.decodeAudioClips(from: decoder)
        hiddenTracks = LibrarySnapshot.decodeHiddenTracks(from: decoder)
        listenLater = LibrarySnapshot.decodeListenLater(from: decoder)
        customTrackNames = LibrarySnapshot.decodeCustomTrackNames(from: decoder)
        listeningReminders = LibrarySnapshot.decodeListeningReminders(from: decoder)
        episodeLinks = LibrarySnapshot.decodeEpisodeLinks(from: decoder)
        listeningProfiles = LibrarySnapshot.decodeListeningProfiles(from: decoder)
        timeBudgetPresets = LibrarySnapshot.decodeTimeBudgetPresets(from: decoder)
        showPlaybackVolumes = LibrarySnapshot.decodeShowPlaybackVolumes(from: decoder)
        ignoredDuplicateGroupIDs = LibrarySnapshot.decodeIgnoredDuplicateGroupIDs(from: decoder)
        listeningJournal = LibrarySnapshot.decodeListeningJournal(from: decoder)
        listeningCalendarPreferences = LibrarySnapshot.decodeListeningCalendarPreferences(from: decoder)
        catchUpPlannerPreferences = LibrarySnapshot.decodeCatchUpPlannerPreferences(from: decoder)
        bingeBuilderPreferences = LibrarySnapshot.decodeBingeBuilderPreferences(from: decoder)
        weeklyListeningTargetPreferences = LibrarySnapshot.decodeWeeklyListeningTargetPreferences(from: decoder)
        allBookmarksPreferences = LibrarySnapshot.decodeAllBookmarksPreferences(from: decoder)
        episodeSpeedOverrides = LibrarySnapshot.decodeEpisodeSpeedOverrides(from: decoder)
        followedShows = LibrarySnapshot.decodeFollowedShows(from: decoder)
        followedShowsPreferences = ((try? container.decodeIfPresent(FollowedShowsPreferences.self, forKey: .followedShowsPreferences)) ?? nil) ?? .standard
        followedShowInbox = ((try? container.decodeIfPresent(FollowedShowInboxState.self, forKey: .followedShowInbox)) ?? nil) ?? .empty
        showAutoplay = ((try? container.decodeIfPresent(ShowAutoplaySettings.self, forKey: .showAutoplay)) ?? nil) ?? .empty
        showPriorities = ((try? container.decodeIfPresent(ShowPrioritySettings.self, forKey: .showPriorities)) ?? nil) ?? .empty
        fileHealthSettings = ((try? container.decodeIfPresent(LibraryFileHealthSettings.self, forKey: .fileHealthSettings)) ?? nil) ?? .empty
        listeningRecapPreferences = ((try? container.decodeIfPresent(ListeningRecapPreferences.self, forKey: .listeningRecapPreferences)) ?? nil) ?? .standard
        storageUsagePreferences = ((try? container.decodeIfPresent(LibraryStoragePreferences.self, forKey: .storageUsagePreferences)) ?? nil) ?? .standard
        retentionPreferences = ((try? container.decodeIfPresent(EpisodeRetentionPreferences.self, forKey: .retentionPreferences)) ?? nil) ?? .standard
        sessionMixPreferences = ((try? container.decodeIfPresent(SessionMixPreferences.self, forKey: .sessionMixPreferences)) ?? nil) ?? .standard
        showCadencePreferences = ((try? container.decodeIfPresent(ShowCadencePreferences.self, forKey: .showCadencePreferences)) ?? nil) ?? .standard
        sponsorSkipPreferences = ((try? container.decodeIfPresent(SponsorSkipPreferences.self, forKey: .sponsorSkipPreferences)) ?? nil) ?? .standard
        seriesTrackerPreferences = ((try? container.decodeIfPresent(SeriesTrackerPreferences.self, forKey: .seriesTrackerPreferences)) ?? nil) ?? .standard
        episodeDigestPreferences = ((try? container.decodeIfPresent(EpisodeDigestPreferences.self, forKey: .episodeDigestPreferences)) ?? nil) ?? .standard
        audioEQPreferences = ((try? container.decodeIfPresent(AudioEQPreferences.self, forKey: .audioEQPreferences)) ?? nil) ?? .standard
        guestDirectoryPreferences = ((try? container.decodeIfPresent(GuestDirectoryPreferences.self, forKey: .guestDirectoryPreferences)) ?? nil) ?? .standard
        mediaRecoveryPreferences = ((try? container.decodeIfPresent(MediaRecoveryPreferences.self, forKey: .mediaRecoveryPreferences)) ?? nil) ?? .standard
        highlightReelPreferences = ((try? container.decodeIfPresent(HighlightReelPreferences.self, forKey: .highlightReelPreferences)) ?? nil) ?? .standard
        opmlCatalogPreferences = ((try? container.decodeIfPresent(OPMLCatalogPreferences.self, forKey: .opmlCatalogPreferences)) ?? nil) ?? .standard
        episodeResearchPreferences = ((try? container.decodeIfPresent(EpisodeResearchPreferences.self, forKey: .episodeResearchPreferences)) ?? nil) ?? .standard
        commandPalettePreferences = ((try? container.decodeIfPresent(CommandPalettePreferences.self, forKey: .commandPalettePreferences)) ?? nil) ?? .standard
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(tracks, forKey: .tracks)
        try container.encode(sourceFolders, forKey: .sourceFolders)
        try container.encode(favoriteTrackIDs, forKey: .favoriteTrackIDs)
        try container.encode(listeningHistory, forKey: .listeningHistory)
        try container.encode(listeningStatuses, forKey: .listeningStatuses)
        try container.encode(showPlaybackSpeeds, forKey: .showPlaybackSpeeds)
        try container.encode(showTrims, forKey: .showTrims)
        try container.encode(listeningStatistics, forKey: .listeningStatistics)
        try container.encode(userPlaylists, forKey: .userPlaylists)
        try container.encode(episodeNotes, forKey: .episodeNotes)
        try container.encode(pinnedTrackIDs, forKey: .pinnedTrackIDs)
        try container.encode(userChapters, forKey: .userChapters)
        try container.encode(skippedChapters, forKey: .skippedChapters)
        try container.encode(showSilenceSettings, forKey: .showSilenceSettings)
        try container.encode(showSkipIntervals, forKey: .showSkipIntervals)
        try container.encode(trackRatings, forKey: .trackRatings)
        try container.encode(trackTags, forKey: .trackTags)
        try container.encode(smartPlaylists, forKey: .smartPlaylists)
        try container.encode(podcastSubscriptions, forKey: .podcastSubscriptions)
        try container.encode(savedLibrarySearches, forKey: .savedLibrarySearches)
        try container.encode(audioClips, forKey: .audioClips)
        try container.encode(hiddenTracks, forKey: .hiddenTracks)
        try container.encode(listenLater, forKey: .listenLater)
        try container.encode(customTrackNames, forKey: .customTrackNames)
        try container.encode(listeningReminders, forKey: .listeningReminders)
        try container.encode(episodeLinks, forKey: .episodeLinks)
        try container.encode(listeningProfiles, forKey: .listeningProfiles)
        try container.encode(timeBudgetPresets, forKey: .timeBudgetPresets)
        try container.encode(showPlaybackVolumes, forKey: .showPlaybackVolumes)
        try container.encode(ignoredDuplicateGroupIDs, forKey: .ignoredDuplicateGroupIDs)
        try container.encode(listeningJournal, forKey: .listeningJournal)
        try container.encode(listeningCalendarPreferences, forKey: .listeningCalendarPreferences)
        try container.encode(catchUpPlannerPreferences, forKey: .catchUpPlannerPreferences)
        try container.encode(bingeBuilderPreferences, forKey: .bingeBuilderPreferences)
        try container.encode(weeklyListeningTargetPreferences, forKey: .weeklyListeningTargetPreferences)
        try container.encode(allBookmarksPreferences, forKey: .allBookmarksPreferences)
        try container.encode(episodeSpeedOverrides, forKey: .episodeSpeedOverrides)
        try container.encode(followedShows, forKey: .followedShows)
        try container.encode(followedShowsPreferences, forKey: .followedShowsPreferences)
        try container.encode(followedShowInbox, forKey: .followedShowInbox)
        try container.encode(showAutoplay, forKey: .showAutoplay)
        try container.encode(showPriorities, forKey: .showPriorities)
        try container.encode(fileHealthSettings, forKey: .fileHealthSettings)
        try container.encode(listeningRecapPreferences, forKey: .listeningRecapPreferences)
        try container.encode(storageUsagePreferences, forKey: .storageUsagePreferences)
        try container.encode(retentionPreferences, forKey: .retentionPreferences)
        try container.encode(sessionMixPreferences, forKey: .sessionMixPreferences)
        try container.encode(showCadencePreferences, forKey: .showCadencePreferences)
        try container.encode(sponsorSkipPreferences, forKey: .sponsorSkipPreferences)
        try container.encode(seriesTrackerPreferences, forKey: .seriesTrackerPreferences)
        try container.encode(episodeDigestPreferences, forKey: .episodeDigestPreferences)
        try container.encode(audioEQPreferences, forKey: .audioEQPreferences)
        try container.encode(guestDirectoryPreferences, forKey: .guestDirectoryPreferences)
        try container.encode(mediaRecoveryPreferences, forKey: .mediaRecoveryPreferences)
        try container.encode(highlightReelPreferences, forKey: .highlightReelPreferences)
        try container.encode(opmlCatalogPreferences, forKey: .opmlCatalogPreferences)
        try container.encode(episodeResearchPreferences, forKey: .episodeResearchPreferences)
        try container.encode(commandPalettePreferences, forKey: .commandPalettePreferences)
    }

    static func decodeTrackTags(from decoder: Decoder) -> [TrackTagAssignment] {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .trackTags) else { return [] }
        var tags: [TrackTagAssignment] = []
        while !array.isAtEnd {
            if let tag = try? array.decode(TrackTagAssignment.self) {
                tags.append(tag)
            } else if (try? array.decode(SkippedTrackTagEntry.self)) == nil {
                break
            }
        }
        return TrackTagLog.normalized(tags)
    }

    static func decodeSmartPlaylists(from decoder: Decoder) -> [SmartPlaylist] {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .smartPlaylists) else { return [] }
        var playlists: [SmartPlaylist] = []
        while !array.isAtEnd {
            if let playlist = try? array.decode(SmartPlaylist.self) {
                playlists.append(playlist)
            } else if (try? array.decode(SkippedSmartPlaylistEntry.self)) == nil {
                break
            }
        }
        return SmartPlaylistCollection.normalized(playlists)
    }

    static func decodeEpisodeNotes(from decoder: Decoder) -> [EpisodeNote] {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .episodeNotes) else { return [] }
        var notes: [EpisodeNote] = []
        while !array.isAtEnd {
            if let note = try? array.decode(EpisodeNote.self) {
                notes.append(note)
            } else if (try? array.decode(SkippedEpisodeNoteEntry.self)) == nil {
                break
            }
        }
        return EpisodeNoteLog.normalized(notes)
    }
}

public enum FavoriteTrackIDs {
    public static func deduplicated(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }
}

public enum LibrarySourceFolders {
    public static func normalizedKey(_ folder: URL) -> String {
        folder.standardizedFileURL.resolvingSymlinksInPath().path
    }

    public static func deduplicated(_ folders: [URL]) -> [URL] {
        var seen = Set<String>()
        return folders.filter { seen.insert(normalizedKey($0)).inserted }
    }

    public static func contains(_ folders: [URL], _ folder: URL) -> Bool {
        let key = normalizedKey(folder)
        return folders.contains { normalizedKey($0) == key }
    }
}

@MainActor
public protocol LibraryStore: AnyObject {
    func loadLibrary() -> [AudioTrack]
    func saveLibrary(_ tracks: [AudioTrack])
    func loadSourceFolders() -> [URL]
    func saveSourceFolders(_ folders: [URL])
    func loadFavoriteTrackIDs() -> [UUID]
    func saveFavoriteTrackIDs(_ ids: [UUID])
    func loadListeningHistory() -> [ListeningHistoryEntry]
    func saveListeningHistory(_ entries: [ListeningHistoryEntry])
    func loadListeningStatuses() -> [ListeningStatusRecord]
    func saveListeningStatuses(_ records: [ListeningStatusRecord])
    func loadShowPlaybackSpeeds() -> [ShowPlaybackSpeed]
    func saveShowPlaybackSpeeds(_ entries: [ShowPlaybackSpeed])
    func loadShowTrims() -> [ShowTrim]
    func saveShowTrims(_ entries: [ShowTrim])
    func loadShowSilenceSettings() -> [ShowSilenceSkipping]
    func saveShowSilenceSettings(_ entries: [ShowSilenceSkipping])
    func loadShowSkipIntervals() -> [ShowSkipInterval]
    func saveShowSkipIntervals(_ entries: [ShowSkipInterval])
    func loadListeningStatistics() -> ListeningStatistics
    func saveListeningStatistics(_ statistics: ListeningStatistics)
    func loadUserPlaylists() -> [UserPlaylist]
    func saveUserPlaylists(_ playlists: [UserPlaylist])
    func loadEpisodeNotes() -> [EpisodeNote]
    func saveEpisodeNotes(_ notes: [EpisodeNote])
    func loadPinnedTrackIDs() -> [UUID]
    func savePinnedTrackIDs(_ ids: [UUID])
    func loadUserChapters() -> [Chapter]
    func saveUserChapters(_ chapters: [Chapter])
    func loadSkippedChapters() -> [SkippedChapterMark]
    func saveSkippedChapters(_ marks: [SkippedChapterMark])
    func loadTrackRatings() -> [TrackRating]
    func saveTrackRatings(_ ratings: [TrackRating])
    func loadTrackTags() -> [TrackTagAssignment]
    func saveTrackTags(_ tags: [TrackTagAssignment])
    func loadSmartPlaylists() -> [SmartPlaylist]
    func saveSmartPlaylists(_ playlists: [SmartPlaylist])
    func loadPodcastSubscriptions() -> [PodcastSubscription]
    func savePodcastSubscriptions(_ subscriptions: [PodcastSubscription])
    func loadSavedLibrarySearches() -> [SavedLibrarySearch]
    func saveSavedLibrarySearches(_ searches: [SavedLibrarySearch])
    func loadAudioClips() -> [AudioClip]
    func saveAudioClips(_ clips: [AudioClip])
    func loadHiddenTracks() -> [HiddenTrackRecord]
    func saveHiddenTracks(_ records: [HiddenTrackRecord])
    func loadListenLater() -> [ListenLaterEntry]
    func saveListenLater(_ entries: [ListenLaterEntry])
    func loadCustomTrackNames() -> [CustomTrackName]
    func saveCustomTrackNames(_ names: [CustomTrackName])
    func loadListeningReminders() -> [ListeningReminder]
    func saveListeningReminders(_ reminders: [ListeningReminder])
    func loadEpisodeLinks() -> [EpisodeLink]
    func saveEpisodeLinks(_ links: [EpisodeLink])
    func loadListeningProfiles() -> [ListeningProfile]
    func saveListeningProfiles(_ profiles: [ListeningProfile])
    func loadTimeBudgetPresets() -> [TimeBudgetPreset]
    func saveTimeBudgetPresets(_ presets: [TimeBudgetPreset])
    func loadShowPlaybackVolumes() -> [ShowPlaybackVolume]
    func saveShowPlaybackVolumes(_ values: [ShowPlaybackVolume])
    func loadIgnoredDuplicateGroupIDs() -> [String]
    func saveIgnoredDuplicateGroupIDs(_ values: [String])
    func loadListeningJournal() -> [ListeningJournalEntry]
    func saveListeningJournal(_ values: [ListeningJournalEntry])
    func loadListeningCalendarPreferences() -> ListeningCalendarPreferences
    func saveListeningCalendarPreferences(_ value: ListeningCalendarPreferences)
    func loadCatchUpPlannerPreferences() -> CatchUpPlannerPreferences
    func saveCatchUpPlannerPreferences(_ value: CatchUpPlannerPreferences)
    func loadBingeBuilderPreferences() -> BingeBuilderPreferences
    func saveBingeBuilderPreferences(_ value: BingeBuilderPreferences)
    func loadWeeklyListeningTargetPreferences() -> WeeklyListeningTargetPreferences
    func saveWeeklyListeningTargetPreferences(_ value: WeeklyListeningTargetPreferences)
    func loadAllBookmarksPreferences() -> AllBookmarksPreferences
    func saveAllBookmarksPreferences(_ value: AllBookmarksPreferences)
    func loadEpisodeSpeedOverrides() -> [EpisodeSpeedOverride]
    func saveEpisodeSpeedOverrides(_ values: [EpisodeSpeedOverride])
    func loadFollowedShows() -> [FollowedShow]
    func saveFollowedShows(_ values: [FollowedShow])
    func loadFollowedShowsPreferences() -> FollowedShowsPreferences
    func saveFollowedShowsPreferences(_ value: FollowedShowsPreferences)
    func loadFollowedShowInbox() -> FollowedShowInboxState
    func saveFollowedShowInbox(_ value: FollowedShowInboxState)
    func loadShowAutoplay() -> ShowAutoplaySettings
    func saveShowAutoplay(_ value: ShowAutoplaySettings)
    func loadShowPriorities() -> ShowPrioritySettings
    func saveShowPriorities(_ value: ShowPrioritySettings)
    func loadFileHealthSettings() -> LibraryFileHealthSettings
    func saveFileHealthSettings(_ value: LibraryFileHealthSettings)
    func loadListeningRecapPreferences() -> ListeningRecapPreferences
    func saveListeningRecapPreferences(_ value: ListeningRecapPreferences)
    func loadStorageUsagePreferences() -> LibraryStoragePreferences
    func saveStorageUsagePreferences(_ value: LibraryStoragePreferences)
    func loadRetentionPreferences() -> EpisodeRetentionPreferences
    func saveRetentionPreferences(_ value: EpisodeRetentionPreferences)
    func loadSessionMixPreferences() -> SessionMixPreferences
    func saveSessionMixPreferences(_ value: SessionMixPreferences)
    func loadShowCadencePreferences() -> ShowCadencePreferences
    func saveShowCadencePreferences(_ value: ShowCadencePreferences)
    func loadSponsorSkipPreferences() -> SponsorSkipPreferences
    func saveSponsorSkipPreferences(_ value: SponsorSkipPreferences)
    func loadSeriesTrackerPreferences() -> SeriesTrackerPreferences
    func saveSeriesTrackerPreferences(_ value: SeriesTrackerPreferences)
    func loadEpisodeDigestPreferences() -> EpisodeDigestPreferences
    func saveEpisodeDigestPreferences(_ value: EpisodeDigestPreferences)
    func loadAudioEQPreferences() -> AudioEQPreferences
    func saveAudioEQPreferences(_ value: AudioEQPreferences)
    func loadGuestDirectoryPreferences() -> GuestDirectoryPreferences
    func saveGuestDirectoryPreferences(_ value: GuestDirectoryPreferences)
    func loadMediaRecoveryPreferences() -> MediaRecoveryPreferences
    func saveMediaRecoveryPreferences(_ value: MediaRecoveryPreferences)
    func loadHighlightReelPreferences() -> HighlightReelPreferences
    func saveHighlightReelPreferences(_ value: HighlightReelPreferences)
    func loadOPMLCatalogPreferences() -> OPMLCatalogPreferences
    func saveOPMLCatalogPreferences(_ value: OPMLCatalogPreferences)
    func loadEpisodeResearchPreferences() -> EpisodeResearchPreferences
    func saveEpisodeResearchPreferences(_ value: EpisodeResearchPreferences)
    func loadCommandPalettePreferences() -> CommandPalettePreferences
    func saveCommandPalettePreferences(_ value: CommandPalettePreferences)
    var corruptionBackupURL: URL? { get }
}

public extension LibraryStore {
    func loadSourceFolders() -> [URL] { [] }
    func saveSourceFolders(_ folders: [URL]) {}
    func loadFavoriteTrackIDs() -> [UUID] { [] }
    func saveFavoriteTrackIDs(_ ids: [UUID]) {}
    func loadListeningHistory() -> [ListeningHistoryEntry] { [] }
    func saveListeningHistory(_ entries: [ListeningHistoryEntry]) {}
    func loadListeningStatuses() -> [ListeningStatusRecord] { [] }
    func saveListeningStatuses(_ records: [ListeningStatusRecord]) {}
    func loadShowPlaybackSpeeds() -> [ShowPlaybackSpeed] { [] }
    func saveShowPlaybackSpeeds(_ entries: [ShowPlaybackSpeed]) {}
    func loadShowTrims() -> [ShowTrim] { [] }
    func saveShowTrims(_ entries: [ShowTrim]) {}
    func loadShowSilenceSettings() -> [ShowSilenceSkipping] { [] }
    func saveShowSilenceSettings(_ entries: [ShowSilenceSkipping]) {}
    func loadShowSkipIntervals() -> [ShowSkipInterval] { [] }
    func saveShowSkipIntervals(_ entries: [ShowSkipInterval]) {}
    func loadListeningStatistics() -> ListeningStatistics { .empty }
    func saveListeningStatistics(_ statistics: ListeningStatistics) {}
    func loadUserPlaylists() -> [UserPlaylist] { [] }
    func saveUserPlaylists(_ playlists: [UserPlaylist]) {}
    func loadEpisodeNotes() -> [EpisodeNote] { [] }
    func saveEpisodeNotes(_ notes: [EpisodeNote]) {}
    func loadPinnedTrackIDs() -> [UUID] { [] }
    func savePinnedTrackIDs(_ ids: [UUID]) {}
    func loadUserChapters() -> [Chapter] { [] }
    func saveUserChapters(_ chapters: [Chapter]) {}
    func loadSkippedChapters() -> [SkippedChapterMark] { [] }
    func saveSkippedChapters(_ marks: [SkippedChapterMark]) {}
    func loadTrackRatings() -> [TrackRating] { [] }
    func saveTrackRatings(_ ratings: [TrackRating]) {}
    func loadTrackTags() -> [TrackTagAssignment] { [] }
    func saveTrackTags(_ tags: [TrackTagAssignment]) {}
    func loadSmartPlaylists() -> [SmartPlaylist] { [] }
    func saveSmartPlaylists(_ playlists: [SmartPlaylist]) {}
    func loadPodcastSubscriptions() -> [PodcastSubscription] { [] }
    func savePodcastSubscriptions(_ subscriptions: [PodcastSubscription]) {}
    func loadSavedLibrarySearches() -> [SavedLibrarySearch] { [] }
    func saveSavedLibrarySearches(_ searches: [SavedLibrarySearch]) {}
    func loadAudioClips() -> [AudioClip] { [] }
    func saveAudioClips(_ clips: [AudioClip]) {}
    func loadHiddenTracks() -> [HiddenTrackRecord] { [] }
    func saveHiddenTracks(_ records: [HiddenTrackRecord]) {}
    func loadListenLater() -> [ListenLaterEntry] { [] }
    func saveListenLater(_ entries: [ListenLaterEntry]) {}
    func loadCustomTrackNames() -> [CustomTrackName] { [] }
    func saveCustomTrackNames(_ names: [CustomTrackName]) {}
    func loadListeningReminders() -> [ListeningReminder] { [] }
    func saveListeningReminders(_ reminders: [ListeningReminder]) {}
    func loadEpisodeLinks() -> [EpisodeLink] { [] }
    func saveEpisodeLinks(_ links: [EpisodeLink]) {}
    func loadListeningProfiles() -> [ListeningProfile] { [] }
    func saveListeningProfiles(_ profiles: [ListeningProfile]) {}
    func loadTimeBudgetPresets() -> [TimeBudgetPreset] { [] }
    func saveTimeBudgetPresets(_ presets: [TimeBudgetPreset]) {}
    func loadShowPlaybackVolumes() -> [ShowPlaybackVolume] { [] }
    func saveShowPlaybackVolumes(_ values: [ShowPlaybackVolume]) {}
    func loadIgnoredDuplicateGroupIDs() -> [String] { [] }
    func saveIgnoredDuplicateGroupIDs(_ values: [String]) {}
    func loadListeningJournal() -> [ListeningJournalEntry] { [] }
    func saveListeningJournal(_ values: [ListeningJournalEntry]) {}
    func loadListeningCalendarPreferences() -> ListeningCalendarPreferences { .standard }
    func saveListeningCalendarPreferences(_ value: ListeningCalendarPreferences) {}
    func loadCatchUpPlannerPreferences() -> CatchUpPlannerPreferences { .standard }
    func saveCatchUpPlannerPreferences(_ value: CatchUpPlannerPreferences) {}
    var corruptionBackupURL: URL? { nil }
}

@MainActor
public final class InMemoryLibraryStore: LibraryStore {
    private var tracks: [AudioTrack]
    private var sourceFolders: [URL]
    private var favoriteTrackIDs: [UUID]
    private var listeningHistory: [ListeningHistoryEntry]
    private var listeningStatuses: [ListeningStatusRecord]
    private var showPlaybackSpeeds: [ShowPlaybackSpeed]
    private var showTrims: [ShowTrim]
    private var listeningStatistics: ListeningStatistics
    private var userPlaylists: [UserPlaylist]
    private var episodeNotes: [EpisodeNote]
    private var pinnedTrackIDs: [UUID]
    private var userChapters: [Chapter]
    private var skippedChapters: [SkippedChapterMark]
    private var showSilenceSettings: [ShowSilenceSkipping]
    private var showSkipIntervals: [ShowSkipInterval]
    private var trackRatings: [TrackRating]
    private var trackTags: [TrackTagAssignment]
    private var smartPlaylists: [SmartPlaylist]
    private var podcastSubscriptions: [PodcastSubscription]
    private var savedLibrarySearches: [SavedLibrarySearch]
    private var audioClips: [AudioClip]
    private var hiddenTracks: [HiddenTrackRecord]
    private var listenLater: [ListenLaterEntry]
    private var customTrackNames: [CustomTrackName]
    private var listeningReminders: [ListeningReminder]
    private var episodeLinks: [EpisodeLink]
    private var listeningProfiles: [ListeningProfile]
    private var timeBudgetPresets: [TimeBudgetPreset]
    private var showPlaybackVolumes: [ShowPlaybackVolume]
    private var ignoredDuplicateGroupIDs: [String]
    private var listeningJournal: [ListeningJournalEntry]
    private var listeningCalendarPreferences: ListeningCalendarPreferences
    private var catchUpPlannerPreferences: CatchUpPlannerPreferences
    private var bingeBuilderPreferences: BingeBuilderPreferences
    private var weeklyListeningTargetPreferences: WeeklyListeningTargetPreferences
    private var allBookmarksPreferences: AllBookmarksPreferences
    private var episodeSpeedOverrides: [EpisodeSpeedOverride]
    private var followedShows: [FollowedShow]
    private var followedShowsPreferences: FollowedShowsPreferences
    private var followedShowInbox: FollowedShowInboxState
    private var showAutoplay: ShowAutoplaySettings
    private var showPriorities: ShowPrioritySettings
    private var fileHealthSettings: LibraryFileHealthSettings
    private var listeningRecapPreferences: ListeningRecapPreferences
    private var storageUsagePreferences: LibraryStoragePreferences
    private var retentionPreferences: EpisodeRetentionPreferences
    private var sessionMixPreferences: SessionMixPreferences
    private var showCadencePreferences: ShowCadencePreferences
    private var sponsorSkipPreferences: SponsorSkipPreferences
    private var seriesTrackerPreferences: SeriesTrackerPreferences
    private var episodeDigestPreferences: EpisodeDigestPreferences
    private var audioEQPreferences: AudioEQPreferences
    private var guestDirectoryPreferences: GuestDirectoryPreferences
    private var mediaRecoveryPreferences: MediaRecoveryPreferences
    private var highlightReelPreferences: HighlightReelPreferences
    private var opmlCatalogPreferences: OPMLCatalogPreferences
    private var episodeResearchPreferences: EpisodeResearchPreferences
    private var commandPalettePreferences: CommandPalettePreferences
    public private(set) var saveCount = 0

    public init(
        tracks: [AudioTrack] = [],
        sourceFolders: [URL] = [],
        favoriteTrackIDs: [UUID] = [],
        listeningHistory: [ListeningHistoryEntry] = [],
        listeningStatuses: [ListeningStatusRecord] = [],
        showPlaybackSpeeds: [ShowPlaybackSpeed] = [],
        showTrims: [ShowTrim] = [],
        listeningStatistics: ListeningStatistics = .empty,
        userPlaylists: [UserPlaylist] = [],
        episodeNotes: [EpisodeNote] = [],
        pinnedTrackIDs: [UUID] = [],
        userChapters: [Chapter] = [],
        skippedChapters: [SkippedChapterMark] = [],
        showSilenceSettings: [ShowSilenceSkipping] = [],
        showSkipIntervals: [ShowSkipInterval] = [],
        trackRatings: [TrackRating] = [],
        trackTags: [TrackTagAssignment] = [],
        smartPlaylists: [SmartPlaylist] = [],
        podcastSubscriptions: [PodcastSubscription] = [],
        savedLibrarySearches: [SavedLibrarySearch] = [],
        audioClips: [AudioClip] = [],
        hiddenTracks: [HiddenTrackRecord] = [],
        listenLater: [ListenLaterEntry] = [],
        customTrackNames: [CustomTrackName] = [],
        listeningReminders: [ListeningReminder] = [],
        episodeLinks: [EpisodeLink] = [],
        listeningProfiles: [ListeningProfile] = [],
        timeBudgetPresets: [TimeBudgetPreset] = [],
        showPlaybackVolumes: [ShowPlaybackVolume] = [],
        ignoredDuplicateGroupIDs: [String] = [],
        listeningJournal: [ListeningJournalEntry] = [],
        listeningCalendarPreferences: ListeningCalendarPreferences = .standard,
        catchUpPlannerPreferences: CatchUpPlannerPreferences = .standard,
        bingeBuilderPreferences: BingeBuilderPreferences = .standard,
        weeklyListeningTargetPreferences: WeeklyListeningTargetPreferences = .standard,
        allBookmarksPreferences: AllBookmarksPreferences = .standard,
        episodeSpeedOverrides: [EpisodeSpeedOverride] = [],
        followedShows: [FollowedShow] = [],
        followedShowsPreferences: FollowedShowsPreferences = .standard,
        followedShowInbox: FollowedShowInboxState = .empty,
        showAutoplay: ShowAutoplaySettings = .empty,
        showPriorities: ShowPrioritySettings = .empty,
        fileHealthSettings: LibraryFileHealthSettings = .empty,
        listeningRecapPreferences: ListeningRecapPreferences = .standard,
        storageUsagePreferences: LibraryStoragePreferences = .standard,
        retentionPreferences: EpisodeRetentionPreferences = .standard,
        sessionMixPreferences: SessionMixPreferences = .standard,
        showCadencePreferences: ShowCadencePreferences = .standard,
        sponsorSkipPreferences: SponsorSkipPreferences = .standard,
        seriesTrackerPreferences: SeriesTrackerPreferences = .standard,
        episodeDigestPreferences: EpisodeDigestPreferences = .standard,
        audioEQPreferences: AudioEQPreferences = .standard,
        guestDirectoryPreferences: GuestDirectoryPreferences = .standard,
        mediaRecoveryPreferences: MediaRecoveryPreferences = .standard,
        highlightReelPreferences: HighlightReelPreferences = .standard,
        opmlCatalogPreferences: OPMLCatalogPreferences = .standard,
        episodeResearchPreferences: EpisodeResearchPreferences = .standard,
        commandPalettePreferences: CommandPalettePreferences = .standard
    ) {
        self.tracks = tracks
        self.sourceFolders = LibrarySourceFolders.deduplicated(sourceFolders)
        self.favoriteTrackIDs = FavoriteTrackIDs.deduplicated(favoriteTrackIDs)
        self.listeningHistory = ListeningHistory.normalized(listeningHistory)
        self.listeningStatuses = ListeningStatusLog.normalized(listeningStatuses)
        self.showPlaybackSpeeds = ShowPlaybackSpeedLog.normalized(showPlaybackSpeeds)
        self.showTrims = ShowTrimLog.normalized(showTrims)
        self.listeningStatistics = listeningStatistics
        self.userPlaylists = UserPlaylistCollection.normalized(userPlaylists)
        self.episodeNotes = EpisodeNoteLog.normalized(episodeNotes)
        self.pinnedTrackIDs = PinnedTrackIDs.deduplicated(pinnedTrackIDs)
        self.userChapters = UserChapterLog.normalized(userChapters)
        self.skippedChapters = SkippedChapterLog.normalized(skippedChapters)
        self.showSilenceSettings = ShowSilenceSkippingLog.normalized(showSilenceSettings)
        self.showSkipIntervals = ShowSkipIntervalLog.normalized(showSkipIntervals)
        self.trackRatings = TrackRatingLog.normalized(trackRatings)
        self.trackTags = TrackTagLog.normalized(trackTags)
        self.smartPlaylists = SmartPlaylistCollection.normalized(smartPlaylists)
        self.podcastSubscriptions = PodcastSubscriptionCollection.normalized(podcastSubscriptions)
        self.savedLibrarySearches = SavedLibrarySearchCollection.normalized(savedLibrarySearches)
        self.audioClips = AudioClipLog.normalized(audioClips)
        self.hiddenTracks = HiddenTrackLog.normalized(hiddenTracks)
        self.listenLater = ListenLaterLog.normalized(listenLater)
        self.customTrackNames = CustomTrackNameLog.normalized(customTrackNames)
        self.listeningReminders = ListeningReminderLog.normalized(listeningReminders)
        self.episodeLinks = EpisodeLinkLog.normalized(episodeLinks)
        self.listeningProfiles = ListeningProfileLog.normalized(listeningProfiles)
        self.timeBudgetPresets = TimeBudgetPresetLog.normalized(timeBudgetPresets)
        self.showPlaybackVolumes = ShowPlaybackVolumeLog.normalized(showPlaybackVolumes)
        self.ignoredDuplicateGroupIDs = DuplicateTrackLog.normalizedIgnored(ignoredDuplicateGroupIDs)
        self.listeningJournal = ListeningJournalLog.normalized(listeningJournal)
        self.listeningCalendarPreferences = listeningCalendarPreferences
        self.catchUpPlannerPreferences = catchUpPlannerPreferences
        self.bingeBuilderPreferences = bingeBuilderPreferences
        self.weeklyListeningTargetPreferences = weeklyListeningTargetPreferences
        self.allBookmarksPreferences = allBookmarksPreferences
        self.episodeSpeedOverrides = EpisodeSpeedOverrideLog.normalized(episodeSpeedOverrides)
        self.followedShows = FollowedShowLog.normalized(followedShows)
        self.followedShowsPreferences = followedShowsPreferences
        self.followedShowInbox = followedShowInbox
        self.showAutoplay = showAutoplay
        self.showPriorities = showPriorities
        self.fileHealthSettings = fileHealthSettings
        self.listeningRecapPreferences = listeningRecapPreferences
        self.storageUsagePreferences = storageUsagePreferences
        self.retentionPreferences = retentionPreferences
        self.sessionMixPreferences = sessionMixPreferences
        self.showCadencePreferences = showCadencePreferences
        self.sponsorSkipPreferences = sponsorSkipPreferences
        self.seriesTrackerPreferences = seriesTrackerPreferences
        self.episodeDigestPreferences = episodeDigestPreferences
        self.audioEQPreferences = audioEQPreferences
        self.guestDirectoryPreferences = guestDirectoryPreferences
        self.mediaRecoveryPreferences = mediaRecoveryPreferences
        self.highlightReelPreferences = highlightReelPreferences
        self.opmlCatalogPreferences = opmlCatalogPreferences
        self.episodeResearchPreferences = episodeResearchPreferences
        self.commandPalettePreferences = commandPalettePreferences
    }

    public func loadLibrary() -> [AudioTrack] {
        tracks
    }

    public func saveLibrary(_ tracks: [AudioTrack]) {
        self.tracks = tracks
        saveCount += 1
    }

    public func loadSourceFolders() -> [URL] {
        sourceFolders
    }

    public func saveSourceFolders(_ folders: [URL]) {
        sourceFolders = LibrarySourceFolders.deduplicated(folders)
        saveCount += 1
    }

    public func loadFavoriteTrackIDs() -> [UUID] {
        favoriteTrackIDs
    }

    public func saveFavoriteTrackIDs(_ ids: [UUID]) {
        favoriteTrackIDs = FavoriteTrackIDs.deduplicated(ids)
        saveCount += 1
    }

    public func loadListeningHistory() -> [ListeningHistoryEntry] {
        listeningHistory
    }

    public func saveListeningHistory(_ entries: [ListeningHistoryEntry]) {
        listeningHistory = ListeningHistory.normalized(entries)
        saveCount += 1
    }

    public func loadListeningStatuses() -> [ListeningStatusRecord] {
        listeningStatuses
    }

    public func saveListeningStatuses(_ records: [ListeningStatusRecord]) {
        listeningStatuses = ListeningStatusLog.normalized(records)
        saveCount += 1
    }

    public func loadShowPlaybackSpeeds() -> [ShowPlaybackSpeed] {
        showPlaybackSpeeds
    }

    public func saveShowPlaybackSpeeds(_ entries: [ShowPlaybackSpeed]) {
        showPlaybackSpeeds = ShowPlaybackSpeedLog.normalized(entries)
        saveCount += 1
    }

    public func loadShowTrims() -> [ShowTrim] {
        showTrims
    }

    public func saveShowTrims(_ entries: [ShowTrim]) {
        showTrims = ShowTrimLog.normalized(entries)
        saveCount += 1
    }

    public func loadShowSilenceSettings() -> [ShowSilenceSkipping] {
        showSilenceSettings
    }

    public func saveShowSilenceSettings(_ entries: [ShowSilenceSkipping]) {
        showSilenceSettings = ShowSilenceSkippingLog.normalized(entries)
        saveCount += 1
    }

    public func loadShowSkipIntervals() -> [ShowSkipInterval] {
        showSkipIntervals
    }

    public func saveShowSkipIntervals(_ entries: [ShowSkipInterval]) {
        showSkipIntervals = ShowSkipIntervalLog.normalized(entries)
        saveCount += 1
    }

    public func loadListeningStatistics() -> ListeningStatistics {
        listeningStatistics
    }

    public func saveListeningStatistics(_ statistics: ListeningStatistics) {
        listeningStatistics = statistics
        saveCount += 1
    }

    public func loadUserPlaylists() -> [UserPlaylist] {
        userPlaylists
    }

    public func saveUserPlaylists(_ playlists: [UserPlaylist]) {
        userPlaylists = UserPlaylistCollection.normalized(playlists)
        saveCount += 1
    }

    public func loadEpisodeNotes() -> [EpisodeNote] {
        episodeNotes
    }

    public func saveEpisodeNotes(_ notes: [EpisodeNote]) {
        episodeNotes = EpisodeNoteLog.normalized(notes)
        saveCount += 1
    }

    public func loadPinnedTrackIDs() -> [UUID] {
        pinnedTrackIDs
    }

    public func savePinnedTrackIDs(_ ids: [UUID]) {
        pinnedTrackIDs = PinnedTrackIDs.deduplicated(ids)
        saveCount += 1
    }

    public func loadUserChapters() -> [Chapter] {
        userChapters
    }

    public func saveUserChapters(_ chapters: [Chapter]) {
        userChapters = UserChapterLog.normalized(chapters)
        saveCount += 1
    }

    public func loadSkippedChapters() -> [SkippedChapterMark] {
        skippedChapters
    }

    public func saveSkippedChapters(_ marks: [SkippedChapterMark]) {
        skippedChapters = SkippedChapterLog.normalized(marks)
        saveCount += 1
    }

    public func loadTrackRatings() -> [TrackRating] {
        trackRatings
    }

    public func saveTrackRatings(_ ratings: [TrackRating]) {
        trackRatings = TrackRatingLog.normalized(ratings)
        saveCount += 1
    }

    public func loadTrackTags() -> [TrackTagAssignment] {
        trackTags
    }

    public func saveTrackTags(_ tags: [TrackTagAssignment]) {
        trackTags = TrackTagLog.normalized(tags)
        saveCount += 1
    }

    public func loadSmartPlaylists() -> [SmartPlaylist] {
        smartPlaylists
    }

    public func saveSmartPlaylists(_ playlists: [SmartPlaylist]) {
        smartPlaylists = SmartPlaylistCollection.normalized(playlists)
        saveCount += 1
    }

    public func loadPodcastSubscriptions() -> [PodcastSubscription] {
        podcastSubscriptions
    }

    public func savePodcastSubscriptions(_ subscriptions: [PodcastSubscription]) {
        podcastSubscriptions = PodcastSubscriptionCollection.normalized(subscriptions)
        saveCount += 1
    }
}

@MainActor
public final class FileLibraryStore: LibraryStore {
    public let fileURL: URL
    public private(set) var lastError: String?
    public private(set) var recoveredFromCorruption = false
    public private(set) var corruptionBackupURL: URL?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private enum ReadOutcome {
        case missing
        case unreadable
        case corrupted(String)
        case decoded(LibrarySnapshot)
    }

    private func readSnapshot() -> ReadOutcome {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .missing }
        guard let data = try? Data(contentsOf: fileURL) else { return .unreadable }
        do {
            return .decoded(try JSONDecoder().decode(LibrarySnapshot.self, from: data))
        } catch {
            return .corrupted(String(describing: error))
        }
    }

    private func existingSnapshotForSaving() -> LibrarySnapshot {
        if case .decoded(let snapshot) = readSnapshot() {
            return snapshot
        }
        return LibrarySnapshot(tracks: [])
    }

    private func writeSnapshot(_ snapshot: LibrarySnapshot) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(snapshot)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
            lastError = nil
        } catch {
            lastError = String(describing: error)
        }
    }

    public func loadLibrary() -> [AudioTrack] {
        recoveredFromCorruption = false
        switch readSnapshot() {
        case .missing:
            return []
        case .unreadable:
            lastError = "unreadable"
            return []
        case .corrupted(let message):
            lastError = message
            recoveredFromCorruption = true
            corruptionBackupURL = CorruptStoreBackup.preserveCorruptedFile(at: fileURL) ?? corruptionBackupURL
            return []
        case .decoded(let snapshot):
            lastError = nil
            var seen = Set<UUID>()
            return snapshot.tracks.map(\.track).filter { seen.insert($0.id).inserted }
        }
    }

    public func loadSourceFolders() -> [URL] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return LibrarySourceFolders.deduplicated(snapshot.sourceFolders)
    }

    public func saveLibrary(_ tracks: [AudioTrack]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.tracks = tracks.map(StoredTrack.init)
        writeSnapshot(snapshot)
    }

    public func saveSourceFolders(_ folders: [URL]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.sourceFolders = LibrarySourceFolders.deduplicated(folders)
        writeSnapshot(snapshot)
    }

    public func loadFavoriteTrackIDs() -> [UUID] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.favoriteTrackIDs
    }

    public func saveFavoriteTrackIDs(_ ids: [UUID]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.favoriteTrackIDs = FavoriteTrackIDs.deduplicated(ids)
        writeSnapshot(snapshot)
    }

    public func loadListeningHistory() -> [ListeningHistoryEntry] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.listeningHistory
    }

    public func saveListeningHistory(_ entries: [ListeningHistoryEntry]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.listeningHistory = ListeningHistory.normalized(entries)
        writeSnapshot(snapshot)
    }

    public func loadListeningStatuses() -> [ListeningStatusRecord] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.listeningStatuses
    }

    public func saveListeningStatuses(_ records: [ListeningStatusRecord]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.listeningStatuses = ListeningStatusLog.normalized(records)
        writeSnapshot(snapshot)
    }

    public func loadShowPlaybackSpeeds() -> [ShowPlaybackSpeed] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.showPlaybackSpeeds
    }

    public func saveShowPlaybackSpeeds(_ entries: [ShowPlaybackSpeed]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.showPlaybackSpeeds = ShowPlaybackSpeedLog.normalized(entries)
        writeSnapshot(snapshot)
    }

    public func loadShowTrims() -> [ShowTrim] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.showTrims
    }

    public func saveShowTrims(_ entries: [ShowTrim]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.showTrims = ShowTrimLog.normalized(entries)
        writeSnapshot(snapshot)
    }

    public func loadShowSilenceSettings() -> [ShowSilenceSkipping] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.showSilenceSettings
    }

    public func saveShowSilenceSettings(_ entries: [ShowSilenceSkipping]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.showSilenceSettings = ShowSilenceSkippingLog.normalized(entries)
        writeSnapshot(snapshot)
    }

    public func loadShowSkipIntervals() -> [ShowSkipInterval] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.showSkipIntervals
    }

    public func saveShowSkipIntervals(_ entries: [ShowSkipInterval]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.showSkipIntervals = ShowSkipIntervalLog.normalized(entries)
        writeSnapshot(snapshot)
    }

    public func loadListeningStatistics() -> ListeningStatistics {
        guard case .decoded(let snapshot) = readSnapshot() else { return .empty }
        return snapshot.listeningStatistics
    }

    public func saveListeningStatistics(_ statistics: ListeningStatistics) {
        var snapshot = existingSnapshotForSaving()
        snapshot.listeningStatistics = statistics
        writeSnapshot(snapshot)
    }

    public func loadUserPlaylists() -> [UserPlaylist] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.userPlaylists
    }

    public func saveUserPlaylists(_ playlists: [UserPlaylist]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.userPlaylists = UserPlaylistCollection.normalized(playlists)
        writeSnapshot(snapshot)
    }

    public func loadEpisodeNotes() -> [EpisodeNote] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.episodeNotes
    }

    public func saveEpisodeNotes(_ notes: [EpisodeNote]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.episodeNotes = EpisodeNoteLog.normalized(notes)
        writeSnapshot(snapshot)
    }

    public func loadPinnedTrackIDs() -> [UUID] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.pinnedTrackIDs
    }

    public func savePinnedTrackIDs(_ ids: [UUID]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.pinnedTrackIDs = PinnedTrackIDs.deduplicated(ids)
        writeSnapshot(snapshot)
    }

    public func loadUserChapters() -> [Chapter] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.userChapters
    }

    public func saveUserChapters(_ chapters: [Chapter]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.userChapters = UserChapterLog.normalized(chapters)
        writeSnapshot(snapshot)
    }

    public func loadSkippedChapters() -> [SkippedChapterMark] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.skippedChapters
    }

    public func saveSkippedChapters(_ marks: [SkippedChapterMark]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.skippedChapters = SkippedChapterLog.normalized(marks)
        writeSnapshot(snapshot)
    }
}

extension FileLibraryStore {
    public func loadTrackRatings() -> [TrackRating] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.trackRatings
    }

    public func saveTrackRatings(_ ratings: [TrackRating]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.trackRatings = TrackRatingLog.normalized(ratings)
        writeSnapshot(snapshot)
    }

    public func loadTrackTags() -> [TrackTagAssignment] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.trackTags
    }

    public func saveTrackTags(_ tags: [TrackTagAssignment]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.trackTags = TrackTagLog.normalized(tags)
        writeSnapshot(snapshot)
    }
}

extension FileLibraryStore {
    public func loadSmartPlaylists() -> [SmartPlaylist] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.smartPlaylists
    }

    public func saveSmartPlaylists(_ playlists: [SmartPlaylist]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.smartPlaylists = SmartPlaylistCollection.normalized(playlists)
        writeSnapshot(snapshot)
    }
}

extension FileLibraryStore {
    public func loadPodcastSubscriptions() -> [PodcastSubscription] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.podcastSubscriptions
    }

    public func savePodcastSubscriptions(_ subscriptions: [PodcastSubscription]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.podcastSubscriptions = PodcastSubscriptionCollection.normalized(subscriptions)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadSavedLibrarySearches() -> [SavedLibrarySearch] {
        savedLibrarySearches
    }

    public func saveSavedLibrarySearches(_ searches: [SavedLibrarySearch]) {
        savedLibrarySearches = SavedLibrarySearchCollection.normalized(searches)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadSavedLibrarySearches() -> [SavedLibrarySearch] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.savedLibrarySearches
    }

    public func saveSavedLibrarySearches(_ searches: [SavedLibrarySearch]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.savedLibrarySearches = SavedLibrarySearchCollection.normalized(searches)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadAudioClips() -> [AudioClip] {
        audioClips
    }

    public func saveAudioClips(_ clips: [AudioClip]) {
        audioClips = AudioClipLog.normalized(clips)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadAudioClips() -> [AudioClip] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.audioClips
    }

    public func saveAudioClips(_ clips: [AudioClip]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.audioClips = AudioClipLog.normalized(clips)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadHiddenTracks() -> [HiddenTrackRecord] {
        hiddenTracks
    }

    public func saveHiddenTracks(_ records: [HiddenTrackRecord]) {
        hiddenTracks = HiddenTrackLog.normalized(records)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadHiddenTracks() -> [HiddenTrackRecord] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.hiddenTracks
    }

    public func saveHiddenTracks(_ records: [HiddenTrackRecord]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.hiddenTracks = HiddenTrackLog.normalized(records)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadListenLater() -> [ListenLaterEntry] {
        listenLater
    }

    public func saveListenLater(_ entries: [ListenLaterEntry]) {
        listenLater = ListenLaterLog.normalized(entries)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadListenLater() -> [ListenLaterEntry] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.listenLater
    }

    public func saveListenLater(_ entries: [ListenLaterEntry]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.listenLater = ListenLaterLog.normalized(entries)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadCustomTrackNames() -> [CustomTrackName] {
        customTrackNames
    }

    public func saveCustomTrackNames(_ names: [CustomTrackName]) {
        customTrackNames = CustomTrackNameLog.normalized(names)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadCustomTrackNames() -> [CustomTrackName] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.customTrackNames
    }

    public func saveCustomTrackNames(_ names: [CustomTrackName]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.customTrackNames = CustomTrackNameLog.normalized(names)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadListeningReminders() -> [ListeningReminder] {
        listeningReminders
    }

    public func saveListeningReminders(_ reminders: [ListeningReminder]) {
        listeningReminders = ListeningReminderLog.normalized(reminders)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadListeningReminders() -> [ListeningReminder] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.listeningReminders
    }

    public func saveListeningReminders(_ reminders: [ListeningReminder]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.listeningReminders = ListeningReminderLog.normalized(reminders)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadEpisodeLinks() -> [EpisodeLink] {
        episodeLinks
    }

    public func saveEpisodeLinks(_ links: [EpisodeLink]) {
        episodeLinks = EpisodeLinkLog.normalized(links)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadEpisodeLinks() -> [EpisodeLink] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.episodeLinks
    }

    public func saveEpisodeLinks(_ links: [EpisodeLink]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.episodeLinks = EpisodeLinkLog.normalized(links)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadListeningProfiles() -> [ListeningProfile] {
        listeningProfiles
    }

    public func saveListeningProfiles(_ profiles: [ListeningProfile]) {
        listeningProfiles = ListeningProfileLog.normalized(profiles)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadListeningProfiles() -> [ListeningProfile] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.listeningProfiles
    }

    public func saveListeningProfiles(_ profiles: [ListeningProfile]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.listeningProfiles = ListeningProfileLog.normalized(profiles)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadTimeBudgetPresets() -> [TimeBudgetPreset] {
        timeBudgetPresets
    }

    public func saveTimeBudgetPresets(_ presets: [TimeBudgetPreset]) {
        timeBudgetPresets = TimeBudgetPresetLog.normalized(presets)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadTimeBudgetPresets() -> [TimeBudgetPreset] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.timeBudgetPresets
    }

    public func saveTimeBudgetPresets(_ presets: [TimeBudgetPreset]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.timeBudgetPresets = TimeBudgetPresetLog.normalized(presets)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadShowPlaybackVolumes() -> [ShowPlaybackVolume] {
        showPlaybackVolumes
    }

    public func saveShowPlaybackVolumes(_ values: [ShowPlaybackVolume]) {
        showPlaybackVolumes = ShowPlaybackVolumeLog.normalized(values)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadShowPlaybackVolumes() -> [ShowPlaybackVolume] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.showPlaybackVolumes
    }

    public func saveShowPlaybackVolumes(_ values: [ShowPlaybackVolume]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.showPlaybackVolumes = ShowPlaybackVolumeLog.normalized(values)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadIgnoredDuplicateGroupIDs() -> [String] {
        ignoredDuplicateGroupIDs
    }

    public func saveIgnoredDuplicateGroupIDs(_ values: [String]) {
        ignoredDuplicateGroupIDs = DuplicateTrackLog.normalizedIgnored(values)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadIgnoredDuplicateGroupIDs() -> [String] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.ignoredDuplicateGroupIDs
    }

    public func saveIgnoredDuplicateGroupIDs(_ values: [String]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.ignoredDuplicateGroupIDs = DuplicateTrackLog.normalizedIgnored(values)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadListeningJournal() -> [ListeningJournalEntry] {
        listeningJournal
    }

    public func saveListeningJournal(_ values: [ListeningJournalEntry]) {
        listeningJournal = ListeningJournalLog.normalized(values)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadListeningJournal() -> [ListeningJournalEntry] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.listeningJournal
    }

    public func saveListeningJournal(_ values: [ListeningJournalEntry]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.listeningJournal = ListeningJournalLog.normalized(values)
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadListeningCalendarPreferences() -> ListeningCalendarPreferences {
        listeningCalendarPreferences
    }

    public func saveListeningCalendarPreferences(_ value: ListeningCalendarPreferences) {
        listeningCalendarPreferences = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadListeningCalendarPreferences() -> ListeningCalendarPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.listeningCalendarPreferences
    }

    public func saveListeningCalendarPreferences(_ value: ListeningCalendarPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.listeningCalendarPreferences = value
        writeSnapshot(snapshot)
    }
}

extension InMemoryLibraryStore {
    public func loadCatchUpPlannerPreferences() -> CatchUpPlannerPreferences {
        catchUpPlannerPreferences
    }

    public func saveCatchUpPlannerPreferences(_ value: CatchUpPlannerPreferences) {
        catchUpPlannerPreferences = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadCatchUpPlannerPreferences() -> CatchUpPlannerPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.catchUpPlannerPreferences
    }

    public func saveCatchUpPlannerPreferences(_ value: CatchUpPlannerPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.catchUpPlannerPreferences = value
        writeSnapshot(snapshot)
    }
}

extension LibrarySnapshot {
    private enum BingeBuilderCodingKeys: String, CodingKey {
        case bingeBuilderPreferences
    }

    static func decodeBingeBuilderPreferences(from decoder: Decoder) -> BingeBuilderPreferences {
        guard let container = try? decoder.container(keyedBy: BingeBuilderCodingKeys.self),
              let value = try? container.decodeIfPresent(BingeBuilderPreferences.self, forKey: .bingeBuilderPreferences) else {
            return .standard
        }
        return value
    }
}

extension LibraryStore {
    public func loadBingeBuilderPreferences() -> BingeBuilderPreferences { .standard }
    public func saveBingeBuilderPreferences(_ value: BingeBuilderPreferences) {}
}

extension InMemoryLibraryStore {
    public func loadBingeBuilderPreferences() -> BingeBuilderPreferences {
        bingeBuilderPreferences
    }

    public func saveBingeBuilderPreferences(_ value: BingeBuilderPreferences) {
        bingeBuilderPreferences = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadBingeBuilderPreferences() -> BingeBuilderPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.bingeBuilderPreferences
    }

    public func saveBingeBuilderPreferences(_ value: BingeBuilderPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.bingeBuilderPreferences = value
        writeSnapshot(snapshot)
    }
}

extension LibrarySnapshot {
    private enum WeeklyListeningTargetCodingKeys: String, CodingKey {
        case weeklyListeningTargetPreferences
    }

    static func decodeWeeklyListeningTargetPreferences(from decoder: Decoder) -> WeeklyListeningTargetPreferences {
        guard let container = try? decoder.container(keyedBy: WeeklyListeningTargetCodingKeys.self),
              let value = try? container.decodeIfPresent(WeeklyListeningTargetPreferences.self, forKey: .weeklyListeningTargetPreferences) else {
            return .standard
        }
        return value
    }
}

extension LibraryStore {
    public func loadWeeklyListeningTargetPreferences() -> WeeklyListeningTargetPreferences { .standard }
    public func saveWeeklyListeningTargetPreferences(_ value: WeeklyListeningTargetPreferences) {}
}

extension InMemoryLibraryStore {
    public func loadWeeklyListeningTargetPreferences() -> WeeklyListeningTargetPreferences {
        weeklyListeningTargetPreferences
    }

    public func saveWeeklyListeningTargetPreferences(_ value: WeeklyListeningTargetPreferences) {
        weeklyListeningTargetPreferences = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadWeeklyListeningTargetPreferences() -> WeeklyListeningTargetPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.weeklyListeningTargetPreferences
    }

    public func saveWeeklyListeningTargetPreferences(_ value: WeeklyListeningTargetPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.weeklyListeningTargetPreferences = value
        writeSnapshot(snapshot)
    }
}

extension LibrarySnapshot {
    private enum AllBookmarksCodingKeys: String, CodingKey {
        case allBookmarksPreferences
    }

    static func decodeAllBookmarksPreferences(from decoder: Decoder) -> AllBookmarksPreferences {
        guard let container = try? decoder.container(keyedBy: AllBookmarksCodingKeys.self),
              let value = try? container.decodeIfPresent(AllBookmarksPreferences.self, forKey: .allBookmarksPreferences) else {
            return .standard
        }
        return value
    }
}

extension LibraryStore {
    public func loadAllBookmarksPreferences() -> AllBookmarksPreferences { .standard }
    public func saveAllBookmarksPreferences(_ value: AllBookmarksPreferences) {}
}

extension InMemoryLibraryStore {
    public func loadAllBookmarksPreferences() -> AllBookmarksPreferences {
        allBookmarksPreferences
    }

    public func saveAllBookmarksPreferences(_ value: AllBookmarksPreferences) {
        allBookmarksPreferences = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadAllBookmarksPreferences() -> AllBookmarksPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.allBookmarksPreferences
    }

    public func saveAllBookmarksPreferences(_ value: AllBookmarksPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.allBookmarksPreferences = value
        writeSnapshot(snapshot)
    }
}

extension LibrarySnapshot {
    private enum EpisodeSpeedOverrideCodingKeys: String, CodingKey {
        case episodeSpeedOverrides
    }

    static func decodeEpisodeSpeedOverrides(from decoder: Decoder) -> [EpisodeSpeedOverride] {
        guard let container = try? decoder.container(keyedBy: EpisodeSpeedOverrideCodingKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .episodeSpeedOverrides) else { return [] }
        var overrides: [EpisodeSpeedOverride] = []
        while !array.isAtEnd {
            if let override = try? array.decode(EpisodeSpeedOverride.self) {
                overrides.append(override)
            } else if (try? array.decode(SkippedEpisodeSpeedOverrideEntry.self)) == nil {
                break
            }
        }
        return EpisodeSpeedOverrideLog.normalized(overrides)
    }
}

private struct SkippedEpisodeSpeedOverrideEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedEpisodeSpeedOverrideEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedEpisodeSpeedOverrideEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

extension LibraryStore {
    public func loadEpisodeSpeedOverrides() -> [EpisodeSpeedOverride] { [] }
    public func saveEpisodeSpeedOverrides(_ values: [EpisodeSpeedOverride]) {}
}

extension InMemoryLibraryStore {
    public func loadEpisodeSpeedOverrides() -> [EpisodeSpeedOverride] {
        episodeSpeedOverrides
    }

    public func saveEpisodeSpeedOverrides(_ values: [EpisodeSpeedOverride]) {
        episodeSpeedOverrides = EpisodeSpeedOverrideLog.normalized(values)
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadEpisodeSpeedOverrides() -> [EpisodeSpeedOverride] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.episodeSpeedOverrides
    }

    public func saveEpisodeSpeedOverrides(_ values: [EpisodeSpeedOverride]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.episodeSpeedOverrides = EpisodeSpeedOverrideLog.normalized(values)
        writeSnapshot(snapshot)
    }
}

extension LibraryStore {
    public func loadFollowedShows() -> [FollowedShow] { [] }
    public func saveFollowedShows(_ values: [FollowedShow]) {}
    public func loadFollowedShowsPreferences() -> FollowedShowsPreferences { .standard }
    public func saveFollowedShowsPreferences(_ value: FollowedShowsPreferences) {}
}

extension InMemoryLibraryStore {
    public func loadFollowedShows() -> [FollowedShow] {
        followedShows
    }

    public func saveFollowedShows(_ values: [FollowedShow]) {
        followedShows = FollowedShowLog.normalized(values)
        saveCount += 1
    }

    public func loadFollowedShowsPreferences() -> FollowedShowsPreferences {
        followedShowsPreferences
    }

    public func saveFollowedShowsPreferences(_ value: FollowedShowsPreferences) {
        followedShowsPreferences = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadFollowedShows() -> [FollowedShow] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return snapshot.followedShows
    }

    public func saveFollowedShows(_ values: [FollowedShow]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.followedShows = FollowedShowLog.normalized(values)
        writeSnapshot(snapshot)
    }

    public func loadFollowedShowsPreferences() -> FollowedShowsPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.followedShowsPreferences
    }

    public func saveFollowedShowsPreferences(_ value: FollowedShowsPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.followedShowsPreferences = value
        writeSnapshot(snapshot)
    }
}

private struct SkippedFollowedShowEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedFollowedShowEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedFollowedShowEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

extension LibrarySnapshot {
    private enum FollowedShowCodingKeys: String, CodingKey {
        case followedShows
    }

    static func decodeFollowedShows(from decoder: Decoder) -> [FollowedShow] {
        guard let container = try? decoder.container(keyedBy: FollowedShowCodingKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .followedShows) else { return [] }
        var shows: [FollowedShow] = []
        while !array.isAtEnd {
            if let show = try? array.decode(FollowedShow.self) {
                shows.append(show)
            } else if (try? array.decode(SkippedFollowedShowEntry.self)) == nil {
                break
            }
        }
        return FollowedShowLog.normalized(shows)
    }
}

extension LibraryStore {
    public func loadFollowedShowInbox() -> FollowedShowInboxState { .empty }
    public func saveFollowedShowInbox(_ value: FollowedShowInboxState) {}
}

extension InMemoryLibraryStore {
    public func loadFollowedShowInbox() -> FollowedShowInboxState {
        followedShowInbox
    }

    public func saveFollowedShowInbox(_ value: FollowedShowInboxState) {
        followedShowInbox = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadFollowedShowInbox() -> FollowedShowInboxState {
        guard case .decoded(let snapshot) = readSnapshot() else { return .empty }
        return snapshot.followedShowInbox
    }

    public func saveFollowedShowInbox(_ value: FollowedShowInboxState) {
        var snapshot = existingSnapshotForSaving()
        snapshot.followedShowInbox = value
        writeSnapshot(snapshot)
    }
}

extension LibraryStore {
    public func loadShowAutoplay() -> ShowAutoplaySettings { .empty }
    public func saveShowAutoplay(_ value: ShowAutoplaySettings) {}
}

extension InMemoryLibraryStore {
    public func loadShowAutoplay() -> ShowAutoplaySettings {
        showAutoplay
    }

    public func saveShowAutoplay(_ value: ShowAutoplaySettings) {
        showAutoplay = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadShowAutoplay() -> ShowAutoplaySettings {
        guard case .decoded(let snapshot) = readSnapshot() else { return .empty }
        return snapshot.showAutoplay
    }

    public func saveShowAutoplay(_ value: ShowAutoplaySettings) {
        var snapshot = existingSnapshotForSaving()
        snapshot.showAutoplay = value
        writeSnapshot(snapshot)
    }
}

extension LibraryStore {
    public func loadShowPriorities() -> ShowPrioritySettings { .empty }
    public func saveShowPriorities(_ value: ShowPrioritySettings) {}
}

extension InMemoryLibraryStore {
    public func loadShowPriorities() -> ShowPrioritySettings {
        showPriorities
    }

    public func saveShowPriorities(_ value: ShowPrioritySettings) {
        showPriorities = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadShowPriorities() -> ShowPrioritySettings {
        guard case .decoded(let snapshot) = readSnapshot() else { return .empty }
        return snapshot.showPriorities
    }

    public func saveShowPriorities(_ value: ShowPrioritySettings) {
        var snapshot = existingSnapshotForSaving()
        snapshot.showPriorities = value
        writeSnapshot(snapshot)
    }
}

extension LibraryStore {
    public func loadFileHealthSettings() -> LibraryFileHealthSettings { .empty }
    public func saveFileHealthSettings(_ value: LibraryFileHealthSettings) {}
}

extension InMemoryLibraryStore {
    public func loadFileHealthSettings() -> LibraryFileHealthSettings {
        fileHealthSettings
    }

    public func saveFileHealthSettings(_ value: LibraryFileHealthSettings) {
        fileHealthSettings = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadFileHealthSettings() -> LibraryFileHealthSettings {
        guard case .decoded(let snapshot) = readSnapshot() else { return .empty }
        return snapshot.fileHealthSettings
    }

    public func saveFileHealthSettings(_ value: LibraryFileHealthSettings) {
        var snapshot = existingSnapshotForSaving()
        snapshot.fileHealthSettings = value
        writeSnapshot(snapshot)
    }
}

extension LibraryStore {
    public func loadListeningRecapPreferences() -> ListeningRecapPreferences { .standard }
    public func saveListeningRecapPreferences(_ value: ListeningRecapPreferences) {}
    public func loadStorageUsagePreferences() -> LibraryStoragePreferences { .standard }
    public func saveStorageUsagePreferences(_ value: LibraryStoragePreferences) {}
    public func loadRetentionPreferences() -> EpisodeRetentionPreferences { .standard }
    public func saveRetentionPreferences(_ value: EpisodeRetentionPreferences) {}
    public func loadSessionMixPreferences() -> SessionMixPreferences { .standard }
    public func saveSessionMixPreferences(_ value: SessionMixPreferences) {}
    public func loadShowCadencePreferences() -> ShowCadencePreferences { .standard }
    public func saveShowCadencePreferences(_ value: ShowCadencePreferences) {}
    public func loadSponsorSkipPreferences() -> SponsorSkipPreferences { .standard }
    public func saveSponsorSkipPreferences(_ value: SponsorSkipPreferences) {}
    public func loadSeriesTrackerPreferences() -> SeriesTrackerPreferences { .standard }
    public func saveSeriesTrackerPreferences(_ value: SeriesTrackerPreferences) {}
    public func loadEpisodeDigestPreferences() -> EpisodeDigestPreferences { .standard }
    public func saveEpisodeDigestPreferences(_ value: EpisodeDigestPreferences) {}
    public func loadAudioEQPreferences() -> AudioEQPreferences { .standard }
    public func saveAudioEQPreferences(_ value: AudioEQPreferences) {}
    public func loadGuestDirectoryPreferences() -> GuestDirectoryPreferences { .standard }
    public func saveGuestDirectoryPreferences(_ value: GuestDirectoryPreferences) {}
    public func loadMediaRecoveryPreferences() -> MediaRecoveryPreferences { .standard }
    public func saveMediaRecoveryPreferences(_ value: MediaRecoveryPreferences) {}
    public func loadHighlightReelPreferences() -> HighlightReelPreferences { .standard }
    public func saveHighlightReelPreferences(_ value: HighlightReelPreferences) {}
    public func loadOPMLCatalogPreferences() -> OPMLCatalogPreferences { .standard }
    public func saveOPMLCatalogPreferences(_ value: OPMLCatalogPreferences) {}
    public func loadEpisodeResearchPreferences() -> EpisodeResearchPreferences { .standard }
    public func saveEpisodeResearchPreferences(_ value: EpisodeResearchPreferences) {}
    public func loadCommandPalettePreferences() -> CommandPalettePreferences { .standard }
    public func saveCommandPalettePreferences(_ value: CommandPalettePreferences) {}
}

extension InMemoryLibraryStore {
    public func loadListeningRecapPreferences() -> ListeningRecapPreferences {
        listeningRecapPreferences
    }

    public func saveListeningRecapPreferences(_ value: ListeningRecapPreferences) {
        listeningRecapPreferences = value
        saveCount += 1
    }

    public func loadStorageUsagePreferences() -> LibraryStoragePreferences {
        storageUsagePreferences
    }

    public func saveStorageUsagePreferences(_ value: LibraryStoragePreferences) {
        storageUsagePreferences = value
        saveCount += 1
    }

    public func loadRetentionPreferences() -> EpisodeRetentionPreferences {
        retentionPreferences
    }

    public func saveRetentionPreferences(_ value: EpisodeRetentionPreferences) {
        retentionPreferences = value
        saveCount += 1
    }

    public func loadSessionMixPreferences() -> SessionMixPreferences {
        sessionMixPreferences
    }

    public func saveSessionMixPreferences(_ value: SessionMixPreferences) {
        sessionMixPreferences = value
        saveCount += 1
    }

    public func loadShowCadencePreferences() -> ShowCadencePreferences {
        showCadencePreferences
    }

    public func saveShowCadencePreferences(_ value: ShowCadencePreferences) {
        showCadencePreferences = value
        saveCount += 1
    }

    public func loadSponsorSkipPreferences() -> SponsorSkipPreferences {
        sponsorSkipPreferences
    }

    public func saveSponsorSkipPreferences(_ value: SponsorSkipPreferences) {
        sponsorSkipPreferences = value
        saveCount += 1
    }

    public func loadSeriesTrackerPreferences() -> SeriesTrackerPreferences {
        seriesTrackerPreferences
    }

    public func saveSeriesTrackerPreferences(_ value: SeriesTrackerPreferences) {
        seriesTrackerPreferences = value
        saveCount += 1
    }

    public func loadEpisodeDigestPreferences() -> EpisodeDigestPreferences {
        episodeDigestPreferences
    }

    public func saveEpisodeDigestPreferences(_ value: EpisodeDigestPreferences) {
        episodeDigestPreferences = value
        saveCount += 1
    }

    public func loadAudioEQPreferences() -> AudioEQPreferences {
        audioEQPreferences
    }

    public func saveAudioEQPreferences(_ value: AudioEQPreferences) {
        audioEQPreferences = value
        saveCount += 1
    }

    public func loadGuestDirectoryPreferences() -> GuestDirectoryPreferences {
        guestDirectoryPreferences
    }

    public func saveGuestDirectoryPreferences(_ value: GuestDirectoryPreferences) {
        guestDirectoryPreferences = value
        saveCount += 1
    }

    public func loadMediaRecoveryPreferences() -> MediaRecoveryPreferences {
        mediaRecoveryPreferences
    }

    public func saveMediaRecoveryPreferences(_ value: MediaRecoveryPreferences) {
        mediaRecoveryPreferences = value
        saveCount += 1
    }

    public func loadHighlightReelPreferences() -> HighlightReelPreferences {
        highlightReelPreferences
    }

    public func saveHighlightReelPreferences(_ value: HighlightReelPreferences) {
        highlightReelPreferences = value
        saveCount += 1
    }

    public func loadOPMLCatalogPreferences() -> OPMLCatalogPreferences {
        opmlCatalogPreferences
    }

    public func saveOPMLCatalogPreferences(_ value: OPMLCatalogPreferences) {
        opmlCatalogPreferences = value
        saveCount += 1
    }

    public func loadEpisodeResearchPreferences() -> EpisodeResearchPreferences {
        episodeResearchPreferences
    }

    public func saveEpisodeResearchPreferences(_ value: EpisodeResearchPreferences) {
        episodeResearchPreferences = value
        saveCount += 1
    }

    public func loadCommandPalettePreferences() -> CommandPalettePreferences {
        commandPalettePreferences
    }

    public func saveCommandPalettePreferences(_ value: CommandPalettePreferences) {
        commandPalettePreferences = value
        saveCount += 1
    }
}

extension FileLibraryStore {
    public func loadListeningRecapPreferences() -> ListeningRecapPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.listeningRecapPreferences
    }

    public func saveListeningRecapPreferences(_ value: ListeningRecapPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.listeningRecapPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadStorageUsagePreferences() -> LibraryStoragePreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.storageUsagePreferences
    }

    public func saveStorageUsagePreferences(_ value: LibraryStoragePreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.storageUsagePreferences = value
        writeSnapshot(snapshot)
    }

    public func loadRetentionPreferences() -> EpisodeRetentionPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.retentionPreferences
    }

    public func saveRetentionPreferences(_ value: EpisodeRetentionPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.retentionPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadSessionMixPreferences() -> SessionMixPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.sessionMixPreferences
    }

    public func saveSessionMixPreferences(_ value: SessionMixPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.sessionMixPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadShowCadencePreferences() -> ShowCadencePreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.showCadencePreferences
    }

    public func saveShowCadencePreferences(_ value: ShowCadencePreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.showCadencePreferences = value
        writeSnapshot(snapshot)
    }

    public func loadSponsorSkipPreferences() -> SponsorSkipPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.sponsorSkipPreferences
    }

    public func saveSponsorSkipPreferences(_ value: SponsorSkipPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.sponsorSkipPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadSeriesTrackerPreferences() -> SeriesTrackerPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.seriesTrackerPreferences
    }

    public func saveSeriesTrackerPreferences(_ value: SeriesTrackerPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.seriesTrackerPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadEpisodeDigestPreferences() -> EpisodeDigestPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.episodeDigestPreferences
    }

    public func saveEpisodeDigestPreferences(_ value: EpisodeDigestPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.episodeDigestPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadAudioEQPreferences() -> AudioEQPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.audioEQPreferences
    }

    public func saveAudioEQPreferences(_ value: AudioEQPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.audioEQPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadGuestDirectoryPreferences() -> GuestDirectoryPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.guestDirectoryPreferences
    }

    public func saveGuestDirectoryPreferences(_ value: GuestDirectoryPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.guestDirectoryPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadMediaRecoveryPreferences() -> MediaRecoveryPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.mediaRecoveryPreferences
    }

    public func saveMediaRecoveryPreferences(_ value: MediaRecoveryPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.mediaRecoveryPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadHighlightReelPreferences() -> HighlightReelPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.highlightReelPreferences
    }

    public func saveHighlightReelPreferences(_ value: HighlightReelPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.highlightReelPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadOPMLCatalogPreferences() -> OPMLCatalogPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.opmlCatalogPreferences
    }

    public func saveOPMLCatalogPreferences(_ value: OPMLCatalogPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.opmlCatalogPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadEpisodeResearchPreferences() -> EpisodeResearchPreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.episodeResearchPreferences
    }

    public func saveEpisodeResearchPreferences(_ value: EpisodeResearchPreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.episodeResearchPreferences = value
        writeSnapshot(snapshot)
    }

    public func loadCommandPalettePreferences() -> CommandPalettePreferences {
        guard case .decoded(let snapshot) = readSnapshot() else { return .standard }
        return snapshot.commandPalettePreferences
    }

    public func saveCommandPalettePreferences(_ value: CommandPalettePreferences) {
        var snapshot = existingSnapshotForSaving()
        snapshot.commandPalettePreferences = value
        writeSnapshot(snapshot)
    }
}
