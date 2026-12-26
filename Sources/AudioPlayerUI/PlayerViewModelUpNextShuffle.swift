import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var canShuffleUpNext: Bool {
        upNextCount >= 2
    }

    public var shuffleUpNextHelp: String {
        UpNextShuffle.buttonHelp(upcomingCount: upNextCount)
    }

    @discardableResult
    public func shuffleUpNext() -> Bool {
        shuffleUpNext(to: UpNextShuffle.shuffledIDs(upNextTracks.map(\.id)))
    }

    @discardableResult
    public func shuffleUpNext<G: RandomNumberGenerator>(using generator: inout G) -> Bool {
        shuffleUpNext(to: UpNextShuffle.shuffledIDs(upNextTracks.map(\.id), using: &generator))
    }

    @discardableResult
    func shuffleUpNext(to shuffled: [UUID]) -> Bool {
        guard canShuffleUpNext else {
            upNextShuffleStatusText = UpNextShuffle.buttonHelp(upcomingCount: upNextCount)
            touch()
            return false
        }
        let before = controller.queueArrangement()
        guard controller.reorderUpcomingTracks(shuffled) else { return false }
        upNextOrderBeforeLastShuffle = before
        upNextOrderAfterLastShuffle = controller.queueArrangement()
        upNextShuffleStatusText = UpNextShuffle.shuffledText(count: shuffled.count)
        touch()
        return true
    }

    public var canUndoUpNextShuffle: Bool {
        guard let before = upNextOrderBeforeLastShuffle, let after = upNextOrderAfterLastShuffle else { return false }
        return controller.queueArrangement() == after && before != after
    }

    @discardableResult
    public func undoUpNextShuffle() -> Bool {
        guard canUndoUpNextShuffle, let before = upNextOrderBeforeLastShuffle else { return false }
        guard controller.restoreQueueArrangement(before) else { return false }
        upNextOrderBeforeLastShuffle = nil
        upNextOrderAfterLastShuffle = nil
        upNextShuffleStatusText = UpNextShuffle.restoredText
        touch()
        return true
    }
}
