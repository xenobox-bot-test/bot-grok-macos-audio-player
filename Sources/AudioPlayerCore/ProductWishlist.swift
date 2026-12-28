import Foundation

public enum ProductMoney {
    public static let maximum = 100_000_000

    public static func parse(_ text: String) throws -> Int {
        let value = AudioToolText.clean(text).replacingOccurrences(of: ",", with: ".")
        let parts = value.components(separatedBy: ".")
        guard (1...2).contains(parts.count), !parts[0].isEmpty, parts[0].count <= 7,
              parts.allSatisfy({ $0.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }),
              let whole = Int(parts[0]) else {
            throw AudioToolError.invalid("Enter a non-negative price with up to two decimal places")
        }
        var fraction = 0
        if parts.count == 2 {
            let digits = parts[1]
            guard (1...2).contains(digits.count), let parsed = Int(digits.count == 1 ? digits + "0" : digits) else {
                throw AudioToolError.invalid("Enter a non-negative price with up to two decimal places")
            }
            fraction = parsed
        }
        let result = whole * 100 + fraction
        guard result <= maximum else {
            throw AudioToolError.invalid("The price cannot exceed 1,000,000")
        }
        return result
    }

    public static func plain(_ cents: Int) -> String {
        let sign = cents < 0 ? "-" : ""
        let value = abs(cents)
        return sign + String(value / 100) + "." + String(format: "%02d", value % 100)
    }

    public static func format(_ cents: Int, currency: String) -> String {
        plain(cents) + " " + currency
    }

    public static func currency(_ text: String) throws -> String {
        let value = AudioToolText.clean(text).uppercased()
        guard value.utf8.count == 3, value.utf8.allSatisfy({ $0 >= 65 && $0 <= 90 }) else {
            throw AudioToolError.invalid("Enter a three-letter currency code such as USD, EUR, or KRW")
        }
        return value
    }
}

public enum ProductWishlistStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case considering
    case wanted
    case purchased
    case dismissed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .considering: return "Considering"
        case .wanted: return "Wanted"
        case .purchased: return "Purchased"
        case .dismissed: return "Dismissed"
        }
    }
}

public enum ProductWishlistPriority: Int, Codable, CaseIterable, Identifiable, Sendable {
    case low = 1
    case normal = 2
    case high = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .low: return "Low"
        case .normal: return "Normal"
        case .high: return "High"
        }
    }
}

public struct ProductPriceRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var cents: Int

    public init(id: UUID = UUID(), date: Date = Date(), cents: Int) {
        self.id = id
        self.date = date
        self.cents = cents
    }
}

public struct ProductWishlistItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var category: String
    public var time: TimeInterval
    public var unitPrice: Int
    public var currency: String
    public var quantity: Int
    public var discount: Int
    public var targetPrice: Int?
    public var status: ProductWishlistStatus
    public var priority: ProductWishlistPriority
    public var note: String
    public var priceHistory: [ProductPriceRecord]

    public init(id: UUID = UUID(), title: String, time: TimeInterval, unitPrice: Int,
                currency: String = "USD", quantity: Int = 1, discount: Int = 0,
                category: String = "", targetPrice: Int? = nil,
                status: ProductWishlistStatus = .considering,
                priority: ProductWishlistPriority = .normal, note: String = "",
                priceHistory: [ProductPriceRecord] = []) {
        self.id = id
        self.title = title
        self.time = time
        self.unitPrice = unitPrice
        self.currency = currency
        self.quantity = quantity
        self.discount = discount
        self.category = category
        self.targetPrice = targetPrice
        self.status = status
        self.priority = priority
        self.note = note
        self.priceHistory = priceHistory
    }

    public var effectiveUnitPrice: Int {
        (unitPrice * (100 - discount) + 50) / 100
    }

    public var total: Int { effectiveUnitPrice * quantity }

    public var reachedTarget: Bool {
        guard let targetPrice else { return false }
        return effectiveUnitPrice <= targetPrice
    }

    public var lowestRecordedPrice: Int? {
        priceHistory.map(\.cents).min()
    }

    public func validate() throws {
        guard try AudioToolText.name(title, label: "product name", limit: 120) == title else {
            throw AudioToolError.invalid("Product names cannot start or end with whitespace")
        }
        guard category.count <= 60, AudioToolText.clean(category) == category,
              note.count <= 1000, AudioToolText.clean(note) == note else {
            throw AudioToolError.invalid("Categories can contain up to 60 characters and notes up to 1000, without surrounding whitespace")
        }
        guard AudioToolText.validTime(time) else {
            throw AudioToolError.invalid("Enter a valid time for the product mention")
        }
        guard (0...ProductMoney.maximum).contains(unitPrice) else {
            throw AudioToolError.invalid("Enter a valid product price")
        }
        guard try ProductMoney.currency(currency) == currency else {
            throw AudioToolError.invalid("Currency codes must use uppercase letters")
        }
        guard (1...99).contains(quantity), (0...100).contains(discount) else {
            throw AudioToolError.invalid("Quantity must be between 1 and 99 and discount between 0 and 100 percent")
        }
        if let targetPrice, !(0...ProductMoney.maximum).contains(targetPrice) {
            throw AudioToolError.invalid("Enter a valid target price")
        }
        guard priceHistory.count <= 50, Set(priceHistory.map(\.id)).count == priceHistory.count else {
            throw AudioToolError.invalid("A product can contain up to 50 price records")
        }
        for record in priceHistory {
            guard (0...ProductMoney.maximum).contains(record.cents),
                  record.date.timeIntervalSinceReferenceDate.isFinite else {
                throw AudioToolError.invalid("A price record is invalid")
            }
        }
    }
}

