import SwiftUI
import AudioPlayerCore

struct WaveformOverviewPanel: View {
    @ObservedObject var model: PlayerViewModel
    @State private var dragFraction: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(model.waveformStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("waveformStatusText")
                Spacer()
                if model.showsWaveformOverview {
                    Picker("Waveform zoom", selection: Binding(
                        get: { model.waveformZoom },
                        set: { model.setWaveformZoom($0) }
                    )) {
                        ForEach(model.waveformZoomChoices, id: \.self) { zoom in
                            Text(zoom.title).tag(zoom)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 280)
                    .accessibilityIdentifier("waveformZoomPicker")
                    Button(model.waveformMarkerButtonTitle) {
                        model.toggleShowsWaveformMarkers()
                    }
                    .font(.caption)
                    .accessibilityIdentifier("waveformMarkersButton")
                }
                Button(model.waveformVisibilityButtonTitle) {
                    model.toggleShowsWaveformOverview()
                }
                .font(.caption)
                .accessibilityIdentifier("waveformVisibilityButton")
            }
            if model.showsWaveformOverview {
                waveformCanvas
                HStack {
                    if let hover = model.waveformHoverTimeText {
                        Text(hover)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("waveformHoverTimeText")
                    }
                    if let status = model.waveformSeekStatus {
                        Text(status)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("waveformSeekStatus")
                        Button {
                            model.clearWaveformSeekStatus()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .help("Dismiss")
                        .accessibilityIdentifier("dismissWaveformSeekStatusButton")
                    }
                    Spacer()
                }
            }
        }
        .task(id: model.currentTrack?.id) {
            await model.refreshCurrentTrackWaveform()
        }
        .onChange(of: model.showsWaveformOverview) { _ in
            Task { await model.refreshCurrentTrackWaveform() }
        }
    }

    private var waveformCanvas: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let height = geometry.size.height
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.08))
                Canvas { context, size in
                    let peaks = model.displayedWaveformPeaks
                    guard !peaks.isEmpty else { return }
                    let barWidth = size.width / CGFloat(peaks.count)
                    let playhead = dragFraction ?? model.waveformPlayheadFraction
                    for (index, peak) in peaks.enumerated() {
                        let fraction = (Double(index) + 0.5) / Double(peaks.count)
                        let barHeight = max(2, CGFloat(peak) * (size.height - 8))
                        let x = CGFloat(index) * barWidth
                        let rect = CGRect(
                            x: x + barWidth * 0.15,
                            y: (size.height - barHeight) / 2,
                            width: max(1, barWidth * 0.7),
                            height: barHeight
                        )
                        let played = playhead.map { fraction <= $0 } ?? false
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: 1),
                            with: .color(played ? Color.accentColor : Color.secondary.opacity(0.55))
                        )
                    }
                    for marker in model.waveformMarkers {
                        guard let fraction = model.waveformMarkerFraction(marker) else { continue }
                        let x = CGFloat(fraction) * size.width
                        var line = Path()
                        line.move(to: CGPoint(x: x, y: 0))
                        line.addLine(to: CGPoint(x: x, y: size.height))
                        let color = marker.kind == .chapter ? Color.orange : Color.purple
                        context.stroke(line, with: .color(color.opacity(0.9)), lineWidth: 1)
                    }
                    if let playhead {
                        let x = CGFloat(playhead) * size.width
                        var line = Path()
                        line.move(to: CGPoint(x: x, y: 0))
                        line.addLine(to: CGPoint(x: x, y: size.height))
                        context.stroke(line, with: .color(Color.primary), lineWidth: 1.5)
                    }
                }
                if model.isWaveformLoading {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = min(max(Double(value.location.x / width), 0), 1)
                        dragFraction = fraction
                        model.setWaveformHoverFraction(fraction)
                    }
                    .onEnded { value in
                        let fraction = min(max(Double(value.location.x / width), 0), 1)
                        model.seekWaveform(toFraction: fraction)
                        dragFraction = nil
                        model.setWaveformHoverFraction(nil)
                    }
            )
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    model.setWaveformHoverFraction(Double(location.x / width))
                case .ended:
                    if dragFraction == nil {
                        model.setWaveformHoverFraction(nil)
                    }
                }
            }
            .frame(height: height)
            .accessibilityIdentifier("waveformOverviewCanvas")
            .accessibilityLabel(model.waveformStatusText)
            .help("Click or drag the waveform to jump in the track")
        }
        .frame(height: 64)
    }
}
