import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var rememberedShowVolumeForCurrentTrack: Float? {
        guard let key = currentShowKey else { return nil }
        return ShowPlaybackVolumeLog.volume(forShowKey: key, in: showPlaybackVolumes)
    }

    public var currentShowHasRememberedVolume: Bool {
        rememberedShowVolumeForCurrentTrack != nil
    }

    public var canRememberVolumeForCurrentShow: Bool {
        guard currentShowKey != nil else { return false }
        return rememberedShowVolumeForCurrentTrack != controller.volume
    }

    public var rememberVolumeForCurrentShowTitle: String {
        guard let name = currentShowName else { return "Remember Volume for This Show" }
        return "Remember \(ShowPlaybackVolumeLog.percentText(controller.volume)) for \(name)"
    }

    public var forgetVolumeForCurrentShowTitle: String {
        guard let name = currentShowName else { return "Use Default Volume for This Show" }
        return "Use Default Volume for \(name)"
    }

    public var showVolumeBadgeText: String? {
        guard let remembered = rememberedShowVolumeForCurrentTrack else { return nil }
        return "Show \(ShowPlaybackVolumeLog.percentText(remembered))"
    }

    public var showVolumeStatusText: String? {
        guard let name = currentShowName else { return nil }
        guard let remembered = rememberedShowVolumeForCurrentTrack else {
            return "\(name) uses the default volume \(ShowPlaybackVolumeLog.percentText(defaultPlaybackVolume))"
        }
        if remembered == controller.volume {
            return "\(name) plays at \(ShowPlaybackVolumeLog.percentText(remembered))"
        }
        return "\(name) remembers \(ShowPlaybackVolumeLog.percentText(remembered))"
    }

    public var defaultPlaybackVolumeLabel: String {
        "Default volume \(ShowPlaybackVolumeLog.percentText(defaultPlaybackVolume))"
    }

    public var rememberedShowVolumeCount: Int {
        showPlaybackVolumes.count
    }

    public var visibleRememberedShowVolumes: [ShowPlaybackVolume] {
        ShowPlaybackVolumeLog.matching(search: showVolumeSearchText, in: showPlaybackVolumes)
    }

    public var rememberedShowVolumesEmptyText: String {
        if showPlaybackVolumes.isEmpty {
            return "No shows remember a volume yet. Play a show and choose Remember Volume for This Show"
        }
        return "No remembered show volumes match the search"
    }

    public func rememberedVolume(for track: AudioTrack) -> Float? {
        guard let key = ShowIdentity.key(for: track) else { return nil }
        return ShowPlaybackVolumeLog.volume(forShowKey: key, in: showPlaybackVolumes)
    }

    public func rememberedVolumeText(for entry: ShowPlaybackVolume) -> String {
        ShowPlaybackVolumeLog.percentText(entry.volume)
    }

    @discardableResult
    public func rememberCurrentVolumeForCurrentShow() -> Bool {
        guard let track = currentTrack,
              let key = ShowIdentity.key(for: track),
              let name = ShowIdentity.name(for: track) else {
            showVolumeErrorText = ShowPlaybackVolumeError.noCurrentShow.message
            touch()
            return false
        }
        let hadRememberedVolume = rememberedShowVolumeForCurrentTrack != nil
        let updated = ShowPlaybackVolumeLog.setting(controller.volume, showKey: key, showName: name, in: showPlaybackVolumes)
        showVolumeErrorText = nil
        guard updated != showPlaybackVolumes else { return false }
        showPlaybackVolumes = updated
        persistShowPlaybackVolumes()
        if !hadRememberedVolume, currentTrackHasManualVolumeChange, defaultPlaybackVolume != defaultPlaybackVolumeBeforeLastManualChange {
            defaultPlaybackVolume = defaultPlaybackVolumeBeforeLastManualChange
            currentTrackHasManualVolumeChange = false
            persistPlaybackPreferences()
        }
        touch()
        return true
    }

    @discardableResult
    public func setRememberedVolume(percentText: String, forShowKey key: String) -> Bool {
        guard let entry = ShowPlaybackVolumeLog.entry(forShowKey: key, in: showPlaybackVolumes) else {
            showVolumeErrorText = ShowPlaybackVolumeError.showNotRemembered.message
            touch()
            return false
        }
        guard let volume = ShowPlaybackVolumeLog.parsedPercent(percentText) else {
            showVolumeErrorText = ShowPlaybackVolumeError.invalidVolume.message
            touch()
            return false
        }
        showVolumeErrorText = nil
        let updated = ShowPlaybackVolumeLog.setting(volume, showKey: entry.showKey, showName: entry.showName, in: showPlaybackVolumes)
        if updated != showPlaybackVolumes {
            showPlaybackVolumes = updated
            persistShowPlaybackVolumes()
        }
        if currentShowKey == key {
            applyVolumeForCurrentTrack()
        }
        touch()
        return true
    }

    @discardableResult
    public func forgetVolumeForCurrentShow() -> Bool {
        guard let key = currentShowKey else {
            showVolumeErrorText = ShowPlaybackVolumeError.noCurrentShow.message
            touch()
            return false
        }
        return forgetVolume(forShowKey: key)
    }

    @discardableResult
    public func forgetVolume(forShowKey key: String) -> Bool {
        let updated = ShowPlaybackVolumeLog.removing(showKey: key, in: showPlaybackVolumes)
        guard updated != showPlaybackVolumes else {
            showVolumeErrorText = ShowPlaybackVolumeError.showNotRemembered.message
            touch()
            return false
        }
        showPlaybackVolumes = updated
        showVolumeErrorText = nil
        persistShowPlaybackVolumes()
        applyVolumeForCurrentTrack()
        touch()
        return true
    }

    @discardableResult
    public func forgetAllShowVolumes() -> Bool {
        guard !showPlaybackVolumes.isEmpty else { return false }
        showPlaybackVolumes = []
        showVolumeErrorText = nil
        persistShowPlaybackVolumes()
        applyVolumeForCurrentTrack()
        touch()
        return true
    }

    @discardableResult
    public func useCurrentVolumeAsDefault() -> Bool {
        guard defaultPlaybackVolume != controller.volume else { return false }
        defaultPlaybackVolume = controller.volume
        defaultPlaybackVolumeBeforeLastManualChange = controller.volume
        currentTrackHasManualVolumeChange = false
        persistPlaybackPreferences()
        touch()
        return true
    }

    @discardableResult
    func noteManualVolumeChange() -> Bool {
        if let track = currentTrack,
           let key = ShowIdentity.key(for: track),
           let name = ShowIdentity.name(for: track),
           ShowPlaybackVolumeLog.volume(forShowKey: key, in: showPlaybackVolumes) != nil {
            let updated = ShowPlaybackVolumeLog.setting(controller.volume, showKey: key, showName: name, in: showPlaybackVolumes)
            if updated != showPlaybackVolumes {
                showPlaybackVolumes = updated
                persistShowPlaybackVolumes()
            }
            return true
        }
        if !currentTrackHasManualVolumeChange {
            defaultPlaybackVolumeBeforeLastManualChange = defaultPlaybackVolume
            currentTrackHasManualVolumeChange = true
        }
        defaultPlaybackVolume = controller.volume
        return false
    }

    func applyRememberedShowVolumeIfTrackChanged() {
        let id = controller.currentTrack?.id
        guard !hasAppliedVolumeForCurrentTrack || id != volumeAppliedForTrackID else { return }
        hasAppliedVolumeForCurrentTrack = true
        volumeAppliedForTrackID = id
        defaultPlaybackVolumeBeforeLastManualChange = defaultPlaybackVolume
        currentTrackHasManualVolumeChange = false
        applyVolumeForCurrentTrack()
    }

    func applyVolumeForCurrentTrack() {
        guard controller.currentTrack != nil else { return }
        let target = rememberedShowVolumeForCurrentTrack ?? defaultPlaybackVolume
        guard controller.volume != target else { return }
        controller.setVolume(target)
    }

    func reloadShowPlaybackVolumes() {
        guard let libraryStore else { return }
        showPlaybackVolumes = ShowPlaybackVolumeLog.normalized(libraryStore.loadShowPlaybackVolumes())
    }

    private func persistShowPlaybackVolumes() {
        libraryStore?.saveShowPlaybackVolumes(showPlaybackVolumes)
    }
}
