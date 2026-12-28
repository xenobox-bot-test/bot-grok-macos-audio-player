import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ProductWishlistTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: ProductWishlistModel!

    private var storeURL: URL { directory.appendingPathComponent("product-wishlist.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("product-wishlist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = ProductWishlistModel()
        model.attach(StudyFileStore<AudioProjectState<ProductWishlistProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create() throws -> UUID {
        try XCTUnwrap(model.add(try ProductWishlistProject(name: "Test episode", track: tracks[0])))
    }

    private func project() throws -> ProductWishlistProject {
        try XCTUnwrap(model.state.selected)
    }

    private func populate(_ id: UUID) throws -> [ProductWishlistItem] {
        let items = [
            ProductWishlistItem(title: "Headphones", time: 10, unitPrice: 8000, currency: "USD",
                                discount: 25, category: "Audio", targetPrice: 6500,
                                status: .wanted, priority: .high),
            ProductWishlistItem(title: "Microphone", time: 40, unitPrice: 5000, currency: "USD",
                                quantity: 2, status: .wanted, priority: .normal),
            ProductWishlistItem(title: "Cable", time: 70, unitPrice: 1500, currency: "USD",
                                status: .wanted, priority: .low),
            ProductWishlistItem(title: "Notebook", time: 90, unitPrice: 1200, currency: "EUR",
                                status: .considering)
        ]
        XCTAssertTrue(model.edit(id) { project in
            for item in items { try project.save(item) }
        })
        return items
    }

    func testMoneyParsingAndPriceCalculations() throws {
        XCTAssertEqual(try ProductMoney.parse("12"), 1200)
        XCTAssertEqual(try ProductMoney.parse("12.5"), 1250)
        XCTAssertEqual(try ProductMoney.parse(" 0,09 "), 9)
        XCTAssertEqual(try ProductMoney.parse("1000000"), 100_000_000)
        XCTAssertEqual(ProductMoney.plain(1205), "12.05")
        XCTAssertEqual(ProductMoney.plain(-50), "-0.50")
        for invalid in ["", "-1", "1.234", "1.", ".5", "abc", "1.2.3", "1000000.01", "nan"] {
            XCTAssertThrowsError(try ProductMoney.parse(invalid), invalid)
        }
        XCTAssertEqual(try ProductMoney.currency(" eur "), "EUR")
        XCTAssertThrowsError(try ProductMoney.currency("US"))
        XCTAssertThrowsError(try ProductMoney.currency("U$D"))

        let item = ProductWishlistItem(title: "Item", time: 0, unitPrice: 999, quantity: 3,
                                       discount: 50, targetPrice: 500)
        XCTAssertEqual(item.effectiveUnitPrice, 500)
        XCTAssertEqual(item.total, 1500)
        XCTAssertTrue(item.reachedTarget)
        let free = ProductWishlistItem(title: "Free", time: 0, unitPrice: 999, discount: 100)
        XCTAssertEqual(free.total, 0)
        XCTAssertFalse(free.reachedTarget)
    }

    func testBudgetsPrioritiesAndPriceHistory() throws {
        let id = try create()
        let items = try populate(id)
        XCTAssertTrue(model.edit(id) {
            try $0.setBudget(8000, currency: "usd")
            try $0.setBudget(2000, currency: "EUR")
        })
        var summaries = try project().summaries
        XCTAssertEqual(summaries.map(\.currency), ["EUR", "USD"])
        let usd = try XCTUnwrap(summaries.first { $0.currency == "USD" })
        XCTAssertEqual(usd.plannedIDs, [items[0].id, items[2].id])
        XCTAssertEqual(usd.deferredIDs, [items[1].id])
        XCTAssertEqual(usd.planned, 7500)
        XCTAssertEqual(usd.remaining, 500)
        XCTAssertEqual(usd.wanted, 17500)

        XCTAssertTrue(model.edit(id) { try $0.setStatus(items[0].id, status: .purchased) })
        summaries = try project().summaries
        XCTAssertEqual(summaries.first { $0.currency == "USD" }?.purchased, 6000)

        XCTAssertTrue(model.edit(id) {
            try $0.recordPrice(items[1].id, cents: 900, date: Date(timeIntervalSince1970: 100))
        })
        XCTAssertEqual(try project().items[1].priceHistory.map(\.cents), [5000, 900])
        XCTAssertEqual(try project().items[1].lowestRecordedPrice, 900)

        XCTAssertTrue(model.edit(id) { try $0.setBudget(100, currency: "USD") })
        XCTAssertEqual(try project().summaries.first { $0.currency == "USD" }?.remaining, -5900)
        XCTAssertTrue(model.edit(id) { try $0.setBudget(nil, currency: "USD") })
        XCTAssertNil(try project().summaries.first { $0.currency == "USD" }?.budget)

        XCTAssertEqual(try project().filtered(search: "audio", status: nil, targetOnly: false).map(\.id), [items[0].id])
        XCTAssertEqual(try project().filtered(search: "", status: .considering, targetOnly: false).map(\.id), [items[3].id])
        XCTAssertEqual(try project().filtered(search: "", status: nil, targetOnly: true).map(\.id), [items[0].id])

        var changed = try project().items[1]
        changed.currency = "GBP"
        let value = changed
        XCTAssertTrue(model.edit(id) { try $0.save(value) })
        XCTAssertEqual(try project().items[1].priceHistory.count, 1)
    }

    func testFullEpisodePausesAtProductMentions() throws {
        let id = try create()
        let items = try populate(id)
        XCTAssertTrue(model.edit(id) {
            try $0.save(ProductWishlistItem(title: "Adapter", time: 10, unitPrice: 500))
            try $0.setStatus(items[1].id, status: .dismissed)
        })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 10
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 10, accuracy: 0.001)
        XCTAssertTrue(model.statusText?.contains("Headphones") == true)
        XCTAssertTrue(model.statusText?.contains("Adapter") == true)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 40
        model.check()
        XCTAssertTrue(model.isActive)
        XCTAssertTrue(model.seek(id, to: 75))
        engine.currentTime = 90
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 90, accuracy: 0.001)

        XCTAssertTrue(model.play(id))
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)
    }

    func testProductMentionPlaybackAndBoundaries() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) { try $0.setMode(.mentions) })
        XCTAssertFalse(model.play(id))
        let items = try populate(id)
        XCTAssertTrue(model.edit(id) { try $0.configure(contextLength: 10, pauseAtMentions: false) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 5, accuracy: 0.001)
        engine.currentTime = 15
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 35, accuracy: 0.001)

        XCTAssertFalse(model.seek(id, to: 25))
        for invalid in [-1.0, 100.0, Double.nan, Double.infinity] {
            XCTAssertFalse(model.seek(id, to: invalid))
        }
        XCTAssertTrue(model.seek(id, to: 92))
        XCTAssertEqual(try project().currentItemID, items[3].id)
        engine.currentTime = 95
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        let endItem = ProductWishlistItem(title: "End", time: 99.5, unitPrice: 0)
        let startItem = ProductWishlistItem(title: "Start", time: 0, unitPrice: 0)
        XCTAssertEqual(try project().context(for: endItem).start, 90)
        XCTAssertEqual(try project().context(for: endItem).end, 100)
        XCTAssertEqual(try project().context(for: startItem).start, 0)

        XCTAssertTrue(model.edit(id) { try $0.continueEpisode(from: items[2].id) })
        XCTAssertEqual(try project().mode, .fullEpisode)
        XCTAssertEqual(try project().position, 70)
        XCTAssertTrue(model.edit(id) { try $0.setStatus(items[3].id, status: .dismissed) })
        XCTAssertFalse(model.edit(id) { try $0.selectItem(items[3].id) })
    }

    func testValidationReplacementAndUndo() throws {
        let id = try create()
        let items = try populate(id)
        let before = try project()
        let invalid = [
            ProductWishlistItem(title: "", time: 1, unitPrice: 100),
            ProductWishlistItem(title: "Outside", time: 100, unitPrice: 100),
            ProductWishlistItem(title: "Negative", time: 1, unitPrice: -1),
            ProductWishlistItem(title: "Quantity", time: 1, unitPrice: 100, quantity: 0),
            ProductWishlistItem(title: "Discount", time: 1, unitPrice: 100, discount: 101),
            ProductWishlistItem(title: "Currency", time: 1, unitPrice: 100, currency: "12A")
        ]
        for item in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(item) })
        }
        XCTAssertFalse(model.edit(id) { try $0.configure(contextLength: 0, pauseAtMentions: true) })
        XCTAssertFalse(model.edit(id) { try $0.setBudget(-1, currency: "USD") })
        XCTAssertEqual(try project(), before)

        let short = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: true) })
        XCTAssertEqual(try project().items.map(\.id), [items[0].id])
        model.undo()
        XCTAssertEqual(try project().items.count, 4)
        XCTAssertTrue(model.edit(id) { try $0.remove(items[0].id) })
        XCTAssertEqual(try project().items.count, 3)
    }

    func testImportAndExport() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.importText(Data("0:20 | 19.99 | eur | 2 | 10 | wanted | =Lamp | desk\r\n5 | 3 | USD | 1 | 0 | considering | Pen\r\n".utf8),
                              replacing: true)
            try $0.setBudget(10000, currency: "EUR")
        })
        XCTAssertEqual(try project().items.map(\.title), ["Pen", "=Lamp | desk"])
        let original = try project()
        let json = try original.documentData()
        XCTAssertTrue(model.edit(id) { try $0.setBudget(nil, currency: "EUR") })
        XCTAssertTrue(model.edit(id) { try $0.importDocument(json, replacing: true) })
        XCTAssertEqual(try project().budgets, original.budgets)
        XCTAssertEqual(try project().items.map(\.unitPrice), [300, 1999])

        let parsed = try ProductWishlistProject.parseText(String(decoding: try project().textData(), as: UTF8.self))
        XCTAssertEqual(parsed.map(\.time), [5, 20])
        XCTAssertEqual(parsed.map(\.discount), [0, 10])
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"'=Lamp | desk\""))

        let before = try project()
        var document = try JSONDecoder().decode(ProductWishlistDocument.self, from: json)
        document.version = 2
        let future = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(future, replacing: true) })
        XCTAssertFalse(model.edit(id) {
            try $0.importText(Data("100 | 1 | USD | 1 | 0 | wanted | Outside".utf8), replacing: true)
        })
        XCTAssertFalse(model.edit(id) { try $0.importText(Data([0xFF]), replacing: false) })
        XCTAssertThrowsError(try ProductWishlistProject.parseText("1 | 2 | USD | 1 | 0 | lost | Bad"))
        XCTAssertEqual(try project(), before)
        XCTAssertFalse(model.export(id, to: storeURL) { try $0.documentData() })

        XCTAssertTrue(model.edit(id) { try $0.importDocument(json, replacing: false) })
        XCTAssertEqual(try project().items.count, 4)
        XCTAssertEqual(Set(try project().items.map(\.id)).count, 4)
    }

    func testRecoveryPersistenceAndMutualExclusion() throws {
        let id = try create()
        let otherModel = player.contentWarnings
        otherModel.connect(player: player)
        let other = try XCTUnwrap(otherModel.add(try ContentWarningProject(name: "Warnings", track: tracks[1])))
        XCTAssertTrue(model.play(id))
        engine.currentTime = 3
        model.check()
        XCTAssertTrue(otherModel.play(other))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 3, accuracy: 0.001)

        XCTAssertTrue(model.play(id))
        XCTAssertFalse(otherModel.isActive)
        model.togglePause()
        XCTAssertTrue(model.isActive)
        XCTAssertFalse(model.isPlaying)
        model.togglePause()
        XCTAssertTrue(model.isPlaying)
        model.stop()

        let restored = ProductWishlistModel()
        restored.attach(StudyFileStore<AudioProjectState<ProductWishlistProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
        try Data([1, 2, 3]).write(to: tracks[0].url)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storeURL)) as? [String: Any])
        var projects = try XCTUnwrap(object["projects"] as? [Any])
        projects.append(projects[0])
        projects.append(["damaged": true])
        object["projects"] = projects
        let partial = try JSONSerialization.data(withJSONObject: object)
        try partial.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.edit(id) { $0.name = "Blocked" })
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertEqual(model.state.projects.map(\.id), [id])
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), partial)

        let broken = Data("broken".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.salvageUnreadableData())
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertTrue(model.state.projects.isEmpty)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), broken)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attachedID = try XCTUnwrap(player.productWishlists.add(
            try ProductWishlistProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<ProductWishlistProject>>(
            fileURL: directory.appendingPathComponent("chapters-product-wishlist.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }

    func testImportedAndRepeatedPricesPreservePriceHistory() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.importText(Data("10 | 12.50 | USD | 1 | 0 | wanted | Lamp".utf8), replacing: true)
        })
        let imported = try XCTUnwrap(try project().items.first)
        XCTAssertEqual(imported.priceHistory.map(\.cents), [1250])

        XCTAssertTrue(model.edit(id) {
            try $0.recordPrice(imported.id, cents: 1250, date: Date(timeIntervalSince1970: 100))
            try $0.recordPrice(imported.id, cents: 900, date: Date(timeIntervalSince1970: 200))
        })
        XCTAssertEqual(try project().items[0].priceHistory.map(\.cents), [1250, 1250, 900])
        XCTAssertEqual(try project().items[0].priceHistory[1].date, Date(timeIntervalSince1970: 100))

        let before = try project()
        for invalid in [-1, ProductMoney.maximum + 1] {
            XCTAssertFalse(model.edit(id) { try $0.recordPrice(imported.id, cents: invalid) })
        }
        XCTAssertFalse(model.edit(id) { try $0.recordPrice(UUID(), cents: 100) })
        XCTAssertEqual(try project(), before)

        XCTAssertTrue(model.edit(id) { value in
            for index in 0..<55 {
                try value.recordPrice(imported.id, cents: 900, date: Date(timeIntervalSince1970: Double(300 + index)))
            }
        })
        XCTAssertEqual(try project().items[0].priceHistory.count, 50)
        XCTAssertEqual(try project().items[0].priceHistory.last?.date, Date(timeIntervalSince1970: 354))

        let history = try project().items[0].priceHistory
        let document = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(document, replacing: true) })
        XCTAssertEqual(try project().items[0].priceHistory, history)
        model.reload()
        XCTAssertEqual(try project().items[0].priceHistory, history)
    }
}
