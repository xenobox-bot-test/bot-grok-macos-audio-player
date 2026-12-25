import SwiftUI
import AudioPlayerCore

struct ShowVolumeMenu: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Menu {
            Button(model.rememberVolumeForCurrentShowTitle) { model.rememberCurrentVolumeForCurrentShow() }
                .disabled(!model.canRememberVolumeForCurrentShow)
            Button(model.forgetVolumeForCurrentShowTitle) { model.forgetVolumeForCurrentShow() }
                .disabled(!model.currentShowHasRememberedVolume)
            Divider()
            Button("Use Current Volume as Default") { model.useCurrentVolumeAsDefault() }
                .disabled(model.defaultPlaybackVolume == model.volume)
            Button("Remembered Show Volumes…") { model.isShowVolumeListPresented = true }
            if let status = model.showVolumeStatusText {
                Divider()
                Text(status)
            }
            Text(model.defaultPlaybackVolumeLabel)
        } label: {
            Image(systemName: model.currentShowHasRememberedVolume ? "speaker.wave.2.fill" : "speaker.wave.2")
                .foregroundStyle(model.currentShowHasRememberedVolume ? Color.accentColor : Color.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(model.showVolumeStatusText ?? "Remember a volume for each show")
        .accessibilityLabel("Show Volume")
        .accessibilityIdentifier("showVolumeMenu")
    }
}

struct ShowVolumesView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void
    @State private var percentDrafts: [String: String] = [:]
    @State private var forgetAllPending = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Remembered Show Volumes")
                    .font(.title2)
                Spacer()
                Text(model.defaultPlaybackVolumeLabel)
                    .foregroundStyle(.secondary)
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            HStack {
                TextField("Search shows", text: $model.showVolumeSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("showVolumeSearchField")
                Button("Forget All", role: .destructive) { forgetAllPending = true }
                    .disabled(model.rememberedShowVolumeCount == 0)
            }
            .padding(.horizontal)
            if let error = model.showVolumeErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("showVolumeErrorText")
            }
            if let status = model.showVolumeStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
            }
            List {
                if model.visibleRememberedShowVolumes.isEmpty {
                    Text(model.rememberedShowVolumesEmptyText)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.visibleRememberedShowVolumes) { entry in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.showName)
                                    .lineLimit(1)
                                Text(model.rememberedVolumeText(for: entry))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            TextField("Percent", text: draftBinding(for: entry))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 70)
                                .accessibilityIdentifier("showVolumePercentField")
                            Button("Set") {
                                let text = percentDrafts[entry.showKey] ?? model.rememberedVolumeText(for: entry)
                                if model.setRememberedVolume(percentText: text, forShowKey: entry.showKey) {
                                    percentDrafts[entry.showKey] = nil
                                }
                            }
                            Button("Forget") { model.forgetVolume(forShowKey: entry.showKey) }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .frame(minWidth: 520, minHeight: 380)
        .confirmationDialog("Forget every remembered show volume?", isPresented: $forgetAllPending) {
            Button("Forget All", role: .destructive) { model.forgetAllShowVolumes() }
            Button("Cancel", role: .cancel) { forgetAllPending = false }
        }
    }

    private func draftBinding(for entry: ShowPlaybackVolume) -> Binding<String> {
        Binding(
            get: { percentDrafts[entry.showKey] ?? model.rememberedVolumeText(for: entry) },
            set: { percentDrafts[entry.showKey] = $0 }
        )
    }
}
