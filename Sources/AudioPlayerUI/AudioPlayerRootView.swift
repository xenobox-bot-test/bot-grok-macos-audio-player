import SwiftUI
import AudioPlayerCore

public struct AudioPlayerRootView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        NavigationSplitView {
            LibrarySidebarView(model: model)
        } content: {
            LibraryTrackListView(model: model)
        } detail: {
            HSplitView {
                PlaybackQueueView(model: model)
                ChaptersAndBookmarksView(model: model)
            }
        }
        .safeAreaInset(edge: .bottom) {
            PlayerControlBar(model: model)
        }
    }
}

public struct PlayerControlBar: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var scrubProgress: Double?

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(TimeFormatting.clock(model.currentTime))
                Slider(
                    value: Binding(
                        get: { scrubProgress ?? model.progress },
                        set: { scrubProgress = $0 }
                    ),
                    in: 0...1,
                    onEditingChanged: { editing in
                        if !editing, let scrubProgress {
                            model.seek(toProgress: scrubProgress)
                            self.scrubProgress = nil
                        }
                    }
                )
                .disabled(model.duration <= 0)
                Text(TimeFormatting.clock(model.duration))
            }
            .font(.caption.monospacedDigit())
            HStack(spacing: 16) {
                VStack(alignment: .leading) {
                    Text(model.currentTrack?.title ?? "Nothing playing")
                        .font(.headline)
                        .lineLimit(1)
                    Text(model.activeChapter?.title ?? model.currentTrack?.displayArtist ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(minWidth: 160, alignment: .leading)
                Spacer()
                Button { model.previous() } label: { Image(systemName: "backward.end.fill") }
                Button { model.skip(by: -15) } label: { Image(systemName: "gobackward.15") }
                Button { model.togglePlayPause() } label: {
                    Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.title)
                }
                Button { model.skip(by: 15) } label: { Image(systemName: "goforward.15") }
                Button { model.next() } label: { Image(systemName: "forward.end.fill") }
                Spacer()
                Picker("Speed", selection: Binding(get: { model.rate.value }, set: { model.setRate($0) })) {
                    ForEach(PlayerControlBar.rateOptions, id: \.self) { value in
                        Text(TimeFormatting.rateLabel(PlaybackRate(value))).tag(value)
                    }
                }
                .frame(width: 90)
                Button { model.addBookmarkAtCurrentTime() } label: { Image(systemName: "bookmark") }
                    .disabled(model.currentTrack == nil)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    static let rateOptions: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
}
