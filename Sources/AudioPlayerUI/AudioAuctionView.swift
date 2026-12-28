import SwiftUI
import AudioPlayerCore

public typealias AudioAuctionModel = AudioProjectModel<AudioAuctionProject>

private struct AudioAuctionDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let lot: AuctionLot
}

struct AudioAuctionView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioAuctionModel
    let close: () -> Void

    @State private var draft: AudioAuctionDraft?
    @State private var bidDraft: AudioAuctionDraft?
    @State private var bidderName = ""
    @State private var bidderBudget = "100"
    @State private var bidderError: String?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Audio Auction",
            introduction: "Run a practice auction for audio clips. Register bidders with credit budgets, set reserves and buy now prices, and settle each lot.",
            close: close,
            make: { try AudioAuctionProject(name: $0, track: $1) }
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
            biddersSection(project)
            Divider()
            lotsSection(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.lots.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            AudioAuctionLotEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $bidDraft) { value in
            AudioAuctionBidEditor(draft: value, model: model, close: { bidDraft = nil })
        }
    }

    private func controls(_ project: AudioAuctionProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Show and play", selection: Binding<AuctionMode>(
                get: { project.mode },
                set: { mode in
                    _ = model.edit(project.id) { try $0.configure(mode: mode, bidder: $0.bidderFilter) }
                }
            )) {
                ForEach(AuctionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("Leading bidder or winner", selection: Binding<UUID?>(
                    get: { project.bidderFilter },
                    set: { bidder in
                        _ = model.edit(project.id) { try $0.configure(mode: $0.mode, bidder: bidder) }
                    }
                )) {
                    Text("All Bidders").tag(UUID?.none)
                    ForEach(project.bidders) { bidder in
                        Text(bidder.name).tag(Optional(bidder.id))
                    }
                }
                Spacer()
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            HStack {
                Text("\(project.lots.filter { $0.status == .sold }.count) of \(project.lots.count) lots sold, \(project.revenue) credits in sales")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Close All Open Lots") {
                    _ = model.edit(project.id) { try $0.closeAllOpenLots() }
                }
                .disabled(!project.lots.contains(where: { $0.status == .open }))
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches these filters", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func biddersSection(_ project: AudioAuctionProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Bidders").font(.headline)
            HStack {
                TextField("Bidder name", text: $bidderName).textFieldStyle(.roundedBorder)
                TextField("Budget in credits", text: $bidderBudget).textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                Button("Add Bidder") {
                    guard let budget = Int(AudioToolText.clean(bidderBudget)) else {
                        bidderError = "Enter the budget as a whole number of credits"
                        return
                    }
                    let name = bidderName
                    if model.edit(project.id, { try $0.addBidder(name: name, budget: budget) }) {
                        bidderName = ""
                        bidderError = nil
                    } else {
                        bidderError = model.errorText ?? "Could not add the bidder"
                    }
                }
                .disabled(project.bidders.count >= 50)
            }
            if let bidderError { Text(bidderError).font(.caption).foregroundColor(.red) }
            if project.bidders.isEmpty {
                Text("Add bidders before placing bids.").foregroundColor(.secondary)
            }
            ForEach(project.bidders) { bidder in
                AudioAuctionBidderRow(project: project, bidder: bidder, model: model)
            }
        }
    }

    private func lotsSection(_ project: AudioAuctionProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Lots").font(.headline)
                Spacer()
                Button("Add Lot") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = AudioAuctionDraft(
                        projectID: project.id,
                        lot: AuctionLot(start: start, end: min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.lots.count >= 100)
            }
            if project.visibleLots.isEmpty {
                Text("No lots to show.").foregroundColor(.secondary)
            }
            ForEach(project.visibleLots) { lot in
                row(lot, project: project)
            }
        }
    }

    private func row(_ lot: AuctionLot, project: AudioAuctionProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(lot.title).font(.headline)
                Text(lot.status.title).font(.caption)
                    .foregroundColor(lot.status == .sold ? .green : .secondary)
                Spacer()
                Text("\(AudioToolText.format(lot.start)) to \(AudioToolText.format(lot.end))")
                    .font(.caption).monospacedDigit()
            }
            if !lot.details.isEmpty {
                Text(lot.details).textSelection(.enabled)
            }
            Text(terms(lot)).font(.caption).foregroundColor(.secondary)
            if let bid = lot.leadingBid {
                HStack {
                    Text("\(lot.status == .sold ? "Winner" : "Highest bid"): \(project.bidderName(bid.bidderID)), \(bid.amount) credits")
                    if bid.amount < lot.reserve {
                        Text("Reserve not met").foregroundColor(.orange)
                    }
                }
            } else {
                Text("No bids yet").foregroundColor(.secondary)
            }
            if !lot.bids.isEmpty {
                DisclosureGroup("Bid History (\(lot.bids.count))") {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(lot.bids.enumerated()), id: \.offset) { _, bid in
                            Text("\(project.bidderName(bid.bidderID)): \(bid.amount) credits")
                                .font(.caption)
                        }
                    }
                }
                .font(.caption)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(lot.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = AudioAuctionDraft(projectID: project.id, lot: lot)
                }
                if lot.status == .open {
                    Button("Place Bid…") {
                        bidDraft = AudioAuctionDraft(projectID: project.id, lot: lot)
                    }
                    .disabled(project.bidders.isEmpty || lot.bids.count >= 100)
                    Button("Close Lot") {
                        _ = model.edit(project.id) { try $0.closeLot(lot.id) }
                    }
                    Menu("More") {
                        Button("Retract Last Bid") {
                            _ = model.edit(project.id) { try $0.retractLastBid(lot.id) }
                        }
                        .disabled(lot.bids.isEmpty)
                        Button("Withdraw Lot") {
                            _ = model.edit(project.id) { try $0.withdraw(lot.id) }
                        }
                    }
                    .fixedSize()
                }
                if lot.status == .unsold || lot.status == .withdrawn {
                    Button("Relist") {
                        _ = model.edit(project.id) { try $0.relist(lot.id) }
                    }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(lot.id) }
                }
                .disabled(lot.status == .sold)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func terms(_ lot: AuctionLot) -> String {
        var parts = [
            "Starting bid \(lot.startingBid)",
            "Increase \(lot.increment)",
            "Reserve \(lot.reserve)"
        ]
        if let buyNow = lot.buyNow { parts.append("Buy now \(buyNow)") }
        return parts.joined(separator: ", ")
    }
}

