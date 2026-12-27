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
        XCTAssertTrue(PCReachRules.startsOver(sentTo: sentTo, onPC: true, now: new))
        XCTAssertFalse(PCReachRules.startsOver(sentTo: sentTo, onPC: true, now: old), "the PC that took it has lost it")
        XCTAssertFalse(PCReachRules.startsOver(sentTo: sentTo, onPC: true, now: nil), "nowhere to paint it")
        XCTAssertTrue(PCReachRules.startsOver(sentTo: nil, onPC: true, now: new), "sent before the address was kept")
        XCTAssertTrue(PCReachRules.startsOver(sentTo: sentTo, onPC: false, now: old), "the phone paints now")
        XCTAssertNil(PCReachRules.mark(nil))
        XCTAssertEqual(sentTo?.contains("my-pc"), false, "a story's files never hold the address")
    }

    func testAChangeInSettingsComesBeforeWhatWentWrong() {
        let refused = DMError(message: "ComfyUI didn't start"), away = URLError(.timedOut)
        func after(_ e: Error, sent: Bool = false, from: Bool = true, onPC: Bool = true, moved: Bool = false) -> PCReachRules.AfterFailure {
            PCReachRules.afterFailure(e, sent: sent, startedOnPC: from, onPC: onPC, moved: moved)
        }
        for e in [refused, away, CancellationError()] as [Error] {
            for sent in [true, false] {
                XCTAssertEqual(after(e, sent: sent, moved: true), .tryAgain, "the old address failed, not the new one")
            }
            XCTAssertEqual(after(e, sent: true, onPC: false), .startOver, "the new painter takes it from the start")
            XCTAssertEqual(after(e, sent: true, from: false, onPC: false), .startOver, "collected after the change")
            XCTAssertEqual(after(e, onPC: false), .tryAgain, "never sent: the new painter takes it")
        }
        XCTAssertEqual(after(away), .wait)
        XCTAssertEqual(after(away, sent: true), .wait)
        XCTAssertEqual(after(CancellationError(), sent: true), .wait)
        XCTAssertEqual(after(refused), .drop)
        XCTAssertEqual(after(refused, sent: true), .drop)
        XCTAssertEqual(after(away, from: false, onPC: false), .drop, "the phone's own failure")
        XCTAssertEqual(after(refused, from: false, onPC: false, moved: true), .drop, "the PC's address says nothing about the phone")
    }

    func testItSaysWhyItsWaiting() {
        XCTAssertTrue(PCReachRules.short.contains("Tailscale"))
        XCTAssertTrue(PCReachRules.long.contains("this iPhone"))
        XCTAssertEqual(PCReachRules.statusLine(count: 2, unreachable: false), "2 pictures painting")
        XCTAssertEqual(PCReachRules.statusLine(count: 1, unreachable: true), "Can't reach your PC: 1 picture waiting. Is Tailscale on?")
    }
}
