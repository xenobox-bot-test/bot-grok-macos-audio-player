import XCTest
@testable import AudioPlayerCore

@MainActor
final class ListeningProfileTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testCreateValidatesNameAndSettingsBounds() {
        let validSettings = ListeningProfileSettings(
            playbackRate: 1.5,
            volume: 0.8,
            stereoBalance: -0.2,
            backwardSkipSeconds: 15,
            forwardSkipSeconds: 30,
            silenceSkippingEnabled: true,
            crossfadeEnabled: true,
            crossfadeLength: .fourSeconds,
            sleepTimerMinutes: 20
        )

        if case .failure(let err) = ListeningProfileLog.create(in: [], name: "   ", icon: .car, settings: validSettings, now: now) {
            XCTAssertEqual(err, .emptyName)
        } else {
            XCTFail("Expected emptyName")
        }

        if case .failure(let err) = ListeningProfileLog.create(in: [], name: String(repeating: "x", count: 61), icon: .car, settings: validSettings, now: now) {
            XCTAssertEqual(err, .nameTooLong(maxLength: 60))
        } else {
            XCTFail("Expected nameTooLong")
        }

        var badRate = validSettings
        badRate.playbackRate = 3.0
        if case .failure(let err) = ListeningProfileLog.create(in: [], name: "Fast", icon: .bolt, settings: badRate, now: now) {
            XCTAssertEqual(err, .invalidPlaybackRate)
        } else {
            XCTFail("Expected invalidPlaybackRate")
        }

        var badVol = validSettings
        badVol.volume = 1.5
        if case .failure(let err) = ListeningProfileLog.create(in: [], name: "Loud", icon: .bolt, settings: badVol, now: now) {
            XCTAssertEqual(err, .invalidVolume)
        } else {
            XCTFail("Expected invalidVolume")
        }

        var badSkip = validSettings
        badSkip.backwardSkipSeconds = 17
        if case .failure(let err) = ListeningProfileLog.create(in: [], name: "Odd Skip", icon: .bolt, settings: badSkip, now: now) {
            XCTAssertEqual(err, .invalidSkipInterval)
        } else {
            XCTFail("Expected invalidSkipInterval")
        }

        var badSleep = validSettings
        badSleep.sleepTimerMinutes = 500
        if case .failure(let err) = ListeningProfileLog.create(in: [], name: "Long Sleep", icon: .moon, settings: badSleep, now: now) {
            XCTAssertEqual(err, .invalidSleepMinutes)
        } else {
            XCTFail("Expected invalidSleepMinutes")
        }

        let created = ListeningProfileLog.create(in: [], name: "Commute", icon: .car, settings: validSettings, isPinned: true, now: now)
        guard case .success(let payload) = created else {
            return XCTFail("Expected success")
        }
        XCTAssertEqual(payload.profile.name, "Commute")
        XCTAssertTrue(payload.profile.settings.summaryText.contains("1.5x"))
        XCTAssertTrue(payload.profile.settings.summaryText.contains("Silence Skip"))
        XCTAssertTrue(payload.profile.settings.summaryText.contains("Sleep 20m"))

        if case .failure(let err) = ListeningProfileLog.create(in: payload.profiles, name: "commute", icon: .car, settings: validSettings, now: now) {
            XCTAssertEqual(err, .duplicateName)
        } else {
            XCTFail("Expected duplicateName")
        }
    }

    func testUpdateDuplicatePinAndRemove() throws {
        let base = try ListeningProfileLog.create(
            in: [],
            name: "Walk",
            icon: .figureWalk,
            settings: ListeningProfileSettings(playbackRate: 1.25),
            isPinned: false,
            now: now
        ).get()

        let dup = try ListeningProfileLog.duplicate(in: base.profiles, id: base.profile.id, now: now).get()
        XCTAssertEqual(dup.profile.name, "Walk Copy")
        XCTAssertEqual(dup.profiles.count, 2)

        let pinned = try ListeningProfileLog.togglePinned(in: dup.profiles, id: dup.profile.id, now: now).get()
        XCTAssertTrue(pinned.profile.isPinned)

        let ordered = ListeningProfileLog.ordered(pinned.profiles)
        XCTAssertEqual(ordered.first?.id, dup.profile.id)

        let updated = try ListeningProfileLog.update(
            in: pinned.profiles,
            id: base.profile.id,
            name: "Morning Walk",
            icon: .figureWalk,
            settings: ListeningProfileSettings(playbackRate: 1.4),
            isPinned: true,
            now: now.addingTimeInterval(60)
        ).get()
        XCTAssertEqual(updated.profile.name, "Morning Walk")
        XCTAssertEqual(updated.profile.settings.playbackRate, 1.4)

        let removed = try ListeningProfileLog.remove(from: updated.profiles, id: dup.profile.id).get()
        XCTAssertEqual(removed.count, 1)
    }

    func testBuiltInTemplatesAndSearchFiltering() {
        let templates = ListeningProfileLog.builtInTemplates(now: now)
        XCTAssertEqual(templates.count, 4)
        for profile in templates {
            XCTAssertNil(ListeningProfileLog.validate(profile.settings))
        }
        let bedtime = ListeningProfileLog.ordered(templates, search: "sleep 30m")
        XCTAssertEqual(bedtime.map(\.name), ["Bedtime"])
    }

    func testSnapshotBackwardCompatibilityAndFileLibraryStoreRoundTrip() throws {
        let legacyJSON = """
        {"version":1,"tracks":[]}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(LibrarySnapshot.self, from: legacyJSON)
        XCTAssertTrue(decoded.listeningProfiles.isEmpty)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: fileURL)
        let profile = ListeningProfile(
            name: "Desk",
            icon: .headphones,
            settings: ListeningProfileSettings(playbackRate: 1.2, volume: 0.7, silenceSkippingEnabled: true),
            isPinned: true,
            createdAt: now,
            updatedAt: now
        )
        store.saveListeningProfiles([profile])
        let reloaded = store.loadListeningProfiles()
        XCTAssertEqual(reloaded.count, 1)
        XCTAssertEqual(reloaded.first?.name, "Desk")
        XCTAssertEqual(reloaded.first?.settings.playbackRate, 1.2)
        XCTAssertTrue(reloaded.first?.settings.silenceSkippingEnabled ?? false)
    }

    func testSnapshotKeepsValidListeningProfilesNextToAMalformedEntry() throws {
        let good = ListeningProfile(name: "Night", settings: ListeningProfileSettings())
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(good))
        let json: [String: Any] = [
            "version": 1,
            "tracks": [],
            "listeningProfiles": [encoded, "broken", ["name": 7]]
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(LibrarySnapshot.self, from: data)
        XCTAssertEqual(decoded.listeningProfiles.map(\.name), ["Night"])
    }
}
