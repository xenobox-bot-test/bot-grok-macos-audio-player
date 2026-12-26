import Foundation
import AudioPlayerCore

public struct MiniPlayerTranscriptExportRequest: Equatable, Sendable {
    public let document: MiniPlayerTranscriptExportDocument
    public let generation: Int
    public let protectedURLs: [URL]
}

struct MiniPlayerTranscriptFailedExport {
    let request: MiniPlayerTranscriptExportRequest
    let url: URL
}

@MainActor
extension PlayerViewModel {
    public func reconcileMiniPlayerTranscriptEpisode() {
        guard miniPlayerTranscriptEpisodeSession.update(trackID: currentTrack?.id) else { return }
        miniPlayerTranscriptEpisodeGeneration += 1
        if !miniPlayerTranscriptSearchText.isEmpty {
            miniPlayerTranscriptSearchText = ""
        }
        if miniPlayerTranscriptSavedFilter != .all {
            miniPlayerTranscriptSavedFilter = .all
        }
        if miniPlayerTranscriptStatusText != nil {
            miniPlayerTranscriptStatusText = nil
        }
        miniPlayerTranscriptFailedExport = nil
        miniPlayerTranscriptExportErrorText = nil
    }

    public func attachMiniPlayerTranscriptExportStore(_ store: MiniPlayerJSONFileStore<MiniPlayerTranscriptExportPreferences>) {
        miniPlayerTranscriptExportStore = store
        do {
            miniPlayerTranscriptExportPreferences = try store.load() ?? MiniPlayerTranscriptExportPreferences()
            miniPlayerTranscriptExportPreferencesWarning = nil
        } catch {
            miniPlayerTranscriptExportPreferences = MiniPlayerTranscriptExportPreferences()
            miniPlayerTranscriptExportPreferencesWarning = "Could not read saved export preferences. Default preferences are being used: \(error.localizedDescription)"
        }
    }

    public func setMiniPlayerTranscriptExportPreferences(_ preferences: MiniPlayerTranscriptExportPreferences) {
        miniPlayerTranscriptExportPreferences = preferences
        guard let store = miniPlayerTranscriptExportStore else { return }
        do {
            try store.save(preferences)
            miniPlayerTranscriptExportPreferencesWarning = nil
        } catch {
            miniPlayerTranscriptExportPreferencesWarning = "Could not save export preferences: \(error.localizedDescription)"
        }
    }

    public func setMiniPlayerTranscriptExportScope(_ scope: MiniPlayerTranscriptExportScope) {
        var preferences = miniPlayerTranscriptExportPreferences
        preferences.scope = scope
        setMiniPlayerTranscriptExportPreferences(preferences)
    }

    public func setMiniPlayerTranscriptExportAppliesTimingOffset(_ applies: Bool) {
        var preferences = miniPlayerTranscriptExportPreferences
        preferences.appliesTimingOffset = applies
        setMiniPlayerTranscriptExportPreferences(preferences)
    }

    public var miniPlayerTranscriptExportRows: [MiniPlayerTranscriptRow] {
        guard currentTrack != nil else { return [] }
        switch miniPlayerTranscriptExportPreferences.scope {
        case .visible:
            return miniPlayerTranscriptRows
        case .entireTranscript:
            return MiniPlayerTranscriptList.rows(cues: currentTrackTranscriptCues, search: "", currentCueID: nil)
        }
    }

    public var canExportMiniPlayerTranscript: Bool {
        miniPlayerTranscriptExportRows.contains { !MiniPlayerTranscriptList.singleLine($0.text).isEmpty }
    }

    public var miniPlayerTranscriptExportSummary: String {
        let count = miniPlayerTranscriptExportRows.count
        let noun = count == 1 ? "1 line" : "\(count) lines"
        switch miniPlayerTranscriptExportPreferences.scope {
        case .visible: return "Export will include \(noun) currently visible"
        case .entireTranscript: return "Export will include \(noun) from the entire transcript"
        }
    }