public struct ProductBudget: Codable, Equatable, Identifiable, Sendable {
    public var currency: String
    public var cents: Int
    public var id: String { currency }

    public init(currency: String, cents: Int) {
        self.currency = currency
        self.cents = cents
    }
}

public struct ProductBudgetSummary: Equatable, Identifiable, Sendable {
    public var currency: String
    public var budget: Int?
    public var purchased: Int
    public var wanted: Int
    public var plannedIDs: [UUID]
    public var deferredIDs: [UUID]
    public var planned: Int

    public var id: String { currency }

    public var remaining: Int? {
        guard let budget else { return nil }
        return budget - purchased - planned
    }
}

public enum ProductPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fullEpisode
    case mentions
    case wantedMentions

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fullEpisode: return "Full Episode"
        case .mentions: return "All Product Mentions"
        case .wantedMentions: return "Wanted Products"
        }
    }
}

public struct ProductWishlistDocument: Codable, Equatable, Sendable {
    public var format = "audio-player-product-wishlist"
    public var version = 1
    public var episodeTitle: String
    public var items: [ProductWishlistItem]
    public var budgets: [ProductBudget]
    public var contextLength: TimeInterval
    public var pauseAtMentions: Bool
}

public struct ProductWishlistProject: AudioProject {
    public static let kindName = "product wishlist"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var items: [ProductWishlistItem] = []
    public var budgets: [ProductBudget] = []
    public var mode = ProductPlaybackMode.fullEpisode
    public var currentItemID: UUID?
    public var position: TimeInterval = 0
    public var contextLength: TimeInterval = 10
    public var pauseAtMentions = true
    public var playbackLimit: TimeInterval?
    public var finished = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var queue: [ProductWishlistItem] {
        switch mode {
        case .fullEpisode: return []
        case .mentions: return items.filter { $0.status != .dismissed }
        case .wantedMentions: return items.filter { $0.status == .wanted }
        }
    }

    public var currentItem: ProductWishlistItem? {
        items.first { $0.id == currentItemID }
    }

    public func context(for item: ProductWishlistItem) -> AudioToolSegment {
        var segment = audio
        let length = min(contextLength, audio.duration)
        var start = max(audio.start, item.time - length / 2)
        var end = min(audio.end, start + length)
        if end - start < length {
            start = max(audio.start, end - length)
        }
        if end <= start { end = audio.end }
        segment.start = start
        segment.end = end
        return segment
    }

    public var currencies: [String] {
        Array(Set(items.map(\.currency) + budgets.map(\.currency))).sorted()
    }

    public var summaries: [ProductBudgetSummary] {
        currencies.map { currency in
            let relevant = items.filter { $0.currency == currency }
            let budget = budgets.first { $0.currency == currency }?.cents
            let purchased = relevant.filter { $0.status == .purchased }.reduce(0) { $0 + $1.total }
            let wantedItems = relevant.filter { $0.status == .wanted }
            let wanted = wantedItems.reduce(0) { $0 + $1.total }
            let ordered = wantedItems.sorted {
                if $0.priority.rawValue != $1.priority.rawValue {
                    return $0.priority.rawValue > $1.priority.rawValue
                }
                if $0.time != $1.time { return $0.time < $1.time }
                return $0.title < $1.title
            }
            var planned = 0
            var plannedIDs: [UUID] = []
            var deferred: [UUID] = []
            for item in ordered {
                if let budget, purchased + planned + item.total > budget {
                    deferred.append(item.id)
                } else {
                    planned += item.total
                    plannedIDs.append(item.id)
                }
            }
            return ProductBudgetSummary(currency: currency, budget: budget, purchased: purchased,
                                        wanted: wanted, plannedIDs: plannedIDs,
                                        deferredIDs: deferred, planned: planned)
        }
    }

