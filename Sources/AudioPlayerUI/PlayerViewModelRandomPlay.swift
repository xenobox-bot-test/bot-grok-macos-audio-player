import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var randomPlayCandidates: [AudioTrack] {
        let failed = Set(visibleTracks.map(\.id).filter { isFailedTrack($0) })
        return RandomTrackSelection.candidates(
            from: visibleTracks,
            failedIDs: failed,
            currentID: currentTrack?.id
        )
    }

    public var canPlayRandomVisibleTrack: Bool {
        !randomPlayCandidates.isEmpty
    }

    public var playRandomButtonTitle: String {
        "Play Random"
    }

    public var playRandomHelp: String {
        let count = randomPlayCandidates.count
        if count == 0 { return "No playable tracks in this list" }
        let noun = count == 1 ? "track" : "tracks"
        return "Plays one of the \(count) playable \(noun) shown in this list"
    }

    @discardableResult
    public func playRandomVisibleTrack() -> Bool {
        var generator = SystemRandomNumberGenerator()
        guard let track = RandomTrackSelection.randomTrack(in: randomPlayCandidates, using: &generator) else { return false }
        return playFromLibrary(trackID: track.id)
    }

    @discardableResult
    public func playRandomVisibleTrack(choosingIndex index: Int) -> Bool {
        guard let track = RandomTrackSelection.track(in: randomPlayCandidates, at: index) else { return false }
        return playFromLibrary(trackID: track.id)
    }
}