    public var miniPlayerTranscriptExportDirectory: URL? {
        guard let path = miniPlayerTranscriptExportPreferences.lastDirectoryPath else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    public var canRetryMiniPlayerTranscriptExport: Bool {
        miniPlayerTranscriptFailedExport != nil
    }

    public func prepareMiniPlayerTranscriptExport(format: MiniPlayerTranscriptExportFormat? = nil) -> MiniPlayerTranscriptExportRequest? {
        reconcileMiniPlayerTranscriptEpisode()
        miniPlayerTranscriptFailedExport = nil
        miniPlayerTranscriptExportErrorText = nil
        do {
            guard let track = currentTrack else { throw MiniPlayerTranscriptExportError.noTrack }
            let preferences = miniPlayerTranscriptExportPreferences
            let chosen = format ?? preferences.format
            let visibleOnly = preferences.scope == .visible
            let document = try MiniPlayerTranscriptExport.document(
                trackID: track.id,
                episodeTitle: displayTitle(for: track),
                rows: miniPlayerTranscriptExportRows,
                cues: currentTrackTranscriptCues,
                format: chosen,
                filter: visibleOnly ? miniPlayerTranscriptSavedFilter : .all,
                search: visibleOnly ? miniPlayerTranscriptSearchText : "",
                timingOffset: preferences.appliesTimingOffset ? currentTranscriptTimingOffset : 0,
                bookmarkedCueIDs: miniPlayerTranscriptBookmarkedCueIDs,
                journalCueIDs: miniPlayerTranscriptJournalSavedCueIDs
            )
            let folder = track.url.deletingLastPathComponent()
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            var protected = [track.url]
            protected += TranscriptSidecarLoader.sidecarCandidates(for: track.url, fileNames: names).map {
                folder.appendingPathComponent($0)
            }
            if let source = currentTrackTranscript.sourceFileName {
                protected.append(folder.appendingPathComponent(source))
            }
            return MiniPlayerTranscriptExportRequest(
                document: document,
                generation: miniPlayerTranscriptEpisodeGeneration,
                protectedURLs: protected
            )
        } catch {
            miniPlayerTranscriptExportErrorText = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    public func completeMiniPlayerTranscriptExport(
        _ request: MiniPlayerTranscriptExportRequest,
        to url: URL,
        write: (MiniPlayerTranscriptExportDocument, URL) throws -> Void = MiniPlayerTranscriptExport.write
    ) -> Bool {
        reconcileMiniPlayerTranscriptEpisode()
        guard currentTrack?.id == request.document.trackID,
              miniPlayerTranscriptEpisodeGeneration == request.generation else {
            miniPlayerTranscriptFailedExport = nil
            miniPlayerTranscriptExportErrorText = MiniPlayerTranscriptExportError.episodeChanged.localizedDescription
            return false
        }
        do {
            try MiniPlayerTranscriptExport.validateDestination(url, format: request.document.format, protectedURLs: request.protectedURLs)
        } catch {
            miniPlayerTranscriptFailedExport = nil
            miniPlayerTranscriptExportErrorText = error.localizedDescription
            return false
        }
        do {
            try write(request.document, url)
        } catch {
            miniPlayerTranscriptFailedExport = MiniPlayerTranscriptFailedExport(request: request, url: url)
            miniPlayerTranscriptExportErrorText = "Could not export the transcript to \(url.lastPathComponent): \(error.localizedDescription)"
            return false
        }
        miniPlayerTranscriptFailedExport = nil
        miniPlayerTranscriptExportErrorText = nil
        var preferences = miniPlayerTranscriptExportPreferences
        preferences.format = request.document.format
        preferences.lastDirectoryPath = url.deletingLastPathComponent().path
        setMiniPlayerTranscriptExportPreferences(preferences)
        let count = request.document.lineCount
        let noun = count == 1 ? "1 transcript line" : "\(count) transcript lines"
        miniPlayerTranscriptStatusText = "Exported \(noun) to \(url.lastPathComponent)"
        return true
    }

    @discardableResult
    public func exportMiniPlayerTranscript(format: MiniPlayerTranscriptExportFormat, to url: URL) -> Bool {
        guard let request = prepareMiniPlayerTranscriptExport(format: format) else { return false }
        return completeMiniPlayerTranscriptExport(request, to: url)
    }

    @discardableResult
    public func retryMiniPlayerTranscriptExport() -> Bool {
        reconcileMiniPlayerTranscriptEpisode()
        guard let failed = miniPlayerTranscriptFailedExport else { return false }
        return completeMiniPlayerTranscriptExport(failed.request, to: failed.url)
    }

    public func dismissMiniPlayerTranscriptExportError() {
        miniPlayerTranscriptFailedExport = nil
        miniPlayerTranscriptExportErrorText = nil
    }
}
