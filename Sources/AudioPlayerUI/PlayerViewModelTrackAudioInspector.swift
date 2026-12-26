import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var canInspectCurrentTrackAudio: Bool {
        currentTrack != nil
    }

    public var trackAudioInspectorButtonTitle: String {
        "Audio Info"
    }

    public var trackAudioInspectorDetails: TrackAudioDetails? {
        guard let trackID = trackAudioInspectorTrackID, let track = trackForAudioInspector(trackID) else { return nil }
        return TrackAudioInspector.inspect(track, title: displayTitle(for: track))
    }

    public var trackAudioInspectorAvailabilityMessage: String? {
        trackAudioInspectorDetails?.availability.message
    }

    public var canRevealTrackAudioInspectorFile: Bool {
        guard let details = trackAudioInspectorDetails else { return false }
        return details.availability != .missing
    }

    public var trackAudioInspectorModifiedText: String? {
        guard let date = trackAudioInspectorDetails?.modifiedAt else { return nil }
        return TrackAudioInspectorDateFormatter.shared.string(from: date)
    }

    func trackForAudioInspector(_ trackID: UUID) -> AudioTrack? {
        if let track = library.first(where: { $0.id == trackID }) { return track }
        if let track = queue.first(where: { $0.id == trackID }) { return track }
        if let track = currentTrack, track.id == trackID { return track }
        return nil
    }

    @discardableResult
    public func presentTrackAudioInspector(for trackID: UUID) -> Bool {
        guard trackForAudioInspector(trackID) != nil else { return false }
        trackAudioInspectorTrackID = trackID
        trackAudioInspectorStatusText = nil
        isTrackAudioInspectorPresented = true
        touch()
        return true
    }

    @discardableResult
    public func presentCurrentTrackAudioInspector() -> Bool {
        guard let track = currentTrack else { return false }
        return presentTrackAudioInspector(for: track.id)
    }

    public func closeTrackAudioInspector() {
        isTrackAudioInspectorPresented = false
        trackAudioInspectorStatusText = nil
        touch()
    }

    @discardableResult
    public func refreshTrackAudioInspector() -> Bool {
        guard trackAudioInspectorDetails != nil else { return false }
        trackAudioInspectorStatusText = "Refreshed audio info"
        touch()
        return true
    }

    @discardableResult
    public func copyTrackAudioInspectorPath(to pasteboard: NSPasteboard = .general) -> Bool {
        guard let details = trackAudioInspectorDetails else { return false }
        pasteboard.clearContents()
        let copied = pasteboard.setString(details.path, forType: .string)
        trackAudioInspectorStatusText = copied ? "Copied file path" : "Could not copy file path"
        touch()
        return copied
    }

    @discardableResult
    public func copyTrackAudioInspectorSummary(to pasteboard: NSPasteboard = .general) -> Bool {
        guard let details = trackAudioInspectorDetails else { return false }
        pasteboard.clearContents()
        let copied = pasteboard.setString(details.summaryText, forType: .string)
        trackAudioInspectorStatusText = copied ? "Copied audio info" : "Could not copy audio info"
        touch()
        return copied
    }

    @discardableResult
    public func revealTrackAudioInspectorFileInFinder() -> Bool {
        guard let details = trackAudioInspectorDetails,
              details.availability != .missing,
              FileManager.default.fileExists(atPath: details.path) else {
            trackAudioInspectorStatusText = "File does not exist on disk"
            touch()
            return false
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: details.path)])
        trackAudioInspectorStatusText = "Revealed \(details.fileName) in Finder"
        touch()
        return true
    }
}

enum TrackAudioInspectorDateFormatter {
    static let shared: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}
