import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct PlayerBarArtworkView: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        if model.showsPlayerBarArtwork {
            Button {
                model.presentArtworkDetail()
            } label: {
                ArtworkImageView(data: model.displayedCurrentTrackArtwork?.data, size: 56, placeholderSymbol: model.currentTrack?.kind == .podcast ? "mic" : "music.note")
            }
            .buttonStyle(.plain)
            .help(model.displayedCurrentTrackArtwork == nil ? "No artwork found. Click for details" : "Show artwork")
            .accessibilityLabel("Artwork for \(model.currentTrackDisplayTitle)")
            .accessibilityIdentifier("playerBarArtworkButton")
            .contextMenu {
                Button("Show Artwork") { model.presentArtworkDetail() }
                Button(model.artworkVisibilityMenuTitle) { model.toggleShowsTrackArtwork() }
                Button("Reload Artwork") { Task { await model.reloadArtwork() } }
            }
            .task(id: artworkTaskID) {
                await model.refreshCurrentTrackArtwork()
            }
        }
    }

    private var artworkTaskID: String {
        "\(model.currentTrack?.id.uuidString ?? "none")-\(model.artworkCacheRevision)-\(model.showsTrackArtwork)"
    }
}

struct ArtworkImageView: View {
    let data: Data?
    let size: CGFloat
    var placeholderSymbol: String = "music.note"

    var body: some View {
        Group {
            if let data, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.15))
                    Image(systemName: placeholderSymbol)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct TrackRowArtworkView: View {
    @ObservedObject var model: PlayerViewModel
    let track: AudioTrack
    @State private var data: Data?

    var body: some View {
        if model.showsTrackArtwork {
            ArtworkImageView(data: data, size: 32, placeholderSymbol: track.kind == .podcast ? "mic" : "music.note")
                .accessibilityIdentifier("trackRowArtwork")
                .task(id: "\(track.id.uuidString)-\(model.artworkCacheRevision)") {
                    let artwork = await model.artwork(for: track)
                    data = artwork?.data
                }
        }
    }
}

public struct TrackArtworkDetailView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 14) {
            Text(model.currentTrackDisplayTitle)
                .font(.title3.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(model.currentTrackDisplayArtist)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            ArtworkImageView(data: model.displayedCurrentTrackArtwork?.data, size: 320, placeholderSymbol: model.currentTrack?.kind == .podcast ? "mic" : "music.note")
                .accessibilityIdentifier("artworkDetailImage")
            VStack(spacing: 4) {
                Text(model.currentTrackArtworkSourceText)
                    .accessibilityIdentifier("artworkSourceText")
                if let detail = model.currentTrackArtworkDetailText {
                    Text(detail)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("artworkDetailText")
                }
                if let status = model.artworkExportStatus {
                    Text(status)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("artworkExportStatus")
                }
            }
            .font(.caption)
            HStack {
                Button("Copy") { model.copyCurrentTrackArtwork() }
                    .disabled(!model.canSaveCurrentTrackArtwork)
                    .accessibilityIdentifier("copyArtworkButton")
                Button("Save…") { saveArtwork() }
                    .disabled(!model.canSaveCurrentTrackArtwork)
                    .accessibilityIdentifier("saveArtworkButton")
                Button("Reload") { Task { await model.reloadArtwork() } }
                    .accessibilityIdentifier("reloadArtworkButton")
                Spacer()
                Button(model.artworkVisibilityMenuTitle) { model.toggleShowsTrackArtwork() }
                    .accessibilityIdentifier("toggleArtworkVisibilityButton")
                Button("Done") { model.dismissArtworkDetail() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("closeArtworkDetailButton")
            }
        }
        .padding(20)
        .frame(minWidth: 400)
        .task(id: model.currentTrack?.id) {
            await model.refreshCurrentTrackArtwork()
        }
    }

    private func saveArtwork() {
        guard let artwork = model.displayedCurrentTrackArtwork else { return }
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = model.suggestedArtworkFileName
        if let type = UTType(filenameExtension: artwork.format.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.saveCurrentTrackArtwork(to: url)
    }
}
