import XCTest

/// Opens each sample screen of the app's layout gallery at three text sizes, from the default up to the
/// accessibility sizes, and saves a picture of every page of it. A picture is kept in the test results
/// (attachments), and also written as a PNG to LAYOUT_SHOTS_DIR when that's set (pass TEST_RUNNER_LAYOUT_SHOTS_DIR
/// to xcodebuild). The test fails when a button runs off the side of the screen, two buttons overlap, or a picture
/// covers any text (a wide character sheet once spilled over the names in Looks); labels
/// wrapping onto two lines is ruled out in the source (ButtonLabelRulesTests), and the pictures show the rest.
final class LayoutGalleryUITests: XCTestCase {
    static let sizes = [
        "UICTContentSizeCategoryL",                     // the default
        "UICTContentSizeCategoryXXXL",                  // the largest before the accessibility sizes
        "UICTContentSizeCategoryAccessibilityXXL",
    ]

    override func setUp() {
        continueAfterFailure = true
    }

    func testPictures() throws { try check("pictures") }
    func testTalk() throws { try check("talk") }
    func testVote() throws { try check("vote") }
    func testVoteHidden() throws { try check("voteHidden") }
    func testSummary() throws { try check("summary") }
    func testMoments() throws { try check("moments") }
    func testLobby() throws { try check("lobby") }
    func testSettings() throws { try check("settings") }
    func testFaces() throws { try check("faces") }
    func testFaceEditor() throws { try check("faceEditor") }
    func testFaceSection() throws { try check("faceSection") }
    func testOptionReactions() throws { try check("optionReactions") }
    func testTips() throws { try check("tips") }
    func testLooks() throws { try check("looks") }
    func testSheetFix() throws { try check("sheetFix") }
    func testNamePage() throws { try check("namePage") }
    func testNamePageGuest() throws { try check("namePageGuest") }
    func testBodyFacts() throws { try check("bodyFacts") }
    func testBodyFactEdit() throws { try check("bodyFactEdit") }
    func testBodyHeight() throws { try check("bodyHeight") }
    func testBodyWeight() throws { try check("bodyWeight") }
    func testGroupPage() throws { try check("groupPage") }
    func testPeopleCard() throws { try check("peopleCard") }
    func testPlaceViews() throws { try check("placeViews") }
    func testJoinList() throws { try check("joinList") }
    func testTableRules() throws { try check("tableRules") }
    func testTableRulesGuest() throws { try check("tableRulesGuest") }
    func testTableRulesWizard() throws { try check("tableRulesWizard") }
    func testCodex() throws { try check("codex") }
    func testCodexGuest() throws { try check("codexGuest") }
    func testStorySoFar() throws { try check("storySoFar") }
    func testChapterPage() throws { try check("chapterPage") }
    func testChapterPageThin() throws { try check("chapterPageThin") }
    func testChapterPageNoPictures() throws { try check("chapterPageNoPictures") }
    func testChapterPageGuest() throws { try check("chapterPageGuest") }
    func testChapterNotHere() throws { try check("chapterNotHere") }
    func testCodexGuestOlderHost() throws { try check("codexGuestOlderHost") }
    func testChapterPicture() throws { try check("chapterPicture") }
    func testChapterEnd() throws { try check("chapterEnd") }
    func testChapterEndSolo() throws { try check("chapterEndSolo") }
    func testPrivacy() throws { try check("privacy") }
    func testStatsQuestion() throws { try check("statsQuestion") }
    func testSharedScreen() throws { try check("sharedScreen") }
    func testVoices() throws { try check("voices") }
    func testVoiceWaiting() throws { try check("voiceWaiting") }
    func testThemes() throws { try check("themes") }
    func testThemeEditor() throws { try check("themeEditor") }
    func testStoryTheme() throws { try check("storyTheme") }
    func testHome() throws { try check("home") }
    func testHomeFirst() throws { try check("homeFirst") }
    func testHomeAll() throws { try check("homeAll") }
    func testHomeOldStory() throws { try check("homeOldStory") }
    func testOldStory() throws { try check("oldStory") }
    func testUniversePage() throws { try check("universePage") }
    func testUniverseSeed() throws { try check("universeSeed") }
    func testUniverses() throws { try check("universes") }
    func testUniversesNone() throws { try check("universesNone") }
    func testBrowse() throws { try check("browse") }
    func testBrowseEmpty() throws { try check("browseEmpty") }
    func testBrowseOffline() throws { try check("browseOffline") }
    func testBrowseTooOld() throws { try check("browseTooOld") }
    func testLibraryPage() throws { try check("libraryPage") }
    func testLibraryDownloading() throws { try check("libraryDownloading") }
    func testLibraryRefused() throws { try check("libraryRefused") }
    func testUniversePageUpdate() throws { try check("universePageUpdate") }
    func testUniversePagePictures() throws { try check("universePagePictures") }
    func testUniversePagePlain() throws { try check("universePagePlain") }
    func testUniversePageNew() throws { try check("universePageNew") }
    func testHomeInParchment() throws { try check("home", theme: "parchment") }
    func testTours() throws { try check("tours") }
    func testWelcome() throws { try check("welcome") }
    func testUniverse() throws { try check("universe") }
    func testUniverseBeside() throws { try check("universeBeside") }
    func testUniverseUpdate() throws { try check("universeUpdate") }
    func testUniverseEraGone() throws { try check("universeEraGone") }
    func testEraPicker() throws { try check("eraPicker") }
    func testRowActions() throws { try check("rowActions") }
    // The widest type families: Storybook (serif) and Terminal (monospaced).
    func testPlay() throws { try check("play") }
    func testPlayNoPicture() throws { try check("playNoPicture") }
    func testPlayGroup() throws { try check("playGroup") }
    func testPlaySpeakers() throws { try check("playSpeakers") }
    func testPlayJoined() throws { try check("playJoined") }

