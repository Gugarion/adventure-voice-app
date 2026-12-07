import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What every place that keeps a table's files must do. `check` is written against the port, so a new kind of
/// storage is held to the same behaviour by adding one line here.
final class TableDropTests: XCTestCase {
    func check(_ drop: any TableDrop, file: StaticString = #filePath, line: UInt = #line) async {
        let nothing = await drop.read("table.json")
        XCTAssertNil(nothing, "a file that was never written", file: file, line: line)
        let wrote = await drop.write("table.json", Data("one".utf8))
        XCTAssertTrue(wrote, file: file, line: line)
        await drop.write("table.json", Data("two".utf8))
        let latest = await drop.read("table.json")
        XCTAssertEqual(latest, Data("two".utf8), "the newest write wins", file: file, line: line)

        await drop.write("moves/b-2.json", Data("{}".utf8))
        await drop.write("moves/a-1.json", Data("{}".utf8))
        await drop.write("moves/notes.txt", Data("x".utf8))
        await drop.write("players/kit.json", Data("{}".utf8))
        let moves = await drop.list("moves")
        XCTAssertEqual(moves, ["a-1.json", "b-2.json"], "only that folder's .json files, in order", file: file, line: line)
        let top = await drop.list("")
        XCTAssertEqual(top, ["table.json"], file: file, line: line)
        let empty = await drop.list("nowhere")
        XCTAssertEqual(empty, [], file: file, line: line)

        await drop.remove("moves/a-1.json")
        await drop.remove("moves/never-there.json")
        let after = await drop.list("moves")
        XCTAssertEqual(after, ["b-2.json"], file: file, line: line)
        let gone = await drop.read("moves/a-1.json")
        XCTAssertNil(gone, file: file, line: line)
    }

    func testAFolderKeepsATable() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        await check(FolderDrop(root: folder))
    }

    func testAFolderNeverReachesOutsideItself() async {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let drop = FolderDrop(root: base.appendingPathComponent("table"))
        for path in ["../escape.json", "a/../../escape.json", "/escape.json", "a//b.json", "", "a\\..\\b.json", "./a.json"] {
            let wrote = await drop.write(path, Data("x".utf8))
            XCTAssertFalse(wrote, path)
            let read = await drop.read(path)
            XCTAssertNil(read, path)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: base.appendingPathComponent("escape.json").path))
    }

    func testTwoDevicesMeetThroughTheSameFolder() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let host = FolderDrop(root: folder), guest = FolderDrop(root: folder)
        let player = UUID()
        await guest.write("moves/phone1-1000.json", try XCTUnwrap(TableWire.encode(.claim(player))))
        let names = await host.list("moves")
        let data = await host.read("moves/" + (names.first ?? ""))
        guard case .claim(let who)? = data.flatMap(TableWire.decode) else { return XCTFail("the host didn't get the move") }
        XCTAssertEqual(who, player)
    }
}
