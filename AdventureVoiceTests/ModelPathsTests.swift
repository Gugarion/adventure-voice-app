import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Downloaded models are found again after an update moves the app's home folder.
final class ModelPathsTests: XCTestCase {
    let oldHome = "/var/mobile/Containers/Data/Application/11111111-2222-3333-4444-555555555555"
    let newHome = "/var/mobile/Containers/Data/Application/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"

    func testSavedRelativeToHome() {
        XCTAssertEqual(ModelPaths.stored(oldHome + "/Library/Caches/models--a--b", home: oldHome), "Library/Caches/models--a--b")
        XCTAssertEqual(ModelPaths.resolve("Library/Caches/models--a--b", home: newHome), newHome + "/Library/Caches/models--a--b")
    }

    func testAnOldFullPathMovesToThisInstall() {
        XCTAssertEqual(ModelPaths.resolve(oldHome + "/Documents/huggingface/x", home: newHome), newHome + "/Documents/huggingface/x")
        XCTAssertEqual(ModelPaths.resolve("/somewhere/else", home: newHome), "/somewhere/else")
    }
}
