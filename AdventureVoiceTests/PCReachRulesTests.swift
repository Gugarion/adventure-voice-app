import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class PCReachRulesTests: XCTestCase {
    func testAnUnreachablePCKeepsThePictureWaiting() {
        for code in [URLError.Code.cannotFindHost, .timedOut, .notConnectedToInternet, .cannotConnectToHost, .dnsLookupFailed] {
            XCTAssertTrue(PCReachRules.keepsWaiting(onPC: true, error: URLError(code)), "\(code)")
        }
    }

    func testOtherFailuresAreReportedNotRetriedForever() {
        XCTAssertFalse(PCReachRules.keepsWaiting(onPC: true, error: URLError(.badServerResponse)))
        XCTAssertFalse(PCReachRules.keepsWaiting(onPC: true, error: DMError(message: "ComfyUI stopped with an error")))
        XCTAssertFalse(PCReachRules.keepsWaiting(onPC: false, error: URLError(.timedOut)), "only the PC's pictures wait for it")
    }

    func testItSaysWhyItsWaiting() {
        XCTAssertTrue(PCReachRules.short.contains("Tailscale"))
        XCTAssertTrue(PCReachRules.long.contains("this iPhone"))
        XCTAssertEqual(PCReachRules.statusLine(count: 2, unreachable: false), "2 pictures painting")
        XCTAssertEqual(PCReachRules.statusLine(count: 1, unreachable: true), "Can't reach your PC: 1 picture waiting. Is Tailscale on?")
    }
}
