import SwiftUI
import AudioPlayerCore

public typealias PodcastCrowdfundingModel = AudioProjectModel<PodcastCrowdfundingProject>

private enum CrowdfundingEntry {
    case campaign
    case tier(PodcastCrowdfundingTier)
    case pledge(PodcastCrowdfundingPledge)
    case goal(PodcastCrowdfundingGoal)
}

private struct CrowdfundingDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let entry: CrowdfundingEntry
}

private struct CrowdfundingDeletion: Identifiable {
    let id = UUID()
    let projectID: UUID
    let entry: CrowdfundingEntry
}

struct PodcastCrowdfundingView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastCrowdfundingModel
    let close: () -> Void

    @State private var draft: CrowdfundingDraft?
    @State private var deletion: CrowdfundingDeletion?
    @State private var filterStatus: PodcastPledgeStatus?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Crowdfunding",
            introduction: "Track listener pledges and rewards, and unlock bonus audio when the campaign reaches its funding goals.",
            close: close,
            make: { try PodcastCrowdfundingProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            campaign(project)
            Divider()
            tierList(project)
            Divider()
            pledgeList(project)
            Divider()
            Group {
                goalList(project)
                Divider()
                ListenerDocumentTransfer(
                    model: model, project: project,
                    canExportText: project.hasEntries,
                    importData: { try $0.importDocument($1, replacing: $2) },
                    exportJSON: { try $0.documentData() },
                    exportCSV: { $0.csvData() }
                )
            }
        }
        .sheet(item: $draft) { value in
            CrowdfundingEditor(draft: value, model: model, close: { draft = nil })
        }
        .confirmationDialog("Delete this entry?", isPresented: Binding<Bool>(
            get: { deletion != nil },
            set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { value in
            Button("Delete", role: .destructive) {
                _ = model.edit(value.projectID) { project in
                    switch value.entry {
                    case .tier(let tier): try project.removeTier(tier.id)
                    case .pledge(let pledge): try project.removePledge(pledge.id)
                    case .goal(let goal): try project.removeGoal(goal.id)
                    case .campaign: break
                    }
                }
                deletion = nil
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        }
    }

    private func open(_ project: PodcastCrowdfundingProject, _ entry: CrowdfundingEntry) {
        draft = CrowdfundingDraft(projectID: project.id, entry: entry)
    }

    private func askDelete(_ project: PodcastCrowdfundingProject, _ entry: CrowdfundingEntry) {
        deletion = CrowdfundingDeletion(projectID: project.id, entry: entry)
    }

    private func campaign(_ project: PodcastCrowdfundingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(project.closed ? "Campaign closed" : "Campaign open").font(.headline)
                Spacer()
                Button("Edit Campaign…") { open(project, .campaign) }
                    .disabled(project.closed)
                Button(project.closed ? "Reopen Campaign" : "Close Campaign") {
                    let closing = !project.closed
                    _ = model.edit(project.id) { try $0.setClosed(closing) }
                }
                .disabled(!project.closed && project.pledges.isEmpty)
            }
            ProgressView(value: min(1, max(0, project.progress)))
            Text("\(project.money(project.received)) received of \(project.money(project.target))")
            HStack(spacing: 16) {
                Text("Outstanding: \(project.money(project.outstanding))")
                Text("Refunded: \(project.money(project.refunded))")
                Text("\(project.supporterCount) supporters")
            }
            .font(.caption).foregroundColor(.secondary)
            Button("Export Supporter Credits…") {
                if let url = audioToolSavePanel(name: project.name + " credits", extension: "txt") {
                    _ = model.export(project.id, to: url) { Data($0.publicCredits().utf8) }
                }
            }
            .disabled(project.received == 0)
        }
    }

    private func tierList(_ project: PodcastCrowdfundingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Rewards").font(.headline)
                Spacer()
                Button("Add Reward") { open(project, .tier(PodcastCrowdfundingTier())) }
                    .disabled(project.closed || project.tiers.count >= 30)
            }
            if project.tiers.isEmpty {
                Text("Add rewards or accept pledges without a reward.").foregroundColor(.secondary)
            }
            ForEach(project.tiers) { tier in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tier.title).font(.headline)
                        Text("Minimum \(project.money(tier.minimum))")
                            .font(.caption).foregroundColor(.secondary)
                        if !tier.details.isEmpty {
                            Text(tier.details).font(.caption)
                        }
                    }
                    Spacer()
                    Text(tier.capacity == 0
                         ? "\(project.claimed(tier.id)) claimed, unlimited"
                         : "\(project.claimed(tier.id)) of \(tier.capacity) claimed")
                        .foregroundColor(.secondary)
                    if !project.closed {
                        Button("Edit…") { open(project, .tier(tier)) }
                        Button("Delete", role: .destructive) { askDelete(project, .tier(tier)) }
                    }
                }
                .padding(8)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(6)
            }
        }
    }

    private func pledgeList(_ project: PodcastCrowdfundingProject) -> some View {
        let visible = project.pledges.filter { filterStatus == nil || $0.status == filterStatus }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Pledges").font(.headline)
                Picker("Show", selection: $filterStatus) {
                    Text("All").tag(Optional<PodcastPledgeStatus>.none)
                    ForEach(PodcastPledgeStatus.allCases, id: \.self) { status in
                        Text(status.title).tag(Optional<PodcastPledgeStatus>.some(status))
                    }
                }
                .frame(maxWidth: 220)
                Spacer()
                Button("Add Pledge") { open(project, .pledge(PodcastCrowdfundingPledge())) }
                    .disabled(project.closed || project.pledges.count >= 1000)
            }
            if visible.isEmpty {
                Text("No pledges to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { pledge in
                pledgeRow(project, pledge)
            }
        }
    }

    private func pledgeRow(_ project: PodcastCrowdfundingProject, _ pledge: PodcastCrowdfundingPledge) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(pledge.supporter).font(.headline)
                if pledge.anonymous {
                    Text("Anonymous in credits").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Text(project.money(pledge.amount)).monospacedDigit()
                Text(pledge.status.title).foregroundColor(pledge.status == .received ? Color.green : Color.secondary)
            }
            HStack {
                Text(project.tier(pledge.tierID)?.title ?? "No reward").foregroundColor(.secondary)
                Spacer()
                if pledge.status == .pledged {
                    Button("Mark Received") {
                        _ = model.edit(project.id) { try $0.setStatus(pledge.id, to: .received) }
                    }
                    Button("Cancel Pledge") {
                        _ = model.edit(project.id) { try $0.setStatus(pledge.id, to: .cancelled) }
                    }
                    if !project.closed {
                        Button("Edit…") { open(project, .pledge(pledge)) }
                    }
                }
                if pledge.status == .received {
                    if pledge.tierID != nil {
                        Toggle("Delivered", isOn: Binding<Bool>(
                            get: { pledge.delivered },
                            set: { delivered in
                                _ = model.edit(project.id) { try $0.setDelivered(pledge.id, delivered: delivered) }
                            }
                        ))
                    }
                    Button("Refund") {
                        _ = model.edit(project.id) { try $0.setStatus(pledge.id, to: .refunded) }
                    }
                }
                if !project.closed && pledge.status != .received {
                    Button("Delete", role: .destructive) { askDelete(project, .pledge(pledge)) }
                }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func goalList(_ project: PodcastCrowdfundingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Bonus Goals").font(.headline)
                Spacer()
                Button("Add Bonus Goal") {
                    let start = min(project.position, max(0, project.audio.end - 0.1))
                    open(project, .goal(PodcastCrowdfundingGoal(
                        threshold: project.target, start: start, end: min(project.audio.end, start + 5)
                    )))
                }
                .disabled(project.closed || project.goals.count >= 50)
            }
            Text("Only received pledges unlock bonus audio. A refund can lock a bonus again.")
                .font(.caption).foregroundColor(.secondary)
            ForEach(project.goals) { goal in
                let unlocked = project.received >= goal.threshold
                HStack {
                    Image(systemName: unlocked ? "lock.open" : "lock")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(goal.title).font(.headline)
                        Text("\(project.money(goal.threshold)), \(AudioToolText.format(goal.start)) to \(AudioToolText.format(goal.end))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Play") {
                        if model.edit(project.id, undo: false, { try $0.selectGoal(goal.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    .disabled(!unlocked)
                    if !project.closed {
                        Button("Edit…") { open(project, .goal(goal)) }
                        Button("Delete", role: .destructive) { askDelete(project, .goal(goal)) }
                    }
                }
            }
        }
    }
}

private struct CrowdfundingEditor: View {
    let draft: CrowdfundingDraft
    @ObservedObject var model: PodcastCrowdfundingModel
    let close: () -> Void

    @State private var titleText = ""
    @State private var amountText = ""
    @State private var detailsText = ""
    @State private var capacityText = "0"
    @State private var currencyText = "USD"
    @State private var startText = "0"
    @State private var endText = "5"
    @State private var selectedTier: UUID?
    @State private var anonymousValue = false
    @State private var loaded = false
    @State private var failureText: String?

    private var tiers: [PodcastCrowdfundingTier] {
        model.project(draft.projectID)?.tiers ?? []
    }

    private var heading: String {
        switch draft.entry {
        case .campaign: return "Campaign"
        case .tier: return "Reward"
        case .pledge: return "Pledge"
        case .goal: return "Bonus Goal"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading).font(.title2).bold()
            fields
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { saveEntry() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 500)
        .onAppear { load() }
    }

    @ViewBuilder
    private var fields: some View {
        switch draft.entry {
        case .campaign:
            TextField("Currency code", text: $currencyText)
            TextField("Funding target", text: $amountText)
        case .tier:
            TextField("Reward title", text: $titleText)
            TextField("Minimum amount", text: $amountText)
            TextField("Capacity, 0 for unlimited", text: $capacityText)
            TextField("Reward details", text: $detailsText)
        case .pledge:
            TextField("Supporter name", text: $titleText)
            TextField("Amount", text: $amountText)
            Picker("Reward", selection: $selectedTier) {
                Text("No reward").tag(Optional<UUID>.none)
                ForEach(tiers) { tier in
                    Text(tier.title).tag(Optional<UUID>.some(tier.id))
                }
            }
            Toggle("Hide supporter name in public credits", isOn: $anonymousValue)
        case .goal:
            TextField("Bonus title", text: $titleText)
            TextField("Funding threshold", text: $amountText)
            HStack {
                TextField("Start", text: $startText)
                Text("to")
                TextField("End", text: $endText)
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch draft.entry {
        case .campaign:
            if let project = model.project(draft.projectID) {
                currencyText = project.currency
                amountText = PodcastCrowdfundingMoney.format(project.target)
            }
        case .tier(let tier):
            titleText = tier.title
            amountText = PodcastCrowdfundingMoney.format(tier.minimum)
            capacityText = String(tier.capacity)
            detailsText = tier.details
        case .pledge(let pledge):
            titleText = pledge.supporter
            amountText = PodcastCrowdfundingMoney.format(pledge.amount)
            selectedTier = pledge.tierID
            anonymousValue = pledge.anonymous
        case .goal(let goal):
            titleText = goal.title
            amountText = PodcastCrowdfundingMoney.format(goal.threshold)
            startText = String(goal.start)
            endText = String(goal.end)
        }
    }

    private func saveEntry() {
        do {
            let amount = try PodcastCrowdfundingMoney.parse(amountText)
            let operation: (inout PodcastCrowdfundingProject) throws -> Void
            switch draft.entry {
            case .campaign:
                let currency = currencyText
                operation = { try $0.configure(currency: currency, target: amount) }
            case .tier(let original):
                guard let capacity = Int(AudioToolText.clean(capacityText)), (0...1000).contains(capacity) else {
                    throw PodcastCrowdfundingError.invalid("Enter a capacity from 0 to 1,000")
                }
                var tier = original
                tier.title = titleText
                tier.minimum = amount
                tier.capacity = capacity
                tier.details = detailsText
                let saved = tier
                operation = { try $0.saveTier(saved) }
            case .pledge(let original):
                var pledge = original
                pledge.supporter = titleText
                pledge.amount = amount
                pledge.tierID = selectedTier
                pledge.anonymous = anonymousValue
                let saved = pledge
                operation = { try $0.savePledge(saved) }
            case .goal(let original):
                var goal = original
                goal.title = titleText
                goal.threshold = amount
                goal.start = try AudioToolText.parse(startText)
                goal.end = try AudioToolText.parse(endText)
                let saved = goal
                operation = { try $0.saveGoal(saved) }
            }
            if model.edit(draft.projectID, operation) {
                close()
            } else {
                failureText = model.errorText ?? "Could not save this entry"
            }
        } catch {
            failureText = error.localizedDescription
        }
    }
}
