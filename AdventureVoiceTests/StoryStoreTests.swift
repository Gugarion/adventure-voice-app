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
}
