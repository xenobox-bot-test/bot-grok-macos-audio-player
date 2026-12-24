import XCTest

final class StressIntentionalFailureTests: XCTestCase {
    func testIntentionalFailureWhenStressFlagIsSet() throws {
        if ProcessInfo.processInfo.environment["STRESS_INTENTIONAL_FAILURE"] == "1" {
            XCTFail("intentional stress failure")
        }
    }
}
