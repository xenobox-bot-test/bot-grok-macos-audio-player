import AppKit
import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var displayedCurrentTrackArtwork: TrackArtwork? {
        guard showsTrackArtwork, let currentTrack, currentTrackArtworkTrackID == currentTrack.id else { return nil }
        return currentTrackArtwork
    }

    public var showsPlayerBarArtwork: Bool {
        showsTrackArtwork && currentTrack != nil
    }

    public var currentTrackArtworkSourceText: String {
        if isCurrentTrackArtworkLoading {
            return "Looking for artwork…"
        }
        guard let artwork = displayedCurrentTrackArtwork else {
            return "No artwork found for this track"
        }
        return artwork.sourceDescription
    }

    public var currentTrackArtworkDetailText: String? {
        guard let artwork = displayedCurrentTrackArtwork else { return nil }
        return "\(artwork.format.rawValue.uppercased()), \(artwork.byteCountText)"
    }

    public var artworkVisibilityMenuTitle: String {
        showsTrackArtwork ? "Hide Artwork" : "Show Artwork"
    }

    public var canSaveCurrentTrackArtwork: Bool {
        displayedCurrentTrackArtwork != nil
    }

    public var suggestedArtworkFileName: String {
        let title = currentTrack.map { displayTitle(for: $0) } ?? "Artwork"
        return TrackArtworkExport.fileName(trackTitle: title, format: displayedCurrentTrackArtwork?.format ?? .png)
    }

    public func refreshCurrentTrackArtwork() async {
        artworkLoadGeneration += 1
        let generation = artworkLoadGeneration
        guard showsTrackArtwork, let track = currentTrack else {
            currentTrackArtwork = nil
            currentTrackArtworkTrackID = nil
            isCurrentTrackArtworkLoading = false
            if currentTrack == nil {
                isArtworkDetailPresented = false
            }
            return
        }
        if currentTrackArtworkTrackID != track.id {
            currentTrackArtwork = nil
            currentTrackArtworkTrackID = nil
            artworkExportStatus = nil
        }
        isCurrentTrackArtworkLoading = true
        let artwork = await artwork(for: track)
        guard generation == artworkLoadGeneration else { return }
        isCurrentTrackArtworkLoading = false
        guard currentTrack?.id == track.id else { return }
        currentTrackArtwork = artwork
        currentTrackArtworkTrackID = track.id
        syncNowPlaying()
    }

    public func artwork(for track: AudioTrack) async -> TrackArtwork? {
        let key = track.url.standardizedFileURL.path
        if let cached = artworkCache[key] {
            return cached
        }
        let loaded = await artworkReader.artwork(for: track.url)
        artworkCache.updateValue(loaded, forKey: key)
        return loaded
    }

    public func artworkImage(for track: AudioTrack) async -> NSImage? {
        guard let artwork = await artwork(for: track) else { return nil }
        return NSImage(data: artwork.data)
    }

    public func setShowsTrackArtwork(_ shows: Bool) {
        guard shows != showsTrackArtwork else { return }
        showsTrackArtwork = shows
        if !shows {
            isArtworkDetailPresented = false
            currentTrackArtwork = nil
            currentTrackArtworkTrackID = nil
        }
        artworkPreferencesStore?.saveArtworkPreferences(TrackArtworkPreferences(showsArtwork: shows))
        artworkCacheRevision += 1
    }

    public func toggleShowsTrackArtwork() {
        setShowsTrackArtwork(!showsTrackArtwork)
    }

    public func presentArtworkDetail() {
        guard showsPlayerBarArtwork else { return }
        artworkExportStatus = nil
        isArtworkDetailPresented = true
    }

    public func dismissArtworkDetail() {
        isArtworkDetailPresented = false
    }

    public func reloadArtwork() async {
        artworkCache.removeAll()
        artworkCacheRevision += 1
        await refreshCurrentTrackArtwork()
    }

    @discardableResult
    public func saveCurrentTrackArtwork(to url: URL) -> Bool {
        guard let artwork = displayedCurrentTrackArtwork else {
            artworkExportStatus = "There is no artwork to save"
            return false
        }
        do {
            try artwork.data.write(to: url, options: .atomic)
            artworkExportStatus = "Saved artwork to \(url.lastPathComponent)"
            return true
        } catch {
            artworkExportStatus = "Could not save artwork to \(url.lastPathComponent)"
            return false
        }
    }

    @discardableResult
    public func copyCurrentTrackArtwork() -> Bool {
        guard let artwork = displayedCurrentTrackArtwork, let image = NSImage(data: artwork.data) else {
            artworkExportStatus = "There is no artwork to copy"
            return false
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let copied = pasteboard.writeObjects([image])
        artworkExportStatus = copied ? "Copied artwork" : "Could not copy artwork"
        return copied
    }
}
