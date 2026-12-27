import AppKit
import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewStudyDigestModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public var selectedProfileID: UUID?
    @Published public var digestTitle = "Podcast Study Digest"
    @Published public var scopeToActionEntries = true
    @Published public var isEditing = false
    @Published public var editingProfileID: UUID?
    @Published public var draftName = ""
    @Published public var draftFormat: ReviewDigestFormat = .markdown
    @Published public var draftGrouping: ReviewDigestGrouping = .episode
    @Published public var includeNotes = true
    @Published public var includeMemoryCues = true
    @Published public var includeTags = true
    @Published public var includeTimestamps = true
    @Published public var includeImpact = true
    @Published public var includeSummaryHeader = true
    @Published public var includeTableOfContents = true
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
        if let first = replay.saved.savedDigestProfiles.first {
            self.selectedProfileID = first.id
            self.loadOptions(from: first)
        }
    }

    public var profiles: [ReviewDigestProfile] {
        replay.saved.savedDigestProfiles
    }

    public var selectedProfile: ReviewDigestProfile? {
        guard let selectedProfileID else { return profiles.first }
        return profiles.first(where: { $0.id == selectedProfileID }) ?? profiles.first
    }

    public var canModify: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public var targetEntries: [ReviewNotesLibraryEntry] {
        if scopeToActionEntries, let library {
            return library.actionEntries
        }
        return replay.saved.notesLibraryEntries()
    }

    public var activeProfile: ReviewDigestProfile {
        ReviewDigestProfile(
            id: selectedProfile?.id ?? UUID(),
            name: draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (selectedProfile?.name ?? "Custom Digest")
                : draftName,
            format: draftFormat,
            grouping: draftGrouping,
            includeNotes: includeNotes,
            includeMemoryCues: includeMemoryCues,
            includeTags: includeTags,
            includeTimestamps: includeTimestamps,
            includeImpact: includeImpact,
            includeSummaryHeader: includeSummaryHeader,
            includeTableOfContents: includeTableOfContents,
            createdAt: replay.now,
            updatedAt: replay.now
        )
    }

    public var previewDocument: ReviewDigestDocument? {
        try? replay.saved.generateStudyDigest(
            title: digestTitle,
            entries: targetEntries,
            profile: activeProfile,
            at: replay.now
        )
    }

    public func selectProfile(_ profile: ReviewDigestProfile) {
        selectedProfileID = profile.id
        isEditing = false
        editingProfileID = nil
        loadOptions(from: profile)
        errorText = nil
    }

    public func startNewProfile() {
        editingProfileID = nil
        draftName = ""
        isEditing = true
        errorText = nil
    }

    public func startEditing(_ profile: ReviewDigestProfile) {
        editingProfileID = profile.id
        selectedProfileID = profile.id
        draftName = profile.name
        loadOptions(from: profile)
        isEditing = true
        errorText = nil
    }

    public func cancelEditing() {
        isEditing = false
        editingProfileID = nil
        if let selectedProfile {
            loadOptions(from: selectedProfile)
        }
        errorText = nil
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before saving a digest profile"
                : "Save or cancel your current edits before saving a digest profile"
            return false
        }
        let now = replay.now
        let existing = editingProfileID.flatMap { id in profiles.first(where: { $0.id == id }) }
        if editingProfileID != nil && existing == nil {
            statusText = nil
            errorText = "This digest profile no longer exists. Cancel editing or create a new profile."
            return false
        }
        let profile = ReviewDigestProfile(
            id: existing?.id ?? UUID(),
            name: draftName,
            format: draftFormat,
            grouping: draftGrouping,
            includeNotes: includeNotes,
            includeMemoryCues: includeMemoryCues,
            includeTags: includeTags,
            includeTimestamps: includeTimestamps,
            includeImpact: includeImpact,
            includeSummaryHeader: includeSummaryHeader,
            includeTableOfContents: includeTableOfContents,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )
        let success = replay.changeNotesLibrary(existing == nil ? "Created digest profile" : "Updated digest profile") { state in
            try state.saveDigestProfile(profile)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not save digest profile"
            return false
        }
        selectedProfileID = profile.id
        isEditing = false
        editingProfileID = nil
        errorText = nil
        statusText = existing == nil ? "Saved profile \"\(profile.name)\"" : "Updated profile \"\(profile.name)\""
        return true
    }

    @discardableResult
    public func deleteProfile(_ profile: ReviewDigestProfile) -> Bool {
        guard canModify else {
            errorText = "Save or cancel your current edits before deleting a digest profile"
            return false
        }
        let success = replay.changeNotesLibrary("Deleted digest profile") { state in
            try state.deleteDigestProfile(profile.id)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not delete digest profile"
            return false
        }
        if selectedProfileID == profile.id {
            selectedProfileID = profiles.first?.id
            if let next = profiles.first {
                loadOptions(from: next)
            }
        }
        if editingProfileID == profile.id {
            isEditing = false
            editingProfileID = nil
        }
        errorText = nil
        statusText = "Deleted profile \"\(profile.name)\""
        return true
    }

    @discardableResult
    public func installPresets() -> Int {
        guard canModify else {
            errorText = "Save or cancel your current edits before installing digest presets"
            return 0
        }
        var added = 0
        let now = replay.now
        let success = replay.changeNotesLibrary("Installed digest presets") { state in
            added = try state.installBuiltInDigestProfiles(at: now)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not install digest presets"
            return 0
        }
        if selectedProfileID == nil, let first = profiles.first {
            selectedProfileID = first.id
            loadOptions(from: first)
        }
        errorText = nil
        statusText = added == 0
            ? "All starter digest profiles are already installed"
            : "Added \(added) starter digest \(added == 1 ? "profile" : "profiles")"
        return added
    }

    public func buildDocument() throws -> ReviewDigestDocument {
        try replay.saved.generateStudyDigest(
            title: digestTitle,
            entries: targetEntries,
            profile: activeProfile,
            at: replay.now
        )
    }

    @discardableResult
    public func copyToClipboard() -> Bool {
        do {
            let document = try buildDocument()
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(document.content, forType: .string)
            errorText = nil
            statusText = "Copied \(document.format.rawValue) digest (\(document.clipCount) clips) to clipboard"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        do {
            guard url.isFileURL else {
                throw ReviewReplayError.invalid("Choose a local file for the digest export")
            }
            guard !replay.notesLibraryExportIsProtected(url) else {
                throw ReviewReplayError.invalid("Choose another file to avoid overwriting audio or saved review data")
            }
            let document = try buildDocument()
            guard let data = document.content.data(using: .utf8) else {
                throw ReviewReplayError.invalid("Could not encode digest text as UTF-8")
            }
            try data.write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported \(document.format.rawValue) digest to \(url.lastPathComponent)"
            return true
        } catch {
            statusText = nil
            errorText = error.localizedDescription
            return false
        }
    }

    public func dismissError() {
        errorText = nil
    }

    private func loadOptions(from profile: ReviewDigestProfile) {
        draftFormat = profile.format
        draftGrouping = profile.grouping
        includeNotes = profile.includeNotes
        includeMemoryCues = profile.includeMemoryCues
        includeTags = profile.includeTags
        includeTimestamps = profile.includeTimestamps
        includeImpact = profile.includeImpact
        includeSummaryHeader = profile.includeSummaryHeader
        includeTableOfContents = profile.includeTableOfContents
    }
}
