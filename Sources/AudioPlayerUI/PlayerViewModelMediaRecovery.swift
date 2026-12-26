import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var mediaRecoveryButtonTitle: String {
        let quarantined = mediaRecoveryPreferences.quarantinedRecords.count
        let activeFindings = mediaRecoveryFindings.filter { !$0.isQuarantined }.count
        let total = quarantined + activeFindings
        return total == 0 ? "Recovery Vault" : "Recovery (\(total))"
    }

    public func presentMediaRecovery(fileManager: FileManager = .default) {
        mediaRecoveryErrorText = nil
        mediaRecoveryStatusText = nil
        scanMediaRecoveryVault(fileManager: fileManager)
        isMediaRecoveryPresented = true
        touch()
    }

    public func closeMediaRecovery() {
        isMediaRecoveryPresented = false
    }

    @discardableResult
    public func scanMediaRecoveryVault(fileManager: FileManager = .default) -> [MediaScanFinding] {
        let quarantinedIDs = Set(mediaRecoveryPreferences.quarantinedRecords.map(\.trackID))
        let findings = MediaRecoveryVaultEngine.scanTracks(
            library,
            quarantinedIDs: quarantinedIDs,
            titleProvider: { [weak self] track in
                self?.displayTitle(for: track) ?? track.title
            },
            fileManager: fileManager
        )
        mediaRecoveryFindings = findings
        touch()
        return findings
    }

    @discardableResult
    public func quarantineMediaTrack(
        trackID: UUID,
        reason: MediaCorruptionReason,
        detail: String,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> Bool {
        guard let track = library.first(where: { $0.id == trackID }) else {
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = MediaRecoveryError.trackNotFound.localizedDescription
            touch()
            return false
        }
        let wasHidden = isTrackHidden(trackID)
        switch MediaRecoveryVaultEngine.quarantineTrack(
            track,
            title: displayTitle(for: track),
            reason: reason,
            detail: detail,
            wasHiddenBefore: wasHidden,
            in: mediaRecoveryPreferences,
            now: now
        ) {
        case .failure(let error):
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            mediaRecoveryPreferences = updated
            if mediaRecoveryPreferences.autoHideOnQuarantine && !wasHidden {
                _ = hideTrack(trackID)
            }
            persistMediaRecoveryPreferences()
            scanMediaRecoveryVault(fileManager: fileManager)
            mediaRecoveryErrorText = nil
            mediaRecoveryStatusText = "Quarantined \(displayTitle(for: track))."
            touch()
            return true
        }
    }

    @discardableResult
    public func restoreQuarantinedMediaTrack(
        trackID: UUID,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> Bool {
        switch MediaRecoveryVaultEngine.restoreQuarantinedTrack(
            trackID: trackID,
            in: mediaRecoveryPreferences,
            now: now
        ) {
        case .failure(let error):
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = error.localizedDescription
            touch()
            return false
        case .success(let result):
            mediaRecoveryPreferences = result.preferences
            if !result.record.wasHiddenBeforeQuarantine && isTrackHidden(trackID) {
                _ = unhideTrack(trackID)
            }
            persistMediaRecoveryPreferences()
            scanMediaRecoveryVault(fileManager: fileManager)
            mediaRecoveryErrorText = nil
            mediaRecoveryStatusText = "Restored \(result.record.trackTitle) from quarantine."
            touch()
            return true
        }
    }

    @discardableResult
    public func undoLastMediaQuarantine(now: Date = Date(), fileManager: FileManager = .default) -> Bool {
        guard let latest = mediaRecoveryPreferences.quarantinedRecords.first else {
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = MediaRecoveryError.nothingToUndo.localizedDescription
            touch()
            return false
        }
        return restoreQuarantinedMediaTrack(trackID: latest.trackID, now: now, fileManager: fileManager)
    }

    @discardableResult
    public func purgeQuarantinedMediaRecord(
        trackID: UUID,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> Bool {
        switch MediaRecoveryVaultEngine.purgeQuarantinedRecord(
            trackID: trackID,
            in: mediaRecoveryPreferences,
            now: now
        ) {
        case .failure(let error):
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            mediaRecoveryPreferences = updated
            persistMediaRecoveryPreferences()
            scanMediaRecoveryVault(fileManager: fileManager)
            mediaRecoveryErrorText = nil
            mediaRecoveryStatusText = "Purged quarantine record."
            touch()
            return true
        }
    }

    @discardableResult
    public func scanRelinkCandidates(
        forQuarantinedTrackID trackID: UUID,
        in folderURL: URL,
        fileManager: FileManager = .default
    ) -> [RelinkCandidate] {
        guard let record = mediaRecoveryPreferences.quarantinedRecords.first(where: { $0.trackID == trackID }) else {
            mediaRecoveryCandidates = []
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = MediaRecoveryError.notQuarantined.localizedDescription
            touch()
            return []
        }
        switch MediaRecoveryVaultEngine.findRelinkCandidates(
            for: record,
            in: folderURL,
            fileManager: fileManager
        ) {
        case .failure(let error):
            mediaRecoveryCandidates = []
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = error.localizedDescription
            touch()
            return []
        case .success(let found):
            mediaRecoveryCandidates = found
            mediaRecoveryPreferences.lastSearchFolderPath = folderURL.path
            persistMediaRecoveryPreferences()
            mediaRecoveryErrorText = nil
            mediaRecoveryStatusText = "Found \(found.count) valid replacement candidate(s)."
            touch()
            return found
        }
    }

    @discardableResult
    public func applyRelinkReplacement(
        trackID: UUID,
        replacementURL: URL,
        fileManager: FileManager = .default,
        now: Date = Date()
    ) -> Bool {
        guard let track = library.first(where: { $0.id == trackID }) else {
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = MediaRecoveryError.trackNotFound.localizedDescription
            touch()
            return false
        }
        switch MediaRecoveryVaultEngine.validateReplacement(
            track: track,
            replacementURL: replacementURL,
            fileManager: fileManager
        ) {
        case .failure(let error):
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updatedTrack):
            guard replaceLibraryTrack(updatedTrack) else {
                mediaRecoveryStatusText = nil
                mediaRecoveryErrorText = MediaRecoveryError.trackNotFound.localizedDescription
                touch()
                return false
            }
            if libraryStore?.corruptionBackupURL == nil {
                persistLibrary()
            }
            let record = mediaRecoveryPreferences.quarantinedRecords.first(where: { $0.trackID == trackID })
            if let record, !record.wasHiddenBeforeQuarantine, isTrackHidden(trackID) {
                _ = unhideTrack(trackID)
            }
            mediaRecoveryPreferences = MediaRecoveryVaultEngine.recordRelinkSuccess(
                trackID: trackID,
                trackTitle: displayTitle(for: updatedTrack),
                replacementURL: replacementURL,
                in: mediaRecoveryPreferences,
                now: now
            )
            mediaRecoveryCandidates = []
            persistMediaRecoveryPreferences()
            scanMediaRecoveryVault(fileManager: fileManager)
            mediaRecoveryErrorText = nil
            mediaRecoveryStatusText = "Verified header and relinked \(displayTitle(for: updatedTrack)) to \(replacementURL.lastPathComponent)."
            touch()
            return true
        }
    }

    public func setMediaRecoveryAutoHide(_ enabled: Bool) {
        mediaRecoveryPreferences.autoHideOnQuarantine = enabled
        persistMediaRecoveryPreferences()
        touch()
    }

    @discardableResult
    public func copyMediaRecoveryAuditMarkdown() -> String? {
        switch MediaRecoveryVaultEngine.exportAuditLogMarkdown(from: mediaRecoveryPreferences) {
        case .failure(let error):
            mediaRecoveryStatusText = nil
            mediaRecoveryErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let markdown):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(markdown, forType: .string)
            mediaRecoveryErrorText = nil
            mediaRecoveryStatusText = "Copied recovery audit log to clipboard."
            touch()
            return markdown
        }
    }

    func persistMediaRecoveryPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveMediaRecoveryPreferences(mediaRecoveryPreferences)
    }
}
