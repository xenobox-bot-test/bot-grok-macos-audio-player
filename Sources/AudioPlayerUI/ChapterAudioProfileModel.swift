import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ChapterAudioProfileModel: ObservableObject {
    @Published public private(set) var state = ChapterAudioProfileState()
    @Published public private(set) var active: ChapterAudioResolution?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var isAnalyzing = false
    @Published public private(set) var measuredLevel: ChapterAudioLevel?
    @Published public private(set) var appliedGain: Double?
    @Published public private(set) var temporaryProfileID: UUID?
    @Published public private(set) var isSuspended = false
    @Published public private(set) var canUndoDeletion = false

    public typealias Analyzer = @Sendable (URL, TimeInterval, TimeInterval?) throws -> ChapterAudioLevel

    private struct Baseline {
        var rate: Float
        var skipSilence: Bool
        var silence: SilenceDetectionSettings
    }

    private struct Context: Equatable {
        var trackID: UUID
        var url: URL
        var chapterID: UUID?
        var resolution: ChapterAudioResolution
        var rate: Float
        var loadCount: Int
    }

    private struct Location: Equatable {
        var trackID: UUID
        var chapterID: UUID?
    }

    private var store: StudyFileStore<ChapterAudioProfileState>?
    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private var analysisTask: Task<Void, Never>?
    private var analysisToken = UUID()
    private var baseline: Baseline?
    private var applied: Baseline?
    private var context: Context?
    private var location: Location?
    private var deleted: ChapterAudioProfileState?
    private var synchronizing = false
    private let analyzer: Analyzer

    public init(analyzer: @escaping Analyzer = { url, start, end in
        try ChapterAudioAnalyzer.measure(url: url, start: start, end: end)
    }) {
        self.analyzer = analyzer
    }

    deinit {
        monitor?.cancel()
        analysisTask?.cancel()
    }

    public func attach(_ store: StudyFileStore<ChapterAudioProfileState>) {
        restorePlayback()
        self.store = store
        deleted = nil
        canUndoDeletion = false
        temporaryProfileID = nil
        isSuspended = false
        reload()
    }

    public func reload() {
        guard let store else { return }
        restorePlayback()
        do {
            state = try store.load() ?? ChapterAudioProfileState()
            loadFailed = false
            errorText = nil
        } catch {
            loadFailed = true
            errorText = "Could not read chapter audio profiles: \(error.localizedDescription)"
        }
        synchronize(force: true)
    }

    public func connect(player: PlayerViewModel) {
        if self.player !== player {
            restorePlayback()
            self.player?.chapterAudioProfileSyncEnabled = false
            self.player = player
            location = nil
        }
    }

    public func startMonitoring(player: PlayerViewModel) {
        connect(player: player)
        player.chapterAudioProfileSyncEnabled = true
        synchronize()
        guard monitor == nil else { return }
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 500_000_000)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.synchronize()
            }
        }
    }

    public func stopMonitoring() {
        monitor?.cancel()
        monitor = nil
        player?.chapterAudioProfileSyncEnabled = false
        restorePlayback()
    }

    public var episodes: [AudioTrack] {
        player?.batchTranscriptChapterTracks ?? []
    }

    public func chapters(for trackID: UUID?) -> [Chapter] {
        guard let player, let trackID else { return [] }
        return player.chapterPlaylists.candidates(for: trackID, player: player).map { $0.chapter }
    }

    private func currentChapter(for track: AudioTrack, player: PlayerViewModel) -> ChapterPlaylistCandidate? {
        let time = player.currentTime
        guard time.isFinite else { return nil }
        return player.chapterPlaylists.candidates(for: track.id, player: player)
            .last { $0.chapter.startTime <= time && time < ($0.endTime ?? .infinity) }
    }

    public func synchronize(force: Bool = false) {
        guard !synchronizing, let player else { return }
        synchronizing = true
        defer { synchronizing = false }

        if state.profiles.isEmpty && baseline == nil && context == nil {
            return
        }
        guard let track = player.currentTrack else {
            if temporaryProfileID != nil { temporaryProfileID = nil }
            if isSuspended { isSuspended = false }
            location = nil
            restorePlayback()
            return
        }
        let candidate = currentChapter(for: track, player: player)
        let currentLocation = Location(trackID: track.id, chapterID: candidate?.chapter.id)
        if location != currentLocation {
            if location != nil {
                temporaryProfileID = nil
                isSuspended = false
            }
            location = currentLocation
        }

        if let previous = context, previous.trackID != track.id || previous.url != track.url || previous.loadCount != player.controller.chapterAudioLoadCount {
            prepareForTrackChange(track: track, player: player)
        }

        var resolution: ChapterAudioResolution?
        if !loadFailed && !isSuspended {
            if let temporaryProfileID, let profile = state.profiles.first(where: { $0.id == temporaryProfileID }) {
                resolution = ChapterAudioResolution(profile: profile, assignment: nil, alternatives: [])
            } else if state.automatic {
                resolution = state.resolve(track: track, chapter: candidate?.chapter)
            }
        }
        guard let resolution else {
            restorePlayback()
            return
        }

        var settings = resolution.profile.settings
        if state.respectPlaylistSpeed,
           resolution.assignment != nil,
           player.chapterPlaylists.isActive,
           let entry = player.chapterPlaylists.activeEntry,
           entry.trackID == track.id,
           let playlistRate = entry.playbackRate {
            settings.rate = playlistRate
        }
        if player.chapterPlaylists.loopPractice.isActive,
           player.chapterPlaylists.loopPractice.activeTrackID == track.id,
           let practiceRate = player.chapterPlaylists.loopPractice.currentRate {
            settings.rate = practiceRate
        }
        let next = Context(
            trackID: track.id,
            url: track.url,
            chapterID: candidate?.chapter.id,
            resolution: resolution,
            rate: settings.rate,
            loadCount: player.controller.chapterAudioLoadCount
        )
        guard force || context != next else { return }

        let controller = player.controller
        if baseline == nil {
            baseline = capture(controller)
        } else if let applied, let previous = context, previous.chapterID != next.chapterID || previous.resolution != next.resolution {
            preserveManualChanges(controller: controller, applied: applied)
        }
        context = next
        active = resolution
        cancelAnalysis()
        errorText = nil
        measuredLevel = nil
        appliedGain = nil

        controller.setRate(settings.rate)
        var silence = baseline?.silence ?? controller.silenceSettings
        silence.thresholdDBFS = settings.silenceThreshold
        silence.minimumSilenceDuration = settings.minimumSilence
        controller.setChapterSilenceSettings(enabled: settings.skipSilence, settings: silence)
        applied = capture(controller)

        let processing = settings.processing
        if processing.isNeutral {
            do {
                try controller.setChapterAudioProcessing(nil)
            } catch {
                errorText = error.localizedDescription
            }
            player.refresh()
            return
        }
        guard controller.supportsChapterAudioProcessing else {
            errorText = "Speed and silence settings were applied, but this audio output does not support equalizer or loudness processing"
            player.refresh()
            return
        }

        isAnalyzing = true
        let token = UUID()
        analysisToken = token
        let analyzer = self.analyzer
        let url = track.url
        let start = candidate?.chapter.startTime ?? 0
        let end = candidate?.endTime
        analysisTask = Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<ChapterAudioLevel, Error> in
                Result { try analyzer(url, start, end) }
            }.value
            guard let self, !Task.isCancelled, self.analysisToken == token,
                  self.context == next, let player = self.player else { return }
            self.isAnalyzing = false
            self.analysisTask = nil
            do {
                let level = try result.get()
                try player.controller.setChapterAudioProcessing(processing, level: level)
                self.measuredLevel = level
                self.appliedGain = processing.outputGain(rms: level.rms, peak: level.peak)
                self.errorText = nil
            } catch {
                try? player.controller.setChapterAudioProcessing(nil)
                self.errorText = "Could not apply audio processing for \(resolution.profile.name): \(error.localizedDescription). Speed and silence settings are still applied"
            }
            player.refresh()
        }
        player.refresh()
    }

    private func capture(_ controller: PlaybackController) -> Baseline {
        Baseline(rate: controller.rate.value, skipSilence: controller.isSilenceSkippingEnabled, silence: controller.silenceSettings)
    }

    private func preserveManualChanges(controller: PlaybackController, applied: Baseline) {
        guard var saved = baseline else { return }
        if controller.rate.value != applied.rate {
            saved.rate = controller.rate.value
        }
        if controller.isSilenceSkippingEnabled != applied.skipSilence {
            saved.skipSilence = controller.isSilenceSkippingEnabled
        }
        if controller.silenceSettings != applied.silence {
            saved.silence = controller.silenceSettings
        }
        baseline = saved
    }

    private func prepareForTrackChange(track: AudioTrack, player: PlayerViewModel) {
        cancelAnalysis()
        let controller = player.controller
        if let old = baseline {
            var next = old
            next.rate = player.effectiveRememberedSpeed(for: track)?.value ?? player.defaultPlaybackRate.value
            let remembered = player.rememberedShowSilenceForCurrentTrack
            next.skipSilence = remembered?.isEnabled ?? player.defaultSilenceSkippingEnabled
            next.silence.thresholdDBFS = remembered?.thresholdDBFS ?? player.defaultSilenceThresholdDBFS

            if player.chapterPlaylists.isActive,
               let entry = player.chapterPlaylists.activeEntry,
               entry.trackID == track.id,
               let rate = entry.playbackRate {
                next.rate = rate
            } else if let applied, controller.rate.value != applied.rate {
                next.rate = controller.rate.value
            }
            baseline = next
        }
        try? controller.setChapterAudioProcessing(nil)
        context = nil
        applied = nil
        active = nil
    }

    private func cancelAnalysis() {
        analysisToken = UUID()
        analysisTask?.cancel()
        analysisTask = nil
        if isAnalyzing { isAnalyzing = false }
    }

    public func restorePlayback() {
        cancelAnalysis()
        defer {
            baseline = nil
            applied = nil
            context = nil
            if active != nil { active = nil }
            if measuredLevel != nil { measuredLevel = nil }
            if appliedGain != nil { appliedGain = nil }
        }
        guard let player, let original = baseline else { return }
        let controller = player.controller
        var restored = original
        if let applied {
            if controller.rate.value != applied.rate { restored.rate = controller.rate.value }
            if controller.isSilenceSkippingEnabled != applied.skipSilence {
                restored.skipSilence = controller.isSilenceSkippingEnabled
            }
            if controller.silenceSettings != applied.silence {
                restored.silence = controller.silenceSettings
            }
        }
        controller.setRate(restored.rate)
        controller.setChapterSilenceSettings(enabled: restored.skipSilence, settings: restored.silence)
        do {
            try controller.setChapterAudioProcessing(nil)
        } catch {
            errorText = "Could not restore original audio: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func saveProfile(_ profile: ChapterAudioProfile) -> UUID? {
        var copy = profile
        copy.name = copy.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var next = state
        if let index = next.profiles.firstIndex(where: { $0.id == copy.id }) {
            next.profiles[index] = copy
        } else {
            next.profiles.append(copy)
        }
        guard commit(next) else { return nil }
        statusText = "Saved \(copy.name)"
        return copy.id
    }

    @discardableResult
    public func duplicateProfile(_ id: UUID) -> UUID? {
        guard let original = state.profiles.first(where: { $0.id == id }) else { return nil }
        var copy = original
        copy.id = UUID()
        copy.name = uniqueName(String(original.name.prefix(100)) + " Copy", existing: state.profiles)
        return saveProfile(copy)
    }

    @discardableResult
    public func deleteProfile(_ id: UUID) -> Bool {
        guard let profile = state.profiles.first(where: { $0.id == id }) else { return false }
        let before = state
        var next = state
        next.profiles.removeAll { $0.id == id }
        next.assignments.removeAll { $0.profileID == id }
        guard commit(next) else { return false }
        deleted = before
        canUndoDeletion = true
        if temporaryProfileID == id {
            temporaryProfileID = nil
            synchronize(force: true)
        }
        statusText = "Deleted \(profile.name) and its assignments"
        return true
    }

    @discardableResult
    public func undoDeletion() -> Bool {
        guard let deleted else { return false }
        var next = state
        let existingProfiles = Set(next.profiles.map { $0.id })
        for profile in deleted.profiles where !existingProfiles.contains(profile.id) {
            var restored = profile
            if next.profiles.contains(where: { SmartChapterPlaylist.fold($0.name) == SmartChapterPlaylist.fold(profile.name) }) {
                restored.name = uniqueName(String(profile.name.prefix(100)) + " Restored", existing: next.profiles)
            }
            next.profiles.append(restored)
        }
        let existingAssignments = Set(next.assignments.map { $0.id })
        let restoredIDs = Set(deleted.profiles.map { $0.id }).subtracting(existingProfiles)
        for assignment in deleted.assignments where restoredIDs.contains(assignment.profileID) && !existingAssignments.contains(assignment.id) {
            next.assignments.append(assignment)
        }
        guard commit(next) else { return false }
        self.deleted = nil
        canUndoDeletion = false
        statusText = "Restored deleted audio profile"
        return true
    }

    @discardableResult
    public func saveAssignment(_ assignment: ChapterAudioAssignment) -> UUID? {
        var copy = assignment
        copy.text = copy.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state.profiles.contains(where: { $0.id == copy.profileID }) else {
            errorText = "Choose an audio profile for this assignment"
            return nil
        }
        var next = state
        if let index = next.assignments.firstIndex(where: { $0.id == copy.id }) {
            next.assignments[index] = copy
        } else {
            next.assignments.append(copy)
        }
        guard commit(next) else { return nil }
        statusText = "Saved audio profile assignment"
        return copy.id
    }

    @discardableResult
    public func removeAssignment(_ id: UUID) -> Bool {
        var next = state
        next.assignments.removeAll { $0.id == id }
        return commit(next)
    }

    @discardableResult
    public func setAssignmentEnabled(_ id: UUID, enabled: Bool) -> Bool {
        guard let index = state.assignments.firstIndex(where: { $0.id == id }) else { return false }
        var next = state
        next.assignments[index].enabled = enabled
        return commit(next)
    }

    @discardableResult
    public func setAutomatic(_ enabled: Bool) -> Bool {
        var next = state
        next.automatic = enabled
        if !enabled {
            let previous = temporaryProfileID
            temporaryProfileID = nil
            if !commit(next) {
                temporaryProfileID = previous
                synchronize()
                return false
            }
            return true
        }
        return commit(next)
    }

    @discardableResult
    public func setRespectPlaylistSpeed(_ enabled: Bool) -> Bool {
        var next = state
        next.respectPlaylistSpeed = enabled
        return commit(next)
    }

    public func useTemporarily(_ id: UUID) {
        guard !loadFailed else { return }
        guard let player, let track = player.currentTrack else {
            errorText = "Open an episode before applying a temporary audio profile"
            return
        }
        guard state.profiles.contains(where: { $0.id == id }) else {
            errorText = "This audio profile no longer exists"
            return
        }
        location = Location(trackID: track.id, chapterID: currentChapter(for: track, player: player)?.chapter.id)
        temporaryProfileID = id
        isSuspended = false
        synchronize(force: true)
    }

    public func suspendCurrentChapter() {
        guard let player, let track = player.currentTrack else {
            errorText = "Open an episode before restoring original audio"
            return
        }
        location = Location(trackID: track.id, chapterID: currentChapter(for: track, player: player)?.chapter.id)
        temporaryProfileID = nil
        isSuspended = true
        restorePlayback()
        if !loadFailed { errorText = nil }
        statusText = "Original audio restored until the next chapter"
        player.refresh()
    }

    public func resumeAutomatic() {
        temporaryProfileID = nil
        isSuspended = false
        synchronize(force: true)
        statusText = "Using saved audio profile assignments"
    }

    @discardableResult
    public func exportProfiles(to url: URL) -> Bool {
        guard !loadFailed else {
            errorText = "Recover chapter audio profiles before exporting"
            return false
        }
        do {
            if let store, store.fileURL.standardizedFileURL == url.standardizedFileURL {
                throw ChapterPlaylistError.invalid("Choose a different file. This file stores your audio profiles")
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(state.profiles).write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported \(state.profiles.count) audio profiles"
            return true
        } catch {
            errorText = "Could not export audio profiles: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func importProfiles(from url: URL) -> Bool {
        guard !loadFailed else {
            errorText = "Recover chapter audio profiles before importing"
            return false
        }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 2_000_000 else {
                throw ChapterPlaylistError.invalid("The audio profile file is too large")
            }
            let profiles = try JSONDecoder().decode([ChapterAudioProfile].self, from: Data(contentsOf: url))
            guard !profiles.isEmpty else {
                throw ChapterPlaylistError.invalid("The file does not contain any audio profiles")
            }
            var next = state
            for profile in profiles {
                try profile.settings.validate()
                var copy = profile
                copy.id = UUID()
                copy.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !copy.name.isEmpty, copy.name.count <= 120 else {
                    throw ChapterPlaylistError.invalid("An imported audio profile has an invalid name")
                }
                if next.profiles.contains(where: { SmartChapterPlaylist.fold($0.name) == SmartChapterPlaylist.fold(copy.name) }) {
                    copy.name = uniqueName(String(copy.name.prefix(100)) + " Imported", existing: next.profiles)
                }
                next.profiles.append(copy)
            }
            guard commit(next) else { return false }
            statusText = "Imported \(profiles.count) audio profiles"
            return true
        } catch {
            errorText = "Could not import audio profiles: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = ChapterAudioProfileState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            statusText = "Chapter audio profiles were reset and the unreadable file was backed up"
            synchronize(force: true)
            return true
        } catch {
            errorText = "Could not recover chapter audio profiles: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    private func uniqueName(_ base: String, existing: [ChapterAudioProfile]) -> String {
        var name = base
        var number = 2
        while existing.contains(where: { SmartChapterPlaylist.fold($0.name) == SmartChapterPlaylist.fold(name) }) {
            name = "\(base) \(number)"
            number += 1
        }
        return name
    }

    private func commit(_ next: ChapterAudioProfileState) -> Bool {
        guard !loadFailed else {
            errorText = "Recover chapter audio profiles before making changes"
            return false
        }
        do {
            try next.validate()
            try store?.save(next)
            state = next
            errorText = nil
            synchronize()
            return true
        } catch {
            errorText = "Could not save chapter audio profiles: \(error.localizedDescription)"
            return false
        }
    }
}
