import Foundation

public enum PodcastRightsMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case clearedEpisode
    case blocked
    case allAssets

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .clearedEpisode: return "Cleared Episode"
        case .blocked: return "Blocked Assets"
        case .allAssets: return "All Assets"
        }
    }
}

public enum PodcastRightsKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case music
    case archive
    case guestVoice
    case soundEffect

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .music: return "Music"
        case .archive: return "Archival Recording"
        case .guestVoice: return "Guest Voice"
        case .soundEffect: return "Sound Effect"
        }
    }
}

public enum PodcastRightsStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case pending
    case granted
    case denied

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pending: return "Pending"
        case .granted: return "Granted"
        case .denied: return "Denied"
        }
    }
}

public enum PodcastRightsDay {
    public static func parse(_ text: String) throws -> String {
        let value = AudioToolText.clean(text)
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1900...9999).contains(year), (1...12).contains(month) else {
            throw AudioToolError.invalid("Enter a date as YYYY-MM-DD")
        }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard day >= 1, day <= days[month - 1] else {
            throw AudioToolError.invalid("Enter a valid calendar date")
        }
        return value
    }

    public static func today(_ date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2000, parts.month ?? 1, parts.day ?? 1)
    }
}

public enum PodcastRightsTerritory {
    public static func parse(_ text: String) throws -> [String] {
        let values = text.split(separator: ",", omittingEmptySubsequences: false)
            .map { AudioToolText.clean(String($0)).uppercased() }
        let result = Array(Set(values)).sorted()
        try validate(result)
        return result
    }

    public static func validate(_ values: [String]) throws {
        guard !values.isEmpty, values.count <= 50, values == Array(Set(values)).sorted() else {
            throw AudioToolError.invalid("Enter 1 to 50 unique two-letter country codes, or WW for worldwide")
        }
        for value in values {
            guard value.utf8.count == 2, value.utf8.allSatisfy({ $0 >= 65 && $0 <= 90 }) else {
                throw AudioToolError.invalid("Use two-letter country codes separated by commas, or WW for worldwide")
            }
        }
        if values.contains("WW") && values.count != 1 {
            throw AudioToolError.invalid("Use WW by itself for worldwide distribution")
        }
    }
}

public struct PodcastRightsAsset: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var kind: PodcastRightsKind
    public var start: TimeInterval
    public var end: TimeInterval
    public var holder: String
    public var status: PodcastRightsStatus
    public var territories: [String]
    public var allowsCommercial: Bool
    public var expires: String?
    public var requiresAttribution: Bool
    public var attribution: String
    public var feeCents: Int
    public var notes: String

    public init(id: UUID = UUID(), title: String = "", kind: PodcastRightsKind = .music,
                start: TimeInterval = 0, end: TimeInterval = 5, holder: String = "",
                status: PodcastRightsStatus = .pending, territories: [String] = ["WW"],
                allowsCommercial: Bool = false, expires: String? = nil,
                requiresAttribution: Bool = false, attribution: String = "",
                feeCents: Int = 0, notes: String = "") {
        self.id = id
        self.title = title
        self.kind = kind
        self.start = start
        self.end = end
        self.holder = holder
        self.status = status
        self.territories = territories
        self.allowsCommercial = allowsCommercial
        self.expires = expires
        self.requiresAttribution = requiresAttribution
        self.attribution = attribution
        self.feeCents = feeCents
        self.notes = notes
    }

    public func cleaned() -> PodcastRightsAsset {
        var value = self
        value.title = AudioToolText.clean(title)
        value.holder = AudioToolText.clean(holder)
        value.attribution = AudioToolText.clean(attribution)
        value.notes = AudioToolText.clean(notes)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "asset title", limit: 200)
        try ListenerEntryValidation.note(holder, limit: 200)
        try ListenerEntryValidation.note(attribution, limit: 500)
        try ListenerEntryValidation.note(notes, limit: 2000)
        try PodcastRightsTerritory.validate(territories)
        if let expires {
            guard try PodcastRightsDay.parse(expires) == expires else {
                throw AudioToolError.invalid("Enter the expiration date as YYYY-MM-DD")
            }
        }
        guard (0...100_000_000).contains(feeCents) else {
            throw AudioToolError.invalid("The license fee must be between 0 and 1,000,000")
        }
        if status == .granted && holder.isEmpty {
            throw AudioToolError.invalid("Enter the rights holder before granting permission")
        }
    }

    public static func money(_ cents: Int) -> String {
        String(format: "%d.%02d", cents / 100, cents % 100)
    }

    public static func parseMoney(_ text: String) throws -> Int {
        let value = AudioToolText.clean(text)
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), !parts[0].isEmpty, parts[0].count <= 7,
              parts.allSatisfy({ $0.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }),
              let whole = Int(parts[0]) else {
            throw AudioToolError.invalid("Enter an amount such as 25 or 25.50")
        }
        var fraction = 0
        if parts.count == 2 {
            guard (1...2).contains(parts[1].count), let number = Int(parts[1]) else {
                throw AudioToolError.invalid("Enter no more than two decimal places")
            }
            fraction = parts[1].count == 1 ? number * 10 : number
        }
        let result = whole * 100 + fraction
        guard result <= 100_000_000 else {
            throw AudioToolError.invalid("The amount cannot exceed 1,000,000")
        }
        return result
    }
}

