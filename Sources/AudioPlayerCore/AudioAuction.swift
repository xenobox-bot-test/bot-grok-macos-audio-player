import Foundation

public enum AuctionLotStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case open
    case sold
    case unsold
    case withdrawn

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .open: return "Open"
        case .sold: return "Sold"
        case .unsold: return "Unsold"
        case .withdrawn: return "Withdrawn"
        }
    }
}

public enum AuctionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case open
    case sold
    case unsold
    case entireEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Lots"
        case .open: return "Open"
        case .sold: return "Sold"
        case .unsold: return "Unsold or Withdrawn"
        case .entireEpisode: return "Entire Episode"
        }
    }
}

public struct AuctionBidder: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var budget: Int

    public init(id: UUID = UUID(), name: String, budget: Int) {
        self.id = id
        self.name = name
        self.budget = budget
    }
}

public struct AuctionBid: Codable, Equatable, Sendable {
    public var bidderID: UUID
    public var amount: Int

    public init(bidderID: UUID, amount: Int) {
        self.bidderID = bidderID
        self.amount = amount
    }
}

public struct AuctionLot: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var details: String
    public var startingBid: Int
    public var increment: Int
    public var reserve: Int
    public var buyNow: Int?
    public var bids: [AuctionBid]
    public var status: AuctionLotStatus

    public init(id: UUID = UUID(), title: String = "", start: TimeInterval = 0,
                end: TimeInterval = 5, details: String = "", startingBid: Int = 10,
                increment: Int = 5, reserve: Int = 10, buyNow: Int? = nil,
                bids: [AuctionBid] = [], status: AuctionLotStatus = .open) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.details = details
        self.startingBid = startingBid
        self.increment = increment
        self.reserve = reserve
        self.buyNow = buyNow
        self.bids = bids
        self.status = status
    }

    public var leadingBid: AuctionBid? { bids.last }

    public var minimumBid: Int {
        if let leadingBid { return leadingBid.amount + increment }
        return startingBid
    }

    public var holdsFunds: Bool {
        status == .open || status == .sold
    }

    public func cleaned() -> AuctionLot {
        var value = self
        value.title = AudioToolText.clean(title)
        value.details = AudioToolText.clean(details)
        return value
    }

    public func validate(audio: AudioToolSegment, bidders: [AuctionBidder]) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "lot title", limit: 200)
        try ListenerEntryValidation.note(details, limit: 2000)
        let limit = 1...1_000_000
        guard limit.contains(startingBid), limit.contains(increment), limit.contains(reserve),
              reserve >= startingBid else {
            throw AudioToolError.invalid("Use whole credits from 1 to 1000000, with a reserve no lower than the starting bid")
        }
        if let buyNow {
            guard limit.contains(buyNow), buyNow >= reserve else {
                throw AudioToolError.invalid("The buy now price must be at least the reserve and no more than 1000000")
            }
        }
        guard bids.count <= 100 else {
            throw AudioToolError.invalid("A lot can have up to 100 bids")
        }
        let bidderIDs = Set(bidders.map { $0.id })
        for (index, bid) in bids.enumerated() {
            guard bidderIDs.contains(bid.bidderID) else {
                throw AudioToolError.invalid("A bid refers to a bidder who is not registered")
            }
            guard limit.contains(bid.amount), bid.amount >= startingBid else {
                throw AudioToolError.invalid("Each bid must meet the starting bid and cannot exceed 1000000")
            }
            if index > 0 {
                let previous = bids[index - 1]
                guard previous.bidderID != bid.bidderID else {
                    throw AudioToolError.invalid("The leading bidder cannot bid against themselves")
                }
                let isBuyNow = buyNow == bid.amount
                guard bid.amount >= previous.amount + increment || (isBuyNow && bid.amount > previous.amount) else {
                    throw AudioToolError.invalid("Each new bid must meet the minimum increase")
                }
            }
            if let buyNow {
                guard bid.amount <= buyNow else {
                    throw AudioToolError.invalid("A bid cannot exceed the buy now price")
                }
                if bid.amount == buyNow {
                    guard index == bids.count - 1, status == .sold else {
                        throw AudioToolError.invalid("A buy now bid must close the lot as sold")
                    }
                }
            }
        }
        if status == .sold {
            guard let leadingBid, leadingBid.amount >= reserve else {
                throw AudioToolError.invalid("A sold lot must have a bid that meets its reserve")
            }
        }
        if status == .unsold, let leadingBid, leadingBid.amount >= reserve {
            throw AudioToolError.invalid("A lot whose leading bid meets the reserve cannot be unsold")
        }
    }
}