private struct AudioAuctionBidderRow: View {
    let project: AudioAuctionProject
    let bidder: AuctionBidder
    @ObservedObject var model: AudioAuctionModel

    @State private var budget: String
    @State private var error: String?

    init(project: AudioAuctionProject, bidder: AuctionBidder, model: AudioAuctionModel) {
        self.project = project
        self.bidder = bidder
        self.model = model
        _budget = State(initialValue: String(bidder.budget))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(bidder.name).bold()
                Text("\(project.available(for: bidder.id)) available, \(project.committed(for: bidder.id, status: .open)) held, \(project.committed(for: bidder.id, status: .sold)) spent")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                TextField("Budget", text: $budget).textFieldStyle(.roundedBorder).frame(width: 90)
                Button("Set Budget") {
                    guard let value = Int(AudioToolText.clean(budget)) else {
                        error = "Enter the budget as a whole number of credits"
                        return
                    }
                    if model.edit(project.id, { try $0.setBudget(value, for: bidder.id) }) {
                        error = nil
                    } else {
                        error = model.errorText ?? "Could not change the budget"
                    }
                }
                .disabled(AudioToolText.clean(budget) == String(bidder.budget))
                Button("Remove") {
                    _ = model.edit(project.id) { try $0.removeBidder(bidder.id) }
                }
                .disabled(project.lots.contains(where: { lot in
                    lot.bids.contains(where: { $0.bidderID == bidder.id })
                }))
            }
            if let error { Text(error).font(.caption).foregroundColor(.red) }
        }
        .onChange(of: bidder.budget) { budget = String($0) }
    }
}

private struct AudioAuctionLotEditor: View {
    let draft: AudioAuctionDraft
    @ObservedObject var model: AudioAuctionModel
    let close: () -> Void

    @State private var lot: AuctionLot
    @State private var start: String
    @State private var end: String
    @State private var startingBid: String
    @State private var increment: String
    @State private var reserve: String
    @State private var buyNow: String
    @State private var error: String?

