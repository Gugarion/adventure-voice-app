import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What every place that keeps a table's files must do. The checks are written against the port and run on
/// every kind of storage in `places()`, so a new kind is held to the same behaviour by adding it there.
/// The table service (host/table-service) is checked when TABLE_SERVICE_URL and TABLE_SERVICE_TOKEN are set,
/// as the Linux CI job does; without them only the folder is checked.
final class TableDropTests: XCTestCase {
    /// A kind of storage, made empty: `open` gives a fresh handle onto the same place each time it's called,
    /// as two devices would have.
    struct Place {
        let name: String
        let open: () -> any TableDrop
    }

    private var cleanups: [() -> Void] = []

    override func tearDown() {
        cleanups.forEach { $0() }
        cleanups = []
        super.tearDown()
    }

    static var service: (url: URL, token: String)? {
        let env = ProcessInfo.processInfo.environment
        guard let text = env["TABLE_SERVICE_URL"], !text.isEmpty, let url = URL(string: text),
              let token = env["TABLE_SERVICE_TOKEN"], !token.isEmpty else { return nil }
        return (url, token)
    }

    func places() -> [Place] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString)")
        cleanups.append { try? FileManager.default.removeItem(at: folder) }
        var out = [Place(name: "folder") { FolderDrop(root: folder) }]
        if let service = Self.service {
            // The service outlives the test, so each test gets its own table folder there.
            let table = "test-\(UUID().uuidString)"
            out.append(Place(name: "table service") { Within(table, HTTPDrop(base: service.url, token: service.token)) })
        }
        return out
    }

    func testEachPlaceKeepsATable() async {
        for place in places() {
            let drop = place.open(), name = place.name
            let nothing = await drop.read("table.json")
            XCTAssertNil(nothing, "\(name): a file that was never written")
            let wrote = await drop.write("table.json", Data("one".utf8))
            XCTAssertTrue(wrote, name)
            await drop.write("table.json", Data("two".utf8))
            let latest = await drop.read("table.json")
            XCTAssertEqual(latest, Data("two".utf8), "\(name): the newest write wins")
            let wroteEmpty = await drop.write("empty.json", Data())
            let empty = await drop.read("empty.json")
            XCTAssertTrue(wroteEmpty, name)
            XCTAssertEqual(empty, Data(), "\(name): an empty file is still a file")

            await drop.write("moves/b-2.json", Data("{}".utf8))
            await drop.write("moves/a-1.json", Data("{}".utf8))
            await drop.write("moves/notes.txt", Data("x".utf8))
            await drop.write("players/kit.json", Data("{}".utf8))
            let moves = await drop.list("moves")
            XCTAssertEqual(moves, ["a-1.json", "b-2.json"], "\(name): only that folder's .json files, in order")
            let top = await drop.list("")
            XCTAssertEqual(top, ["empty.json", "table.json"], name)
            let nowhere = await drop.list("nowhere")
            XCTAssertEqual(nowhere, [], name)

            await drop.remove("moves/a-1.json")
            await drop.remove("moves/never-there.json")
            let after = await drop.list("moves")
            XCTAssertEqual(after, ["b-2.json"], name)
            let gone = await drop.read("moves/a-1.json")
            XCTAssertNil(gone, name)

            let big = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
            let wroteBig = await drop.write("images/lantern.json", big)
            let readBig = await drop.read("images/lantern.json")
            XCTAssertTrue(wroteBig, name)
            XCTAssertEqual(readBig, big, "\(name): a picture-sized file comes back byte for byte")
        }
    }

    func testNoPlaceTakesAPathThatLeadsOutside() async {
        for place in places() {
            let drop = place.open()
            for path in ["../escape.json", "a/../../escape.json", "/escape.json", "a//b.json", "", "a\\..\\b.json", "./a.json", "a/"] {
                let wrote = await drop.write(path, Data("x".utf8))
                XCTAssertFalse(wrote, "\(place.name): \(path)")
                let read = await drop.read(path)
                XCTAssertNil(read, "\(place.name): \(path)")
            }
        }
    }

    func testAFolderNeverReachesOutsideItself() async {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let drop = FolderDrop(root: base.appendingPathComponent("table"))
        for path in ["../escape.json", "a/../../escape.json"] { await drop.write(path, Data("x".utf8)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: base.appendingPathComponent("escape.json").path))
    }

    func testTwoDevicesMeetInTheSamePlace() async throws {
        for place in places() {
            let host = place.open(), guest = place.open()
            let player = UUID()
            await guest.write("moves/phone1-1000.json", try XCTUnwrap(TableWire.encode(.claim(player))))
            let names = await host.list("moves")
            let data = await host.read("moves/" + (names.first ?? ""))
            guard case .claim(let who)? = data.flatMap(TableWire.decode) else { return XCTFail("\(place.name): the host didn't get the move") }
            XCTAssertEqual(who, player)
        }
    }

    func testTheServiceRefusesAWrongToken() async throws {
        guard let service = Self.service else { throw XCTSkip("TABLE_SERVICE_URL and TABLE_SERVICE_TOKEN are not set") }
        let right = HTTPDrop(base: service.url, token: service.token)
        let wrong = HTTPDrop(base: service.url, token: service.token + "x")
        let path = "test-\(UUID().uuidString)/table.json"
        await right.write(path, Data("kept".utf8))
        let wrote = await wrong.write(path, Data("changed".utf8))
        XCTAssertFalse(wrote)
        let read = await wrong.read(path)
        XCTAssertNil(read)
        await wrong.remove(path)
        let still = await right.read(path)
        XCTAssertEqual(still, Data("kept".utf8))
        await right.remove(path)
    }

    func testAnUnreachableServiceFailsQuietly() async throws {
        let drop = HTTPDrop(base: try XCTUnwrap(URL(string: "http://127.0.0.1:1")), token: "t")
        let wrote = await drop.write("table.json", Data("x".utf8))
        XCTAssertFalse(wrote, "the caller is told to try again")
        let read = await drop.read("table.json")
        XCTAssertNil(read)
        let names = await drop.list("")
        XCTAssertEqual(names, [])
    }

    func testTheServicePathRules() {
        for good in ["table.json", "6F9619FF-8B86-D011-B42D-00C04FC964FF/players/kit.json", "a/b_c-d.e.json"] {
            XCTAssertTrue(HTTPDrop.isValid(good), good)
        }
        for bad in ["", "a b.json", "café.json", ".hidden", "a/.tmp-1", String(repeating: "x", count: 129),
                    Array(repeating: "a", count: 17).joined(separator: "/"), "a?b.json", "a%2e.json"] {
            XCTAssertFalse(HTTPDrop.isValid(bad), bad)
        }
    }
}

/// A drop seen through one folder of another, the way a real table lives under its story's folder.
private struct Within: TableDrop {
    let folder: String
    let inner: any TableDrop
    init(_ folder: String, _ inner: any TableDrop) { self.folder = folder; self.inner = inner }

    /// An empty or bad path stays bad, rather than turning into the folder itself.
    private func full(_ path: String) -> String { path.isEmpty || path.hasPrefix("/") ? "/" : folder + "/" + path }

    func read(_ path: String) async -> Data? { await inner.read(full(path)) }
    func write(_ path: String, _ data: Data) async -> Bool { await inner.write(full(path), data) }
    func remove(_ path: String) async { await inner.remove(full(path)) }
    func list(_ dir: String) async -> [String] { await inner.list(dir.isEmpty ? folder : full(dir)) }
}