public struct AuctionDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var bidders: [AuctionBidder]
    public var lots: [AuctionLot]
}

public struct AudioAuctionProject: AudioProject {
    public static let kindName = "audio auction"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var bidders: [AuctionBidder] = []
    public var lots: [AuctionLot] = []
    public var mode = AuctionMode.all
    public var bidderFilter: UUID?
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard bidders.count <= 50,
              Set(bidders.map { $0.id }).count == bidders.count,
              Set(bidders.map { $0.name.lowercased() }).count == bidders.count else {
            throw AudioToolError.invalid("Register up to 50 bidders with different names")
        }
        guard lots.count <= 100, Set(lots.map { $0.id }).count == lots.count else {
            throw AudioToolError.invalid("Save up to 100 lots with unique identifiers")
        }
        for lot in lots {
            try lot.validate(audio: audio, bidders: bidders)
        }
        for index in lots.indices.dropFirst() {
            guard lots[index - 1].start <= lots[index].start else {
                throw AudioToolError.invalid("Auction lots must be in time order")
            }
        }
        for bidder in bidders {
            try ListenerEntryValidation.text(bidder.name, label: "bidder", limit: 100)
            guard (1...10_000_000).contains(bidder.budget) else {
                throw AudioToolError.invalid("A bidder's budget must be between 1 and 10000000 credits")
            }
            guard available(for: bidder.id) >= 0 else {
                throw AudioToolError.invalid("\(bidder.name) does not have enough credits for these bids")
            }
        }
        if let bidderFilter, !bidders.contains(where: { $0.id == bidderFilter }) {
            throw AudioToolError.invalid("The filtered bidder is no longer registered")
        }
    }

    public func committed(for bidderID: UUID, status: AuctionLotStatus) -> Int {
        lots.reduce(0) { total, lot in
            guard lot.status == status, let bid = lot.leadingBid, bid.bidderID == bidderID else {
                return total
            }
            return total + bid.amount
        }
    }

    public func available(for bidderID: UUID) -> Int {
        guard let bidder = bidders.first(where: { $0.id == bidderID }) else { return 0 }
        return bidder.budget - committed(for: bidderID, status: .open) - committed(for: bidderID, status: .sold)
    }

    public func bidderName(_ bidderID: UUID) -> String {
        bidders.first(where: { $0.id == bidderID })?.name ?? "Unknown bidder"
    }

    public var revenue: Int {
        lots.reduce(0) { total, lot in
            lot.status == .sold ? total + (lot.leadingBid?.amount ?? 0) : total
        }
    }

    public var visibleLots: [AuctionLot] {
        lots.filter { lot in
            if let bidderFilter {
                guard lot.holdsFunds, lot.leadingBid?.bidderID == bidderFilter else { return false }
            }
            switch mode {
            case .all, .entireEpisode: return true
            case .open: return lot.status == .open
            case .sold: return lot.status == .sold
            case .unsold: return lot.status == .unsold || lot.status == .withdrawn
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        if mode == .entireEpisode { return [audio] }
        return ListenerTimelinePlayback.merged(
            audio: audio, ranges: visibleLots.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout AudioAuctionProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.lots = next.lots.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of lotID: UUID) throws -> Int {
        guard let index = lots.firstIndex(where: { $0.id == lotID }) else {
            throw AudioToolError.invalid("This auction lot no longer exists")
        }
        return index
    }

    public mutating func addBidder(name: String, budget: Int) throws {
        let bidder = AuctionBidder(
            name: try AudioToolText.name(name, label: "bidder", limit: 100), budget: budget
        )
        guard !bidders.contains(where: { $0.name.lowercased() == bidder.name.lowercased() }) else {
            throw AudioToolError.invalid("A bidder with this name is already registered")
        }
        try change { $0.bidders.append(bidder) }
    }

    public mutating func setBudget(_ budget: Int, for bidderID: UUID) throws {
        guard let index = bidders.firstIndex(where: { $0.id == bidderID }) else {
            throw AudioToolError.invalid("This bidder is no longer registered")
        }
        try change { $0.bidders[index].budget = budget }
    }

    public mutating func removeBidder(_ bidderID: UUID) throws {
        guard bidders.contains(where: { $0.id == bidderID }) else {
            throw AudioToolError.invalid("This bidder is no longer registered")
        }
        guard !lots.contains(where: { lot in lot.bids.contains(where: { $0.bidderID == bidderID }) }) else {
            throw AudioToolError.invalid("This bidder has bids in the auction and cannot be removed")
        }
        try change { next in
            next.bidders.removeAll { $0.id == bidderID }
            if next.bidderFilter == bidderID { next.bidderFilter = nil }
        }
    }

    public mutating func save(_ lot: AuctionLot) throws {
        let value = lot.cleaned()
        try change { next in
            if let index = next.lots.firstIndex(where: { $0.id == value.id }) {
                let old = next.lots[index]
                var updated = value
                updated.bids = old.bids
                updated.status = old.status
                if !old.bids.isEmpty || old.status != .open {
                    guard old.title == value.title, old.start == value.start, old.end == value.end,
                          old.startingBid == value.startingBid, old.increment == value.increment,
                          old.reserve == value.reserve, old.buyNow == value.buyNow else {
                        throw AudioToolError.invalid("Only the description can change after bidding starts or the lot closes")
                    }
                }
                next.lots[index] = updated
            } else {
                var added = value
                added.bids = []
                added.status = .open
                next.lots.append(added)
            }
        }
    }

    public mutating func remove(_ lotID: UUID) throws {
        let index = try index(of: lotID)
        guard lots[index].status != .sold else {
            throw AudioToolError.invalid("A sold lot cannot be deleted")
        }
        try change { $0.lots.remove(at: index) }
    }

    public mutating func placeBid(_ lotID: UUID, bidder bidderID: UUID, amount: Int) throws {
        let index = try index(of: lotID)
        let lot = lots[index]
        guard lot.status == .open else {
            throw AudioToolError.invalid("This lot is no longer open for bidding")
        }
        guard bidders.contains(where: { $0.id == bidderID }) else {
            throw AudioToolError.invalid("Choose a registered bidder")
        }
        guard lot.leadingBid?.bidderID != bidderID else {
            throw AudioToolError.invalid("This bidder is already leading")
        }
        guard (1...1_000_000).contains(amount) else {
            throw AudioToolError.invalid("Enter a bid between 1 and 1000000 credits")
        }
        let isBuyNow = lot.buyNow == amount
        if isBuyNow {
            guard amount > (lot.leadingBid?.amount ?? 0) else {
                throw AudioToolError.invalid("The buy now price must be higher than the leading bid")
            }
        } else {
            guard amount >= lot.minimumBid else {
                if let buyNow = lot.buyNow, lot.minimumBid > buyNow {
                    throw AudioToolError.invalid("The only remaining bid is the buy now price of \(buyNow)")
                }
                throw AudioToolError.invalid("The minimum bid is \(lot.minimumBid) credits")
            }
        }
        if let buyNow = lot.buyNow, amount > buyNow {
            throw AudioToolError.invalid("A bid cannot exceed the buy now price of \(buyNow)")
        }
        guard available(for: bidderID) >= amount else {
            throw AudioToolError.invalid("\(bidderName(bidderID)) has only \(available(for: bidderID)) credits available")
        }
        try change { next in
            next.lots[index].bids.append(AuctionBid(bidderID: bidderID, amount: amount))
            if isBuyNow { next.lots[index].status = .sold }
        }
    }

    public mutating func retractLastBid(_ lotID: UUID) throws {
        let index = try index(of: lotID)
        guard lots[index].status == .open, !lots[index].bids.isEmpty else {
            throw AudioToolError.invalid("Only bids on an open lot can be retracted")
        }
        try change { $0.lots[index].bids.removeLast() }
    }

    public mutating func closeLot(_ lotID: UUID) throws {
        let index = try index(of: lotID)
        guard lots[index].status == .open else {
            throw AudioToolError.invalid("This lot is already closed")
        }
        try change { next in
            let lot = next.lots[index]
            if let bid = lot.leadingBid, bid.amount >= lot.reserve {
                next.lots[index].status = .sold
            } else {
                next.lots[index].status = .unsold
            }
        }
    }

    public mutating func closeAllOpenLots() throws {
        guard lots.contains(where: { $0.status == .open }) else {
            throw AudioToolError.invalid("There are no open lots")
        }
        try change { next in
            for index in next.lots.indices where next.lots[index].status == .open {
                let lot = next.lots[index]
                if let bid = lot.leadingBid, bid.amount >= lot.reserve {
                    next.lots[index].status = .sold
                } else {
                    next.lots[index].status = .unsold
                }
            }
        }
    }

    public mutating func withdraw(_ lotID: UUID) throws {
        let index = try index(of: lotID)
        guard lots[index].status == .open else {
            throw AudioToolError.invalid("Only an open lot can be withdrawn")
        }
        try change { $0.lots[index].status = .withdrawn }
    }

    public mutating func relist(_ lotID: UUID) throws {
        let index = try index(of: lotID)
        guard lots[index].status == .unsold || lots[index].status == .withdrawn else {
            throw AudioToolError.invalid("Only unsold or withdrawn lots can be relisted")
        }
        try change { next in
            next.lots[index].status = .open
            next.lots[index].bids = []
        }
    }

    public mutating func configure(mode: AuctionMode, bidder: UUID?) throws {
        try change { next in
            let changed = next.mode != mode || next.bidderFilter != bidder
            next.mode = mode
            next.bidderFilter = bidder
            if changed { next.restart() }
        }
    }

    public mutating func select(_ lotID: UUID) throws {
        let lot = lots[try index(of: lotID)]
        if mode != .entireEpisode && !visibleLots.contains(where: { $0.id == lotID }) {
            throw AudioToolError.invalid("This lot is hidden by the current filters")
        }
        try seekPlayback(to: lot.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = next.lots.filter { $0.end > next.audio.end }
                guard !removed.contains(where: { $0.status == .sold }) else {
                    throw AudioToolError.invalid("The replacement audio would remove a sold lot")
                }
                next.lots.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no auction lots available with these filters")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the auction lots")
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        try timeline.seek(to: position, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(AuctionDocument(
            format: "audio-player-audio-auction", version: 1, bidders: bidders, lots: lots
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(AuctionDocument.self, from: data)
        guard document.format == "audio-player-audio-auction", document.version == 1 else {
            throw AudioToolError.invalid("This audio auction format or version is not supported")
        }
        var imported = self
        imported.bidders = document.bidders.map {
            AuctionBidder(id: $0.id, name: AudioToolText.clean($0.name), budget: $0.budget)
        }
        imported.lots = document.lots.map { $0.cleaned() }.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        imported.bidderFilter = nil
        try imported.validate()

        let replaceAll = replacing || (lots.isEmpty && bidders.isEmpty)
        var resultBidders = replaceAll ? [] : bidders
        var mapping: [UUID: UUID] = [:]
        for bidder in imported.bidders {
            if let existing = resultBidders.first(where: { $0.name.lowercased() == bidder.name.lowercased() }) {
                guard existing.budget == bidder.budget else {
                    throw AudioToolError.invalid("\(bidder.name) has a different budget in the imported auction")
                }
                mapping[bidder.id] = existing.id
            } else {
                var added = bidder
                added.id = UUID()
                resultBidders.append(added)
                mapping[bidder.id] = added.id
            }
        }
        let resultLots = try imported.lots.map { lot -> AuctionLot in
            var value = lot
            value.id = UUID()
            value.bids = try lot.bids.map { bid in
                guard let bidderID = mapping[bid.bidderID] else {
                    throw AudioToolError.invalid("A bid refers to a bidder who is not registered")
                }
                return AuctionBid(bidderID: bidderID, amount: bid.amount)
            }
            return value
        }
        try change { next in
            next.bidders = resultBidders
            next.lots = (replaceAll ? [] : next.lots) + resultLots
            if replaceAll { next.bidderFilter = nil }
        }
    }

    public func csvData() -> Data {
        var rows = ["title,start_seconds,end_seconds,status,starting_bid,reserve,buy_now,bids,leading_bidder,leading_bid,details"]
        for lot in lots {
            rows.append([
                ListenerCSV.field(lot.title),
                String(lot.start),
                String(lot.end),
                ListenerCSV.field(lot.status.title),
                String(lot.startingBid),
                String(lot.reserve),
                lot.buyNow.map { String($0) } ?? "",
                String(lot.bids.count),
                ListenerCSV.field(lot.leadingBid.map { bidderName($0.bidderID) } ?? ""),
                lot.leadingBid.map { String($0.amount) } ?? "",
                ListenerCSV.field(lot.details)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