    public func filtered(search: String, status: ProductWishlistStatus?, targetOnly: Bool) -> [ProductWishlistItem] {
        let query = AudioToolText.clean(search)
        return items.filter { item in
            if let status, item.status != status { return false }
            if targetOnly && !item.reachedTarget { return false }
            if query.isEmpty { return true }
            return [item.title, item.category, item.note, item.currency].contains {
                $0.localizedCaseInsensitiveContains(query)
            }
        }
    }

    public func validate() throws {
        try audio.validate()
        guard items.count <= 200, Set(items.map(\.id)).count == items.count else {
            throw AudioToolError.invalid("A product wishlist can contain up to 200 products with unique identifiers")
        }
        for (index, item) in items.enumerated() {
            try item.validate()
            guard item.time >= audio.start, item.time < audio.end else {
                throw AudioToolError.invalid("Every product mention must be inside the episode")
            }
            if index > 0 && items[index - 1].time > item.time {
                throw AudioToolError.invalid("Products must be saved in time order")
            }
        }
        guard budgets.count <= 20, Set(budgets.map(\.currency)).count == budgets.count else {
            throw AudioToolError.invalid("Set up to 20 budgets, one for each currency")
        }
        for budget in budgets {
            guard try ProductMoney.currency(budget.currency) == budget.currency,
                  (0...ProductMoney.maximum).contains(budget.cents) else {
                throw AudioToolError.invalid("A budget is invalid")
            }
        }
        guard contextLength.isFinite, contextLength >= 1, contextLength <= 120 else {
            throw AudioToolError.invalid("Product context must last between 1 and 120 seconds")
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if let playbackLimit {
            guard playbackLimit.isFinite, playbackLimit > audio.start, playbackLimit <= audio.end else {
                throw AudioToolError.invalid("The saved stopping point is outside the episode")
            }
        }
        if mode != .fullEpisode {
            if let currentItemID {
                guard let item = queue.first(where: { $0.id == currentItemID }) else {
                    throw AudioToolError.invalid("The current product is not in the playback list")
                }
                let segment = context(for: item)
                guard position >= segment.start, position <= segment.end else {
                    throw AudioToolError.invalid("The saved position is outside the product context")
                }
            } else if !queue.isEmpty {
                throw AudioToolError.invalid("Select a product before saving the wishlist")
            }
        }
    }

    private static func ordered(_ values: [ProductWishlistItem]) -> [ProductWishlistItem] {
        values.enumerated().sorted {
            if $0.element.time != $1.element.time { return $0.element.time < $1.element.time }
            return $0.offset < $1.offset
        }.map(\.element)
    }

    private mutating func change(_ body: (inout ProductWishlistProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.items = Self.ordered(next.items)
        next.budgets.sort { $0.currency < $1.currency }
        try next.validate()
        self = next
    }

    private mutating func reconcile() {
        playbackLimit = nil
        finished = false
        guard mode != .fullEpisode else {
            currentItemID = nil
            return
        }
        let list = queue
        if let currentItemID, let item = list.first(where: { $0.id == currentItemID }) {
            let segment = context(for: item)
            if position < segment.start || position > segment.end {
                position = segment.start
            }
            return
        }
        let target = position
        if let item = list.first(where: { $0.time >= target }) ?? list.first {
            currentItemID = item.id
            position = context(for: item).start
        } else {
            currentItemID = nil
            position = min(audio.end, max(audio.start, position))
        }
    }

    private static func normalized(_ item: ProductWishlistItem) throws -> ProductWishlistItem {
        var value = item
        value.title = try AudioToolText.name(item.title, label: "product name", limit: 120)
        value.category = AudioToolText.clean(item.category)
        value.note = AudioToolText.clean(item.note)
        value.currency = try ProductMoney.currency(item.currency)
        return value
    }

    public mutating func save(_ item: ProductWishlistItem, date: Date = Date()) throws {
        var value = try Self.normalized(item)
        try change { next in
            if let index = next.items.firstIndex(where: { $0.id == value.id }) {
                let old = next.items[index]
                if old.currency != value.currency {
                    value.priceHistory = [ProductPriceRecord(date: date, cents: value.unitPrice)]
                } else if old.unitPrice != value.unitPrice {
                    value.priceHistory = old.priceHistory
                    value.priceHistory.append(ProductPriceRecord(date: date, cents: value.unitPrice))
                    if value.priceHistory.count > 50 {
                        value.priceHistory.removeFirst(value.priceHistory.count - 50)
                    }
                }
                next.items[index] = value
                if next.mode != .fullEpisode && next.currentItemID == value.id && old.time != value.time {
                    next.position = next.context(for: value).start
                }
            } else {
                if value.priceHistory.isEmpty {
                    value.priceHistory = [ProductPriceRecord(date: date, cents: value.unitPrice)]
                }
                next.items.append(value)
            }
            next.items = Self.ordered(next.items)
            next.reconcile()
        }
    }

    public mutating func remove(_ itemID: UUID) throws {
        try change { next in
            guard next.items.contains(where: { $0.id == itemID }) else {
                throw AudioToolError.invalid("This product no longer exists")
            }
            next.items.removeAll { $0.id == itemID }
            if next.currentItemID == itemID { next.currentItemID = nil }
            next.reconcile()
        }
    }

    public mutating func setStatus(_ itemID: UUID, status: ProductWishlistStatus) throws {
        try change { next in
            guard let index = next.items.firstIndex(where: { $0.id == itemID }) else {
                throw AudioToolError.invalid("This product no longer exists")
            }
            next.items[index].status = status
            next.items = Self.ordered(next.items)
            next.reconcile()
        }
    }

    public mutating func recordPrice(_ itemID: UUID, cents: Int, date: Date = Date()) throws {
        guard var item = items.first(where: { $0.id == itemID }) else {
            throw AudioToolError.invalid("This product no longer exists")
        }
        guard (0...ProductMoney.maximum).contains(cents) else {
            throw AudioToolError.invalid("Enter a valid product price")
        }
        if item.unitPrice == cents {
            try change { next in
                guard let index = next.items.firstIndex(where: { $0.id == itemID }) else {
                    throw AudioToolError.invalid("This product no longer exists")
                }
                next.items[index].priceHistory.append(ProductPriceRecord(date: date, cents: cents))
                let count = next.items[index].priceHistory.count
                if count > 50 {
                    next.items[index].priceHistory.removeFirst(count - 50)
                }
            }
            return
        }
        item.unitPrice = cents
        try save(item, date: date)
    }

    public mutating func setBudget(_ cents: Int?, currency: String) throws {
        let code = try ProductMoney.currency(currency)
        try change { next in
            next.budgets.removeAll { $0.currency == code }
            if let cents {
                next.budgets.append(ProductBudget(currency: code, cents: cents))
            }
        }
    }

    public mutating func configure(contextLength: TimeInterval, pauseAtMentions: Bool) throws {
        try change { next in
            next.contextLength = contextLength
            next.pauseAtMentions = pauseAtMentions
            next.reconcile()
        }
    }

    public mutating func setMode(_ value: ProductPlaybackMode) throws {
        try change { next in
            guard next.mode != value else { return }
            next.mode = value
            next.currentItemID = nil
            next.reconcile()
        }
    }

    public mutating func selectItem(_ itemID: UUID) throws {
        try change { next in
            guard let item = next.items.first(where: { $0.id == itemID }) else {
                throw AudioToolError.invalid("This product no longer exists")
            }
            if item.status == .dismissed {
                throw AudioToolError.invalid("Change the product status before playing a dismissed product")
            }
            if next.mode == .fullEpisode || (next.mode == .wantedMentions && item.status != .wanted) {
                next.mode = .mentions
            }
            next.currentItemID = itemID
            next.position = next.context(for: item).start
            next.playbackLimit = nil
            next.finished = false
        }
    }

    public mutating func continueEpisode(from itemID: UUID) throws {
        try change { next in
            guard let item = next.items.first(where: { $0.id == itemID }) else {
                throw AudioToolError.invalid("This product no longer exists")
            }
            next.mode = .fullEpisode
            next.currentItemID = nil
            next.position = item.time
            next.playbackLimit = nil
            next.finished = false
        }
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.items.removeAll { $0.time >= track.duration }
            }
            next.mode = .fullEpisode
            next.position = 0
            next.currentItemID = nil
            next.reconcile()
        }
    }

