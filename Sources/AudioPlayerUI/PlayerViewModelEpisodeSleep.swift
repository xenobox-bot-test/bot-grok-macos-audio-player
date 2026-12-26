import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var episodeSleepPresetCounts: [Int] {
        EpisodeSleepCount.presets
    }

    public func episodeSleepMenuTitle(for count: Int) -> String {
        EpisodeSleepCount.menuTitle(for: count)
    }

    public var isSleepTimerCountingEpisodes: Bool {
        controller.isSleepTimerCountingEpisodes
    }

    public var episodeSleepStatusText: String? {
        guard isSleepTimerCountingEpisodes else { return nil }
        return EpisodeSleepCount.statusText(remaining: controller.sleepTimer.remainingEpisodes)
    }

    public var canAddEpisodeToSleepTimer: Bool {
        isSleepTimerCountingEpisodes && controller.sleepTimer.remainingEpisodes < EpisodeSleepCount.maximum
    }

    @discardableResult
    public func startSleepTimerAfterEpisodes(_ count: Int) -> Bool {
        guard controller.startSleepTimerAfterEpisodes(count) else { return false }
        touch()
        return true
    }

    @discardableResult
    public func addEpisodeToSleepTimer() -> Bool {
        guard controller.addEpisodeToSleepTimer() else { return false }
        touch()
        return true
    }
}
