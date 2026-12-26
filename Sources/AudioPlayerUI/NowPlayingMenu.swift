import SwiftUI
import AudioPlayerCore

public struct NowPlayingMenu: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        Menu {
            Toggle("Show in macOS Now Playing", isOn: Binding(
                get: { model.showsInNowPlaying },
                set: { model.setShowsInNowPlaying($0) }
            ))
            .accessibilityIdentifier("nowPlayingVisibilityToggle")
            Toggle("Control with media keys and headphones", isOn: Binding(
                get: { model.acceptsRemoteCommands },
                set: { model.setAcceptsRemoteCommands($0) }
            ))
            .accessibilityIdentifier("nowPlayingRemoteCommandsToggle")
            Divider()
            Text(model.nowPlayingStatusText)
        } label: {
            Label(model.nowPlayingButtonTitle, systemImage: model.nowPlayingSymbolName)
        }
        .help(model.nowPlayingStatusText)
        .disabled(!model.isNowPlayingAvailable)
        .accessibilityIdentifier("nowPlayingMenu")
    }
}
