#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Which faces in an iPhone picture get painted again larger, so their eyes come out right.
final class FaceTouchUpTests: XCTestCase {
    func testASmallFaceGetsASquareAroundIt() {
        // A face 40 px high, centred at (512, 144) from the top of a 1024 x 576 scene.
        let face = CGRect(x: 0.485, y: 1 - 0.25 - 40.0 / 576 / 2, width: 0.03, height: 40.0 / 576)
        let r = FaceTouchUp.regions(faces: [face], width: 1024, height: 576)
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r[0].width, 88)
        XCTAssertEqual(r[0].height, 88)
        XCTAssertEqual(r[0].midX, 512, accuracy: 2)
        XCTAssertEqual(r[0].midY, 144, accuracy: 2)
    }

    func testTinyAndLargeFacesAreLeftAlone() {
        let tiny = CGRect(x: 0.5, y: 0.5, width: 0.01, height: 0.01)       // under 14 px
        let close = CGRect(x: 0.3, y: 0.2, width: 0.3, height: 0.5)        // a close-up is detailed already
        XCTAssertEqual(FaceTouchUp.regions(faces: [tiny, close], width: 1024, height: 576), [])
    }

    func testSquaresStayInsideAndDontOverlap() {
        let corner = CGRect(x: 0.0, y: 0.9, width: 0.05, height: 0.1)       // top-left corner
        let near = CGRect(x: 0.02, y: 0.88, width: 0.04, height: 0.09)      // overlaps it
        let far = CGRect(x: 0.8, y: 0.3, width: 0.04, height: 0.09)
        let r = FaceTouchUp.regions(faces: [corner, near, far], width: 1024, height: 576)
        XCTAssertEqual(r.count, 2)
        for s in r { XCTAssertTrue(CGRect(x: 0, y: 0, width: 1024, height: 576).contains(s)) }
        XCTAssertEqual(r[0].minX, 0)
        XCTAssertEqual(r[0].minY, 0)
    }

    func testAtMostTwoFaces() {
        let faces = (0..<5).map { CGRect(x: 0.1 + 0.18 * Double($0), y: 0.4, width: 0.04, height: 0.1) }
        XCTAssertEqual(FaceTouchUp.regions(faces: faces, width: 1024, height: 576).count, 2)
        XCTAssertEqual(FaceTouchUp.regions(faces: faces, width: 1024, height: 576, limit: FaceTouchUp.maxSheetFaces).count, 3)
    }

    func testPromptKeepsTheFaceAndAddsNoScenery() {
        let p = FaceTouchUp.prompt()
        XCTAssertTrue(p.hasPrefix("Picture 1 redrawn"))
        XCTAssertTrue(p.contains("same face, sex, age"))
        XCTAssertTrue(p.contains("background as picture 1"))
        XCTAssertTrue(p.contains("No new scenery"))
        XCTAssertTrue(FaceTouchUp.prompt(who: "Mira, tall smuggler").contains("(Mira, tall smuggler)"))
    }

    func testStartsPartWayThroughTheSchedule() {
        let sigmas: [Float] = [1, 0.95, 0.88, 0.78, 0.62, 0.44, 0.3, 0.15, 0]
        XCTAssertEqual(FaceTouchUp.startStep(sigmas: sigmas, denoise: 0.45), 5)
        XCTAssertEqual(FaceTouchUp.startStep(sigmas: sigmas, denoise: 0.01), 7)      // always one step left
        XCTAssertEqual(FaceTouchUp.startStep(sigmas: [1, 0], denoise: 0.45), 0)
    }

    func testMaskChangesOnlyTheFace() {
        XCTAssertLessThan(FaceTouchUp.solid, FaceTouchUp.gone)
        XCTAssertLessThanOrEqual(FaceTouchUp.gone, 0.55)
    }
}
