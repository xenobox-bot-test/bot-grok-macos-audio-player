import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewDuplicateClipsModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public var options = ReviewDuplicateScanOptions()
    @Published public var expandTimeRange = true
    @Published public var combineNotes = true
    @Published public var combineTags = true
    @Published public var adoptMemoryCue = true
    @Published public var keepHighestImpact = true
    @Published public private(set) var dismissedClusterIDs = Set<String>()
    @Published public private(set) var selectedPrimaryByCluster: [String: ReviewAnnotationLocation] = [:]
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
    }

    public var canResolve: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public var allClusters: [ReviewDuplicateCluster] {
        (try? replay.saved.scanDuplicateClips(options: options)) ?? []
    }

    public var visibleClusters: [ReviewDuplicateCluster] {
        allClusters.filter { !dismissedClusterIDs.contains($0.id) }
    }

    public var dismissedCount: Int {
        allClusters.filter { dismissedClusterIDs.contains($0.id) }.count
    }

    public func selectedPrimary(for cluster: ReviewDuplicateCluster) -> ReviewAnnotationLocation {
        if let chosen = selectedPrimaryByCluster[cluster.id],
           cluster.entries.contains(where: { $0.location == chosen }) {
            return chosen
        }
        return cluster.recommendedPrimaryID
    }

    public func selectPrimary(_ location: ReviewAnnotationLocation, for cluster: ReviewDuplicateCluster) {
        guard cluster.entries.contains(where: { $0.location == location }) else { return }
        selectedPrimaryByCluster[cluster.id] = location
    }

    public func mergeOptions(for cluster: ReviewDuplicateCluster) -> ReviewDuplicateMergeOptions {
        ReviewDuplicateMergeOptions(
            primaryLocation: selectedPrimary(for: cluster),
            expandTimeRange: expandTimeRange,
            combineNotes: combineNotes,
            combineTags: combineTags,
            adoptMemoryCue: adoptMemoryCue,
            keepHighestImpact: keepHighestImpact
        )
    }

    public func previewMerge(for cluster: ReviewDuplicateCluster) -> ReviewDuplicateMergePreview? {
        try? replay.saved.previewDuplicateMerge(cluster: cluster, options: mergeOptions(for: cluster))
    }

    @discardableResult
    public func applyMerge(for cluster: ReviewDuplicateCluster) -> Bool {
        guard canResolve else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before resolving duplicates"
                : "Save or cancel your current edits before resolving duplicates"
            return false
        }
        var outcome: ReviewDuplicateResolutionResult?
        let mergeOpts = mergeOptions(for: cluster)
        let now = replay.now
        let success = replay.changeNotesLibraryStructure("Merged duplicate review clips") { state in
            outcome = try state.applyDuplicateMerge(cluster: cluster, options: mergeOpts, at: now)
        }
        guard success, let result = outcome else {
            errorText = replay.errorText ?? "Could not merge duplicate clips"
            return false
        }
        selectedPrimaryByCluster[cluster.id] = nil
        dismissedClusterIDs.remove(cluster.id)
        errorText = nil
        statusText = "Merged \(result.removedCount) duplicate \(result.removedCount == 1 ? "clip" : "clips") into the primary clip"
        return true
    }

    @discardableResult
    public func keepPrimaryOnly(for cluster: ReviewDuplicateCluster) -> Bool {
        guard canResolve else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before removing duplicates"
                : "Save or cancel your current edits before removing duplicates"
            return false
        }
        var outcome: ReviewDuplicateResolutionResult?
        let primary = selectedPrimary(for: cluster)
        let success = replay.changeNotesLibraryStructure("Removed duplicate review clips") { state in
            outcome = try state.keepPrimaryOnly(cluster: cluster, primaryLocation: primary)
        }
        guard success, let result = outcome else {
            errorText = replay.errorText ?? "Could not remove duplicate clips"
            return false
        }
        selectedPrimaryByCluster[cluster.id] = nil
        dismissedClusterIDs.remove(cluster.id)
        errorText = nil
        statusText = "Removed \(result.removedCount) duplicate \(result.removedCount == 1 ? "clip" : "clips")"
        return true
    }

    public func dismissCluster(_ cluster: ReviewDuplicateCluster) {
        dismissedClusterIDs.insert(cluster.id)
        errorText = nil
        statusText = "Dismissed duplicate group for \"\(cluster.episodeTitle)\""
    }

    public func restoreDismissed() {
        dismissedClusterIDs.removeAll()
        errorText = nil
        statusText = "Restored dismissed duplicate groups"
    }

    public func filterLibraryToEpisode(_ cluster: ReviewDuplicateCluster) {
        guard let library else { return }
        library.resetFilters()
        library.query.trackID = cluster.trackID
        errorText = nil
        statusText = "Filtered review notes library to \"\(cluster.episodeTitle)\""
    }

    public func dismissError() {
        errorText = nil
    }
}
