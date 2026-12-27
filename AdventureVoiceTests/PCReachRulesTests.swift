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

    func testAPictureAnotherPCNeverHadStartsOver() {
        let old = URL(string: "https://my-pc.example.ts.net:8443")!, new = URL(string: "http://192.168.1.20:8443")!
        let sentTo = PCReachRules.mark(old)
        XCTAssertTrue(PCReachRules.startsOver(sentTo: sentTo, now: new))
        XCTAssertFalse(PCReachRules.startsOver(sentTo: sentTo, now: old), "the PC that took it has lost it")
        XCTAssertFalse(PCReachRules.startsOver(sentTo: sentTo, now: nil), "nowhere to paint it")
        XCTAssertFalse(PCReachRules.startsOver(sentTo: nil, now: new), "sent before the address was kept")
        XCTAssertNil(PCReachRules.mark(nil))
        XCTAssertEqual(sentTo?.contains("my-pc"), false, "a story's files never hold the address")
    }

    func testItSaysWhyItsWaiting() {
        XCTAssertTrue(PCReachRules.short.contains("Tailscale"))
        XCTAssertTrue(PCReachRules.long.contains("this iPhone"))
        XCTAssertEqual(PCReachRules.statusLine(count: 2, unreachable: false), "2 pictures painting")
        XCTAssertEqual(PCReachRules.statusLine(count: 1, unreachable: true), "Can't reach your PC: 1 picture waiting. Is Tailscale on?")
    }
}
