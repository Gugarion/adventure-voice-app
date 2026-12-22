import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The story store keeps stories as plain files, so it works the same on any kind of device.
final class StoryStoreTests: XCTestCase {
    func testAStoryIsSavedFoundAndRemoved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("stories-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StoryStore(root: folder)
        let story = store.createStory(title: "The Lantern Road", bible: "# The Lantern Road\n\nA made-up story.")
        XCTAssertEqual(store.stories().map(\.title), ["The Lantern Road"])
        XCTAssertTrue(store.bible(for: story).contains("A made-up story."))

        store.saveBible("# The Lantern Road\n\nSecond draft.", for: story)
        let again = StoryStore(root: folder)          // as if the app were opened again
        let found = try XCTUnwrap(again.stories().first)
        XCTAssertEqual(found.id, story.id)
        XCTAssertTrue(again.bible(for: found).contains("Second draft."))

        again.delete(found)
        XCTAssertTrue(again.stories().isEmpty)
    }

    func testTheLobbyAndAPicturesViewSurviveSaving() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("stories-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StoryStore(root: folder)
        var story = store.createStory(title: "The Lantern Road", bible: "# The Lantern Road")
        story.lobby = true
        store.save(story)
        store.saveIllustrations([Illustration(chapter: 1, turn: 0, scene: "A lamp on a gate", cast: [], view: "pl-gate",
                                              file: "gate.png", backend: "test")], for: story)

        let again = StoryStore(root: folder)
        let found = try XCTUnwrap(again.stories().first)
        XCTAssertEqual(found.lobby, true)
        XCTAssertEqual(again.illustrations(for: found).first?.view, "pl-gate")
    }

    func testFilesWithoutTheLobbyOrAViewStillOpen() throws {
        let story = try JSONDecoder().decode(StoryMeta.self, from: Data(#"{"title":"The Lantern Road"}"#.utf8))
        XCTAssertEqual(story.title, "The Lantern Road")
        XCTAssertNil(story.lobby)
        let picture = try JSONDecoder().decode(Illustration.self, from: Data(#"{"chapter":1,"turn":2,"file":"gate.png"}"#.utf8))
        XCTAssertEqual(picture.file, "gate.png")
        XCTAssertNil(picture.view)
    }
}
