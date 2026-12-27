import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var baseChaptersForCurrentTrack: [Chapter] {
        guard let track = currentTrack else { return [] }
        let injected = ChapterIndex.chapters(chapters, for: track.id)
        if !injected.isEmpty { return injected }
        return embeddedChaptersByTrackID[track.id] ?? []
    }

    var allKnownChapters: [Chapter] {
        var result = chapters
        for (trackID, embedded) in embeddedChaptersByTrackID where ChapterIndex.chapters(chapters, for: trackID).isEmpty {
            result.append(contentsOf: embedded)
        }
        for chapter in userChapters where !result.contains(where: {
            $0.trackID == chapter.trackID && abs($0.startTime - chapter.startTime) < UserChapterLog.duplicateTolerance
        }) {
            result.append(chapter)
        }
        if !chapterTimelineOverrides.isEmpty {
            result.removeAll { chapterTimelineOverrides[$0.trackID] != nil }
            for id in chapterTimelineOverrides.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
                result.append(contentsOf: chapterTimelineOverrides[id] ?? [])
            }
        }
        return result
    }

    public func isUserChapter(_ chapter: Chapter) -> Bool {
        if let edited = chapterTimelineOverrides[chapter.trackID] {
            return edited.contains(where: { $0.id == chapter.id })
        }
        return userChapters.contains { $0.id == chapter.id }
    }

    public var canAddChapterAtCurrentTime: Bool {
        canAddChapter(at: controller.currentTime)
    }

    public func canAddChapter(at time: TimeInterval) -> Bool {
        guard let track = currentTrack, !isFailedTrack(track.id) else { return false }
        guard time.isFinite else { return false }
        return !currentTrackChapters.contains { abs($0.startTime - time) < UserChapterLog.duplicateTolerance }
    }

    public var addChapterButtonHelp: String {
        "Add a chapter at \(TimeFormatting.clock(controller.currentTime))"
    }

    @discardableResult
    public func addChapterAtCurrentTime(title: String? = nil, at capturedTime: TimeInterval? = nil) -> Chapter? {
        let requested = capturedTime ?? controller.currentTime
        guard canAddChapter(at: requested), let track = currentTrack else { return nil }
        let time = max(0, requested)
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolved = trimmed.isEmpty ? "Chapter at \(TimeFormatting.clock(time))" : trimmed
        let chapter = Chapter(trackID: track.id, title: resolved, startTime: time)
        if var edited = chapterTimelineOverrides[track.id] {
            edited.append(chapter)
            guard chapterPlaylists.timelineEditor.updateApplied(edited, trackID: track.id) else {
                chapterEditStatus = chapterPlaylists.timelineEditor.errorText
                return nil
            }
            chapterEditStatus = "Added \(chapter.title)"
            touch()
            return chapter
        }
        userChapters = UserChapterLog.normalized(userChapters + [chapter])
        persistUserChapters()
        chapterEditStatus = "Added \(chapter.title)"
        touch()
        return chapter
    }

    @discardableResult
    public func renameUserChapter(id: UUID, title: String) -> Bool {
        if let trackID = chapterTimelineOverrides.first(where: { $0.value.contains(where: { $0.id == id }) })?.key,
           var edited = chapterTimelineOverrides[trackID],
           let index = edited.firstIndex(where: { $0.id == id }) {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != edited[index].title else { return false }
            edited[index] = Chapter(id: id, trackID: trackID, title: trimmed, startTime: edited[index].startTime)
            guard chapterPlaylists.timelineEditor.updateApplied(edited, trackID: trackID) else { return false }
            touch()
            return true
        }
        guard let index = userChapters.firstIndex(where: { $0.id == id }) else { return false }
        let existing = userChapters[index]
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != existing.title else { return false }
        userChapters[index] = Chapter(id: existing.id, trackID: existing.trackID, title: trimmed, startTime: existing.startTime)
        persistUserChapters()
        touch()
        return true
    }

    @discardableResult
    public func removeUserChapter(id: UUID) -> Bool {
        if let trackID = chapterTimelineOverrides.first(where: { $0.value.contains(where: { $0.id == id }) })?.key,
           let edited = chapterTimelineOverrides[trackID] {
            guard chapterPlaylists.timelineEditor.updateApplied(edited.filter { $0.id != id }, trackID: trackID) else { return false }
            touch()
            return true
        }
        let kept = userChapters.filter { $0.id != id }
        guard kept.count != userChapters.count else { return false }
        userChapters = kept
        persistUserChapters()
        touch()
        return true
    }

    public var currentTrackUserChapterCount: Int {
        guard let track = currentTrack else { return 0 }
        return userChapters.filter { $0.trackID == track.id }.count
    }

    func loadUserChaptersFromStore() {
        guard let libraryStore else { return }
        userChapters = UserChapterLog.normalized(libraryStore.loadUserChapters())
    }

    private func persistUserChapters() {
        libraryStore?.saveUserChapters(userChapters)
    }

    func dropUserChaptersForTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = UserChapterLog.droppingChapters(notIn: present, from: userChapters)
        guard kept != userChapters else { return }
        userChapters = kept
        persistUserChapters()
    }

    func loadEmbeddedChaptersForCurrentTrackIfNeeded() {
        guard let track = currentTrack else { return }
        let trackID = track.id
        guard embeddedChaptersByTrackID[trackID] == nil,
              !embeddedChapterLoadsInFlight.contains(trackID),
              ChapterIndex.chapters(chapters, for: trackID).isEmpty else { return }
        embeddedChapterLoadsInFlight.insert(trackID)
        let url = track.url
        let duration = track.duration
        Task { @MainActor [weak self] in
            let loaded = await EmbeddedChapterReader.loadChapters(from: url, trackID: trackID, duration: duration)
            guard let self else { return }
            self.embeddedChapterLoadsInFlight.remove(trackID)
            self.embeddedChaptersByTrackID[trackID] = loaded
            if !loaded.isEmpty {
                self.touch()
            }
        }
    }

    public func waitForEmbeddedChapterLoad() async {
        loadEmbeddedChaptersForCurrentTrackIfNeeded()
        while !embeddedChapterLoadsInFlight.isEmpty {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