    init(draft: AudioAuctionDraft, model: AudioAuctionModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        let lot = draft.lot
        _lot = State(initialValue: lot)
        _start = State(initialValue: String(lot.start))
        _end = State(initialValue: String(lot.end))
        _startingBid = State(initialValue: String(lot.startingBid))
        _increment = State(initialValue: String(lot.increment))
        _reserve = State(initialValue: String(lot.reserve))
        _buyNow = State(initialValue: lot.buyNow.map { String($0) } ?? "")
    }

    private var locked: Bool {
        !draft.lot.bids.isEmpty || draft.lot.status != .open
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Auction Lot").font(.title2).bold()
            Group {
                TextField("Lot title", text: $lot.title).textFieldStyle(.roundedBorder)
                HStack {
                    TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                    Text("to")
                    TextField("End", text: $end).textFieldStyle(.roundedBorder)
                }
                HStack {
                    field("Starting bid", text: $startingBid)
                    field("Minimum increase", text: $increment)
                }
                HStack {
                    field("Reserve", text: $reserve)
                    field("Buy now, optional", text: $buyNow)
                }
            }
            .disabled(locked)
            if locked {
                Text("Bidding has started or this lot is closed. Only the description can change.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Text("Description")
            TextEditor(text: $lot.details).frame(minHeight: 80)
                .border(Color.secondary.opacity(0.3))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption)
            TextField(title, text: text).textFieldStyle(.roundedBorder)
        }
    }

    private func number(_ text: String, label: String) throws -> Int {
        guard let value = Int(AudioToolText.clean(text)) else {
            throw AudioToolError.invalid("Enter the \(label) as a whole number of credits")
        }
        return value
    }

    private func save() {
        do {
            var value = lot
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            value.startingBid = try number(startingBid, label: "starting bid")
            value.increment = try number(increment, label: "minimum increase")
            value.reserve = try number(reserve, label: "reserve")
            let buy = AudioToolText.clean(buyNow)
            value.buyNow = buy.isEmpty ? nil : try number(buy, label: "buy now price")
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the auction lot"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct AudioAuctionBidEditor: View {
    let draft: AudioAuctionDraft
    @ObservedObject var model: AudioAuctionModel
    let close: () -> Void

    @State private var bidderID: UUID?
    @State private var amount: String
    @State private var error: String?

    init(draft: AudioAuctionDraft, model: AudioAuctionModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        let lot = draft.lot
        let project = model.project(draft.projectID)
        let eligible = project?.bidders.first(where: { $0.id != lot.leadingBid?.bidderID })
        _bidderID = State(initialValue: eligible?.id)
        let suggested = min(lot.minimumBid, lot.buyNow ?? lot.minimumBid)
        _amount = State(initialValue: String(suggested))
    }

    var body: some View {
        let project = model.project(draft.projectID)
        let lot = project?.lots.first(where: { $0.id == draft.lot.id }) ?? draft.lot
        VStack(alignment: .leading, spacing: 12) {
            Text("Place Bid").font(.title2).bold()
            Text(lot.title).foregroundColor(.secondary)
            if let project {
                Picker("Bidder", selection: $bidderID) {
                    Text("Choose a bidder").tag(UUID?.none)
                    ForEach(project.bidders) { bidder in
                        Text("\(bidder.name), \(project.available(for: bidder.id)) credits available")
                            .tag(Optional(bidder.id))
                    }
                }
            }
            TextField("Bid in credits", text: $amount).textFieldStyle(.roundedBorder)
            Text("Minimum bid: \(lot.minimumBid) credits").font(.caption).foregroundColor(.secondary)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                if let buyNow = lot.buyNow {
                    Button("Buy Now for \(buyNow)") { submit(buyNow) }
                        .disabled(bidderID == nil)
                }
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Place Bid") {
                    guard let value = Int(AudioToolText.clean(amount)) else {
                        error = "Enter the bid as a whole number of credits"
                        return
                    }
                    submit(value)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(bidderID == nil)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func submit(_ value: Int) {
        guard let bidderID else {
            error = "Choose a registered bidder"
            return
        }
        if model.edit(draft.projectID, {
            try $0.placeBid(draft.lot.id, bidder: bidderID, amount: value)
        }) {
            close()
        } else {
            error = model.errorText ?? "Could not place the bid"
        }
    }
}