    /// The host's real Play screen in a chapter of forty turns: it opens at the latest turn, scrolls all the way back to
    /// the first without ever stalling, and jumps to the latest again.
    func testLongChapter() throws {
        for size in [Self.sizes[0], Self.sizes[2]] {
            let place = "longChapter at " + size.replacingOccurrences(of: "UICTContentSizeCategory", with: "")
            let app = XCUIApplication()
            app.launchArguments = ["-layoutGallery", "longChapter", "-UIPreferredContentSizeCategoryName", size]
            app.launch()
            func shows(_ words: String) -> XCUIElement {
                app.descendants(matching: .any)
                    .matching(NSPredicate(format: "identifier == 'storyStage.picture' AND label BEGINSWITH %@", words)).firstMatch
            }
            let latest = app.buttons["Jump to the latest part of the story"]
            XCTAssertTrue(shows("Ser Aldous").waitForExistence(timeout: 30), "\(place): it doesn't open at the latest turn")
            save(XCUIScreen.main.screenshot(), name: place.replacingOccurrences(of: " at ", with: "-") + "-1")
            var slowest = 0.0, swipes = 0
            while !shows("Rain drums").exists, swipes < 90 {
                let start = Date()
                app.swipeDown(velocity: 6000)
                slowest = max(slowest, Date().timeIntervalSince(start))
                swipes += 1
            }
            XCTAssertTrue(shows("Rain drums").waitForExistence(timeout: 5), "\(place): \(swipes) swipes back never reached the first turn")
            XCTAssertLessThan(slowest, 15, "\(place): a swipe took \(Int(slowest)) seconds")
            print("\(place): \(swipes) swipes, the slowest took \(slowest) seconds")
            save(XCUIScreen.main.screenshot(), name: place.replacingOccurrences(of: " at ", with: "-") + "-2")
            XCTAssertTrue(latest.waitForExistence(timeout: 5), "\(place): no way back to the latest turn")
            if latest.exists { latest.tap() }
            XCTAssertTrue(shows("Ser Aldous").waitForExistence(timeout: 10), "\(place): the jump didn't reach the latest turn")
            // At the end of the story, a new move is followed, down to the thinking row under it.
            swipes = 0
            while latest.exists, swipes < 20 { app.swipeUp(velocity: 3000); swipes += 1 }
            XCTAssertFalse(latest.exists, "\(place): \(swipes) swipes never reached the end")
            app.buttons["Add a move"].tap()
            Thread.sleep(forTimeInterval: 1.5)                      // the scroll to it
            let move = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Wait for me at the gate'")).firstMatch
            XCTAssertTrue(move.exists && move.isHittable, "\(place): a new move isn't in view")
            XCTAssertFalse(latest.exists, "\(place): a new move left the reader behind")
            save(XCUIScreen.main.screenshot(), name: place.replacingOccurrences(of: " at ", with: "-") + "-3")
            app.terminate()
        }
    }

