import SwiftUI
import AudioPlayerCore

public typealias PodcastRightsModel = AudioProjectModel<PodcastRightsProject>

private struct PodcastRightsDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let asset: PodcastRightsAsset
}

private struct PodcastRightsDistributionDraft: Identifiable {
    let id = UUID()
    let project: PodcastRightsProject
}

private struct PodcastRightsRenewalDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let asset: PodcastRightsAsset
}

struct PodcastRightsClearanceView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastRightsModel
    let close: () -> Void

    @State private var draft: PodcastRightsDraft?
    @State private var distribution: PodcastRightsDistributionDraft?
    @State private var renewal: PodcastRightsRenewalDraft?
    @State private var reviewer = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Rights Clearance",
            introduction: "Track permission for music, archival audio, and guest voices. Check territories, commercial use, expiration dates, credits, and license costs before release.",
            close: close,
            make: { try PodcastRightsProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                controls(project)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            distributionSection(project)
            Divider()
            assetsSection(project)
            Divider()
            releaseSection(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.assets.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            PodcastRightsEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $distribution) { value in
            PodcastRightsDistributionEditor(project: value.project, model: model,
                                            close: { distribution = nil })
        }
        .sheet(item: $renewal) { value in
            PodcastRightsRenewalEditor(draft: value, model: model, close: { renewal = nil })
        }
    }

    private func controls(_ project: PodcastRightsProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Playback", selection: Binding<PodcastRightsMode>(
                get: { project.mode },
                set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
            )) {
                ForEach(PodcastRightsMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Text("\(project.assets.count - project.blockedAssets.count) of \(project.assets.count) assets cleared")
                    .foregroundColor(.secondary)
                Spacer()
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches this playback mode", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func distributionSection(_ project: PodcastRightsProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Planned Distribution").font(.headline)
                Spacer()
                Button("Edit Distribution…") {
                    distribution = PodcastRightsDistributionDraft(project: project)
                }
            }
            Text("Release: \(project.releaseDay)    Territories: \(project.territories.joined(separator: ", "))    \(project.commercial ? "Commercial" : "Noncommercial")")
            Text("License fees: \(PodcastRightsAsset.money(project.totalFeeCents)) of \(PodcastRightsAsset.money(project.budgetCents)) budget")
                .foregroundColor(project.isOverBudget ? .red : .secondary)
            if project.isOverBudget {
                Label("License fees exceed the budget", systemImage: "exclamationmark.triangle")
                    .foregroundColor(.red)
            }
        }
    }

    private func assetsSection(_ project: PodcastRightsProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Third-Party Audio").font(.headline)
                Spacer()
                Button("Add Asset") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = PodcastRightsDraft(
                        projectID: project.id,
                        asset: PodcastRightsAsset(start: start, end: min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.assets.count >= 200)
            }
            if project.assets.isEmpty {
                Text("No third-party audio recorded.").foregroundColor(.secondary)
            }
            ForEach(project.assets) { asset in
                row(asset, project: project)
            }
        }
    }

    private func row(_ asset: PodcastRightsAsset, project: PodcastRightsProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(asset.title).bold()
                Text(asset.kind.title).foregroundColor(.secondary)
                Spacer()
                Text("\(AudioToolText.format(asset.start)) to \(AudioToolText.format(asset.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(asset.holder.isEmpty ? "Unknown rights holder" : asset.holder), \(asset.status.title), \(asset.territories.joined(separator: ", "))")
                .font(.caption).foregroundColor(.secondary)
            Text("Expires: \(asset.expires ?? "Never")    Fee: \(PodcastRightsAsset.money(asset.feeCents))    \(asset.allowsCommercial ? "Commercial use allowed" : "Noncommercial only")")
                .font(.caption).foregroundColor(.secondary)
            if !asset.notes.isEmpty {
                Text(asset.notes).textSelection(.enabled)
            }
            let issues = project.issues(for: asset)
            if issues.isEmpty {
                Label("Cleared", systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundColor(.green)
            } else {
                ForEach(issues, id: \.self) { issue in
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundColor(.orange)
                }
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(asset.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(!project.playbackSegments.contains {
                    asset.start >= $0.start && asset.start < $0.end
                })
                Button("Edit…") { draft = PodcastRightsDraft(projectID: project.id, asset: asset) }
                Menu("Permission") {
                    ForEach(PodcastRightsStatus.allCases) { status in
                        Button(status.title) {
                            _ = model.edit(project.id) { try $0.setStatus(status, for: asset.id) }
                        }
                    }
                }
                .fixedSize()
                Button("Renew…") {
                    renewal = PodcastRightsRenewalDraft(projectID: project.id, asset: asset)
                }
                .disabled(asset.status == .denied || asset.holder.isEmpty)
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(asset.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func releaseSection(_ project: PodcastRightsProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Credits and Release Sign-off").font(.headline)
            if project.credits.isEmpty {
                Text("No credits for cleared assets.").foregroundColor(.secondary)
            } else {
                ForEach(project.credits, id: \.self) { credit in
                    Text(credit).textSelection(.enabled)
                }
            }
            if let signed = project.signedOffBy {
                HStack {
                    Label("Signed off by \(signed)", systemImage: "checkmark.seal.fill")
                        .foregroundColor(.green)
                    Spacer()
                    Button("Revoke Sign-off") {
                        _ = model.edit(project.id) { try $0.revokeSignoff() }
                    }
                }
            } else {
                HStack {
                    TextField("Reviewer", text: $reviewer).textFieldStyle(.roundedBorder)
                    Button("Sign Off Release") {
                        let value = reviewer
                        if model.edit(project.id, { try $0.signOff(reviewer: value) }) {
                            reviewer = ""
                        }
                    }
                    .disabled(AudioToolText.clean(reviewer).isEmpty || project.assets.isEmpty ||
                              !project.blockedAssets.isEmpty || project.isOverBudget)
                }
            }
            Text("Imported assets and replacement audio require granted permissions to be confirmed again.")
                .font(.caption).foregroundColor(.secondary)
        }
    }
}

private struct PodcastRightsEditor: View {
    let draft: PodcastRightsDraft
    @ObservedObject var model: PodcastRightsModel
    let close: () -> Void

    @State private var asset: PodcastRightsAsset
    @State private var start: String
    @State private var end: String
    @State private var territories: String
    @State private var expires: String
    @State private var fee: String
    @State private var error: String?

    init(draft: PodcastRightsDraft, model: PodcastRightsModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _asset = State(initialValue: draft.asset)
        _start = State(initialValue: String(draft.asset.start))
        _end = State(initialValue: String(draft.asset.end))
        _territories = State(initialValue: draft.asset.territories.joined(separator: ", "))
        _expires = State(initialValue: draft.asset.expires ?? "")
        _fee = State(initialValue: PodcastRightsAsset.money(draft.asset.feeCents))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Third-Party Audio Rights").font(.title2).bold()
            Group {
                HStack {
                    TextField("Asset title", text: $asset.title).textFieldStyle(.roundedBorder)
                    TextField("Rights holder", text: $asset.holder).textFieldStyle(.roundedBorder)
                }
                HStack {
                    TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                    Text("to")
                    TextField("End", text: $end).textFieldStyle(.roundedBorder)
                }
                HStack {
                    Picker("Kind", selection: $asset.kind) {
                        ForEach(PodcastRightsKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    Picker("Permission", selection: $asset.status) {
                        ForEach(PodcastRightsStatus.allCases) { status in
                            Text(status.title).tag(status)
                        }
                    }
                }
                TextField("Licensed territories, such as US, KR, or WW", text: $territories)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    TextField("Expires YYYY-MM-DD, empty for never", text: $expires)
                        .textFieldStyle(.roundedBorder)
                    TextField("License fee", text: $fee).textFieldStyle(.roundedBorder)
                }
                Toggle("Commercial use allowed", isOn: $asset.allowsCommercial)
            }
            Group {
                Toggle("Attribution required", isOn: $asset.requiresAttribution)
                TextField("Attribution", text: $asset.attribution).textFieldStyle(.roundedBorder)
                Text("Notes")
                TextEditor(text: $asset.notes).frame(minHeight: 60)
                    .border(Color.secondary.opacity(0.3))
                Text("Changing the time range, rights holder, or kind of an existing asset resets permission to pending.")
                    .font(.caption).foregroundColor(.secondary)
            }
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 580)
    }

    private func save() {
        do {
            var value = asset
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            value.territories = try PodcastRightsTerritory.parse(territories)
            let expiration = AudioToolText.clean(expires)
            value.expires = expiration.isEmpty ? nil : try PodcastRightsDay.parse(expiration)
            value.feeCents = try PodcastRightsAsset.parseMoney(fee)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the rights entry"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PodcastRightsDistributionEditor: View {
    let project: PodcastRightsProject
    @ObservedObject var model: PodcastRightsModel
    let close: () -> Void

    @State private var territories: String
    @State private var commercial: Bool
    @State private var day: String
    @State private var budget: String
    @State private var error: String?

    init(project: PodcastRightsProject, model: PodcastRightsModel, close: @escaping () -> Void) {
        self.project = project
        self.model = model
        self.close = close
        _territories = State(initialValue: project.territories.joined(separator: ", "))
        _commercial = State(initialValue: project.commercial)
        _day = State(initialValue: project.releaseDay)
        _budget = State(initialValue: PodcastRightsAsset.money(project.budgetCents))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Planned Distribution").font(.title2).bold()
            TextField("Release date YYYY-MM-DD", text: $day).textFieldStyle(.roundedBorder)
            TextField("Territories, such as US, KR, or WW", text: $territories)
                .textFieldStyle(.roundedBorder)
            Toggle("Commercial release", isOn: $commercial)
            TextField("License budget", text: $budget).textFieldStyle(.roundedBorder)
            Text("Saving distribution settings removes any existing release sign-off.")
                .font(.caption).foregroundColor(.secondary)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    private func save() {
        do {
            let places = try PodcastRightsTerritory.parse(territories)
            let release = try PodcastRightsDay.parse(day)
            let amount = try PodcastRightsAsset.parseMoney(budget)
            let isCommercial = commercial
            if model.edit(project.id, {
                try $0.setDistribution(territories: places, commercial: isCommercial,
                                       releaseDay: release, budgetCents: amount)
            }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the distribution settings"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PodcastRightsRenewalEditor: View {
    let draft: PodcastRightsRenewalDraft
    @ObservedObject var model: PodcastRightsModel
    let close: () -> Void

    @State private var day: String
    @State private var error: String?

    init(draft: PodcastRightsRenewalDraft, model: PodcastRightsModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _day = State(initialValue: draft.asset.expires ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Renew License").font(.title2).bold()
            Text(draft.asset.title)
            TextField("New expiration YYYY-MM-DD, empty for never", text: $day)
                .textFieldStyle(.roundedBorder)
            Text("Saving records a granted permission through the new expiration date.")
                .font(.caption).foregroundColor(.secondary)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save Renewal") {
                    let value = AudioToolText.clean(day)
                    if model.edit(draft.projectID, {
                        try $0.renew(draft.asset.id, until: value.isEmpty ? nil : value)
                    }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not renew the license"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
