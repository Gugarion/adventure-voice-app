import Foundation
import XCTest
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Over iCloud everyone at the table can read and write every file. What a player sends opens only on the host's
/// phone, and what isn't theirs, isn't whole or isn't in its place is never taken for a move. Keys are made up.
final class TableSealTests: XCTestCase {
    struct Phone {
        let signing = TableSeal.SigningKey(), agreement = TableSeal.AgreementKey()
        var id: String { TableSeal.phoneID(signing: signing.publicKey, agreement: agreement.publicKey) }
        var hostKey: String { TableSeal.hostKey(agreement.publicKey) }
    }

    let host = Phone(), player = Phone(), other = Phone()
    let story = "6F0C2F0E-0000-4000-8000-000000000001"
    let body = Data(#"{"message":{"secret":{"_0":"I pocket the brass key"}}}"#.utf8)
    let when = Date(timeIntervalSince1970: 1_733_283_478)

    func path(_ phone: Phone, story: String? = nil, later: TimeInterval = 0) -> String {
        "\(story ?? self.story)/moves/\(CloudRules.moveFile(phone: phone.id, at: when.addingTimeInterval(later)))"
    }

    func seal(_ body: Data? = nil, from phone: Phone? = nil, to key: String? = nil) throws -> Data {
        let phone = phone ?? player
        return try XCTUnwrap(TableSeal.sealMove(body ?? self.body, path: path(phone), to: key ?? host.hostKey, signing: phone.signing))
    }

    func open(_ data: Data, at path: String? = nil, on phone: Phone? = nil) -> TableSeal.Opened {
        TableSeal.openMove(data, path: path ?? self.path(player), agreement: (phone ?? host).agreement)
    }

    /// The same file with one part changed.
    func changed(_ data: Data, _ change: (inout TableSeal.SealedMove) -> Void) throws -> Data {
        var move = try JSONDecoder().decode(TableSeal.SealedMove.self, from: data)
        change(&move)
        return try JSONEncoder().encode(move)
    }

    // MARK: Moves

    func testAMoveOpensOnTheHostsPhone() throws {
        XCTAssertEqual(open(try seal()), .move(phone: player.id, body: body))
        let photo = Data((0..<900_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        XCTAssertEqual(open(try seal(photo)), .move(phone: player.id, body: photo))
    }

    func testNothingReadableIsInTheFile() throws {
        let file = try seal()
        let move = try JSONDecoder().decode(TableSeal.SealedMove.self, from: file)
        for bytes in [file, move.key, move.sealed, move.signature] {
            XCTAssertNil(bytes.range(of: Data("brass key".utf8)))
            XCTAssertNil(bytes.range(of: Data("secret".utf8)))
        }
    }

    func testTheSameMoveIsSealedDifferentlyEachTime() throws {
        let a = try JSONDecoder().decode(TableSeal.SealedMove.self, from: seal())
        let b = try JSONDecoder().decode(TableSeal.SealedMove.self, from: seal())
        XCTAssertNotEqual(a.key, b.key)
        XCTAssertNotEqual(a.sealed, b.sealed)
    }

    func testAChangedFileIsForged() throws {
        let file = try seal()
        XCTAssertEqual(open(try changed(file) { $0.to = other.hostKey }), .forged)
        XCTAssertEqual(open(try changed(file) { $0.key[$0.key.startIndex] ^= 1 }), .forged)
        XCTAssertEqual(open(try changed(file) { $0.sealed[$0.sealed.startIndex] ^= 1 }), .forged)
        XCTAssertEqual(open(try changed(file) { $0.signature[$0.signature.startIndex] ^= 1 }), .forged)
    }

    /// The signature covers the parts one after another, so bytes moved across a border would still match it.
    func testBytesMovedFromOnePartToTheNextAreForged() throws {
        XCTAssertEqual(open(try changed(try seal()) { m in
            m.sealed = Data(m.key.suffix(1)) + m.sealed
            m.key = Data(m.key.dropLast())
        }), .forged)
        // An encapsulated key that happens to hold a line break, split there.
        let to = host.hostKey, rest = Data(repeating: 7, count: 32)
        let context = Data("adventure-together move 1\n\(path(player))\n\(to)\n".utf8)
        let signature = try player.signing.signature(for: context + Data("ab\n".utf8) + rest + Data([1, 2, 3]))
        let split = TableSeal.SealedMove(to: to + "\nab", key: rest, sealed: Data([1, 2, 3]), signature: signature)
        XCTAssertEqual(open(try JSONEncoder().encode(split)), .forged)
    }

    func testAMoveCountsOnlyInItsOwnPlace() throws {
        let file = try seal()
        XCTAssertEqual(open(file, at: path(player, story: "6F0C2F0E-0000-4000-8000-000000000002")), .forged)
        XCTAssertEqual(open(file, at: path(player, later: 60)), .forged)
        XCTAssertEqual(open(file, at: path(other)), .forged)
        XCTAssertEqual(open(file, at: "\(story)/moves/\(player.id).json"), .forged)
        XCTAssertEqual(open(file, at: "\(story)/moves/nobody-1733283478000.json"), .forged)
    }

    /// A player who can't read someone else's move can't send it as their own either.
    func testSomeoneElsesMoveSignedAgainDoesntOpen() throws {
        let stolen = try changed(try seal()) { m in
            let context = Data("adventure-together move 1\n\(path(other))\n\(host.hostKey)\n".utf8)
            m.signature = try! other.signing.signature(for: context + m.key + m.sealed)
        }
        XCTAssertEqual(open(stolen, at: path(other)), .unknown)
    }

    func testAMoveForAnotherHostKeyIsKnownAsSuch() throws {
        XCTAssertEqual(open(try seal(), on: other), .otherKey(phone: player.id))
        XCTAssertEqual(open(try seal(to: other.hostKey)), .otherKey(phone: player.id))
    }

    func testWhatOlderBuildsWroteIsUnknown() throws {
        // Signed but readable (version 13), and a bare move.
        let old = try JSONSerialization.data(withJSONObject: ["phone": player.id, "body": body.base64EncodedString(),
                                                              "signature": Data(count: 64).base64EncodedString()])
        XCTAssertEqual(open(old), .unknown)
        XCTAssertEqual(open(body), .unknown)
        XCTAssertEqual(open(Data()), .unknown)
    }

    func testNothingIsSealedForAKeyThatIsntOne() {
        for bad in ["", "not a key", String(host.hostKey.dropLast(4)), host.hostKey + "AAAA", host.id] {
            XCTAssertFalse(TableSeal.isHostKey(bad), bad)
            XCTAssertNil(TableSeal.sealMove(body, path: path(player), to: bad, signing: player.signing), bad)
        }
        XCTAssertTrue(TableSeal.isHostKey(host.hostKey))
    }

    /// Every kind of phone has to read what the others write: this file was made on Linux.
    func testAFileMadeElsewhereOpensHere() throws {
        let signing = try TableSeal.SigningKey(rawRepresentation: Data(repeating: 1, count: 32))
        let agreement = try TableSeal.AgreementKey(rawRepresentation: Data(repeating: 2, count: 32))
        let hostAgreement = try TableSeal.AgreementKey(rawRepresentation: Data(repeating: 3, count: 32))
        let id = TableSeal.phoneID(signing: signing.publicKey, agreement: agreement.publicKey)
        let path = "\(story)/moves/\(CloudRules.moveFile(phone: id, at: when))"
        XCTAssertEqual(TableSeal.openMove(Data(Self.fixed.utf8), path: path, agreement: hostAgreement), .move(phone: id, body: body))
    }

    static let fixed = #"{"key":"cyt4nTkRMnFPUoeiUCWGywpbUbToYWYat\/KoVuT0sHA=","sealed":"o+k0ZQYkYVT3E+AQKx90wNy\/xKH5ZlnVycO9Dns1Rr93CnmvsPX0TAB+cFcEwaJc+v4QF3YvtRFf+F1YSkYmMh3lHk7o5A==","signature":"dElcZ+5+tK66Z6OqLR4yVfHmYnrbM5SihalgluTlNg9CUd2ZC5QZvTdrKbGIKyTzR6dHhNSNuG1bNKNAhffvCA==","to":"Xf7dO2vUf2-ijuFdlp1bsOpTd01Ii9r53xxuASSz7yI"}"#

    // MARK: A player's own file

    func testAPlayersFileOpensOnTheirPhoneOnly() throws {
        let file = try XCTUnwrap(TableSeal.sealSeat(body, for: player.id, agreement: host.agreement))
        XCTAssertNil(file.range(of: Data("brass key".utf8)))
        XCTAssertEqual(TableSeal.openSeat(file, hostKey: host.hostKey, agreement: player.agreement), body)
        XCTAssertNil(TableSeal.openSeat(file, hostKey: host.hostKey, agreement: other.agreement))
        XCTAssertNil(TableSeal.openSeat(file, hostKey: other.hostKey, agreement: player.agreement))
        XCTAssertNil(TableSeal.openSeat(file, hostKey: "not a key", agreement: player.agreement))
        XCTAssertNil(TableSeal.sealSeat(body, for: "not a phone", agreement: host.agreement))
        var text = String(decoding: file, as: UTF8.self)
        let at = text.index(text.startIndex, offsetBy: 30)
        text.replaceSubrange(at...at, with: text[at] == "A" ? "B" : "A")
        XCTAssertNil(TableSeal.openSeat(Data(text.utf8), hostKey: host.hostKey, agreement: player.agreement))
        // And it never passes for a move, though the host's same key made it.
        XCTAssertEqual(open(file), .unknown)
    }

    // MARK: All the way through a table's files

    func testAMoveTravelsThroughTheTablesFiles() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("seal-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let sent = path(player)
        XCTAssertTrue(HTTPDrop.isValid(sent), "the table service takes the path too")
        var box = CloudOutbox()
        box.add(path: sent, move: body, choice: nil)
        let theirs = FolderDrop(root: folder), hosts = FolderDrop(root: folder)
        for item in box.unwritten {
            let sealed = try XCTUnwrap(TableSeal.sealMove(item.move, path: item.path, to: host.hostKey, signing: player.signing))
            let written = await theirs.write(item.path, sealed)
            XCTAssertTrue(written)
            box.markWritten(item.path, at: Date())
        }
        XCTAssertTrue(box.items.isEmpty)
        let names = await hosts.list("\(story)/moves")
        XCTAssertEqual(names.count, 1)
        let found = "\(story)/moves/\(try XCTUnwrap(names.first))"
        let read = await hosts.read(found)
        XCTAssertEqual(open(try XCTUnwrap(read), at: found), .move(phone: player.id, body: body))
    }
}
