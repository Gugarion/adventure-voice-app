import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Join links (one https link for every way in, the app's own links still read) and short table codes.
final class JoinLinkTests: XCTestCase {
    /// A made-up address standing in for the one the build will be given.
    let address = JoinAddress(configured: "https://tables.lantern-road-games.net/at")!
    let token = "0aBcD_eF-9xYz"
    var invite: ICloudInvite { ICloudInvite(token: token)! }

    func url(_ s: String) -> URL { URL(string: s)! }

    // MARK: The configured address

    func testPlaceholderAndOddAddressesMeanNoAddress() {
        for s: String? in [nil, "", "   ", "https://example.com/adventure-together", "https://www.example.com/x",
                           "https://example.org", "https://join.example", "https://localhost/at", "https://box.local",
                           "http://tables.lantern-road-games.net", "$(JOIN_LINK_ADDRESS)", "tables.lantern-road-games.net",
                           "https://user:pw@tables.lantern-road-games.net", "https://tables.lantern-road-games.net:8443",
                           "https://tables.lantern-road-games.net/at?x=1", "https://tables.lantern-road-games.net/at#x",
                           "https://nodot",
                           "https://tables.lantern-road-games.net/" + String(repeating: "a", count: 300)] {
            XCTAssertNil(JoinAddress(configured: s), s ?? "nil")
        }
    }

    func testRealAddressIsTidied() {
        let a = JoinAddress(configured: "  https://Tables.Lantern-Road-Games.net/at/  ")
        XCTAssertEqual(a?.host, "tables.lantern-road-games.net")
        XCTAssertEqual(a?.joinPath, "/at/join")
        XCTAssertEqual(JoinAddress(configured: "https://lantern-road-games.net")?.joinPath, "/join")
    }

    // MARK: Building and reading back

    func testEveryTargetRoundTripsThroughTheAppLink() {
        let targets: [JoinTarget] = [.nearby, .cloud(invite), .rejoin(RejoinLink(table: UUID(), mode: .cloud)),
                                     .rejoin(RejoinLink(table: UUID(), mode: .nearby))]
        for t in targets {
            let link = JoinLink.appLink(t)
            XCTAssertEqual(link.scheme, "adventurevoice")
            XCTAssertEqual(JoinLink.parse(link, address: nil), t)
            XCTAssertEqual(JoinLink.parse(link, address: address), t)
        }
        XCTAssertEqual(JoinLink.appLink(.nearby).absoluteString, "adventurevoice://join")
    }

    func testShareableTargetsRoundTripThroughTheWebLink() {
        for t: JoinTarget in [.nearby, .cloud(invite)] {
            let link = JoinLink.webLink(t, at: address)!
            XCTAssertEqual(link.scheme, "https")
            XCTAssertEqual(link.host, "tables.lantern-road-games.net")
            XCTAssertEqual(link.path, "/at/join")
            XCTAssertEqual(JoinLink.parse(link, address: address), t)
        }
        XCTAssertEqual(JoinLink.webLink(.nearby, at: address)?.absoluteString, "https://tables.lantern-road-games.net/at/join")
    }

    func testTheSecretStaysAfterTheHash() {
        let link = JoinLink.webLink(.cloud(invite), at: address)!
        XCTAssertEqual(link.fragment, "icloud=" + token)
        XCTAssertNil(link.query)
        XCTAssertFalse(link.path.contains(token))
        XCTAssertEqual(link.absoluteString, "https://tables.lantern-road-games.net/at/join#icloud=" + token)
    }

    func testRejoinLinksNeverGoOnTheWeb() {
        let r = JoinTarget.rejoin(RejoinLink(table: UUID(), mode: .cloud))
        XCTAssertNil(JoinLink.webLink(r, at: address))
        XCTAssertNil(JoinLink.linkToShare(r, address: address))
        XCTAssertEqual(JoinLink.linkToShow(r, address: address).scheme, "adventurevoice")
        // An https link can't carry one either.
        let id = UUID().uuidString
        XCTAssertNil(JoinLink.parse(url("https://tables.lantern-road-games.net/at/rejoin?table=\(id)&mode=cloud"), address: address))
    }

    func testOldLinksStillWork() {
        XCTAssertEqual(JoinLink.parse(url("adventurevoice://join"), address: nil), .nearby)
        XCTAssertEqual(JoinLink.parse(url("adventurevoice://join/"), address: nil), .nearby)
        XCTAssertEqual(JoinLink.parse(url("ADVENTUREVOICE://JOIN"), address: nil), .nearby)
        XCTAssertEqual(JoinLink.parse(url("adventurevoice://join?from=qr"), address: nil), .nearby)
        let id = UUID()
        XCTAssertEqual(JoinLink.parse(url("adventurevoice://rejoin?table=\(id.uuidString)&mode=nearby"), address: nil),
                       .rejoin(RejoinLink(table: id, mode: .nearby)))
        XCTAssertEqual(JoinLink.parse(url("adventurevoice://rejoin?mode=cloud&table=\(id.uuidString)"), address: nil),
                       .rejoin(RejoinLink(table: id, mode: .cloud)))
    }

    func testICloudInviteLinksAreReadAndRebuilt() {
        for s in ["https://www.icloud.com/share/\(token)", "https://www.icloud.com/share/\(token)#The_Lantern_Road",
                  "https://icloud.com/share/\(token)/", "HTTPS://WWW.ICLOUD.COM/share/\(token)?x=1"] {
            XCTAssertEqual(JoinLink.parse(url(s), address: nil), .cloud(invite), s)
        }
        XCTAssertEqual(invite.url.absoluteString, "https://www.icloud.com/share/" + token)
        for s in ["http://www.icloud.com/share/\(token)", "https://www.icloud.com.evil.example/share/\(token)",
                  "https://evil.example/www.icloud.com/share/\(token)", "https://www.icloud.com/share/",
                  "https://www.icloud.com/share/\(token)/more", "https://www.icloud.com/photos/\(token)",
                  "https://me@www.icloud.com/share/\(token)", "https://www.icloud.com:444/share/\(token)",
                  "https://www.icloud.com/share/a%2Fb", "https://www.icloud.com/share/" + String(repeating: "a", count: 129)] {
            XCTAssertNil(JoinLink.parse(url(s), address: address), s)
        }
    }

    // MARK: Hostile and broken links

    func testLinksForOtherPlacesAreRefused() {
        for s in ["https://tables.lantern-road-games.net.evil.example/at/join", "https://evil.example/at/join",
                  "https://tables.lantern-road-games.net/join", "https://tables.lantern-road-games.net/at/joinx",
                  "https://tables.lantern-road-games.net/at/join/extra", "http://tables.lantern-road-games.net/at/join",
                  "https://me@tables.lantern-road-games.net/at/join", "https://tables.lantern-road-games.net:8443/at/join",
                  "ftp://tables.lantern-road-games.net/at/join", "adventurevoice://open", "adventurevoice://join/more",
                  "adventurevoice://settings", "javascript:alert(1)", "file:///etc/passwd", "mailto:kit@lantern.invalid"] {
            XCTAssertNil(JoinLink.parse(url(s), address: address), s)
        }
    }

    func testBrokenFragmentsAreRefused() {
        let base = "https://tables.lantern-road-games.net/at/join#"
        for f in ["icloud=", "icloud", "icloud=\(token)&icloud=\(token)", "icloud=a%2Fb", "icloud=a/b", "=x",
                  "icloud=\(token)&&", "icloud=" + String(repeating: "a", count: 129),
                  Array(repeating: "k=v", count: 9).joined(separator: "&"), "averyveryverylongkey=1", "k=v=w"] {
            XCTAssertNil(JoinLink.parse(url(base + f), address: address), f)
            XCTAssertNil(JoinLink.parse(url("adventurevoice://join#" + f), address: nil), f)
        }
        // Something a newer app adds is skipped.
        XCTAssertEqual(JoinLink.parse(url(base + "icloud=\(token)&name=Kit"), address: address), .cloud(invite))
        XCTAssertEqual(JoinLink.parse(url(base + "seat=2"), address: address), .nearby)
        // A chat app's tracking tag is ignored.
        XCTAssertEqual(JoinLink.parse(url("https://tables.lantern-road-games.net/at/join?utm_source=chat#icloud=\(token)"), address: address),
                       .cloud(invite))
    }

    func testBrokenRejoinLinksAreRefused() {
        let id = UUID().uuidString
        for s in ["adventurevoice://rejoin", "adventurevoice://rejoin?table=\(id)",
                  "adventurevoice://rejoin?table=\(id)&mode=cloud&mode=nearby",
                  "adventurevoice://rejoin?table=\(id)&table=\(id)&mode=cloud",
                  "adventurevoice://rejoin?table=\(id)&mode=cloud&extra=1",
                  "adventurevoice://rejoin?table=\(id)&mode=cloud#icloud=\(token)",
                  "adventurevoice://rejoin/x?table=\(id)&mode=cloud"] {
            XCTAssertNil(JoinLink.parse(url(s), address: nil), s)
        }
    }

    func testOversizedLinksAreRefusedUnread() {
        let long = "https://tables.lantern-road-games.net/at/join?pad=" + String(repeating: "a", count: 1100)
        XCTAssertNil(JoinLink.parse(url(long), address: address))
        XCTAssertNil(JoinLink.parse(pasted: String(repeating: "x ", count: 3000) + "adventurevoice://join", address: nil))
    }

    // MARK: Which link to show

    func testWithThePlaceholderTheAppBehavesAsBefore() {
        let none = JoinAddress(configured: "https://example.com/adventure-together")
        XCTAssertNil(none)
        XCTAssertEqual(JoinLink.linkToShow(.nearby, address: none).absoluteString, "adventurevoice://join")
        XCTAssertNil(JoinLink.linkToShare(.nearby, address: none), "no dead or untappable link to send")
        XCTAssertEqual(JoinLink.linkToShow(.cloud(invite), address: none), invite.url)
        XCTAssertEqual(JoinLink.linkToShare(.cloud(invite), address: none), invite.url)
        // And no https link is taken for one of ours.
        XCTAssertNil(JoinLink.parse(url("https://example.com/adventure-together/join"), address: none))
    }

    func testWithARealAddressEveryWayInIsTheWebLink() {
        let web = JoinLink.webLink(.nearby, at: address)!
        XCTAssertEqual(JoinLink.linkToShow(.nearby, address: address), web)
        XCTAssertEqual(JoinLink.linkToShare(.nearby, address: address), web)
        let cloud = JoinLink.webLink(.cloud(invite), at: address)!
        XCTAssertEqual(JoinLink.linkToShow(.cloud(invite), address: address), cloud)
        XCTAssertEqual(JoinLink.linkToShare(.cloud(invite), address: address), cloud)
    }

    // MARK: Pasted text

    func testPastedLinksAndMessages() {
        XCTAssertEqual(JoinLink.parse(pasted: "  adventurevoice://join \n", address: nil), .nearby)
        XCTAssertEqual(JoinLink.parse(pasted: "Join my game: <https://tables.lantern-road-games.net/at/join#icloud=\(token)>.", address: address),
                       .cloud(invite))
        XCTAssertEqual(JoinLink.parse(pasted: "Mira says: https://www.icloud.com/share/\(token) see you there!", address: nil), .cloud(invite))
        XCTAssertNil(JoinLink.parse(pasted: "", address: address))
        XCTAssertNil(JoinLink.parse(pasted: "The Lantern Road, tonight at eight", address: address))
        XCTAssertNil(JoinLink.parse(pasted: "https://evil.example/at/join", address: address))
    }

    // MARK: Short table codes

    func testCodesAreSixCharactersWithoutLookAlikes() {
        XCTAssertEqual(TableCode.alphabet.count, 32)
        for c in "ILOU" { XCTAssertFalse(TableCode.alphabet.contains(c)) }
        var g = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let code = TableCode.random(using: &g)
            XCTAssertEqual(code.value.count, TableCode.length)
            XCTAssertTrue(code.value.allSatisfy { TableCode.alphabet.contains($0) })
            XCTAssertEqual(TableCode(typed: code.display), code)
            XCTAssertEqual(TableCode(typed: code.value.lowercased()), code)
        }
    }

    func testCodesShowAndReadOut() {
        let code = TableCode(typed: "K7MP3X")!
        XCTAssertEqual(code.display, "K7M-P3X")
        XCTAssertEqual(code.description, "K7M-P3X")
        XCTAssertEqual(code.spoken, "K, 7, M. P, 3, X.")
    }

    func testWhatAPersonTypesIsForgiven() {
        let code = TableCode(typed: "K7M-P3X")!
        for s in ["k7m p3x", " K7M–P3X ", "k.7.m.p.3.x", "K7M_P3X", "K 7 M - P 3 X"] {
            XCTAssertEqual(TableCode(typed: s), code, s)
        }
        XCTAssertEqual(TableCode(typed: "OIL-UAB")?.value, "011VAB")
        XCTAssertEqual(TableCode(typed: "oil uab"), TableCode(typed: "011VAB"))
    }

    func testNonCodesAreRefused() {
        for s in ["", "K7M", "K7MP3XQ", "K7M!P3X", "K7M/P3X", "K7MP3É", "K７MP3X", "K7M\u{0}P3X",
                  String(repeating: " ", count: 40) + "K7MP3X", "K7M🙂P3X"] {
            XCTAssertNil(TableCode(typed: s), s)
        }
    }

    func testRandomCodesUseTheWholeAlphabet() {
        var g = SeededGenerator(seed: 7)
        var seen = Set<Character>()
        for _ in 0..<200 { seen.formUnion(TableCode.random(using: &g).value) }
        XCTAssertEqual(seen.count, 32)
    }

    // MARK: Looking a table up by its code

    func testMemoryLookupFindsPublishedTables() async throws {
        let codes = MemoryTableCodes()
        let code = TableCode(typed: "K7M-P3X")!
        let nothing = try await codes.find(code)
        XCTAssertNil(nothing)
        try await codes.publish(.cloud(invite), as: code)
        let found = try await codes.find(TableCode(typed: "k7m p3x")!)
        XCTAssertEqual(found, .cloud(invite))
        try await codes.publish(.cloud(invite), as: code)          // the same table again is fine
        do {
            try await codes.publish(.nearby, as: code)
            XCTFail("a code stands for one table")
        } catch { XCTAssertEqual(error as? TableCodeError, .taken) }
        do {
            try await codes.publish(.rejoin(RejoinLink(table: UUID(), mode: .cloud)), as: TableCode(typed: "AAAAAA")!)
            XCTFail("a phone's way back to its seat is never given a code")
        } catch { XCTAssertEqual(error as? TableCodeError, .notShareable) }
        try await codes.withdraw(code)
        let gone = try await codes.find(code)
        XCTAssertNil(gone)
    }
}

/// The same numbers every run.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
