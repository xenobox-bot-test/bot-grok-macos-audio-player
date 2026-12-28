import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastProductionBudgetTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastProductionBudgetModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-production-budget.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-production-budget-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil),
                                           engine: StubAudioEngine())
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = PodcastProductionBudgetModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastProductionBudgetProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastProductionBudgetProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPaymentsRefundsAndCategoryAllocations() throws {
        var value = try PodcastProductionBudgetProject(name: "Budget", track: tracks[0])
        try value.configureBudget(currency: " eur ", budget: 100_000)
        try value.allocate(.recording, amount: 60_000)
        try value.allocate(.music, amount: 20_000)
        let studio = ProductionExpense(title: " Studio ", vendor: "Room A", category: .recording,
                                       start: 10, end: 30, estimated: 50_000)
        let music = ProductionExpense(title: "Music", vendor: "Composer", category: .music,
                                      start: 40, end: 60, estimated: 15_000)
        try value.save(music)
        try value.save(studio)
        XCTAssertEqual(value.currency, "EUR")
        XCTAssertEqual(value.expenses.map { $0.id }, [studio.id, music.id])
        XCTAssertEqual(value.expenses[0].title, "Studio")
        XCTAssertEqual(value.totalForecast, 65_000)

        let date = Date(timeIntervalSinceReferenceDate: 1000)
        try value.record(studio.id, kind: .payment, amount: 20_000, reference: "Deposit", date: date)
        try value.setActual(studio.id, amount: 65_000)
        XCTAssertEqual(value.expenses[0].outstanding, 45_000)
        XCTAssertTrue(value.expenses[0].overEstimate)
        XCTAssertEqual(value.categorySummaries.first(where: { $0.category == .recording })?.overAllocated, true)

        try value.record(studio.id, kind: .payment, amount: 45_000, date: date)
        XCTAssertTrue(value.expenses[0].settled)
        try value.record(studio.id, kind: .refund, amount: 5_000, reference: "Discount", date: date)
        XCTAssertEqual(value.expenses[0].netPaid, 60_000)
        XCTAssertEqual(value.expenses[0].refunded, 5_000)
        XCTAssertEqual(value.expenses[0].forecast, 60_000)
        XCTAssertEqual(value.totalPaid, 60_000)
        XCTAssertEqual(value.remaining, 25_000)

        try value.configure(mode: .paid, category: nil)
        XCTAssertEqual(value.visibleExpenses.map { $0.id }, [studio.id])
        try value.configure(mode: .unpaid, category: .music)
        XCTAssertEqual(value.visibleExpenses.map { $0.id }, [music.id])
        XCTAssertThrowsError(try value.select(studio.id))

        try value.setCancelled(music.id, true)
        XCTAssertEqual(value.totalForecast, 60_000)
        XCTAssertThrowsError(try value.record(music.id, kind: .payment, amount: 100))
        XCTAssertThrowsError(try value.setActual(music.id, amount: 100))
        try value.configure(mode: .cancelled, category: nil)
        XCTAssertEqual(value.visibleExpenses.map { $0.id }, [music.id])
        try value.setCancelled(music.id, false)
        XCTAssertEqual(value.totalForecast, 75_000)
    }

    func testValidationSplittingAndDeletion() throws {
        var value = try PodcastProductionBudgetProject(name: "Budget", track: tracks[0])
        XCTAssertEqual(try ProductionMoney.parse("125.5"), 12_550)
        XCTAssertEqual(try ProductionMoney.parse("0.05"), 5)
        XCTAssertEqual(try ProductionMoney.parse("1000000"), 100_000_000)
        XCTAssertEqual(ProductionMoney.plain(-105), "-1.05")
        for invalid in ["", "-1", "1.234", "1.", ".5", "abc", "1e3", "1000000.01", "1.2.3"] {
            XCTAssertThrowsError(try ProductionMoney.parse(invalid), invalid)
        }

        let expense = ProductionExpense(title: "Editing, \"final\"", vendor: "Editor",
                                        category: .editing, start: 10, end: 30, estimated: 10_001)
        try value.save(expense)
        let second = try value.split(expense.id, at: 20, firstAmount: 5_000)
        XCTAssertEqual(value.expenses.map { $0.estimated }, [5_000, 5_001])
        XCTAssertEqual(value.expenses.last?.id, second)

        try value.record(expense.id, kind: .payment, amount: 2_000)
        let before = value
        XCTAssertThrowsError(try value.record(expense.id, kind: .refund, amount: 2_001))
        XCTAssertThrowsError(try value.record(expense.id, kind: .payment, amount: 0))
        XCTAssertThrowsError(try value.setActual(expense.id, amount: 1_999))
        XCTAssertThrowsError(try value.remove(expense.id))
        XCTAssertThrowsError(try value.split(expense.id, at: 15, firstAmount: 100))
        XCTAssertThrowsError(try value.split(second, at: 25, firstAmount: 6_000))
        XCTAssertThrowsError(try value.configureBudget(currency: "GBP", budget: 100))
        XCTAssertThrowsError(try value.allocate(.editing, amount: 1))
        XCTAssertThrowsError(try value.save(ProductionExpense(title: "", vendor: "A", start: 1, end: 2)))
        XCTAssertThrowsError(try value.save(ProductionExpense(title: "A", vendor: "", start: 1, end: 2)))
        XCTAssertThrowsError(try value.save(ProductionExpense(title: "A", vendor: "B", start: 1, end: 2,
                                                             estimated: -1)))
        XCTAssertEqual(value, before)

        var edited = value.expenses[0]
        edited.title = "Edited"
        edited.transactions = []
        try value.save(edited)
        XCTAssertEqual(value.expenses[0].transactions.count, 1)
        try value.replaceAudio(with: tracks[1], removeOutOfRange: false)
        XCTAssertEqual(value.audio.trackID, tracks[1].id)

        try value.removeLastTransaction(expense.id)
        XCTAssertThrowsError(try value.removeLastTransaction(expense.id))
        try value.remove(expense.id)
        XCTAssertEqual(value.expenses.map { $0.id }, [second])

        let csv = String(decoding: value.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.hasPrefix("title,vendor,category"))
        XCTAssertTrue(csv.contains("\"Editing, \"\"final\"\"\""))
    }

    func testImportCurrencyAndPaymentHistoryProtection() throws {
        var source = try PodcastProductionBudgetProject(name: "Source", track: tracks[0])
        try source.configureBudget(currency: "EUR", budget: 10_000)
        try source.allocate(.guests, amount: 4_000)
        let expense = ProductionExpense(title: "Travel", vendor: "Guest", category: .guests,
                                        start: 50, end: 60, estimated: 3_000)
        try source.save(expense)
        try source.record(expense.id, kind: .payment, amount: 1_000,
                          date: Date(timeIntervalSinceReferenceDate: 2000))
        let data = try source.documentData()

        var target = try PodcastProductionBudgetProject(name: "Target", track: tracks[0])
        try target.importDocument(data, replacing: false)
        XCTAssertEqual(target.currency, "EUR")
        XCTAssertEqual(target.budget, 10_000)
        XCTAssertEqual(target.totalPaid, 1_000)
        XCTAssertNotEqual(target.expenses[0].id, expense.id)

        try target.importDocument(data, replacing: false)
        XCTAssertEqual(target.expenses.count, 2)
        XCTAssertEqual(Set(target.expenses.flatMap { $0.transactions.map { $0.id } }).count, 2)
        let before = target
        XCTAssertThrowsError(try target.replaceAudio(with: tracks[1], removeOutOfRange: true))
        XCTAssertEqual(target, before)

        var other = try PodcastProductionBudgetProject(name: "Other", track: tracks[0])
        try other.configureBudget(currency: "USD", budget: 500)
        XCTAssertThrowsError(try other.importDocument(data, replacing: false))
        try other.importDocument(data, replacing: true)
        XCTAssertEqual(other.currency, "EUR")

        var document = try JSONDecoder().decode(ProductionBudgetDocument.self, from: data)
        document.expenses[0].transactions[0].kind = .refund
        let invalid = try JSONEncoder().encode(document)
        XCTAssertThrowsError(try target.importDocument(invalid, replacing: true))
        XCTAssertEqual(target, before)
    }

    func testTransferReplacementAndPlayback() throws {
        let id = try XCTUnwrap(model.add(try PodcastProductionBudgetProject(name: "Transfer", track: tracks[0])))
        XCTAssertTrue(model.edit(id) {
            try $0.save(ProductionExpense(title: "Early", vendor: "Studio", start: 5, end: 10, estimated: 1000))
            try $0.save(ProductionExpense(title: "Late", vendor: "Studio", start: 50, end: 60, estimated: 2000))
        })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().expenses.count, 4)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().expenses.count, 2)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().expenses.count, 1)
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })

        var value = try project()
        try value.preparePlayback()
        let first = try XCTUnwrap(value.playbackSegments.first)
        XCTAssertEqual(try value.playbackCursor().segment, first)
        value.recordPlayback(first.end)
        let advanced = try value.advancePlayback()
        if value.playbackSegments.count > 1 {
            XCTAssertEqual(advanced, .continuePlaying)
        } else {
            XCTAssertTrue(value.timeline.finished)
        }
        XCTAssertThrowsError(try value.seekPlayback(to: -1))
        XCTAssertThrowsError(try value.seekPlayback(to: .nan))

        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastProductionBudgetProject(name: "Empty", track: tracks[2]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastProductionBudgetProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(ProductionExpense(title: "Early", vendor: "Studio", start: 5, end: 10, estimated: 1000)) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(ProductionExpense(title: "Late", vendor: "Studio", start: 50, end: 60, estimated: 2000)) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastProductionBudgetModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastProductionBudgetProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.save(ProductionExpense(title: "Late", vendor: "Studio", start: 50, end: 60, estimated: 2000)) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastProductionBudgets.add(
            try PodcastProductionBudgetProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastProductionBudgetProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-production-budget.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)

        let missing = PodcastProductionBudgetModel()
        missing.attach(StudyFileStore<AudioProjectState<PodcastProductionBudgetProject>>(
            fileURL: directory.appendingPathComponent("missing.json")
        ))
        XCTAssertFalse(missing.loadFailed)
        XCTAssertTrue(missing.state.projects.isEmpty)
    }

    func testSalvageKeepsReadableProjects() throws {
        let id = try XCTUnwrap(model.add(try PodcastProductionBudgetProject(name: "Readable", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(ProductionExpense(title: "Early", vendor: "Studio", start: 5, end: 10, estimated: 1000)) })
        var damaged = try project()
        damaged.id = UUID()
        damaged.currency = "invalid"
        let readableData = try JSONEncoder().encode(try project())
        let damagedData = try JSONEncoder().encode(damaged)
        let readableObject = try JSONSerialization.jsonObject(with: readableData)
        let damagedObject = try JSONSerialization.jsonObject(with: damagedData)
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(model.state.projects.map { $0.id }, [id])
        XCTAssertEqual(model.state.selectedID, id)
    }
}
