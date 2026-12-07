import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class TurnRecoveryTests: XCTestCase {
    func testConnectionLossesAreSentAgain() {
        XCTAssertTrue(TurnRecovery.isConnectionLoss(URLError(.networkConnectionLost)))   // "The network connection was lost."
        XCTAssertTrue(TurnRecovery.isConnectionLoss(URLError(.notConnectedToInternet)))
        XCTAssertTrue(TurnRecovery.isConnectionLoss(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)))
    }

    func testOtherFailuresAreNot() {
        XCTAssertFalse(TurnRecovery.isConnectionLoss(URLError(.cancelled)))
        XCTAssertFalse(TurnRecovery.isConnectionLoss(URLError(.badServerResponse)))
        XCTAssertFalse(TurnRecovery.isConnectionLoss(NSError(domain: "API", code: 400)))
        XCTAssertFalse(TurnRecovery.isConnectionLoss(CancellationError()))
    }
}
