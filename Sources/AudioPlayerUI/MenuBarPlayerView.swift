import AppKit
import SwiftUI
import AudioPlayerCore

@MainActor
enum MenuBarPlayerWindowProbe {
    static func isMainPlayerWindowVisible(in windows: [NSWindow] = NSApp?.windows ?? []) -> Bool {
        windows.contains { window in
            window.isVisible && window.styleMask.contains(.titled) && !(window is NSPanel)
        }
    }

    static func bringMainPlayerWindowForward() {
        NSApp.activate(ignoringOtherApps: true)
        let windows = NSApp.windows.filter { $0.styleMask.contains(.titled) && !($0 is NSPanel) }
        let target = windows.first(where: { $0.isVisible }) ?? windows.first
        target?.makeKeyAndOrderFront(nil)
    }
}

public struct MenuBarPlayerLabel: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: model.menuBarPlayerSymbolName)
            if let title = model.menuBarPlayerLabelTitle {
                Text(title)
            }
        }
        .accessibilityLabel(model.currentTrack == nil ? "Menu bar player" : "Menu bar player, \(model.menuBarPlayerTitle)")
    }
}

public struct MenuBarPlayerView: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var scrubProgress: Double?

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            progressSection
            transportControls
            statusRow
            if model.showsMenuBarUpNext {
                Divider()
                upNextSection
            }
            if let status = model.menuBarPlayerBookmarkStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("menuBarBookmarkStatus")
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 340)
        .task(id: artworkTaskID) {
            await model.refreshCurrentTrackArtwork()
        }
        .onReceive(Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()) { _ in
            if !MenuBarPlayerWindowProbe.isMainPlayerWindowVisible() {
                model.refreshPlaybackProgress(elapsed: 0.25)
            }
        }
    }

    private var artworkTaskID: String {
        "\(model.currentTrack?.id.uuidString ?? "none")-\(model.artworkCacheRevision)-\(model.showsTrackArtwork)"
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            if model.showsTrackArtwork {
                ArtworkImageView(
                    data: model.displayedCurrentTrackArtwork?.data,
                    size: 64,
                    placeholderSymbol: model.currentTrack?.kind == .podcast ? "mic" : "music.note"
                )
                .accessibilityIdentifier("menuBarArtwork")
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(model.menuBarPlayerTitle)
                    .font(.headline)
                    .lineLimit(2)
                    .accessibilityIdentifier("menuBarPlayerTitle")
                Text(model.menuBarPlayerSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .accessibilityIdentifier("menuBarPlayerSubtitle")
                Text(model.menuBarPlayerRateText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                model.toggleCurrentTrackFavorite()
            } label: {
                Image(systemName: model.isCurrentTrackFavorite ? "star.fill" : "star")
                    .foregroundStyle(model.isCurrentTrackFavorite ? Color.yellow : Color.secondary)
            }
            .buttonStyle(.borderless)
            .disabled(!model.canUseMenuBarTransport)
            .help(model.currentTrackFavoriteHelp)
            .accessibilityIdentifier("menuBarFavoriteButton")
        }
    }

    private var progressSection: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { scrubProgress ?? model.menuBarPlayerProgress },
                    set: { scrubProgress = $0 }
                ),
                in: 0...1,
                onEditingChanged: { editing in
                    if !editing, let target = scrubProgress {
                        model.menuBarSeek(toProgress: target)
                        scrubProgress = nil
                    }
                }
            )
            .disabled(!model.canUseMenuBarTransport || model.duration <= 0)
            .accessibilityIdentifier("menuBarProgressSlider")
            HStack {
                Text(model.menuBarPlayerTimeText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("menuBarTimeText")
                Spacer()
            }
        }
    }

    private var transportControls: some View {
        HStack(spacing: 18) {
            Spacer()
            Button { model.previous() } label: {
                Image(systemName: "backward.end.fill")
            }
            .help("Previous track")
            .accessibilityIdentifier("menuBarPreviousButton")
            Button { model.menuBarSkipBackward() } label: {
                Image(systemName: model.backwardSkipSymbolName)
            }
            .disabled(!model.canUseMenuBarTransport)
            .help(model.backwardSkipHelp)
            .accessibilityIdentifier("menuBarSkipBackwardButton")
            Button { model.menuBarTogglePlayPause() } label: {
                Image(systemName: model.menuBarPlayerPlayPauseSymbolName)
                    .font(.title2)
            }
            .help(model.menuBarPlayerPlayPauseTitle)
            .accessibilityLabel(model.menuBarPlayerPlayPauseTitle)
            .accessibilityIdentifier("menuBarPlayPauseButton")
            Button { model.menuBarSkipForward() } label: {
                Image(systemName: model.forwardSkipSymbolName)
            }
            .disabled(!model.canUseMenuBarTransport)
            .help(model.forwardSkipHelp)
            .accessibilityIdentifier("menuBarSkipForwardButton")
            Button { model.next() } label: {
                Image(systemName: "forward.end.fill")
            }
            .help("Next track")
            .accessibilityIdentifier("menuBarNextButton")
            Spacer()
        }
        .buttonStyle(.borderless)
    }

    private var statusRow: some View {
        HStack {
            Menu {
                ForEach(PlayerControlBar.rateOptions, id: \.self) { option in
                    Button {
                        model.setRate(option)
                    } label: {
                        if PlaybackRate(option) == model.rate {
                            Label(TimeFormatting.rateLabel(PlaybackRate(option)), systemImage: "checkmark")
                        } else {
                            Text(TimeFormatting.rateLabel(PlaybackRate(option)))
                        }
                    }
                }
            } label: {
                Label(model.menuBarPlayerRateText, systemImage: "speedometer")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityIdentifier("menuBarSpeedMenu")
            Spacer()
            Button {
                model.menuBarAddBookmark()
            } label: {
                Label("Bookmark", systemImage: "bookmark")
            }
            .buttonStyle(.borderless)
            .disabled(!model.canUseMenuBarTransport)
            .help("Bookmark the current moment")
            .accessibilityIdentifier("menuBarBookmarkButton")
            if let sleep = model.menuBarPlayerSleepText {
                Label(sleep, systemImage: "moon.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("menuBarSleepText")
            }
        }
    }

    private var upNextSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.menuBarUpNextHeaderText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("menuBarUpNextHeader")
            ForEach(model.menuBarUpNextTracks) { track in
                Button {
                    model.menuBarPlayUpNextTrack(id: track.id)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.circle")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(model.displayTitle(for: track))
                                .lineLimit(1)
                            let artist = model.displayArtist(for: track)
                            if !artist.isEmpty {
                                Text(artist)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        Text(MenuBarPlayerText.clock(track.duration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Play \(model.displayTitle(for: track))")
                .accessibilityIdentifier("menuBarUpNextRow")
            }
            if let hidden = model.menuBarHiddenUpNextText {
                Text(hidden)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Show Player Window") {
                MenuBarPlayerWindowProbe.bringMainPlayerWindowForward()
            }
            .accessibilityIdentifier("menuBarShowPlayerWindowButton")
            Spacer()
            Menu {
                Button(model.menuBarTitleVisibilityMenuTitle) { model.toggleShowsTitleInMenuBar() }
                Button(model.menuBarUpNextVisibilityMenuTitle) { model.toggleShowsMenuBarUpNext() }
                Divider()
                Button(model.menuBarPlayerVisibilityMenuTitle) { model.toggleShowsMenuBarPlayer() }
                Divider()
                Button("Quit") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityIdentifier("menuBarOptionsMenu")
        }
    }
}

public struct MenuBarPlayerCommands: Commands {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some Commands {
        CommandGroup(after: .sidebar) {
            Divider()
            Button(model.menuBarPlayerVisibilityMenuTitle) { model.toggleShowsMenuBarPlayer() }
            Button(model.menuBarTitleVisibilityMenuTitle) { model.toggleShowsTitleInMenuBar() }
                .disabled(!model.showsMenuBarPlayer)
        }
    }
}