    func testPlayInParchment() throws { try check("play", theme: "parchment") }
    func testPlayInStarlight() throws { try check("play", theme: "starlight") }
    func testVoteInParchment() throws { try check("vote", theme: "parchment") }
    func testSharedScreenInStarlight() throws { try check("sharedScreen", theme: "starlight") }
    func testThemesInStarlight() throws { try check("themes", theme: "starlight") }

    private func check(_ screen: String, theme: String? = nil) throws {
        for size in Self.sizes {
            let app = XCUIApplication()
            app.launchArguments = ["-layoutGallery", screen, "-UIPreferredContentSizeCategoryName", size]
                + (theme.map { ["-layoutTheme", $0] } ?? [])
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)["gallery.\(screen)"].firstMatch.waitForExistence(timeout: 20),
                          "\(screen) didn't open at \(size)")
            let short = size.replacingOccurrences(of: "UICTContentSizeCategory", with: "") + (theme.map { "-" + $0 } ?? "")
            if pictures(app).firstMatch.exists {
                Thread.sleep(forTimeInterval: 1)                // a picture's pixels arrive just after its place does
            } else if screen == "placeViews" || screen == "home" || screen == "universePage" {
                XCTFail("\(screen) at \(short): no pictures found, so the picture check would check nothing")
            }
            if screen.hasPrefix("play") { checkJump(app, where: "\(screen) at \(short)") }
            var last: Data?, named = false, ended = false
            for page in 1...(screen.hasPrefix("home") || screen.hasPrefix("universePage") || screen.hasPrefix("browse") || screen.hasPrefix("library") || screen == "universes" || screen == "universeSeed" || screen == "settings" ? 12 : 6) {     // these run down the page at the largest sizes
                let shot = XCUIScreen.main.screenshot()
                let png = shot.pngRepresentation
                if png == last { ended = true; break }          // scrolled to the end
                last = png
                save(shot, name: "\(screen)-\(short)-\(page)")
                checkButtons(app, where: "\(screen) at \(short), page \(page)")
                checkPictures(app, where: "\(screen) at \(short), page \(page)")
                if screen == "playSpeakers", !named {
                    let words = NSPredicate(format: "label BEGINSWITH 'Mira of the Fens: '")
                    named = app.descendants(matching: .any).matching(words).firstMatch.exists
                }
                if screen == "settings" {                       // along the margin: a swipe that lands on a slider moves nothing
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.8))
                        .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.25)))
                } else {
                    app.swipeUp()
                }
            }
            if screen == "playSpeakers" { XCTAssertTrue(named, "\(screen) at \(short): no line says who speaks it") }
            if screen == "playJoined", ended {
                XCTAssertFalse(app.buttons["Jump to the latest part of the story"].exists, "\(screen) at \(short): at the end, but it doesn't know")
            }
            if screen == "playJoined" { checkStageFollows(app, where: "\(screen) at \(short)") }
            app.terminate()
        }
    }

    /// The Play screen opens jumped to its second turn, which must start just below the stage: not under it, and
    /// not far down with a gap. The stage must follow: that turn's picture really drawn, or the title card.
    private func checkJump(_ app: XCUIApplication, where place: String) {
        let stage = self.stage(app), turn = app.staticTexts["storyTurn1"]
        guard stage.waitForExistence(timeout: 5), turn.waitForExistence(timeout: 5) else {
            return XCTFail("\(place): the stage or the turn it opens at is missing")
        }
        let gap = turn.frame.minY - stage.frame.maxY
        XCTAssertTrue(gap > -2 && gap < 60, "\(place): the turn starts \(Int(gap)) points below the stage")
        let wanted = place.hasPrefix("playNoPicture")
            ? NSPredicate(format: "identifier == 'storyStage.card' AND label == 'Chapter 4'")
            : NSPredicate(format: "identifier == 'storyStage.picture' AND label BEGINSWITH 'Ser Aldous'")
        XCTAssertTrue(app.descendants(matching: .any).matching(wanted).firstMatch.waitForExistence(timeout: 5),
                      "\(place): the stage shows \"\(self.stage(app).label)\" (\(self.stage(app).identifier)), not the turn being read")
    }

    /// Scrolled back up to the first turn, the stage shows that turn's picture again.
    private func checkStageFollows(_ app: XCUIApplication, where place: String) {
        let first = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'storyStage.picture' AND label BEGINSWITH 'Rain drums'")).firstMatch
        for _ in 1...12 where !first.waitForExistence(timeout: 1.5) { app.swipeDown() }
        XCTAssertTrue(first.waitForExistence(timeout: 5), "\(place): scrolled back to the first turn, the stage shows \"\(self.stage(app).label)\"")
    }

    private func stage(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'storyStage'")).firstMatch
    }

    /// Every StoredImage, whatever kind of element it counts as (one that opens on a tap is a button too).
    private func pictures(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "storedPicture")
    }

    private func save(_ shot: XCUIScreenshot, name: String) {
        let a = XCTAttachment(screenshot: shot)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["LAYOUT_SHOTS_DIR"], !dir.isEmpty {
            let folder = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
        }
    }

    /// Where a button is, for a failure message: "x 20...180, y 400...444".
    private func box(_ f: CGRect) -> String { "(x \(Int(f.minX))...\(Int(f.maxX)), y \(Int(f.minY))...\(Int(f.maxY)))" }

    /// One button sits inside the other, give or take a point and a half: a menu's button holds an unnamed inner
    /// button of its own, whose frame can be rounded a point off the outer one.
    private func holds(_ outer: CGRect, _ inner: CGRect) -> Bool { outer.insetBy(dx: -1.5, dy: -1.5).contains(inner) }

    /// A button with one line of words and a picture (a finished chapter's card on Home): the line is reported as big as
    /// the whole button, so its real place isn't known, and the picture inside isn't covering it.
    private func isWholeButton(_ text: CGRect, around picture: CGRect, _ app: XCUIApplication) -> Bool {
        holds(text, picture) && app.buttons.allElementsBoundByIndex.contains { $0.exists && holds($0.frame, text) && holds(text, $0.frame) }
    }

    /// No picture (StoredImage, found by its identifier) covers any text or runs off the side of the screen.
    private func checkPictures(_ app: XCUIApplication, where place: String) {
        let screen = app.windows.firstMatch.frame
        // A picture scrolled up under the navigation bar isn't covering the bar's title: only what's below it counts.
        let bar = app.navigationBars.firstMatch
        let top = bar.exists ? bar.frame.maxY : screen.minY
        let below = CGRect(x: screen.minX - 2000, y: top, width: screen.width + 4000, height: max(0, homeFloor(app, screen) - top))
        let rows = sidewaysRows(app)
        let pictures = self.pictures(app).allElementsBoundByIndex
            .filter(\.exists).map { ($0.label, $0.frame.intersection(below)) }
            .filter { !$0.1.isNull && !$0.1.isEmpty && $0.1.intersects(screen) }
        guard !pictures.isEmpty else { return }
        let texts = app.staticTexts.allElementsBoundByIndex.filter(\.exists)
            .map { ($0.label, $0.frame, $0.identifier == "pictureCard") }.filter { !$0.1.isEmpty && $0.1.intersects(screen) }
        for (picture, p) in pictures {
            if p.minX < screen.minX - 1 || (p.maxX > screen.maxX + 1 && !goesOn(p, in: rows)) {
                XCTFail("\(place): picture \"\(picture)\" \(box(p)) runs off the screen")
            }
            for (text, t, isCard) in texts where !(isCard && holds(t, p)) {
                let overlap = p.intersection(t)
                if !overlap.isNull, overlap.width > 2, overlap.height > 2, !isWholeButton(t, around: p, app) {
                    XCTFail("\(place): picture \"\(picture)\" \(box(p)) covers \"\(text.prefix(40))\" \(box(t))")
                }
            }
        }
    }

    /// Home's rows of cards that scroll sideways: their cards go on past the right edge on purpose. They're checked at
    /// rest, so nothing in them may start left of the screen, and the first card has to fit whole.
    private func sidewaysRows(_ app: XCUIApplication) -> [CGRect] {
        app.scrollViews.matching(identifier: "sidewaysRow").allElementsBoundByIndex.filter(\.exists).map(\.frame)
    }

    /// In a sideways row and past its first card.
    private func goesOn(_ f: CGRect, in rows: [CGRect]) -> Bool {
        rows.contains { $0.minY - 1 <= f.minY && f.maxY <= $0.maxY + 1 && f.minX > $0.minX + 100 }
    }

    /// Where the buttons that stay at the bottom of Home or a universe's page begin: what scrolled under them is out of sight.
    private func homeFloor(_ app: XCUIApplication, _ screen: CGRect) -> CGFloat {
        let bar = app.descendants(matching: .any)["homeBar"].firstMatch
        return bar.exists ? bar.frame.minY : screen.maxY
    }

    /// Every button on screen fits across it, and no two overlap.
    private func checkButtons(_ app: XCUIApplication, where place: String) {
        let screen = app.windows.firstMatch.frame
        // A list scrolls on under the navigation bar (faded out by the system), so only the part of a button below
        // the bar counts. The bar's own buttons, such as Done, are checked whole, and the bar ends below the
        // lowest of them: a glass Done button can reach a little below the bar's own frame. A button wholly under
        // the bar is out of sight and isn't checked at all.
        let bar = app.navigationBars.firstMatch
        let barFrames = bar.exists ? bar.buttons.allElementsBoundByIndex.filter(\.exists).map(\.frame) : []
        let barBottom = ([bar.exists ? bar.frame.maxY : screen.minY] + barFrames.map(\.maxY)).max() ?? screen.minY
        // The Play screen's stage hides what scrolls under it, like the bar. Its own buttons are checked whole.
        let stage = self.stage(app)
        let stageFrame = stage.exists ? stage.frame : .null
        let covered = stageFrame.isNull ? barBottom : max(barBottom, stageFrame.maxY)
        let onStage = Set(["Picture options", "New painting ready"])
        // Likewise the row at the bottom of the Play screen, for the "..." of a turn that scrolled under it.
        let invite = app.buttons["Invite"]
        // On a joined phone it's the box to type in, with the padding above it.
        let typeBox = app.descendants(matching: .any)["typeBox"].firstMatch
        let floor = stage.exists && invite.exists ? invite.frame.minY
            : stage.exists && typeBox.exists ? typeBox.frame.minY - 16 : screen.maxY
        let rows = sidewaysRows(app)
        let homeFloor = self.homeFloor(app, screen)
        let atBottom = Set(["New story", "Join friends", "Start a story here", "Make a universe"])
        let barButtons = Set(barFrames.map { "\($0)" })
        let shown = app.buttons.allElementsBoundByIndex.compactMap { b -> (String, CGRect)? in
            guard b.exists else { return nil }
            var f = b.frame
            if b.identifier.hasPrefix("storyStage") { return nil }      // the whole picture is a button, with others on it
            if b.label == "Jump to the latest part of the story" { return nil }     // floats over the story on purpose
            if !barButtons.contains("\(f)"), !onStage.contains(b.label), b.identifier != "stageFace", f.minY < covered {
                guard f.maxY > covered else { return nil }
                f = CGRect(x: f.minX, y: covered, width: f.width, height: f.maxY - covered)
            }
            // The menu's button holds an unnamed one of its own, which scrolls under the row with it.
            if b.label == "More for this part of the story" || b.label.isEmpty, f.maxY > floor {
                guard f.minY < floor else { return nil }
                f.size.height = floor - f.minY
            }
            if !atBottom.contains(b.label), f.maxY > homeFloor {
                guard f.minY < homeFloor else { return nil }
                f.size.height = homeFloor - f.minY
            }
            guard f.height > 2, !f.isEmpty, f.maxY > screen.minY, f.minY < screen.maxY else { return nil }
            return (b.label, f)
        }
        for (label, f) in shown where f.minX < screen.minX - 1 || (f.maxX > screen.maxX + 1 && !goesOn(f, in: rows)) {
            XCTFail("\(place): \"\(label)\" runs off the screen (\(Int(f.minX))...\(Int(f.maxX)) of \(Int(screen.width)))")
        }
        for i in shown.indices {
            for j in shown.indices where j > i {
                let overlap = shown[i].1.intersection(shown[j].1)
                if !overlap.isNull, overlap.width > 2, overlap.height > 2,
                   !holds(shown[i].1, shown[j].1), !holds(shown[j].1, shown[i].1) {   // a button inside a row's own button is fine
                    XCTFail("\(place): \"\(shown[i].0)\" \(box(shown[i].1)) and \"\(shown[j].0)\" \(box(shown[j].1)) overlap")
                }
            }
        }
    }
}
