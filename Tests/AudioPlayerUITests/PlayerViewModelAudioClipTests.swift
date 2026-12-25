import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelAudioClipTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var episode: AudioTrack!
    private var song: AudioTrack!

    override func setUp() async throws {
        engine = StubAudioEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.mp3"), title: "Episode", album: "Daily Build", duration: 300, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 300, kind: .music)
        store = InMemoryLibraryStore(tracks: [episode!, song!])
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: [episode, song], controller: controller, libraryStore: store)
        model.currentDate = { Date(timeIntervalSince1970: 1_000) }
        return model
    }

    private func load(_ track: AudioTrack, at time: TimeInterval) {
        model.enqueue(track)
        XCTAssertTrue(model.controller.load(trackID: track.id))
        model.controller.seek(to: time)
    }

    @discardableResult
    private func saveClip(on track: AudioTrack, start: TimeInterval, end: TimeInterval, title: String = "") -> UUID {
        load(track, at: start)
        XCTAssertTrue(model.markAudioClipStart())
        model.controller.seek(to: end)
        XCTAssertTrue(model.markAudioClipEnd())
        let id = model.saveMarkedAudioClip(title: title)
        XCTAssertNotNil(id)
        return id ?? UUID()
    }

    func testMarkingAndSavingAClipStoresItAndClearsMarks() {
        XCTAssertFalse(model.canMarkAudioClip)
        XCTAssertFalse(model.markAudioClipStart())
        XCTAssertEqual(model.audioClipErrorText, "Play a track before saving a clip")

        load(episode, at: 30)
        XCTAssertTrue(model.canMarkAudioClip)
        XCTAssertFalse(model.markAudioClipEnd())
        XCTAssertEqual(model.audioClipErrorText, "Set the clip start first")
        XCTAssertTrue(model.markAudioClipStart())
        XCTAssertEqual(model.audioClipMarkStart, 30)
        XCTAssertEqual(model.audioClipMarksText, "Clip marks: 0:30 to not set")
        XCTAssertFalse(model.canSaveMarkedAudioClip)

        model.controller.seek(to: 30.5)
        XCTAssertFalse(model.markAudioClipEnd())
        XCTAssertEqual(model.audioClipErrorText, "A clip must be at least 1 second long")
        model.controller.seek(to: 20)
        XCTAssertFalse(model.markAudioClipEnd())
        XCTAssertEqual(model.audioClipErrorText, "The clip end must come after the clip start")

        model.controller.seek(to: 95)
        XCTAssertTrue(model.markAudioClipEnd())
        XCTAssertTrue(model.canSaveMarkedAudioClip)
        XCTAssertEqual(model.audioClipMenuTitle, "Clips Marked")
        let id = model.saveMarkedAudioClip(title: "Key point", note: "remember this")
        XCTAssertNotNil(id)
        XCTAssertEqual(model.audioClips.count, 1)
        XCTAssertEqual(model.audioClips.first?.title, "Key point")
        XCTAssertEqual(model.audioClips.first?.note, "remember this")
        XCTAssertEqual(model.audioClips.first?.trackID, episode.id)
        XCTAssertEqual(model.audioClips.first?.createdAt, Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(store.loadAudioClips().map(\.title), ["Key point"])
        XCTAssertFalse(model.hasAudioClipMarks)
        XCTAssertEqual(model.audioClipStatusText, "Saved clip Key point")
        XCTAssertEqual(model.audioClipsSidebarTitle, "Clips (1)")
        XCTAssertEqual(model.currentTrackAudioClips.map(\.id), [id])
    }

    func testMarksBelongToTheTrackTheyWereSetOn() {
        load(episode, at: 10)
        XCTAssertTrue(model.markAudioClipStart())
        load(song, at: 40)
        XCTAssertNil(model.audioClipMarkStart)
        XCTAssertFalse(model.hasAudioClipMarks)
        XCTAssertNil(model.saveMarkedAudioClip())
        XCTAssertEqual(model.audioClipErrorText, "Set the clip start first")
        XCTAssertTrue(model.markAudioClipStart())
        XCTAssertEqual(model.audioClipMarkStart, 40)
        XCTAssertNil(model.audioClipMarkEnd)
    }

    func testSavingFromTypedTimesValidatesInput() {
        load(episode, at: 0)
        XCTAssertNil(model.saveAudioClip(startText: "abc", endText: "1:00", title: "", note: ""))
        XCTAssertEqual(model.audioClipErrorText, "abc is not a time like 1:23 or 1:02:03")
        XCTAssertNil(model.saveAudioClip(startText: "1:00", endText: "6:00", title: "", note: ""))
        XCTAssertEqual(model.audioClipErrorText, "The clip end is past the end of the track")
        XCTAssertNil(model.saveAudioClip(startText: "1:00", endText: "2:00", title: String(repeating: "t", count: 81), note: ""))
        XCTAssertEqual(model.audioClipErrorText, "Clip titles can be up to 80 characters")

        let id = model.saveAudioClip(startText: "1:00", endText: "2:00", title: "", note: "")
        XCTAssertNotNil(id)
        XCTAssertEqual(model.audioClip(id: id!)?.title, "Clip 1:00 to 2:00")
        XCTAssertNil(model.saveAudioClip(startText: "60", endText: "120", title: "Again", note: ""))
        XCTAssertEqual(model.audioClipErrorText, "This track already has a clip for that range named Clip 1:00 to 2:00")
        XCTAssertNotNil(model.saveAudioClip(startText: "1:00", endText: "2:00", title: "Song clip", note: "", trackID: song.id))
        XCTAssertEqual(model.audioClips(for: song.id).count, 1)
        XCTAssertEqual(model.audioClipDraftProblem(startText: "2:00", endText: "1:00", title: "", editing: nil, trackID: nil), "The clip end must come after the clip start")
        XCTAssertNil(model.audioClipDraftProblem(startText: "3:00", endText: "3:30", title: "", editing: nil, trackID: nil))
    }

    func testEditingRenamingAndDeletingClips() {
        let first = saveClip(on: episode, start: 10, end: 40, title: "First")
        let second = saveClip(on: episode, start: 60, end: 90, title: "Second")

        XCTAssertNil(model.saveAudioClip(startText: "0:10", endText: "0:40", title: "Overlap", note: "", editing: second))
        XCTAssertEqual(model.audioClipErrorText, "This track already has a clip for that range named First")
        XCTAssertEqual(model.saveAudioClip(startText: "1:00", endText: "1:50", title: "Second edited", note: "note", editing: second), second)
        XCTAssertEqual(model.audioClip(id: second)?.end, 110)
        XCTAssertEqual(model.audioClip(id: second)?.title, "Second edited")
        XCTAssertEqual(model.audioClip(id: second)?.note, "note")
        XCTAssertEqual(model.audioClipStatusText, "Updated clip Second edited")

        XCTAssertTrue(model.renameAudioClip(id: first, to: "  "))
        XCTAssertEqual(model.audioClip(id: first)?.title, "Clip 0:10 to 0:40")
        XCTAssertFalse(model.renameAudioClip(id: first, to: String(repeating: "x", count: 81)))
        XCTAssertFalse(model.renameAudioClip(id: UUID(), to: "Missing"))
        XCTAssertEqual(model.audioClipErrorText, "That clip no longer exists")

        XCTAssertTrue(model.deleteAudioClip(id: first))
        XCTAssertEqual(model.audioClips.map(\.id), [second])
        XCTAssertFalse(model.deleteAudioClip(id: first))
        XCTAssertEqual(model.deleteAudioClips(for: episode.id), 1)
        XCTAssertEqual(model.deleteAudioClips(for: episode.id), 0)
        XCTAssertTrue(store.loadAudioClips().isEmpty)
    }

    func testPlayingAClipSeeksToStartAndPausesAtEnd() {
        let id = saveClip(on: song, start: 20, end: 50, title: "Chorus")
        model.controller.stop()
        XCTAssertTrue(model.playAudioClip(id: id))
        XCTAssertEqual(model.currentTrack?.id, song.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 20)
        XCTAssertEqual(model.activeAudioClipID, id)
        XCTAssertEqual(model.activeAudioClipTitle, "Playing clip Chorus")
        XCTAssertEqual(model.audioClipMenuTitle, "Clip: Chorus")
        XCTAssertEqual(model.audioClipProgress(for: model.audioClip(id: id)!), 0)

        engine.currentTime = 35
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.audioClipProgress(for: model.audioClip(id: id)!) ?? -1, 0.5, accuracy: 0.001)

        engine.currentTime = 50.2
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.currentTime, 50)
        XCTAssertNil(model.activeAudioClipID)
        XCTAssertEqual(model.audioClipStatusText, "Clip Chorus ended")
    }

    func testRepeatingClipsLoopsBackToTheClipStart() {
        let id = saveClip(on: episode, start: 100, end: 120, title: "Loop me")
        XCTAssertTrue(model.setRepeatsAudioClips(true))
        XCTAssertFalse(model.setRepeatsAudioClips(true))
        XCTAssertTrue(model.playAudioClip(id: id))
        engine.currentTime = 121
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 100)
        XCTAssertEqual(model.activeAudioClipID, id)
        model.stopAudioClipPlayback()
        XCTAssertNil(model.activeAudioClipID)
        engine.currentTime = 125
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertTrue(model.isPlaying)
    }

    func testPlayingAClipFromAnotherTrackLoadsThatTrack() {
        let id = saveClip(on: song, start: 5, end: 15, title: "Song clip")
        load(episode, at: 200)
        model.controller.play()
        XCTAssertTrue(model.playAudioClip(id: id))
        XCTAssertEqual(model.currentTrack?.id, song.id)
        XCTAssertEqual(model.currentTime, 5)
        XCTAssertFalse(model.playAudioClip(id: UUID()))
        XCTAssertEqual(model.audioClipErrorText, "That clip no longer exists")
    }

    func testClipLibraryFiltersSortsAndCopies() {
        let a = saveClip(on: episode, start: 10, end: 20, title: "Intro talk")
        let b = saveClip(on: song, start: 30, end: 45, title: "Chorus")
        model.selectAudioClipLibrary()
        XCTAssertTrue(model.isAudioClipLibrarySelected)
        XCTAssertEqual(model.visibleAudioClips.map(\.id), [a, b])

        model.audioClipSearchText = "chorus"
        XCTAssertEqual(model.visibleAudioClips.map(\.id), [b])
        model.audioClipSearchText = "episode"
        XCTAssertEqual(model.visibleAudioClips.map(\.id), [a])
        model.audioClipSearchText = "zzz"
        XCTAssertTrue(model.visibleAudioClips.isEmpty)
        XCTAssertEqual(model.audioClipLibraryEmptyText, "No clips match zzz")
        XCTAssertFalse(model.copyVisibleAudioClips())
        XCTAssertEqual(model.audioClipStatusText, "There are no clips to copy")

        model.audioClipSearchText = ""
        model.setAudioClipSortOrder(.title)
        XCTAssertEqual(model.visibleAudioClips.map(\.title), ["Chorus", "Intro talk"])
        load(song, at: 0)
        model.audioClipShowsCurrentTrackOnly = true
        XCTAssertEqual(model.visibleAudioClips.map(\.id), [b])
        XCTAssertEqual(model.audioClipDetailText(model.audioClip(id: b)!), "Song, 0:30 to 0:45, 15 sec")

        XCTAssertTrue(model.copyVisibleAudioClips())
        XCTAssertEqual(model.audioClipExportText, "Song\tChorus\t0:30\t0:45")
        XCTAssertEqual(model.audioClipStatusText, "Copied 1 clip")

        model.select(section: .allTracks)
        XCTAssertFalse(model.isAudioClipLibrarySelected)
        model.selectAudioClipLibrary()
        model.searchText = "song"
        let search = model.saveCurrentLibrarySearch(named: "Songs")
        XCTAssertNotNil(search)
        XCTAssertFalse(model.isAudioClipLibrarySelected)
    }

    func testClipsReloadFromStoreAndDropWhenTheirTrackIsRemoved() {
        let id = saveClip(on: episode, start: 10, end: 20, title: "Kept")
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.audioClips.map(\.id), [id])

        XCTAssertTrue(model.removeFromLibrary(trackID: episode.id))
        model.removeFromQueue(trackID: episode.id)
        XCTAssertTrue(model.audioClips.isEmpty)
        XCTAssertTrue(store.loadAudioClips().isEmpty)
    }
}
