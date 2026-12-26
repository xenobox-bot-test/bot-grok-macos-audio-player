import SwiftUI
import AudioPlayerCore

struct LibraryDropTargetOverlay: View {
    var body: some View {
        ZStack {
            Color.accentColor.opacity(0.12)
            VStack(spacing: 10) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 40))
                Text("Drop audio files, folders, or playlists to import")
                    .font(.title3)
            }
            .padding(28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                .padding(8)
        )
        .allowsHitTesting(false)
        .accessibilityIdentifier("libraryDropTargetOverlay")
    }
}

public struct LibraryDropSummaryBanner: View {
    @ObservedObject private var model: PlayerViewModel
    private let summary: String

    public init(model: PlayerViewModel, summary: String) {
        self.model = model
        self.summary = summary
    }

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "tray.and.arrow.down")
            Text(summary)
                .font(.callout)
                .accessibilityIdentifier("libraryDropSummaryText")
            Spacer()
            Button("Add to Queue") { model.enqueueLibraryDropImportedTracks() }
                .disabled(!model.canEnqueueLibraryDropImportedTracks)
            Button { model.clearLibraryDropSummary() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss drop summary")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}
