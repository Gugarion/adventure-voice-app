import XCTest

/// The important windows and questions open and stay open until they're closed. Windows used to close again at
/// once when they were attached inside a screen rather than on its root (Views/WindowHost.swift); WindowRulesTests
/// rules that out in the source, and these check it on a simulator, on the layout gallery's sample screens.
final class WindowStaysOpenUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-layoutGallery", screen]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["gallery.\(screen)"].firstMatch.waitForExistence(timeout: 20),
                      "\(screen) didn't open")
        return app
    }

    /// `element` appears, and is still there a few seconds later.
    private func staysOpen(_ element: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(what) didn't open", file: file, line: line)
        sleep(3)
        XCTAssertTrue(element.exists, "\(what) closed by itself", file: file, line: line)
    }

    /// Scrolls down until `element` can be tapped.
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable, "couldn't find \(element)")
    }

    /// "Change this face" on a player's page opens the face editor.
    func testFaceEditorStaysOpen() throws {
        let app = launch("faceSection")
        let change = app.buttons["Change this face"].firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 20), "the player's faces didn't open")
        change.tap()
        let editor = app.navigationBars["Reaction face"]
        staysOpen(editor, "the face editor")
        XCTAssertTrue(app.switches["Animal muzzle"].firstMatch.exists, "the face editor's controls aren't there")
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5), "Cancel didn't close the face editor")
        app.terminate()
    }

    /// A design's line on a name's page opens the design.
    func testADesignOpensFromAPage() throws {
        let app = launch("lookWindows")
        XCTAssertTrue(app.navigationBars["Ser Aldous Brook"].waitForExistence(timeout: 10), "the name's page didn't open")
        let sigil = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Emblem' AND label CONTAINS 'House Corrin sigil'")).firstMatch
        scrollTo(sigil, in: app)
        sigil.tap()
        staysOpen(app.navigationBars["House Corrin sigil"], "the design's window")
        app.terminate()
    }

    /// The "..." on that line takes the design off without opening it.
    func testADesignComesOffOnAPage() throws {
        let app = launch("lookWindows")
        XCTAssertTrue(app.navigationBars["Ser Aldous Brook"].waitForExistence(timeout: 10), "the name's page didn't open")
        let actions = app.buttons["Actions for House Corrin sigil"].firstMatch
        scrollTo(actions, in: app)
        actions.tap()
        let off = app.buttons["Take it off"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 5), "the design's menu didn't open")
        XCTAssertFalse(app.navigationBars["House Corrin sigil"].exists, "the menu opened the design too")
        off.tap()
        XCTAssertTrue(actions.waitForNonExistence(timeout: 5), "the design is still on the page")
        app.terminate()
    }

    /// A character's page: the look editor from Change the look...; Add a design > New design... inside it (build 47
    /// closed it at once); and Where on... for a design the character shows.
    func testLookWindowsStayOpen() throws {
        let app = launch("lookWindows")
        let change = app.buttons["Change the look..."].firstMatch
        XCTAssertTrue(app.navigationBars["Ser Aldous Brook"].waitForExistence(timeout: 10), "the name's page didn't open")

        scrollTo(change, in: app)
        change.tap()
        let add = app.buttons["Add a design"].firstMatch
        staysOpen(add, "the look editor")
        scrollTo(add, in: app)
        add.tap()
        let fromMenu = app.buttons["New design..."].firstMatch
        XCTAssertTrue(fromMenu.waitForExistence(timeout: 5), "the Add a design menu didn't open")
        fromMenu.tap()
        let designSheet = app.navigationBars["New design"]
        staysOpen(designSheet, "New design from a look")
        designSheet.buttons["Cancel"].tap()
        XCTAssertTrue(designSheet.waitForNonExistence(timeout: 5), "Cancel didn't close New design")
        sleep(1)
        XCTAssertTrue(add.exists, "the look editor closed too")

        let design = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'House Corrin sigil'")).firstMatch
        scrollTo(design, in: app)
        design.tap()
        let whereOn = app.alerts["Where on Ser Aldous Brook?"]
        staysOpen(whereOn, "Where on...")
        whereOn.buttons["Cancel"].tap()
        XCTAssertTrue(whereOn.waitForNonExistence(timeout: 5), "Cancel didn't close Where on...")
        XCTAssertTrue(add.exists, "the look editor closed with the question")
        app.terminate()
    }

    /// A picture, the photo buttons and the lobby card, each inside a form's rows, open their window or question.
    func testRowWindowsStayOpen() throws {
        let app = launch("rowWindows")

        // A viewable picture carries the button trait, so it isn't always reported as an image.
        let picture = app.descendants(matching: .any)["storedPicture"].firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 10), "the sample picture isn't there")
        picture.tap()
        let done = app.navigationBars.buttons["Done"].firstMatch
        staysOpen(done, "the picture viewer")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "Done didn't close the picture viewer")

        let usePhoto = app.buttons["Use a photo"].firstMatch
        if usePhoto.waitForExistence(timeout: 3) {         // asked once per phone, until it's allowed
            usePhoto.tap()
            let consent = app.alerts["Send photos to Anthropic?"]
            staysOpen(consent, "the photo question")
            consent.buttons["Cancel"].tap()
            XCTAssertTrue(consent.waitForNonExistence(timeout: 5), "Cancel didn't close the photo question")
        }

        let start = app.buttons["Start the story"].firstMatch
        scrollTo(start, in: app)
        start.tap()
        let question = app.staticTexts["Nobody has joined yet. Start anyway?"].firstMatch
        staysOpen(question, "Start anyway?")
        // A confirmation dialog's Cancel-role choice isn't drawn as a button on newer iOS: tapping outside is the way out.
        let wait = app.buttons["Wait for friends"].firstMatch
        if wait.waitForExistence(timeout: 2) {
            wait.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        }
        XCTAssertTrue(question.waitForNonExistence(timeout: 5), "Wait for friends didn't close the question")

        // A row's "…" button asks before it removes (Views/RowActions.swift), from the screen's root.
        let actions = app.buttons["Actions for the sample note"].firstMatch
        scrollTo(actions, in: app)
        actions.tap()
        let remove = app.buttons["Remove"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "the row's menu didn't open")
        remove.tap()
        let removeQuestion = app.staticTexts["Remove this note?"].firstMatch
        staysOpen(removeQuestion, "Remove this note?")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        XCTAssertTrue(removeQuestion.waitForNonExistence(timeout: 5), "tapping outside didn't close the question")
        app.terminate()
    }

    /// A place's views: Paint a view and a view's Rename open their window from inside the section's rows.
    func testPlaceViewWindowsStayOpen() throws {
        let app = launch("placeViews")

        let paint = app.buttons["Paint a view..."].firstMatch
        scrollTo(paint, in: app)
        paint.tap()
        let paintSheet = app.navigationBars["Paint a view"]
        staysOpen(paintSheet, "Paint a view")
        paintSheet.buttons["Cancel"].tap()
        XCTAssertTrue(paintSheet.waitForNonExistence(timeout: 5), "Cancel didn't close Paint a view")

        let actions = app.buttons["Actions for inside the gatehouse"].firstMatch
        scrollTo(actions, in: app)
        actions.tap()
        let rename = app.buttons["Rename"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5), "the view's menu didn't open")
        rename.tap()
        let renameSheet = app.navigationBars["Rename view"]
        staysOpen(renameSheet, "Rename view")
        renameSheet.buttons["Cancel"].tap()
        XCTAssertTrue(renameSheet.waitForNonExistence(timeout: 5), "Cancel didn't close Rename view")
        app.terminate()
    }
}
