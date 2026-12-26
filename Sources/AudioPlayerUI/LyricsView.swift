import SwiftUI
import AudioPlayerCore

public struct LyricsView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 0) {
            LyricsHeader(model: model)
            Divider()
            if let status = model.lyricsPanelStatusText {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "music.mic")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(status)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("lyricsStatusText")
                    Button("Reload Lyrics") {
                        Task { await model.reloadLyricsForCurrentTrack() }
                    }
                    .disabled(model.currentTrack == nil)
                    .accessibilityIdentifier("reloadLyricsButton")
                    Spacer()
                }
                .padding()
                .frame(maxWidth: .infinity)
            } else {
                LyricsLineList(model: model)
            }
        }
        .frame(minWidth: 240)
        .task(id: model.currentTrack?.id) {
            await model.refreshLyricsForCurrentTrack()
        }
        .accessibilityIdentifier("lyricsPanel")
    }
}

struct LyricsHeader: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Lyrics")
                    .font(.headline)
                Spacer()
                Button { model.jumpToPreviousLyricLine() } label: { Image(systemName: "chevron.backward") }
                    .buttonStyle(.borderless)
                    .disabled(!model.canJumpToPreviousLyricLine)
                    .help("Previous lyric line")
                    .accessibilityIdentifier("previousLyricLineButton")
                Button { model.jumpToNextLyricLine() } label: { Image(systemName: "chevron.forward") }
                    .buttonStyle(.borderless)
                    .disabled(!model.canJumpToNextLyricLine)
                    .help("Next lyric line")
                    .accessibilityIdentifier("nextLyricLineButton")
                Button { model.copyLyrics() } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.borderless)
                    .disabled(!model.canCopyLyrics)
                    .help("Copy lyrics")
                    .accessibilityIdentifier("copyLyricsButton")
                Button { model.toggleFollowsLyricsPlayback() } label: {
                    Image(systemName: model.followsLyricsPlayback ? "location.fill" : "location")
                }
                .buttonStyle(.borderless)
                .disabled(!model.currentTrackLyricsAreSynchronized)
                .help(model.lyricsFollowButtonTitle)
                .accessibilityLabel(model.lyricsFollowButtonTitle)
                .accessibilityIdentifier("followLyricsButton")
                Button {
                    Task { await model.reloadLyricsForCurrentTrack() }
                } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .disabled(model.currentTrack == nil)
                    .help("Reload lyrics from disk")
                    .accessibilityIdentifier("reloadLyricsHeaderButton")
                Button { model.setLyricsPanelPresented(false) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Hide lyrics")
                    .accessibilityIdentifier("hideLyricsButton")
            }
            if let source = model.lyricsSourceText {
                Text(source)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("lyricsSourceText")
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search lyrics", text: $model.lyricsSearchText)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("lyricsSearchField")
                if !model.lyricsSearchText.isEmpty {
                    Button { model.clearLyricsSearch() } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .help("Clear lyrics search")
                        .accessibilityIdentifier("clearLyricsSearchButton")
                }
            }
            if model.currentTrackLyricsAreSynchronized {
                HStack(spacing: 8) {
                    Button("Later") { model.makeLyricsLater() }
                        .disabled(!model.canMakeLyricsLater)
                        .help("Show lyrics later")
                        .accessibilityIdentifier("lyricsLaterButton")
                    Text(model.lyricsOffsetText)
                        .font(.caption)
                        .monospacedDigit()
                        .accessibilityIdentifier("lyricsOffsetText")
                    Button("Earlier") { model.makeLyricsEarlier() }
                        .disabled(!model.canMakeLyricsEarlier)
                        .help("Show lyrics earlier")
                        .accessibilityIdentifier("lyricsEarlierButton")
                    Button("Reset") { model.resetLyricsOffset() }
                        .disabled(!model.canResetLyricsOffset)
                        .accessibilityIdentifier("resetLyricsOffsetButton")
                    Spacer()
                }
                .controlSize(.small)
            }
            if let copyStatus = model.lyricsCopyStatus {
                Text(copyStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("lyricsCopyStatusText")
            }
        }
        .padding(10)
    }
}

struct LyricsLineList: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if let summary = model.lyricsSearchSummaryText, model.visibleLyricLines.isEmpty {
                        Text(summary)
                            .foregroundStyle(.secondary)
                            .padding()
                            .accessibilityIdentifier("lyricsSearchSummaryText")
                    }
                    ForEach(model.visibleLyricLines) { line in
                        LyricLineRow(model: model, line: line)
                            .id(line.id)
                    }
                }
                .padding(10)
            }
            .onChange(of: model.activeLyricLineID) { newValue in
                guard model.followsLyricsPlayback, !model.isLyricsSearchActive, let newValue else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
            .onAppear {
                if model.followsLyricsPlayback, let id = model.activeLyricLineID {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }
}

struct LyricLineRow: View {
    @ObservedObject var model: PlayerViewModel
    let line: LyricLine

    var body: some View {
        let isActive = model.activeLyricLineID == line.id
        Button {
            model.seek(toLyricLine: line)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let time = line.time {
                    Text(LyricsTimeline.timestampText(time))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                Text(line.text.isEmpty ? "♪" : line.text)
                    .font(isActive ? .body.weight(.semibold) : .body)
                    .foregroundStyle(isActive ? Color.accentColor : Color.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(isActive ? Color.accentColor.opacity(0.12) : Color.clear)
            .cornerRadius(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canSeek(toLyricLine: line))
        .accessibilityIdentifier("lyricLine-\(line.id)")
    }
}
