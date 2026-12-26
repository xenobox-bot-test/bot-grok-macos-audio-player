import XCTest
@testable import AudioPlayerCore

final class MiniPlayerAudioOutputBalanceTests: XCTestCase {
    func testVolumePresetsCoverQuarterStepsAndIgnoreMutedPlayback() {
        XCTAssertEqual(MiniPlayerVolumePreset.allCases.map(\.rawValue), [25, 50, 75, 100])
        XCTAssertEqual(MiniPlayerVolumePreset.half.volume, 0.5)
        XCTAssertEqual(MiniPlayerVolumePreset.threeQuarters.title, "75%")
        XCTAssertTrue(MiniPlayerVolumePreset.half.matches(volume: 0.5, isMuted: false))
        XCTAssertFalse(MiniPlayerVolumePreset.half.matches(volume: 0.5, isMuted: true))
        XCTAssertFalse(MiniPlayerVolumePreset.full.matches(volume: 0.9, isMuted: false))
    }

    func testBadgeStaysIdleUntilOutputBalanceVolumeOrMuteChanges() {
        XCTAssertEqual(
            MiniPlayerAudioOutputBalance.badgeText(
                followsSystemDefault: true,
                isFallingBack: false,
                selectionName: nil,
                activeName: "MacBook Pro Speakers",
                balance: 0,
                volume: 1,
                isMuted: false
            ),
            "Audio"
        )
        XCTAssertFalse(
            MiniPlayerAudioOutputBalance.isHighlighted(
                followsSystemDefault: true,
                isFallingBack: false,
                balance: 0,
                volume: 1,
                isMuted: false
            )
        )
    }

    func testBadgeNamesChosenOutputLowerVolumeAndOffCenterBalance() {
        XCTAssertEqual(
            MiniPlayerAudioOutputBalance.badgeText(
                followsSystemDefault: false,
                isFallingBack: false,
                selectionName: "USB Headphones",
                activeName: "USB Headphones",
                balance: -0.5,
                volume: 0.5,
                isMuted: false
            ),
            "USB Headphones, 50%, Left 50%"
        )
        XCTAssertTrue(
            MiniPlayerAudioOutputBalance.isHighlighted(
                followsSystemDefault: false,
                isFallingBack: false,
                balance: -0.5,
                volume: 0.5,
                isMuted: false
            )
        )
    }

    func testBadgeShowsMuteAndAMissingOutputDevice() {
        XCTAssertEqual(
            MiniPlayerAudioOutputBalance.badgeText(
                followsSystemDefault: true,
                isFallingBack: false,
                selectionName: nil,
                activeName: nil,
                balance: 0,
                volume: 0.8,
                isMuted: true
            ),
            "Muted"
        )
        XCTAssertEqual(
            MiniPlayerAudioOutputBalance.outputName(
                followsSystemDefault: false,
                isFallingBack: true,
                selectionName: "AirPods Pro",
                activeName: "MacBook Pro Speakers"
            ),
            "AirPods Pro missing"
        )
    }

    func testSummaryDescribesMutedVolumeAndBalance() {
        XCTAssertEqual(
            MiniPlayerAudioOutputBalance.summaryText(volume: 0.4, isMuted: false, balance: 0),
            "Volume 40%, balance Center"
        )
        XCTAssertEqual(
            MiniPlayerAudioOutputBalance.summaryText(volume: 0.4, isMuted: true, balance: 0.3),
            "Muted at 40%, balance Right 30%"
        )
    }

    func testSignatureChangesWithTrackOutputBalanceVolumeAndMute() {
        let track = UUID()
        let base = MiniPlayerAudioOutputBalance.signature(
            trackID: track,
            selectionUID: nil,
            activeUID: "builtin",
            isFallingBack: false,
            balance: 0,
            volume: 1,
            isMuted: false
        )
        XCTAssertNotEqual(base, MiniPlayerAudioOutputBalance.signature(
            trackID: UUID(),
            selectionUID: nil,
            activeUID: "builtin",
            isFallingBack: false,
            balance: 0,
            volume: 1,
            isMuted: false
        ))
        XCTAssertNotEqual(base, MiniPlayerAudioOutputBalance.signature(
            trackID: track,
            selectionUID: "usb",
            activeUID: "usb",
            isFallingBack: false,
            balance: 0,
            volume: 1,
            isMuted: false
        ))
        XCTAssertNotEqual(base, MiniPlayerAudioOutputBalance.signature(
            trackID: track,
            selectionUID: nil,
            activeUID: "builtin",
            isFallingBack: false,
            balance: 0.2,
            volume: 1,
            isMuted: false
        ))
        XCTAssertNotEqual(base, MiniPlayerAudioOutputBalance.signature(
            trackID: track,
            selectionUID: nil,
            activeUID: "builtin",
            isFallingBack: false,
            balance: 0,
            volume: 0.5,
            isMuted: false
        ))
        XCTAssertNotEqual(base, MiniPlayerAudioOutputBalance.signature(
            trackID: track,
            selectionUID: nil,
            activeUID: "builtin",
            isFallingBack: false,
            balance: 0,
            volume: 1,
            isMuted: true
        ))
    }

    func testBalancePresetsAreLeftCenterAndRight() {
        XCTAssertEqual(MiniPlayerAudioOutputBalance.balancePresets, [.left, .center, .right])
        XCTAssertEqual(MiniPlayerAudioOutputBalanceText.deviceChosen("USB Headphones"), "Output switched to USB Headphones")
        XCTAssertEqual(MiniPlayerAudioOutputBalanceText.balanceChanged(0), "Stereo balance is centered")
        XCTAssertEqual(MiniPlayerAudioOutputBalanceText.balanceChanged(-0.1), "Stereo balance moved to Left 10%")
    }
}
