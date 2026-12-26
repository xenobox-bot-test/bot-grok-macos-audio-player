import SwiftUI
import AudioPlayerCore

extension FollowCurrentTrackAnchor {
    var unitPoint: UnitPoint {
        switch self {
        case .top: return .top
        case .center: return .center
        case .bottom: return .bottom
        }
    }
}

private struct FollowCurrentTrackModifier: ViewModifier {
    @ObservedObject var model: PlayerViewModel
    let proxy: ScrollViewProxy
    let list: FollowCurrentTrackList
    @State private var lastManualRequestCount = 0

    func body(content: Content) -> some View {
        content
            .onAppear {
                lastManualRequestCount = model.followCurrentTrackManualRequestCount
                scroll(manual: false)
            }
            .onChange(of: model.followCurrentTrackLibraryToken) { _ in
                let manual = model.followCurrentTrackManualRequestCount != lastManualRequestCount
                lastManualRequestCount = model.followCurrentTrackManualRequestCount
                scroll(manual: manual)
            }
    }

    private func scroll(manual: Bool) {
        guard case .scroll(let id) = model.followCurrentTrackOutcome(for: list, manual: manual) else { return }
        let anchor = model.followCurrentTrackSettings.anchor.unitPoint
        if model.followCurrentTrackSettings.animatesScrolling {
            withAnimation { proxy.scrollTo(id, anchor: anchor) }
        } else {
            proxy.scrollTo(id, anchor: anchor)
        }
    }
}

extension View {
    func followsCurrentTrack(model: PlayerViewModel, proxy: ScrollViewProxy, list: FollowCurrentTrackList) -> some View {
        modifier(FollowCurrentTrackModifier(model: model, proxy: proxy, list: list))
    }
}

public struct FollowCurrentTrackView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Follow Current Track")
                        .font(.title2.weight(.semibold))
                    Text("Keep the playing track in view in the library and the queue")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.isFollowCurrentTrackEnabled ? "On" : "Off")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.isFollowCurrentTrackEnabled ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("followCurrentTrackStateBadge")
            }

            if let warning = model.followCurrentTrackRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissFollowCurrentTrackRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("followCurrentTrackRecoveryWarning")
            }

            Toggle("Follow the current track", isOn: Binding(
                get: { model.isFollowCurrentTrackEnabled },
                set: { _ = model.setFollowCurrentTrackEnabled($0) }
            ))
            .toggleStyle(.switch)
            .accessibilityIdentifier("followCurrentTrackEnableToggle")

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Follow in the library", isOn: Binding(
                    get: { model.followCurrentTrackSettings.followsLibrary },
                    set: { _ = model.setFollowCurrentTrackFollowsLibrary($0) }
                ))
                Toggle("Follow in the queue", isOn: Binding(
                    get: { model.followCurrentTrackSettings.followsQueue },
                    set: { _ = model.setFollowCurrentTrackFollowsQueue($0) }
                ))
                Toggle("Only while playing", isOn: Binding(
                    get: { model.followCurrentTrackSettings.onlyWhilePlaying },
                    set: { _ = model.setFollowCurrentTrackOnlyWhilePlaying($0) }
                ))
                Toggle("Animate scrolling", isOn: Binding(
                    get: { model.followCurrentTrackSettings.animatesScrolling },
                    set: { _ = model.setFollowCurrentTrackAnimatesScrolling($0) }
                ))
            }
            .accessibilityIdentifier("followCurrentTrackOptions")

            Picker("Place the track at", selection: Binding(
                get: { model.followCurrentTrackSettings.anchor },
                set: { _ = model.setFollowCurrentTrackAnchor($0) }
            )) {
                ForEach(FollowCurrentTrackAnchor.allCases) { anchor in
                    Text(anchor.title).tag(anchor)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("followCurrentTrackAnchorPicker")

            VStack(alignment: .leading, spacing: 2) {
                Label(model.followCurrentTrackLibraryStatusText, systemImage: "music.note.list")
                Label(model.followCurrentTrackQueueStatusText, systemImage: "list.bullet")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("followCurrentTrackListStatus")

            if let error = model.followCurrentTrackErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("followCurrentTrackError")
            }
            if let status = model.followCurrentTrackStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("followCurrentTrackStatus")
            }

            Divider()

            HStack {
                Text(model.followCurrentTrackSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Show Current Track Now") { _ = model.requestFollowCurrentTrackNow() }
                    .accessibilityIdentifier("followCurrentTrackNowButton")
                Button("Reset") { _ = model.resetFollowCurrentTrackSettings() }
                    .accessibilityIdentifier("followCurrentTrackResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("followCurrentTrackDoneButton")
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