public struct PodcastRightsDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var assets: [PodcastRightsAsset]
}

public struct PodcastRightsProject: AudioProject {
    public static let kindName = "podcast rights clearance"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var assets: [PodcastRightsAsset] = []
    public var mode = PodcastRightsMode.clearedEpisode
    public var territories = ["WW"]
    public var commercial = false
    public var releaseDay: String
    public var budgetCents = 0
    public var signedOffBy: String?
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack, releaseDay: String = PodcastRightsDay.today()) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        self.releaseDay = try PodcastRightsDay.parse(releaseDay)
        try validate()
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        try PodcastRightsTerritory.validate(territories)
        guard try PodcastRightsDay.parse(releaseDay) == releaseDay else {
            throw AudioToolError.invalid("Enter the release date as YYYY-MM-DD")
        }
        guard (0...100_000_000).contains(budgetCents) else {
            throw AudioToolError.invalid("The budget must be between 0 and 1,000,000")
        }
        guard assets.count <= 200, Set(assets.map { $0.id }).count == assets.count else {
            throw AudioToolError.invalid("Save up to 200 rights entries with unique identifiers")
        }
        for asset in assets { try asset.validate(audio: audio) }
        for index in assets.indices.dropFirst() {
            guard assets[index - 1].start <= assets[index].start else {
                throw AudioToolError.invalid("Rights entries must be in time order")
            }
        }
        if let signedOffBy {
            try ListenerEntryValidation.text(signedOffBy, label: "reviewer", limit: 100)
            guard blockedAssets.isEmpty, !isOverBudget else {
                throw AudioToolError.invalid("Resolve blocked assets and budget overruns before signing off")
            }
        }
    }

    public func issues(for asset: PodcastRightsAsset) -> [String] {
        var result: [String] = []
        switch asset.status {
        case .pending: result.append("Permission is pending")
        case .denied: result.append("Permission was denied")
        case .granted: break
        }
        if let expires = asset.expires, expires < releaseDay {
            result.append("License expires before the release date")
        }
        if commercial && !asset.allowsCommercial {
            result.append("Commercial use is not allowed")
        }
        if !asset.territories.contains("WW") {
            let missing = territories.filter { !asset.territories.contains($0) }
            if !missing.isEmpty {
                result.append("Not licensed for " + missing.joined(separator: ", "))
            }
        }
        if asset.requiresAttribution && asset.attribution.isEmpty {
            result.append("Required attribution is missing")
        }
        return result
    }

    public var blockedAssets: [PodcastRightsAsset] { assets.filter { !issues(for: $0).isEmpty } }
    public var totalFeeCents: Int { assets.reduce(0) { $0 + $1.feeCents } }
    public var isOverBudget: Bool { totalFeeCents > budgetCents }

    public var credits: [String] {
        var result: [String] = []
        for asset in assets where issues(for: asset).isEmpty && !asset.attribution.isEmpty {
            if !result.contains(asset.attribution) { result.append(asset.attribution) }
        }
        return result
    }

    public var playbackSegments: [AudioToolSegment] {
        switch mode {
        case .clearedEpisode:
            return ListenerTimelinePlayback.complement(
                audio: audio, excluding: blockedAssets.map { ListenerTimeRange($0.start, $0.end) }
            )
        case .blocked:
            return ListenerTimelinePlayback.merged(
                audio: audio, ranges: blockedAssets.map { ListenerTimeRange($0.start, $0.end) }
            )
        case .allAssets:
            return ListenerTimelinePlayback.merged(
                audio: audio, ranges: assets.map { ListenerTimeRange($0.start, $0.end) }
            )
        }
    }

    private mutating func change(invalidatesSignoff: Bool = true,
                                 _ body: (inout PodcastRightsProject) throws -> Void) throws {
        var next = self
        try body(&next)
        if invalidatesSignoff && next.signedOffBy == signedOffBy {
            next.signedOffBy = nil
        }
        next.assets = next.assets.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of assetID: UUID) throws -> Int {
        guard let index = assets.firstIndex(where: { $0.id == assetID }) else {
            throw AudioToolError.invalid("This rights entry no longer exists")
        }
        return index
    }

    public mutating func save(_ asset: PodcastRightsAsset) throws {
        let value = asset.cleaned()
        try change { next in
            if let index = next.assets.firstIndex(where: { $0.id == value.id }) {
                var updated = value
                let old = next.assets[index]
                if old.start != value.start || old.end != value.end || old.holder != value.holder ||
                    old.kind != value.kind {
                    updated.status = .pending
                }
                next.assets[index] = updated
            } else {
                next.assets.append(value)
            }
        }
    }

    public mutating func remove(_ assetID: UUID) throws {
        let index = try index(of: assetID)
        try change { $0.assets.remove(at: index) }
    }

    public mutating func setStatus(_ status: PodcastRightsStatus, for assetID: UUID) throws {
        let index = try index(of: assetID)
        try change { $0.assets[index].status = status }
    }

    public mutating func renew(_ assetID: UUID, until day: String?) throws {
        let index = try index(of: assetID)
        let expiration = try day.map { try PodcastRightsDay.parse($0) }
        if let expiration, expiration < releaseDay {
            throw AudioToolError.invalid("The renewal must last at least until the release date")
        }
        guard assets[index].status != .denied else {
            throw AudioToolError.invalid("A denied permission cannot be renewed. Edit the entry to request permission again")
        }
        try change { next in
            next.assets[index].expires = expiration
            next.assets[index].status = .granted
        }
    }

    public mutating func setDistribution(territories: [String], commercial: Bool,
                                         releaseDay: String, budgetCents: Int) throws {
        let day = try PodcastRightsDay.parse(releaseDay)
        try change { next in
            next.territories = territories
            next.commercial = commercial
            next.releaseDay = day
            next.budgetCents = budgetCents
        }
    }

    public mutating func signOff(reviewer: String) throws {
        let value = try AudioToolText.name(reviewer, label: "reviewer", limit: 100)
        guard !assets.isEmpty else {
            throw AudioToolError.invalid("Add rights entries before signing off")
        }
        guard blockedAssets.isEmpty else {
            throw AudioToolError.invalid("Resolve all blocked assets before signing off")
        }
        guard !isOverBudget else {
            throw AudioToolError.invalid("License fees exceed the budget")
        }
        try change(invalidatesSignoff: false) { $0.signedOffBy = value }
    }

    public mutating func revokeSignoff() throws {
        guard signedOffBy != nil else {
            throw AudioToolError.invalid("This episode has not been signed off")
        }
        try change { $0.signedOffBy = nil }
    }

    public mutating func setMode(_ mode: PodcastRightsMode) throws {
        guard mode != self.mode else { return }
        try change(invalidatesSignoff: false) { next in
            next.mode = mode
            next.restart()
        }
    }

    public func playbackStart(for asset: PodcastRightsAsset) -> TimeInterval? {
        for segment in playbackSegments where segment.end > asset.start && segment.start < asset.end {
            return max(asset.start, segment.start)
        }
        return nil
    }

    public mutating func select(_ assetID: UUID) throws {
        let asset = assets[try index(of: assetID)]
        guard let start = playbackStart(for: asset) else {
            throw AudioToolError.invalid("This asset is not included in the current playback mode")
        }
        try seekPlayback(to: start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.assets.removeAll { $0.end > next.audio.end }
            }
            for index in next.assets.indices where next.assets[index].status == .granted {
                next.assets[index].status = .pending
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There is no audio available in this rights playback mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished reviewing podcast rights")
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
        return try ListenerEntryValidation.encode(PodcastRightsDocument(
            format: "audio-player-podcast-rights", version: 1, assets: assets
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastRightsDocument.self, from: data)
        guard document.format == "audio-player-podcast-rights", document.version == 1 else {
            throw AudioToolError.invalid("This podcast rights format or version is not supported")
        }
        guard !document.assets.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any rights entries")
        }
        let imported = try document.assets.map { asset -> PodcastRightsAsset in
            var value = asset.cleaned()
            try value.validate(audio: audio)
            value.id = UUID()
            if value.status == .granted { value.status = .pending }
            return value
        }
        try change { next in
            next.assets = (replacing ? [] : next.assets) + imported
        }
    }

    public func csvData() -> Data {
        var rows = ["title,kind,start_seconds,end_seconds,rights_holder,status,territories,commercial,expires,fee,attribution,issues"]
        for asset in assets {
            rows.append([
                ListenerCSV.field(asset.title),
                ListenerCSV.field(asset.kind.title),
                String(asset.start),
                String(asset.end),
                ListenerCSV.field(asset.holder),
                ListenerCSV.field(asset.status.title),
                ListenerCSV.field(asset.territories.joined(separator: " ")),
                asset.allowsCommercial ? "yes" : "no",
                asset.expires ?? "",
                PodcastRightsAsset.money(asset.feeCents),
                ListenerCSV.field(asset.attribution),
                ListenerCSV.field(issues(for: asset).joined(separator: "; "))
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
