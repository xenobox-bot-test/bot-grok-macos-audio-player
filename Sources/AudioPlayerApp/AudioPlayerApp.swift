import AppKit
import SwiftUI
import AudioPlayerCore
import AudioPlayerUI

@main
struct AudioPlayerApp: App {
    @StateObject private var model: PlayerViewModel

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = support.appendingPathComponent("AudioPlayer", isDirectory: true)
        let storeURL = directory.appendingPathComponent("library.json")
        let resumeURL = directory.appendingPathComponent("resume.json")
        let preferencesURL = directory.appendingPathComponent("preferences.json")
        let artworkPreferencesURL = directory.appendingPathComponent("artwork-preferences.json")
        let viewModel = PlayerViewModel(
            controller: PlaybackController(
                engine: AVFoundationAudioEngine(),
                resumeStore: FileResumePositionStore(fileURL: resumeURL)
            ),
            libraryStore: FileLibraryStore(fileURL: storeURL),
            preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL),
            artworkPreferencesStore: FileTrackArtworkPreferencesStore(fileURL: artworkPreferencesURL)
        )
        _model = StateObject(wrappedValue: viewModel)
    }

    var body: some Scene {
        WindowGroup {
            AudioPlayerRootView(
                model: model,
                onRequestImportFolder: { presentFolderPanel() },
                onRequestImportFiles: { presentFilePanel() }
            )
        }
        .commands {
            PlaybackShortcutCommands(model: model)
        }
    }

    @MainActor
    private func presentFolderPanel() {
        let panel = AudioImportPanel.configureFolderPanel()
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { @MainActor in
            for url in urls {
                await model.importFolder(url)
            }
        }
    }

    @MainActor
    private func presentFilePanel() {
        let panel = AudioImportPanel.configureFilePanel()
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { @MainActor in
            await model.importAudio(from: urls)
        }
    }
}