    private func nextMention(after time: TimeInterval) -> TimeInterval? {
        guard pauseAtMentions else { return nil }
        return items.first {
            $0.status != .dismissed && $0.time > time + 0.000001 && $0.time < audio.end
        }?.time
    }

    private mutating func updateLimit() {
        guard mode == .fullEpisode, let next = nextMention(after: position) else {
            playbackLimit = nil
            return
        }
        playbackLimit = next
    }

    private mutating func restart() {
        finished = false
        playbackLimit = nil
        if mode == .fullEpisode {
            position = audio.start
        } else if let first = queue.first {
            currentItemID = first.id
            position = context(for: first).start
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        if finished { restart() }
        if mode == .fullEpisode {
            if position >= audio.end - 0.001 { position = audio.start }
            updateLimit()
            if let limit = playbackLimit, limit - audio.start < 0.1 {
                playbackLimit = nil
                let later = items.first {
                    $0.status != .dismissed && $0.time >= audio.start + 0.1 && $0.time < audio.end
                }?.time
                playbackLimit = later
            }
            if let limit = playbackLimit, limit <= position {
                playbackLimit = nil
            }
            return
        }
        guard let item = currentItem, queue.contains(where: { $0.id == item.id }) else {
            if mode == .wantedMentions {
                throw AudioToolError.invalid("Mark a product as wanted to listen to wanted products")
            }
            throw AudioToolError.invalid("Add a product before playing product mentions")
        }
        let segment = context(for: item)
        if position >= segment.end - 0.001 {
            position = segment.start
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        if mode == .fullEpisode {
            var segment = audio
            if let playbackLimit, playbackLimit > position {
                segment.end = playbackLimit
            } else if let playbackLimit, playbackLimit == position, playbackLimit - audio.start >= 0.1 {
                segment.end = playbackLimit
            }
            return AudioProjectCursor(segment: segment, position: position)
        }
        guard let item = currentItem else {
            if queue.isEmpty {
                return AudioProjectCursor(segment: audio, position: position)
            }
            throw AudioToolError.invalid("Select a product to play")
        }
        return AudioProjectCursor(segment: context(for: item), position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite else { return }
        if mode == .fullEpisode {
            let upper = playbackLimit ?? audio.end
            position = min(max(upper, audio.start), max(audio.start, time))
        } else if let item = currentItem {
            let segment = context(for: item)
            position = min(segment.end, max(segment.start, time))
        }
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if mode == .fullEpisode {
            if let limit = playbackLimit, limit < audio.end {
                position = limit
                playbackLimit = nil
                let names = items.filter { abs($0.time - limit) < 0.000001 && $0.status != .dismissed }
                    .map(\.title).joined(separator: ", ")
                return .stop("Product mentioned: \(names). Press Play to continue")
            }
            position = audio.end
            playbackLimit = nil
            finished = true
            return .stop("Finished the episode")
        }
        let list = queue
        guard let index = list.firstIndex(where: { $0.id == currentItemID }) else {
            throw AudioToolError.invalid("The current product no longer exists")
        }
        guard index + 1 < list.count else {
            position = context(for: list[index]).end
            finished = true
            return .stop("Finished the product mentions")
        }
        let next = list[index + 1]
        currentItemID = next.id
        position = context(for: next).start
        if pauseAtMentions {
            return .stop("Product mention finished. Press Play to hear the next product")
        }
        return .continuePlaying
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        if mode == .fullEpisode {
            position = time
            finished = false
            updateLimit()
            if let limit = playbackLimit, limit - audio.start < 0.1 {
                playbackLimit = items.first {
                    $0.status != .dismissed && $0.time >= audio.start + 0.1 && $0.time < audio.end
                }?.time
            }
            return
        }
        if let item = currentItem {
            let segment = context(for: item)
            if time >= segment.start && time < segment.end {
                position = time
                finished = false
                return
            }
        }
        guard let item = queue.first(where: {
            let segment = context(for: $0)
            return time >= segment.start && time < segment.end
        }) else {
            throw AudioToolError.invalid("Choose a time near a product mention, or switch to the full episode")
        }
        currentItemID = item.id
        position = time
        finished = false
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        if finished { return .stop }
        guard let cursor = try? playbackCursor() else { return .stop }
        return cursor.segment == segment ? .keep : .restart
    }

    public func documentData() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(ProductWishlistDocument(
            episodeTitle: audio.sourceTitle, items: items, budgets: budgets,
            contextLength: contextLength, pauseAtMentions: pauseAtMentions
        ))
    }

    private mutating func applyImport(_ imported: [ProductWishlistItem], replacing: Bool) throws {
        guard !imported.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any products")
        }
        var values: [ProductWishlistItem] = []
        for item in imported {
            var value = try Self.normalized(item)
            value.id = UUID()
            if value.priceHistory.isEmpty {
                value.priceHistory = [ProductPriceRecord(cents: value.unitPrice)]
            }
            values.append(value)
        }
        items = Self.ordered((replacing ? [] : items) + values)
        mode = .fullEpisode
        currentItemID = nil
        reconcile()
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document: ProductWishlistDocument
        do {
            document = try JSONDecoder().decode(ProductWishlistDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid product wishlist document")
        }
        guard document.format == "audio-player-product-wishlist", document.version == 1 else {
            throw AudioToolError.invalid("This product wishlist format or version is not supported")
        }
        try change { next in
            try next.applyImport(document.items, replacing: replacing)
            if replacing {
                next.budgets = document.budgets
                next.contextLength = document.contextLength
                next.pauseAtMentions = document.pauseAtMentions
            } else {
                for budget in document.budgets where !next.budgets.contains(where: { $0.currency == budget.currency }) {
                    next.budgets.append(budget)
                }
            }
        }
    }

    public static func parseText(_ text: String) throws -> [ProductWishlistItem] {
        var result: [ProductWishlistItem] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        for (index, raw) in lines.enumerated() {
            let line = AudioToolText.clean(raw.replacingOccurrences(of: "\u{FEFF}", with: ""))
            if line.isEmpty { continue }
            do {
                let fields = line.split(separator: "|", maxSplits: 6, omittingEmptySubsequences: false)
                    .map { AudioToolText.clean(String($0)) }
                guard fields.count == 7 else {
                    throw AudioToolError.invalid("Use time | price | currency | quantity | discount | status | product")
                }
                guard let quantity = Int(fields[3]), (1...99).contains(quantity) else {
                    throw AudioToolError.invalid("Quantity must be between 1 and 99")
                }
                guard let discount = Int(fields[4]), (0...100).contains(discount) else {
                    throw AudioToolError.invalid("Discount must be between 0 and 100 percent")
                }
                guard let status = ProductWishlistStatus(rawValue: fields[5].lowercased()) else {
                    throw AudioToolError.invalid("Status must be considering, wanted, purchased, or dismissed")
                }
                let item = ProductWishlistItem(
                    title: try AudioToolText.name(fields[6], label: "product name", limit: 120),
                    time: try AudioToolText.parse(fields[0]),
                    unitPrice: try ProductMoney.parse(fields[1]),
                    currency: try ProductMoney.currency(fields[2]),
                    quantity: quantity, discount: discount, status: status
                )
                try item.validate()
                result.append(item)
            } catch {
                throw AudioToolError.invalid("Line \(index + 1): \(error.localizedDescription)")
            }
        }
        guard !result.isEmpty else {
            throw AudioToolError.invalid("The text does not contain any products")
        }
        return result
    }

    public mutating func importText(_ data: Data, replacing: Bool) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("The text file must use UTF-8")
        }
        let parsed = try Self.parseText(text)
        try change { next in
            try next.applyImport(parsed, replacing: replacing)
        }
    }

    public func textData() -> Data {
        let lines = items.map { item in
            [
                String(item.time), ProductMoney.plain(item.unitPrice), item.currency,
                String(item.quantity), String(item.discount), item.status.rawValue,
                item.title.components(separatedBy: .newlines).joined(separator: " ")
            ].joined(separator: " | ")
        }
        return Data((lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")).utf8)
    }

    public func csvData() -> Data {
        var lines = ["episode,time_seconds,product,category,currency,unit_price,quantity,discount_percent,total,status,priority,note"]
        for item in items {
            lines.append([
                ListenerCSV.field(audio.sourceTitle), String(item.time),
                ListenerCSV.field(item.title), ListenerCSV.field(item.category),
                item.currency, ProductMoney.plain(item.unitPrice), String(item.quantity),
                String(item.discount), ProductMoney.plain(item.total),
                item.status.rawValue, item.priority.title, ListenerCSV.field(item.note)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
