import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var canGoToTime: Bool {
        currentTrack != nil && duration > 0
    }

    public var goToTimeButtonHelp: String {
        guard let track = currentTrack else { return "Load a track to go to a time" }
        guard duration > 0 else { return "\(track.title) has no known length" }
        return "Go to a time in \(track.title)"
    }

    public var goToTimeRangeText: String {
        "Between 0:00 and \(TimeFormatting.clock(duration))"
    }

    public func goToTimePreview(for text: String) -> String? {
        guard case .time(let seconds) = GoToTimeInput.parse(text) else { return nil }
        guard duration > 0, seconds <= duration else { return nil }
        return "Jumps to \(TimeFormatting.clock(seconds))"
    }

    public func goToTimeValidationMessage(for text: String) -> String? {
        switch GoToTimeInput.parse(text) {
        case .empty:
            return nil
        case .invalid:
            return "Use a time such as 90, 12:34 or 1:02:03"
        case .time(let seconds):
            if seconds > duration {
                return "That time is past the end of this track (\(TimeFormatting.clock(duration)))"
            }
            return nil
        }
    }

    @discardableResult
    public func goToTime(_ text: String) -> Bool {
        guard currentTrack != nil else {
            goToTimeError = "Load a track to go to a time"
            goToTimeStatus = nil
            touch()
            return false
        }
        switch GoToTimeInput.parse(text) {
        case .empty:
            goToTimeError = "Enter a time such as 12:34 or 1:02:03"
            goToTimeStatus = nil
            touch()
            return false
        case .invalid:
            goToTimeError = "Use a time such as 90, 12:34 or 1:02:03"
            goToTimeStatus = nil
            touch()
            return false
        case .time(let seconds):
            guard duration > 0 else {
                goToTimeError = "This track has no known length"
                goToTimeStatus = nil
                touch()
                return false
            }
            guard seconds <= duration else {
                goToTimeError = "That time is past the end of this track (\(TimeFormatting.clock(duration)))"
                goToTimeStatus = nil
                touch()
                return false
            }
            guard seek(to: seconds) else {
                goToTimeError = "This track cannot be moved to another time right now"
                goToTimeStatus = nil
                touch()
                return false
            }
            goToTimeError = nil
            goToTimeStatus = "Jumped to \(TimeFormatting.clock(seconds))"
            touch()
            return true
        }
    }

    public func clearGoToTimeFeedback() {
        guard goToTimeError != nil || goToTimeStatus != nil else { return }
        goToTimeError = nil
        goToTimeStatus = nil
        touch()
    }
}
