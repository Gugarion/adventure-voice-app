import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The end-of-chapter Crawl and the table-mood line. Names are made up.
final class CrawlTests: XCTestCase {
    let ana = UUID(), bo = UUID(), cy = UUID()
    var t = Date(timeIntervalSince1970: 0)

    func e(_ kind: TableEvent.Kind, _ player: UUID?, _ text: String, _ detail: String? = nil, turn: Int, chapter: Int = 1) -> TableEvent {
        t = t.addingTimeInterval(1)
        var ev = TableEvent(chapter: chapter, turn: turn, kind: kind, player: player, text: text, detail: detail)
        ev.at = t
        return ev
    }

    func name(_ id: UUID) -> String? { [ana: "Ana", bo: "Bo", cy: "Cy"][id] }

    func testAwards() {
        var log: [TableEvent] = []
        for turn in [2, 4] {
            log.append(e(.options, nil, "A) Open the well\nB) Walk away\nC) Shout down it", turn: turn))
            log.append(e(.vote, ana, "choice", "A", turn: turn))
            log.append(e(.vote, bo, "choice", "C", turn: turn))
            log.append(e(.vote, cy, "choice", "A", turn: turn))
            log.append(e(.emoji, cy, "😂", "C", turn: turn))
            log.append(e(.emoji, cy, "😂", "C", turn: turn))
            log.append(e(.decided, turn == 4 ? cy : nil, turn == 4 ? "Lower Bo in a bucket" : "Open the well", "A", turn: turn))
        }
        for turn in 2...5 { log.append(e(.meanwhile, bo, "pockets the coin", turn: turn)) }
        log.append(e(.vote, ana, "choice", "B", turn: 9, chapter: 2))
        let a = Crawl.awards(log, chapter: 1, name: name)
        XCTAssertEqual(a.first, "Wildest idea that won: Cy's \u{201C}Lower Bo in a bucket\u{201D}")
        XCTAssertTrue(a.contains("Lone wolf: Bo voted against the party 2 times"))
        XCTAssertTrue(a.contains("Laughed hardest: Cy (4 😂), most of all at \u{201C}Shout down it\u{201D}"))
        XCTAssertFalse(a.contains { $0.contains("Meanwhile") }, "an award would tell the table who acts in secret")
        XCTAssertTrue(Crawl.awards(log, chapter: 3, name: name).isEmpty)
    }

    func testMoodLineIsCappedPerPlayer() {
        let line = Crawl.moodLine(["a": Array(repeating: "😂", count: 20), "b": ["🔥"]])
        XCTAssertEqual(line, "Table mood on your last turn (for tone and running gags only, never outcomes or choices): 😂×3 🔥×1.")
        XCTAssertNil(Crawl.moodLine([:]))
        var party = Party()
        party.players = [PartyPlayer(name: "Ana")]
        party.mood = ["a": ["🔥"]]
        XCTAssertFalse(party.header(speaker: nil).contains("Table mood"), "off unless the host turns it on")
        party.tableMood = true
        XCTAssertTrue(party.header(speaker: nil).contains("Table mood"))
    }
}
