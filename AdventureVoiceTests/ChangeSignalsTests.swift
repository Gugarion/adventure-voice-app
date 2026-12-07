import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Shared objects announce their changes the same way on every platform. Apple's own Combine does it there;
/// these tests cover the stand-in used everywhere else.
#if !canImport(Combine)
final class ChangeSignalsTests: XCTestCase {
    final class Counter: ObservableObject {
        @Published var count = 0
        @Published private(set) var label = "" { didSet { seen.append(label) } }
        var seen: [String] = []
        func rename(_ s: String) { label = s }
    }

    func testAPublishedPropertyAnnouncesEachChange() {
        let c = Counter()
        var changes = 0, valueWhenTold = -1
        let listener = ObjectChanges.observe(c) { changes += 1; valueWhenTold = c.count }
        c.count = 5
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(valueWhenTold, 0, "told before the change, as on Apple platforms")
        XCTAssertEqual(c.count, 5)
        c.rename("Kit")
        XCTAssertEqual(c.seen, ["Kit"])
        c.objectWillChange.send()
        XCTAssertEqual(changes, 3)
        listener.cancel()
        c.count = 6
        XCTAssertEqual(changes, 3, "nothing after it stops listening")
    }

    func testListenersGoAwayWithTheirObjectOrTheirHandle() {
        var changes = 0
        var c: Counter? = Counter()
        var listener: ObjectChanges.Listener? = ObjectChanges.observe(c!) { changes += 1 }
        c!.count = 1
        listener = nil
        c!.count = 2
        XCTAssertEqual(changes, 1)
        _ = listener
        let other = ObjectChanges.observe(c!) { changes += 10 }
        c = nil
        let fresh = Counter()                  // may reuse the same memory; must not inherit the old listener
        fresh.count = 3
        XCTAssertEqual(changes, 1)
        other.cancel()
    }

    @MainActor func testTheNarrationLogIsShared() {
        let log = NarrationLog.shared
        log.clear()
        var changes = 0
        let listener = ObjectChanges.observe(log) { changes += 1 }
        log.add(.init(voice: "test", characters: 10, synthSeconds: 0.2, audioSeconds: 1, retries: 0, outcome: "ok"))
        XCTAssertEqual(log.entries.count, 1)
        XCTAssertGreaterThan(changes, 0)
        listener.cancel(); log.clear()
    }
}
#endif
