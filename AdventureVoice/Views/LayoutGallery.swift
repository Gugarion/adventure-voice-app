#if DEBUG
import SwiftUI
import UIKit

/// Test builds only: the screens most likely to break at large text, filled with made-up sample state, so the
/// layout UI tests (AdventureVoiceUITests) can open each one at several text sizes and save a picture of it.
/// Opened with the launch argument `-layoutGallery <screen>`; release builds don't have it.
struct LayoutGallery: View {
    enum Screen: String, CaseIterable {
        case talk                             // the mic: listening, about to send, about to listen
        case pictures, vote, voteHidden, summary, moments, lobby, settings, faces, faceEditor, faceSection, optionReactions, tips, looks, sheetFix
        case tableRules, tableRulesGuest, tableRulesWizard, codex, codexGuest, storySoFar, privacy, statsQuestion, sharedScreen
        case themes, themeEditor, storyTheme
        case play, playNoPicture, playGroup   // the Play screen's stage with the story under it
        case playSpeakers                     // eight people talking in one turn
        case playJoined                       // the same on a joined phone, with its own controls
        case longChapter                      // the real Play screen at the end of a long chapter
        case voices, voiceWaiting             // the characters' voices, one still to be made, and that one's page
        case home, homeFirst, homeAll     // Home with stories, Home on a new phone, and All stories
        case homeOldStory, oldStory       // a story of another format: first on Home, and opened
        case universePage, universePagePlain, universePageNew     // a universe's page: with pictures, without, and brand new
        case universeSeed                 // Save a starting point, replacing an older one, with something in every section
        case universes, universesNone     // the list of universes, and without any
        case browse, browseEmpty, browseOffline, browseTooOld       // the library: a card of every kind, and its notices
        case libraryPage, libraryDownloading, libraryRefused        // one universe of it, and its download
        case universePageUpdate           // a universe's page with an update to download
        case universePagePictures         // its pictures, approved and not
        case tours, welcome
        case universe                     // a shared universe's page, before it's added
        case universeBeside               // the same, for a file that uses the id of one of ours
        case universeUpdate               // Update from universe, with something in every section
        case universeEraGone              // Update from universe when the story's era is gone, with an Undo left
        case eraPicker                    // New story's choice of era
        case chapterPage, chapterPageThin // a chapter's page: a long chapter, and one with nothing kept
        case chapterPageNoPictures // a chapter played without pictures: what happened, its choices, highlights
        case chapterPageGuest, chapterNotHere // on a joined phone: with some of its pictures, and before its page has come
        case codexGuestOlderHost          // a joined phone's Codex when the host's app doesn't send chapters
        case chapterPicture               // a picture with the words it was painted for
        case chapterEnd, chapterEndSolo   // the card at a chapter's end, a joined phone's under the host's; and in solo play
        case rowActions                   // rows with their "…" button
        case namePage, namePageGuest      // a name's page on the host's phone and on a joined phone
        case bodyFacts, bodyFactEdit      // "Body" on a character's page with every kind of line, and changing one
        case bodyHeight, bodyWeight       // a height and a weight in either unit
        case groupPage                    // a house's page: no look, but the designs its people share
        case peopleCard                   // a people's card: details in both lists, one with no answer to tap, and what can be put back
        case placeViews                   // a place's views on its page
        case joinList                     // tables found nearby, one with a host whose app is too old
        case lookWindows, rowWindows      // the window tests (WindowStaysOpenUITests), not the layout pictures
    }

    let screen: Screen

    /// The theme the screen is drawn in: Ember, or one asked for with `-layoutTheme <id>`, so the widest type
    /// families (Storybook, Terminal) are checked too.
    static var theme: Theme {
        UserDefaults.standard.string(forKey: "layoutTheme").flatMap { id in Theme.defaults.first { $0.id == id } } ?? .ember
    }

    /// A made-up custom theme with one pair that's hard to read, so the editor shows its suggestion.
    private static var sampleTheme: Theme {
        var t = Theme(id: "custom-sample", name: "Lantern Road at Dusk", dark: Theme.defaults[1].dark, light: Theme.defaults[1].light,
                      type: .storybook)
        t.dark.quietText = "#4A4038"
        return t
    }

    /// The screen asked for at launch, if any.
    static var requested: Screen? {
        UserDefaults.standard.string(forKey: "layoutGallery").flatMap(Screen.init(rawValue:))
    }

    // Made-up players.
    private static let ana = UUID(), ben = UUID(), cleo = UUID()
    private static let storyID = UUID()
    private static let names = [ana: "Anastasia", ben: "Ben", cleo: "Cleo"]
    private static let options = [
        TurnOption(letter: "A", text: "Slip through the maintenance shaft before the patrol comes back around."),
        TurnOption(letter: "B", text: "Bluff your way past the guards with the stolen badge."),
        TurnOption(letter: "C", text: "Wait in the dark and listen."),
    ]
    /// A story row's actions, as Home gives them.
    private static let storyRowActions = [
        RowAction(title: "Rename", systemImage: "pencil"),
        RowAction(title: "Move to universe", systemImage: "globe", inSwipe: false,
                  choices: [RowAction(title: "None (standalone)", systemImage: "circle")]),
        RowAction.removeAsked("Delete") {},
    ]

    var body: some View {
        Group {
            if screen == .settings {
                SettingsView()
            } else if screen == .privacy {
                // Settings > Privacy with sharing on, so the address box shows too.
                NavigationStack { PrivacySettingsView(model: Self.stats) }
            } else if screen == .statsQuestion {
                StatsQuestionView(model: Self.stats)
            } else if screen == .tableRules {
                // The host's Table rules page at a table with friends: live controls, house rules in their words,
                // a "Change..." button per wizard page, and the table's content limits.
                TableRulesPage(values: Self.tableRulesValues, host: Self.noChanges, proposeStyle: { _ in })
            } else if screen == .tableRulesWizard {
                // The first page of the table rules wizard: house rules chosen, with words typed in their box.
                TableRulesWizard(rules: Self.tableRules, save: { _ in })
            } else if screen == .tableRulesGuest {
                // The same page on a joined phone: values only, with its own sound switch.
                TableRulesPage(values: Self.tableRulesValues, host: nil, proposeStyle: { _ in },
                               sound: AnyView(GuestScreenSound(inRoom: .constant(true))))
            } else if screen == .play || screen == .playNoPicture || screen == .playGroup || screen == .playSpeakers {
                NavigationStack { PlayStageSample(screen: screen, pictures: [Self.sample(.square), Self.sample(.scene)], sheet: Self.sample(.sheet)) }
            } else if screen == .longChapter {
                NavigationStack { PlayView(session: Self.longChapter) }
                    .overlay(alignment: .leading) {
                        // For the test: a move arrives while the reader is at the end.
                        Button("Add a move") {
                            let session = Self.longChapter
                            session.entries.append(.init(id: (session.entries.last?.id ?? 0) + 1, role: .player, text: PlayStageSample.newMove))
                            session.phase = .thinking       // as after a real move: the thinking row comes in too
                        }
                        .font(.system(size: 11))            // small at every text size, clear of the swipes
                    }
            } else if screen == .voices {
                CastVoicesView(session: Self.voicesSample)
            } else if screen == .voiceWaiting {
                NavigationStack {
                    CharacterVoiceEditor(session: Self.voicesSample,
                                         speaker: .init(key: "mira", name: "Mira of the Lantern Road", description: "low and dry, a little hoarse"))
                }
            } else if screen == .joinList {
                Form {
                    Section("Tables nearby") {
                        FoundTableRow(name: "Anastasia's table", story: "The Lantern Road", hostTooOld: false) {}
                        FoundTableRow(name: "Ben's table", story: "The Clockmaker's Last Winter in the Drowned Quarter", hostTooOld: true) {}
                    }
                }
            } else if screen == .playJoined {
                NavigationStack {
                    if let state = Self.joinedPlay.state {
                        GuestPlayView(guest: Self.joinedPlay, state: state)
                            .navigationTitle(state.title)
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }
            } else if screen == .sharedScreen {
                // The room's shared screen mid-vote: the scene's picture, the story, a move with its fate check,
                // whose turn it is and the options with live votes.
                SharedScreenBoard(view: SharedScreen.view(Self.screenState), picture: Self.sample(.sheet),
                                  joinCode: Invite(.nearby).qrImage())
            } else if screen == .codex || screen == .codexGuest || screen == .codexGuestOlderHost {
                // The Codex's contents: Story so far, the chapters (under an older host only the one in play), the shelves with
                // counts, on the host's phone the hidden entries, then the pictures, looks and pronunciations.
                NavigationStack {
                    CodexList(contents: screen == .codex ? Self.codexHost : Self.codexGuest, search: .constant(""),
                              lookUp: { _ in }, chapters: screen == .codexGuestOlderHost ? Array(Self.chapterRows.suffix(1)) : Self.chapterRows,
                              picture: Self.chapterPicture,
                              more: AnyView(Self.codexMore(host: screen == .codex, earlier: screen == .codexGuestOlderHost)))
                        .navigationTitle("Codex")
                        .navigationBarTitleDisplayMode(.inline)
                }
            } else if screen == .chapterPage || screen == .chapterPageThin || screen == .chapterPageNoPictures {
                // A long chapter with pictures of every shape (one of them lost), choices and highlights; a chapter
                // from before anything was kept; and one without pictures, so its choices come first.
                NavigationStack {
                    ChapterPageView(page: screen == .chapterPage ? Self.chapter : screen == .chapterPageThin
                                        ? ChapterPages.Page(chapter: 1, now: false) : Self.chapterNoPictures,
                                    picture: Self.chapterPicture, open: { _ in })
                }
            } else if screen == .chapterPageGuest {
                NavigationStack {
                    ChapterPageView(page: Self.chapterPartlyHere, more: GuestChapter.Missing.picturesOnHost.line, picture: Self.chapterPicture,
                                    open: { _ in })
                }
            } else if screen == .chapterNotHere {
                NavigationStack { ChapterNotHere(chapter: 12, why: .coming) }
            } else if screen == .chapterPicture {
                // The turn with eight speakers under its picture, with a picture before it and more after.
                NavigationStack {
                    ChapterPictureView(page: Self.chapter, start: Self.chapter.scenes[1].turn, names: PlayStageSample.speakers,
                                       sheets: ["mira": Self.sample(.sheet), "captain": Self.sample(.sheet)],
                                       picture: Self.chapterPicture)
                }
            } else if screen == .chapterEnd || screen == .chapterEndSolo {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        PreviouslyRow(chapter: 11) {}
                        ChapterEndCard(chapter: 12, cover: Self.sample(.scene), pictures: 14, choices: 9,
                                       highlights: screen == .chapterEnd ? Self.chapter.highlights : [], lookBack: {}, begin: {})
                        if screen == .chapterEnd { ChapterEndCard(chapter: 12, pictures: 14, highlights: Self.chapter.highlights, lookBack: {}) }
                    }
                    .padding()
                }
            } else if screen == .storySoFar {
                // The Story so far page: about this story, chapters, where things stand, open threads and a
                // correction waiting to go to the DM.
                NavigationStack {
                    StorySoFarList(page: Self.storyPage, table: true,
                                   waiting: [StoryCorrection(name: "Ben", text: "Mira still has the harbour master's key from chapter one.")],
                                   remove: { _ in }, apply: {}, correct: {})
                        .navigationTitle("Story so far")
                        .navigationBarTitleDisplayMode(.inline)
                }
            } else if screen == .faceEditor {
                FaceEditor(start: Self.faces[Self.ben] ?? FaceRecipe(), done: { _ in })
            } else if screen == .faceSection {
                // As on a player's page: the faces in a form, with the button that opens the editor.
                Form {
                    FaceEditorSection(face: Self.faces[Self.ben], isOwn: true, ofPlayer: true, about: "",
                                      choose: { _, _ in }, save: { _ in })
                }
            } else if screen == .namePage || screen == .lookWindows {
                // A character's page on the host's phone: who plays them, the look, the photo place, painting and
                // the player's sections. The window tests open a design's window and the look editor (its New
                // design... and Where on...) from here.
                NamePageWindow(session: Self.session, target: .name("guide:aldous"))
            } else if screen == .bodyFacts {
                Form {
                    LookSection(rows: Self.lookRows, edit: { _ in }, confirmAge: {}, paintAgain: {})
                }
            } else if screen == .bodyFactEdit {
                LookLineSheet(row: Self.lookRows[4]) { _ in nil }
            } else if screen == .bodyHeight {
                LookLineSheet(row: Self.lookRows[2]) { _ in nil }
            } else if screen == .bodyWeight {
                LookLineSheet(row: Self.lookRows[3]) { _ in nil }
            } else if screen == .groupPage {
                NamePageWindow(session: Self.session, target: .name("house-corrin"))
            } else if screen == .peopleCard {
                Form { KindCardSection(session: Self.peopleSession, entry: Self.sillari) }
            } else if screen == .placeViews {
                // A place's views: a draft to keep, two kept ones with their "…", one painting, and Paint a view.
                Form {
                    PlaceViewsList(place: "The Salt Gate",
                                   views: [(Self.viewPlate("pl-gallery1", "from the top of the old harbour lighthouse"), Self.sample(.sheet)),
                                           (Self.viewPlate("pl-gallery2", "inside the gatehouse"), Self.sample(.square))],
                                   drafts: [(Self.viewPlate("pl-gallery3", "from the drowned causeway at low tide", draft: true), Self.sample(.sheet))],
                                   painting: true, canPaint: true, paint: { _ in }, keep: { _ in }, remove: { _ in }, rename: { _, _ in })
                }
            } else if screen == .namePageGuest {
                // The player's own character's page on a joined phone: ties, look, photo, faces, arc card, stepping away.
                GuestNamePageWindow(guest: Self.guest, id: "mira")
            } else if screen == .rowWindows {
                // Pieces that open a window or ask from inside a form's rows.
                Form {
                    Section("Picture") {
                        StoredImage(url: Self.sample(.sheet), fit: true, viewable: true, description: "Sample sheet").frame(height: 160)
                    }
                    Section("Photo") {
                        CharacterPhotoButtons(hasPhoto: false) { _ in }
                    }
                    Section {
                        LobbyCard(players: [(name: "Anastasia", here: true, ownPhone: false)], invite: {}, start: {})
                    }
                    Section("Waiting notes") {
                        Text("Ask the ferryman about the lantern.")
                            .rowActions("the sample note", [.remove(ask: "Remove this note?", message: "It won't go to the DM.") {}])
                    }
                }
            } else if screen == .rowActions {
                // Rows with their "…" button: a long name wraps, the button stays one size beside it.
                NavigationStack {
                    List {
                        Section("Plain rows") {
                            Text("Wilhelmina Ashgrove-Thistlewaite of the Lantern Road")
                                .rowActions("Wilhelmina", [RowAction(title: "Rename", systemImage: "pencil"),
                                                           .remove("Delete", ask: "Delete this?") {}])
                            Text("Lark")
                                .rowActions("Lark", [.remove(ask: "Remove this?") {}])
                        }
                        Section("Rows that open a page") {
                            NavigationLink {} label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text("The Long Winter Beneath the Salt Gate").font(.headline)
                                        Text("Chapter 4 · 2 players").font(.caption).foregroundStyle(.theme(.quietText))
                                    }
                                    Spacer(minLength: 0)
                                    RowActionsButton(name: "The Long Winter", actions: Self.storyRowActions)
                                }
                            }
                            .rowActions("The Long Winter", Self.storyRowActions, button: false)
                        }
                    }
                }
            } else if screen == .oldStory {
                NavigationStack { BlockedStoryView(title: "The Long Winter Beneath the Salt Gate", state: .needsConverting,
                                                   said: LookHandover.Report(unreachable: 1).storyLine, again: {}) }
            } else if screen == .home || screen == .homeFirst || screen == .homeOldStory {
                NavigationStack {
                    HomePage(shelf: screen == .home ? Self.shelf : screen == .homeOldStory ? Self.oldShelf : HomeShelf(),
                             notices: screen != .homeFirst ? HomeNotices() : HomeNotices(needsKey: true, offersTutorial: true),
                             ready: Self.ready, actions: HomeActions(story: { _ in Self.storyRowActions }))
                        .navigationTitle("Home")
                        .navigationBarTitleDisplayMode(.inline)
                }
            } else if screen == .homeAll {
                NavigationStack {
                    AllStoriesView(shelf: Self.shelf, message: "Backup saved.", story: { _ in Self.storyRowActions })
                        .navigationDestination(for: StoryMeta.self) { Text($0.title) }
                }
            } else if screen == .universePagePictures {
                NavigationStack { UniversePicturesView(name: "The Lantern Road Country", pack: Self.picturePack) }
            } else if screen == .universePage || screen == .universePagePlain || screen == .universePageNew || screen == .universePageUpdate {
                NavigationStack {
                    Self.universePage(screen)
                        .navigationDestination(for: StoryMeta.self) { Text($0.title) }
                }
            } else if screen == .universes || screen == .universesNone {
                NavigationStack {
                    UniverseListView(universes: screen == .universes ? Self.shelf.universes : [],
                                     browseLine: LibraryPages.browseLine(online: true, updates: screen == .universes ? 2 : 0))
                }
            } else if screen == .browse || screen == .browseEmpty || screen == .browseOffline || screen == .browseTooOld {
                NavigationStack { Self.browse(screen) }
            } else if screen == .libraryPage || screen == .libraryDownloading || screen == .libraryRefused {
                Self.libraryPage(screen)
            } else if screen == .universe {
                // The curated kingdom's page, as a friend's file or Home opens it.
                if let kingdom = CuratedUniverses.bundled().first {
                    UniversePreviewView(item: OpenedUniverse(opened: kingdom, curated: true))
                }
            } else if screen == .universeBeside {
                if let kingdom = CuratedUniverses.bundled().first {
                    UniversePreviewView(item: OpenedUniverse(opened: kingdom, plan: .init(kind: .add, beside: true, id: UUID())))
                }
            } else if screen == .universeUpdate {
                UniverseUpdateList(update: Self.sampleUniverseUpdate, canUndo: true, apply: { _ in }, undo: {})
            } else if screen == .universeSeed {
                StartingPointForm(universe: "The Lantern Road Country", model: .constant(Self.startingPoint))
            } else if screen == .universeEraGone {
                UniverseUpdateList(update: nil, canUndo: true, apply: { _ in }, undo: {}, eraGone: true)
            } else if screen == .eraPicker {
                NavigationStack {
                    Form { EraPicker(eras: Self.sampleEras, choice: .constant("winter")) }
                        .navigationTitle("New story")
                        .navigationBarTitleDisplayMode(.inline)
                }
            } else if screen == .welcome {
                // The first screen on a new install, with its three choices.
                WelcomeView(done: { _ in })
            } else if screen == .themes {
                NavigationStack { ThemeSettingsView() }
            } else if screen == .themeEditor {
                // Every colour shown, with one hard pair and its suggestion.
                NavigationStack { ThemeEditor(start: Self.sampleTheme, quick: false, save: { _ in }) }
            } else if screen == .storyTheme {
                // A host's Theme page with the story theme locked for the table.
                StoryThemeView(storyID: Self.storyID, multiplayer: true,
                               table: TableTheme(mode: .lock, theme: Self.sampleTheme), save: { _ in })
            } else if screen == .tips {
                // A look as the Looks editor shows it: instant hints while typing, then the DM's tips after Save.
                Form {
                    Section("Fixed look") {
                        Text(Self.crown)
                        QuickTipRows(text: Self.crown, field: .character)
                    }
                    DescriptionTipsSection(review: Self.crownReview, use: { _ in }, keep: {})
                    DescriptionTipsSection(review: Self.storyReview, keepTitle: "Give it to the DM anyway", keep: {})
                    Section { TipBadge(count: 2) }
                }
            } else if screen == .sheetFix {
                // A fixed sheet next to the one in use, in a look's editor, with the look updated to match.
                Form {
                    SheetCompareSection(name: "Ser Aldous Brook", current: Self.sample(.sheet), new: Self.sample(.sheet),
                                        changes: ["remove the tabard", "darker skin"], startLook: Self.longLook, lookUpdated: true,
                                        busy: nil, keep: { _ in }, fixAnother: {}, again: {}, discard: {})
                    SheetCompareSection(name: "The Salt Gate", current: Self.sample(.square), new: Self.sample(.square),
                                        changes: [], startLook: "A sea wall of black stone with a rusted portcullis.",
                                        lookUpdated: false, busy: "Your PC is painting the sheet...",
                                        keep: { _ in }, fixAnother: {}, again: {}, discard: {})
                    Section {
                        Button("Fix a detail", systemImage: "wand.and.stars") {}
                        Button("Paint the reference sheet again", systemImage: "paintbrush") {}
                    } header: {
                        Text("Reference sheet")
                    }
                    Section("Sheets that didn't come out right") {
                        SheetFailedRows(hasOlder: true, again: {})
                        SheetFailedRows(hasOlder: false, again: {})
                    }
                }
            } else if screen == .looks {
                // Look rows (Check every look): reference pictures of every shape beside long and short looks.
                List {
                    Section("Characters") {
                        LookRow(name: "Ser Aldous Brook", look: Self.longLook, changes: 2, tips: 2, picture: Self.sample(.sheet))
                        LookRow(name: "Mira of the Fens", look: "Tall, sharp-eyed, a grey wool cloak.", painting: true,
                                picture: Self.sample(.sheet))
                        LookRow(name: "The Old King", look: Self.crown, painting: true, picture: Self.sample(.missing))
                        LookRow(name: "Lark", look: "A small girl in a patched red coat.")
                        LookRow(name: "Tomas Reed", look: "A stooped ferryman in a tarred coat.",
                                failed: "Its sheet for Drowned by the tide didn't come out right",
                                picture: Self.sample(.sheet))
                    }
                    Section("Peoples and creatures") {
                        LookRow(name: "Tidewalker", kindLine: "One of the Drowned",
                                look: Self.longLook, picture: Self.sample(.tall))
                    }
                    Section("Designs nothing shows") {
                        LookRow(name: "House Corrin sigil", kindLine: "Emblem or sigil",
                                look: "A large silver crescent moon above three wavy black lines, on a deep blue field.")
                    }
                    // A look's own shared designs, as the look editor shows them.
                    Section {
                        Button {} label: { LabeledContent("House Corrin sigil", value: "the chest of their clothing") }
                        LabeledContent("Salt Watch uniform", value: "From the Drowned")
                        Menu {} label: { Label("Add a design", systemImage: "seal").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
                    } header: {
                        Text("Designs")
                    }
                    Section("Places") {
                        LookRow(name: "The Salt Gate", look: "A sea wall of black stone with a rusted portcullis.",
                                picture: Self.sample(.square))
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) { content }
                        .padding()
                }
            }
        }
        .accessibilityIdentifier("gallery.\(screen.rawValue)")
    }

    @ViewBuilder private var content: some View {
        switch screen {
        case .pictures:
            RepaintCompare(now: URL(fileURLWithPath: "/missing-now.png"), new: URL(fileURLWithPath: "/missing-new.png"),
                           description: "A test scene", keepNew: {}, keepOld: {})
        case .talk:
            let said = "I hold the lantern up and ask the ferryman, quietly, who else crossed tonight."
            TalkPanel(showing: .listening(.hearing, heard: said), meter: MicMeter(), cancel: {})
            TalkPanel(showing: .listening(.finishing, heard: said), cancel: {})
            TalkPanel(showing: .sending(Array(repeating: said, count: 6).joined(separator: " "), seconds: 3), cancel: {})
            TalkPanel(showing: .soon, cancel: {})
        case .vote:
            PartyChoiceCard(choice: Self.openChoice, me: Self.ana, names: Self.names, canGoOn: true, submit: { _ in true })
            PartyChoiceCard(choice: Self.spotlight, me: Self.ben, names: Self.names, submit: { _ in true })
        case .voteHidden:
            PartyChoiceCard(choice: Self.hiddenChoice, me: Self.ana, names: Self.names, submit: { _ in true })
            ChoiceResultCard(result: Self.spotlight.result(name: Self.name, turns: [:], gone: .away))
        case .summary:
            ChoiceResultCard(result: Self.closedChoice.result(name: Self.name, turns: [:], current: Self.ana))
            ChoiceResultCard(result: Self.spotlightDecided.result(name: Self.name, turns: [:]))
        case .moments:
            SkipVoteCard(vote: SkipVote(voters: [Self.ana, Self.ben, Self.cleo], votes: [Self.ben.uuidString: true]),
                         here: [(id: Self.ana, name: "Anastasia"), (id: Self.ben, name: "Ben")], cast: { _, _ in }, goOn: {})
            ReactionCard(beat: ReactionBeat(proposal: "Ben wants to sell the star map to the smuggler.",
                                            players: [Self.ana, Self.cleo],
                                            answers: [Self.cleo.uuidString: GameSession.reactionAnswers[1]]),
                         players: [(id: Self.ana, name: "Anastasia"), (id: Self.cleo, name: "Cleo")], answer: { _, _ in })
            StyleVoteCard(style: .storybook, vote: SkipVote(voters: [Self.ana, Self.ben]), me: Self.ana, canDecide: true,
                          send: { _ in })
        case .lobby:
            LobbyCard(players: [(name: "Anastasia", here: true, ownPhone: false), (name: "Ben", here: true, ownPhone: true),
                                (name: "Cleo", here: false, ownPhone: true)],
                      invite: {}, start: {})
        case .faces:
            // Reactions as each player's own drawn face: under an option, on the table-mood line, and a
            // player's whole set as their page shows it.
            PartyChoiceCard(choice: Self.reactedChoice, me: Self.ana, names: Self.names, face: { Self.face($0) }, submit: { _ in true })
            MoodRow(mood: [Self.ana.uuidString: ["😂", "🤔"], Self.ben.uuidString: ["🙄"], Self.cleo.uuidString: ["😍", "😱"]],
                    me: Self.ana, names: Self.names, face: { Self.face($0) }, react: { _ in })
            ForEach([Self.ana, Self.ben, Self.cleo], id: \.self) { id in
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46))], spacing: 10) {
                    ForEach(FaceExpression.allCases, id: \.self) { e in
                        DrawnFace(recipe: Self.faces[id] ?? FaceRecipe(), expression: e, size: 40)
                    }
                }
            }
        case .optionReactions:
            // Plain options with no vote on them, reacted to by players who weren't here together, and an
            // older turn's reactions by letter.
            ForEach(Self.options, id: \.letter) { o in
                ReactableOption(option: o, disabled: false,
                                reactions: OptionReactions.by(Self.leftReactions, turn: 3, letter: o.letter),
                                names: Self.names, face: { Self.face($0) }, me: Self.ana, pick: {})
            }
            Label("B) Bluff your way past the guards with the stolen badge.", systemImage: "checkmark")
                .font(.callout).foregroundStyle(.secondary)
            PastOptionReactions(all: Self.leftReactions, turn: 3, names: Self.names, face: { Self.face($0) })
        case .tours:
            // A guided tour's card: a first step (no Back), a step waiting for the player and the
            // longest step, with an outlined spot under them.
            ForEach(Self.tourCards, id: \.self) { run in TourCard(run: run) }
        case .play, .playNoPicture, .playGroup, .playSpeakers, .playJoined, .longChapter, .voices, .voiceWaiting, .settings, .faceEditor, .faceSection, .tips, .looks, .sheetFix, .namePage, .namePageGuest, .bodyFacts, .bodyFactEdit, .bodyHeight, .bodyWeight, .groupPage, .peopleCard, .placeViews, .joinList, .lookWindows, .rowWindows, .tableRules, .tableRulesGuest, .tableRulesWizard, .codex, .codexGuest, .storySoFar,
             .privacy, .statsQuestion, .sharedScreen, .themes, .themeEditor, .storyTheme, .home, .homeFirst, .homeAll, .homeOldStory, .oldStory, .universePage, .universePagePlain, .universePageNew, .universeSeed, .universes, .universesNone, .welcome, .chapterPage, .chapterPageThin, .chapterPageNoPictures, .chapterPageGuest, .chapterNotHere, .codexGuestOlderHost, .chapterPicture, .chapterEnd, .chapterEndSolo, .universe, .universeBeside, .universeUpdate, .universeEraGone, .eraPicker, .rowActions,
             .browse, .browseEmpty, .browseOffline, .browseTooOld, .libraryPage, .libraryDownloading, .libraryRefused, .universePageUpdate, .universePagePictures:
            EmptyView()
        }
    }

    private static let lookRows: [LookPage.Row] = [
        .init(key: "age", value: "34 years old", source: .unconfirmed, canEdit: true, canConfirm: true),
        .init(key: "gender", value: "woman", source: .stated, canEdit: true),
        .init(key: "height", value: "183 cm tall", source: .stated, canEdit: true),
        .init(key: "weight", value: "82.5 kg", source: .stated, canEdit: true),
        .init(key: "build", value: "wiry build with long arms and stooped shoulders", source: .stated, canEdit: true),
        .init(key: "skin", value: "warm tan skin", source: .guessed, canEdit: true),
        .init(key: "fitness", source: .unknown, canEdit: true),
        .init(key: "hair", value: "long black hair in one braid", source: .stated, canEdit: true),
        .init(key: "clothing", value: "a patched green travelling coat over a linen shirt", source: .stated, canEdit: true),
        .init(key: "footwear", source: .unknown, canEdit: true),
    ]

    /// Home with a picture of every shape, a story without one, a table with friends and an unfinished chapter.
    private static let shelf: HomeShelf = {
        let road = UniverseMeta(name: "The Lantern Road Country"), harbour = UniverseMeta(name: "Harbour")
        func story(_ title: String, _ chapter: Int, _ universe: UniverseMeta? = nil) -> StoryMeta {
            var s = StoryMeta(title: title)
            s.chapter = chapter
            s.universeID = universe?.id
            return s
        }
        var shelf = HomeShelf()
        shelf.stories = [
            HomeShelf.Story(story: story("The Long Winter Beneath the Salt Gate", 4, road), cover: sample(.square), friends: 2,
                            waiting: 1, universeNews: true),
            HomeShelf.Story(story: story("After the Thaw", 2, road), cover: sample(.scene), friends: 1, universeNews: true),
            HomeShelf.Story(story: story("The Clockmaker's Unfortunate Apprentice", 1), cover: sample(.tall), friends: 3, waiting: 2),
            HomeShelf.Story(story: story("Tide", 1, harbour)),
        ]
        shelf.universes = [HomeShelf.Universe(universe: road, cover: sample(.scene), stories: 2,
                                              listing: .init(from: "From The Lamplighters' Reading Circle", fanWorld: true, shared: true,
                                                             line: "A cold coast where one lit road joins the hill towns, and nobody says who pays for the oil."),
                                              news: true),
                           HomeShelf.Universe(universe: harbour, stories: 1, listing: .init(from: "Shared with you", shared: true))]
        shelf.chapters = [HomeShelf.Chapter(number: 1, cover: sample(.scene), finished: true),
                          HomeShelf.Chapter(number: 2, cover: sample(.tall), finished: true),
                          HomeShelf.Chapter(number: 3, finished: true), HomeShelf.Chapter(number: 4, finished: false)]
        shelf.now = "The last lantern on the quay goes out, and somewhere behind the Salt Gate a second bell begins to answer the first."
        return shelf
    }()

    private static let oldShelf: HomeShelf = {
        var old = shelf
        old.stories[0].looks = .needsConverting
        old.stories[1].looks = .newerApp
        return old
    }()

    /// A picture in every state, and one that is still missing.
    private static let picturePack: UniverseShelf.Pack = {
        func item(_ name: String, _ group: UniverseManifest.PictureGroup, _ picture: Sample?, _ state: PictureMarks.State,
                  label: String? = nil, canApprove: Bool = true) -> PictureMarks.Item {
            PictureMarks.Item(key: name, name: name, group: group, file: picture?.rawValue, label: label, state: state,
                              canApprove: canApprove)
        }
        var story = StoryMeta(title: "The Long Winter Beneath the Salt Gate")
        story.chapter = 4
        let kinds: [Sample] = [.sheet, .tall, .square, .scene]
        return UniverseShelf.Pack(items: [
            item("Maren Oake", .characters, .sheet, .approved),
            item("Tobias Underwharf-Fennimore", .characters, .tall, .waiting),
            item("The Lamplighters of the Upper Road", .kinds, .sheet, .lookChanged, label: "Line-up", canApprove: false),
            item("Salt herons", .kinds, nil, .missing),
            item("The Salt Gate", .places, .scene, .waiting),
            item("The Salt Gate", .places, .square, .lookChanged, label: "From the breakwater at low tide"),
        ], story: story, art: Dictionary(kinds.map { ($0.rawValue, sample($0)) }, uniquingKeysWith: { a, _ in a }))
    }()

    /// A universe's page: one with a file, pictures and a waiting update; one made here, without pictures; and one just made.
    private static func universePage(_ screen: Screen) -> UniversePageView {
        func card(_ name: String, _ line: String?, _ picture: Sample? = nil) -> UniverseShelf.Card {
            UniverseShelf.Card(id: name, name: name, line: line, picture: picture.map { sample($0) })
        }
        let people = [
            card("The Lamplighters of the Upper Road", "They keep every lantern between the hill towns burning, and never say who pays them.", .tall),
            card("Salt herons", "Tall grey birds that follow the last boat home.", .square),
            card("House Ferrow", "Owns the quay and most of what lands on it."),
            card("Maren Oake", nil, .sheet)]
            + (1...12).map { card("Lantern keeper \($0)", "Looks after one mile of the road.") }
        let places = [
            card("The Salt Gate", "The old sea gate, shut since the harbour froze.", .scene),
            card("Underwharf-by-the-Breakwater", "A town built on the piles of an older one.", .square),
            card("Hollow Hill", "Nobody has seen its lantern lit.")]
        func plain(_ cards: [UniverseShelf.Card]) -> [UniverseShelf.Card] { cards.map { var c = $0; c.picture = nil; return c } }
        let road = shelf.universes[0], harbour = shelf.universes[1]
        let stories = { (u: HomeShelf.Universe) in shelf.stories.filter { $0.story.universeID == u.id } }
        switch screen {
        case .universePage, .universePageUpdate:
            var page = UniverseShelf(from: "Official", fanWorld: true, about: "A cold coast where one lit road joins the hill towns. "
                                     + "The lamplighters keep it burning, the sea keeps what it takes, and this winter the harbour hasn't thawed.")
            page.sections = [.init(section: .people, cards: people), .init(section: .places, cards: places)]
            page.hidden = 4
            page.hasLooks = true
            page.pack = picturePack
            let taken = screen == .universePage         // out of the library, or with an update in it
            return UniversePageView(card: road, stories: stories(road), page: page, newer: taken ? nil : libraryItems[1],
                                    note: taken ? LibraryVerdicts.blockedNotice + " It stays on this iPhone, but can't be shared." : nil,
                                    story: { _ in storyRowActions })
        case .universePagePlain:
            var page = UniverseShelf(about: "A harbour town with more boats than berths.")
            page.sections = [.init(section: .people, cards: plain(people)), .init(section: .places, cards: plain(places))]
            page.takenFrom = "Tide"
            page.fromLatest = true
            page.newStories = .init(canSave: true)
            page.pack = picturePack
            return UniversePageView(card: harbour, stories: stories(harbour), page: page, story: { _ in storyRowActions })
        default:
            return UniversePageView(card: HomeShelf.Universe(universe: UniverseMeta(name: "The Country Behind the Clockmaker's Door")),
                                    stories: [], page: UniverseShelf())
        }
    }

    /// Replacing a starting point, with a choice of stories and one of everything.
    private static let startingPoint: StartingPointForm.Model = {
        func story(_ title: String) -> StoryMeta { var s = shelf.stories[0].story; s.id = UUID(); s.title = title; return s }
        let sources = [StartingPointSource(story: story("The Lamplighter's Long Way Home Through the Drowned Harbour"), state: .ready),
                       StartingPointSource(story: story("Tide"), state: .nothing), StartingPointSource(story: story("Salt"), state: .openFirst)]
        var m = StartingPointForm.Model()
        m.sources = sources
        m.chosen = sources[0].id
        m.options = .init(title: "The Lantern Road Country", blurb: "A cold coast where one lit road joins the hill towns.")
        m.choices.changed = [WorldEntry(id: "mill", kind: .place, name: "The Old Mill Below the Salt Gate")]
        m.choices.changedHidden = 2
        m.choices.players = [VisualEntry(key: "maren", kind: "character", name: "Maren Oake of the Upper Lantern Road", look: "")]
        m.replaces = true
        var plan = CanonRules.Plan()
        plan.added = [.init(area: .world, key: "gate", name: "The Salt Gate of the Drowned Harbour", outcome: .added), .init(area: .world, key: "x", name: nil, outcome: .added)]
        plan.changed = [.init(area: .look, key: "kit", name: "Kit", outcome: .takeTheirs)]
        plan.removed = [.init(area: .world, key: "ford", name: "The Ford", outcome: .removedByThem)]
        m.preview = StartingPointPreview(entries: 48, designs: 3, pictures: 61, voices: 9, bytes: 184_000_000, hidden: 3,
                                         leftOut: [.init(name: "Maren Oake of the Upper Lantern Road", reason: .player), .init(name: "Odo", reason: .recordedVoice)],
                                         changes: plan)
        return m
    }()

    private static let ready = [
        ReadyToPlay(id: "kingdom", title: "The Kingdom Under the Hill", kind: .universe),
        ReadyToPlay(id: "road", title: "Night Train to Varrow", blurb: "Eleven passengers, ten tickets, and a conductor who won't say which stop is next.",
                    kind: .story),
    ]

    /// A universe of the library, with everything its list can say.
    private static let libraryEntry = UniverseCatalog.Entry(
        id: UUID(), update: 3, title: "The Lantern Road Country", line: "A cold coast where one lit road joins the hill towns.",
        paragraph: "A cold coast where one lit road joins the hill towns. The lamplighters keep it burning, the sea keeps what it takes, "
            + "and this winter the harbour hasn't thawed.",
        whatsNew: "The drowned lighthouse and its keepers.", maker: "Adventure Together", license: .curated,
        tone: .init(violence: 2, dark: 2, romance: 1, horror: 1), ceiling: .kidsOnly,
        counts: .init(entries: 48, people: 12, kinds: 3, places: 9, designs: 6, pictures: 61, voices: 9, sealed: 4),
        highlights: .init(kinds: ["Salt herons", "Lantern keepers"], houses: ["House Ferrow"],
                          places: ["The Salt Gate", "Underwharf-by-the-Breakwater", "Hollow Hill"], people: ["Maren Oake"],
                          designs: ["Lamplighters' coats"], style: "Ink and watercolour"),
        cover: nil, files: [])

    /// A card of every kind.
    private static let libraryItems: [LibraryPages.Item] = {
        func item(_ title: String, _ line: String, _ status: String) -> LibraryPages.Item {
            LibraryPages.Item(id: UUID(), title: title, line: line, status: status, source: .app)
        }
        var update = item("The Lantern Road Country", libraryEntry.line, "On this iPhone \u{00B7} Update 3 is available")
        update.source = .site(libraryEntry)
        update.update = 3
        update.whatsNew = libraryEntry.whatsNew
        update.bytes = 8_400_000
        return [item("Saltwind Isles", "Harbour towns under storm glass, where every ship pays its toll in weather.", "Official \u{00B7} 8.4 MB"),
                update,
                item("The Kingdom Under the Hill", "Seven halls below one mountain.", "Official \u{00B7} In the app"),
                item("The Country Behind the Clockmaker's Unfortunate Door", "", "You have this one from a person"),
                item("Hollow Fen", "Nobody has seen its lantern lit.", "Needs a newer Adventure Together"),
                item("Harbour", "More boats than berths.", "You made this one")]
    }()

    private static func browse(_ screen: Screen) -> BrowsePage {
        let cover: (LibraryPages.Item) async -> UIImage? = { i in
            i.line.isEmpty ? nil : UIImage(contentsOfFile: sample(.scene).path)
        }
        switch screen {
        case .browseEmpty: return BrowsePage(items: [], hasList: true)
        case .browseOffline: return BrowsePage(items: Array(libraryItems.prefix(2)), trouble: .unreachable, day: "20 December", hasList: true, cover: cover)
        case .browseTooOld: return BrowsePage(items: [], trouble: .newerApp)
        default: return BrowsePage(items: libraryItems, hasList: true, cover: cover)
        }
    }

    private static func libraryPage(_ screen: Screen) -> LibraryUniversePage {
        let step: LibraryPages.Step
        switch screen {
        case .libraryDownloading: step = .fetching(done: 4_000_000, of: 8_400_000, paused: true)
        case .libraryRefused: step = .failed(.didntMatch)
        default: step = .offer(bytes: 8_400_000, update: nil, fromPerson: true)
        }
        return LibraryUniversePage(entry: libraryEntry, cover: UIImage(contentsOfFile: sample(.scene).path), step: step)
    }

    /// A made-up universe's eras: a long name, a long summary, and one without any.
    private static let sampleEras = [
        UniverseEra(id: "founding", title: "The Founding of the Lantern Road", order: 1,
                    summary: "The first lanterns are lit between the hill towns, and nobody agrees who should keep them burning."),
        UniverseEra(id: "winter", title: "The Long Winter", order: 2,
                    summary: "The harbour has frozen shut for a third year. The towns share what they have, or don't."),
        UniverseEra(id: "thaw", title: "After the Thaw", order: 3)]

    /// A made-up universe's newer version: one of each kind of change, the longest names, and two hidden.
    private static var sampleUniverseUpdate: GameSession.UniverseUpdate {
        func c(_ area: CanonRules.Area, _ key: String, _ name: String?, _ o: UniverseRules.Outcome) -> CanonRules.Change {
            CanonRules.Change(area: area, key: key, name: name, outcome: o)
        }
        var plan = CanonRules.Plan()
        plan.added = [c(.world, "salt-gate", "The Salt Gate of the Drowned Harbour", .added), c(.look, "odo", "Odo the Tinker", .added),
                      c(.world, "under", nil, .added)]
        plan.changed = [c(.look, "kit", "Kit", .takeTheirs), c(.style, CanonRules.styleKey, "Art style", .takeTheirs)]
        plan.conflicts = [c(.world, "ford", "The Ford Where the Lantern Road Ends", .conflict), c(.look, "mira", "Mira Fen", .conflict),
                          c(.look, "shade", nil, .conflict)]
        plan.removed = [c(.world, "mill", "Old Mill", .removedByThem)]
        return GameSession.UniverseUpdate(universe: "The Lantern Road Country", from: 2, to: 3, plan: plan)
    }

    private static func name(_ id: UUID) -> String { names[id] ?? "A player" }

    private static var tourCards: [TourRun] {
        var waiting = TourRun(TourCatalog.basics)
        while waiting.step.waitsFor == nil { _ = waiting.next() }
        let longest = TourCatalog.all.flatMap { t in t.steps.indices.map { (t, $0) } }
            .max { $0.0.steps[$0.1].text.count < $1.0.steps[$1.1].text.count }!
        var long = TourRun(longest.0)
        for _ in 0..<longest.1 { _ = long.next() }
        return [TourRun(TourCatalog.host), waiting, long]
    }

    /// Made-up stats in a file of their own, never the phone's: sharing on, with a few counts.
    @MainActor private static let stats: StatsModel = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("gallery-stats-\(UUID().uuidString).json")
        let local = LocalTelemetry(url: url, header: {
            StatsHeader(app: "2.0", build: "1", platform: "ios", osVersion: "27.0", tier: .runsWell)
        })
        local.setConsent(.sharing)
        local.record(.feature(.rewind))
        local.record(.dmTurn(model: "claude-opus-5-5", effort: "medium", firstWordsSeconds: 3, totalSeconds: 18,
                             characters: 900, retries: 0, outcome: .ok))
        return StatsModel(stats: local)
    }()

    /// Made-up table rules: a grim, player-led story, with a few words of the table's own.
    private static let tableRules: TableRules = {
        var r = TableRules()
        r.set("tone", to: 4)
        r.set("freedom", to: 2)
        r.setNote("We like heists and long cons, and a rival crew that keeps turning up at the worst moment.", for: .story)
        r.choose(.houseRules)
        r.setHouseRules("Once a session, anyone can spend their lucky coin to change one detail of a scene. Nobody's character dies without their player agreeing first.")
        return r
    }()

    /// The made-up rules at a table with friends: a time limit, rounds on their own time and two content limits.
    private static let tableRulesValues = TableRulesValues(
        rules: tableRules, multiplayer: true, mode: .narrative, style: .party, voteLimit: 10, hiddenVotes: true,
        tableMood: false, turnHours: 24, yourCall: true,
        ceiling: [ContentDial.allCases[0].rawValue: 1, ContentDial.allCases[1].rawValue: 2])

    /// The host's controls, doing nothing: the gallery only draws the page.
    private static let noChanges = TableRulesChanges(
        mode: { _ in }, voteLimit: { _ in }, hiddenVotes: { _ in }, tableMood: { _ in }, turnHours: { _ in },
        yourCall: { _ in }, ceiling: { _, _ in }, openWorld: { _ in }, save: { _ in })

    /// A made-up table as the shared screen gets it: a vote under way after a move with a fate check.
    private static var screenState: TableState {
        let seats = [ana, ben, cleo].map { id in
            TableSeat(id: id, name: names[id] ?? "", character: "", present: true, active: id == ana, declared: false, taken: true)
        }
        var s = TableState(storyID: UUID(), title: "The Lantern Road", chapter: 3,
                           entries: [TableEntry(id: 1, dm: true, text: "The patrol passes."),
                                     TableEntry(id: 2, dm: false, text: "Anastasia: I climb the outer wall.", fate: .successAtCost),
                                     TableEntry(id: 3, dm: true, text: "You reach the top, but your satchel tears open and a lantern rolls into the dark below. Somewhere inside, a dog starts barking. The guards will check the yard soon.",
                                                options: options.map { TableOption(letter: $0.letter, text: $0.text) })],
                           live: "", busy: false, seats: seats, mode: .narrative, spotlight: nil, reaction: nil,
                           you: nil, yourMove: nil, skipVote: nil)
        var c = PartyChoice.start(turn: 3, options: options, voters: [ana, ben, cleo], limitMinutes: nil, hidden: false)
        c.apply(.vote("A"), by: ben)
        c.apply(.vote("A"), by: cleo)
        s.choice = c
        s.display = true
        s.pictures = [TablePicture(id: "gallery-scene", entry: 3, key: nil, name: nil)]
        return s
    }

    /// Made-up world entries as the host sees them, and two they haven't learned yet.
    private static let worldSeen: [WorldRules.Seen] = [
        WorldRules.Seen(id: "mira", kind: .person, name: "Mira of the Fens", text: "A ferry pilot who knows every channel of the marsh and owes the harbour master a great deal of money.",
                        secret: nil, claim: false, status: .active, links: []),
        WorldRules.Seen(id: "salt-gate", kind: .place, name: "The Salt Gate", text: "A sea wall of black stone.",
                        secret: "The portcullis chain was cut through and only looks whole.", claim: false, status: .active, links: []),
        WorldRules.Seen(id: "uncle-bram", kind: .person, name: "Lord Bram", text: "The knight's uncle, a lord of the coast.",
                        secret: nil, claim: true, status: .active, links: []),
    ]
    private static let worldHidden: [WorldEntry] = [
        WorldEntry(id: "lantern-guild", kind: .faction, name: "The Lantern Guild", revealed: true),
        WorldEntry(id: "drowned-bell", kind: .item, name: "The Drowned Bell"),
    ]

    /// The Codex as the host sees it, from the world above, a look with no entry and a spoiler they chose.
    private static var codexHost: Codex.Contents {
        Codex.host(seen: worldSeen, cards: [], world: World(), hidden: worldHidden, unlocked: ["salt-gate"],
                   guide: [VisualEntry(key: "harbour-master", kind: "character", name: "The Harbour Master of Greywater Sound", look: "")])
    }

    private static var codexGuest: Codex.Contents {
        Codex.guest(cards: worldSeen.map { WorldCard(id: $0.id, kind: $0.kind.rawValue, name: $0.name, text: $0.text, claim: $0.claim ? true : nil) })
    }

    /// The Codex's own rows below the names, as CodexView and GuestCodexView show them.
    @ViewBuilder private static func codexMore(host: Bool, earlier: Bool) -> some View {
        Section("Pictures") {
            if host { Label("Painting now", systemImage: "paintbrush").rowLabel().badge(2) }
            Label("Characters and places", systemImage: "person.crop.rectangle.stack").rowLabel()
            if earlier { Label("Earlier pictures", systemImage: "photo.stack").rowLabel() }
            if host {
                Label("Art style", systemImage: "paintpalette").rowLabel()
                Label("Check every look", systemImage: "lightbulb").rowLabel().badge(3)
                Label("Paint everyone again", systemImage: "person.2.crop.square.stack").rowLabel()
            }
        }
        Section {
            Label("Pronunciations", systemImage: "character.bubble").rowLabel()
        }
    }

    /// A chapter's pictures are named by their shape.
    private static func chapterPicture(_ file: String) -> URL { sample(Sample(rawValue: file) ?? .missing) }

    private static let chapterRows = [
        ChapterPages.Row(number: 1, now: false, cover: "scene", pictures: 14),
        ChapterPages.Row(number: 2, now: false, cover: "tall", pictures: 1),
        ChapterPages.Row(number: 3, now: false),
        ChapterPages.Row(number: 4, now: true, pictures: 4),
    ]

    /// The same chapter on a phone that has four of its pictures.
    private static let chapterPartlyHere: ChapterPages.Page = {
        var page = chapter
        page.scenes = Array(page.scenes.prefix(4))
        return page
    }()

    private static let chapter: ChapterPages.Page = {
        let shapes: [Sample] = [.scene, .scene, .tall, .square, .missing, .scene, .sheet, .scene, .square, .scene, .scene, .tall, .scene, .scene]
        let scenes = shapes.enumerated().map { i, shape in
            ChapterPages.Scene(turn: .init(chapter: 3, turn: i * 2), file: shape.rawValue,
                               words: i == 1 ? .init(body: PlayStageSample.talk.body, speech: PlayStageSample.talk.speech)
                                   : .init(body: PlayStageSample.turns[i % PlayStageSample.turns.count]))
        }
        return ChapterPages.Page(
            chapter: 3, now: false, cover: "scene",
            happened: ["Mira takes the knight across the marsh at night, and the ferry comes back without its lantern.",
                       "The Salt Gate is shut to them.",
                       "Lord Bram offers help, at a price nobody names, and Captain Wexcombe-Hallow counts the keys twice.",
                       "Someone inside the watch house cut the portcullis chain."],
            scenes: scenes, choices: choices,
            highlights: ["Lone wolf: Ben voted against the party 4 times", "Peacemaker: Ana changed their vote twice"])
    }()

    private static let chapterNoPictures = ChapterPages.Page(chapter: 3, now: false, happened: chapter.happened, choices: choices,
                                                             highlights: chapter.highlights)

    /// An option taken, votes settled three ways and a long move of the player's own.
    private static let choices: [ChapterPages.Choice] = {
        let gate = [TurnOption(letter: "A", text: "Talk to the guard"), TurnOption(letter: "B", text: "Climb the wall"),
                    TurnOption(letter: "C", text: "Wait for dark, count the lanterns on the wall and slip in behind the last cart of the evening")]
        let ford = [TurnOption(letter: "A", text: "Swim"), TurnOption(letter: "B", text: "Follow the bank north, whatever Captain Wexcombe-Hallow says about it"),
                    TurnOption(letter: "C", text: "Turn back")]
        func choice(_ turn: Int, _ words: String, _ options: [TurnOption], chosen: String? = nil, outcome: String? = nil,
                    instead: String? = nil) -> ChapterPages.Choice {
            ChapterPages.Choice(turn: .init(chapter: 3, turn: turn), words: words, options: options, chosen: chosen,
                                outcome: outcome, instead: instead)
        }
        return [choice(0, "The gate is shut, and the guard won't look up.", gate, chosen: "B"),
                choice(2, "The river runs high under the broken bridge, and the far bank is only a line of reeds in the rain.", ford,
                       chosen: "B", outcome: "Tie: the party attempts B."),
                choice(4, "The captain waits.", gate, outcome: "The party goes with D) Ask what the keys are worth (Ben's idea)."),
                choice(6, "Lord Bram pours the wine himself.", ford, outcome: "The party lets the DM pick."),
                choice(9, "The chain is cut clean through.", gate,
                       instead: "Mira: We build a raft from the ferry's doors, leave the lantern burning on the pier so they think we're still here, and drift past the Salt Gate with the tide.")]
    }()

    private static let storyPage = StorySoFar.Page(
        about: ["A ferry pilot and a disgraced knight search the drowned coast for the bell that keeps the sea back."],
        chapters: [StorySoFar.ChapterRecap(chapter: 1, lines: ["Mira takes the knight across the marsh at night.", "The Salt Gate is shut to them."]),
                   StorySoFar.ChapterRecap(chapter: 2, lines: ["Lord Bram offers help, at a price nobody names."])],
        now: ["Chapter 3, at the Salt Gate, at low tide, with the guards changing watch."],
        threads: ["Who cut the portcullis chain?", "What does Lord Bram really want from the knight's family?"])

    /// Skin can be settled either way, hair only as "They differ", and the eyes were shared until the app moved them.
    private static let sillari: VisualEntry = {
        var e = VisualEntry(key: "sillari", kind: KindRules.kind, name: "Sillari", look: "Tall people with grey-green skin and long pointed ears")
        e.card = KindCard(source: "New", mustShow: ["silver hair", "amber eyes"],
                          varies: ["skin": "olive, slate or rust", "hair": "black at the tips; waist-long", "eyes": "amber, gold or green"])
        e.settle()
        return e
    }()
    @MainActor private static let peopleSession: GameSession = {
        let s = GameSession(story: StoryMeta(id: UUID(uuidString: "5A3B1E60-0000-4000-8000-000000000002") ?? UUID(), title: "Sample story"),
                            settings: AppSettings())
        s.visualGuide = VisualGuide(style: "Painterly fantasy art", entries: [sillari])
        return s
    }()

    /// A made-up story with a character, a shared design he shows, a place, and who and what they're tied to. Kept in
    /// memory, all but its one picture file; the story's id is fixed, so that has one folder.
    @MainActor fileprivate static let session: GameSession = {
        let s = GameSession(story: StoryMeta(id: UUID(uuidString: "5A3B1E60-0000-4000-8000-000000000001") ?? UUID(), title: "Sample story"),
                            settings: AppSettings())
        s.visualGuide = VisualGuide(style: "Painterly fantasy art", entries: [
            VisualEntry(key: "aldous", kind: "character", name: "Ser Aldous Brook", look: longLook,
                        shares: [SharedUse(key: "corrin")]),
            VisualEntry(key: "corrin", kind: SharedDesignRules.kind, name: "House Corrin sigil",
                        look: "A large silver crescent moon above three wavy black lines, on a deep blue field.", form: "emblem"),
            VisualEntry(key: "livery", kind: SharedDesignRules.kind, name: "Livery of the Corrin household guard",
                        look: "A deep blue tabard with silver edging over plain mail.", form: "clothing"),
            VisualEntry(key: "gate", kind: "place", name: "The Salt Gate", look: "A sea wall of black stone with a rusted portcullis."),
        ])
        s.world.entries = [WorldEntry(id: "house-corrin", kind: .house, name: "House Corrin",
                                      known: "Keepers of the Salt Gate for nine generations, and lords of very little else.",
                                      common: true,
                                      links: [WorldLink(rel: .flies, to: "corrin"), WorldLink(rel: .wears, to: "livery")]),
                           WorldEntry(id: "aldous", kind: .person, name: "Ser Aldous Brook",
                                      known: "A knight without a lord, and the last to leave the ferry.", common: true,
                                      links: [WorldLink(rel: .swornTo, to: "house-corrin"), WorldLink(rel: .enemyOf, to: "ysolde")]),
                           WorldEntry(id: "gate", kind: .place, name: "The Salt Gate", known: "A sea wall of black stone.", common: true,
                                      links: [WorldLink(rel: .seatOf, to: "house-corrin")]),
                           WorldEntry(id: "ysolde", kind: .person, name: "Captain Ysolde Wexcombe-Hallow", known: "She kept the keys.",
                                      common: true, links: [WorldLink(rel: .memberOf, to: "house-corrin")], status: .dead)]
        let picture = s.imageURL(file: "scene.png")
        try? FileManager.default.createDirectory(at: picture.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.copyItem(at: LayoutGallery.sample(.scene), to: picture)
        s.illustrations = [0, 4, 6, 9].map { turn in
            Illustration(chapter: 1, turn: turn, scene: "", cast: ["aldous"], place: "gate", file: "scene.png", backend: "sample", chosen: true)
        }
        s.party.players = [PartyPlayer(name: "Anastasia", character: "Ser Aldous Brook", characterKey: "aldous"),
                           PartyPlayer(name: "Ben", character: "Mira of the Fens")]
        return s
    }()

    /// A joined phone seated as Mira, who serves a house she knows of.
    @MainActor private static let guest: TableGuest = {
        let me = PartyPlayer(name: "Ben", character: "Mira of the Fens")
        let state = TableState(storyID: UUID(), title: "Sample story", chapter: 2, entries: [], live: "", busy: false,
                             seats: [TableSeat(id: me.id, name: "Ben", character: "Mira of the Fens", present: true, active: true,
                                               declared: false, taken: true)],
                             mode: .narrative, spotlight: nil, reaction: nil, you: me, yourMove: nil, skipVote: nil)
        return TableGuest(sample: state, world: [
            WorldCard(id: "mira", kind: "person", name: "Mira of the Fens",
                      text: "A ferry pilot who knows every channel of the marsh.",
                      links: [.init(rel: WorldLink.Relation.serves.rawValue, to: "house-corrin")]),
            WorldCard(id: "house-corrin", kind: "house", name: "House Corrin", text: "Keepers of the Salt Gate."),
        ])
    }()

    /// A joined phone in the middle of a chapter: two turns with their pictures, and moves waiting for the DM, long
    /// enough that the second turn can scroll up to the stage.
    @MainActor private static let joinedPlay: TableGuest = {
        let g = TableGuest()
        let story = UUID()
        var me = PartyPlayer(name: "Ben", character: "Mira of the Fens")
        me.arcOffered = true
        let ana = UUID()
        let waiting = [
            "Mira of the Fens: I keep to the wall and count the steps down, one hand on the cut chain so it doesn't ring.",
            "Ser Aldous Brook: I hold the lamp low and listen at the gap before anyone goes in.",
            "Mira of the Fens: If the bell rings again I want to know how far below us it is.",
            "Ser Aldous Brook: Then we wait for it. Nobody speaks until it does.",
            "Mira of the Fens: I look back at the watch house to see whether a shutter has moved.",
            "Ser Aldous Brook: I pull the gate to behind us, all but a finger's width.",
        ]
        // The second turn is full of talk, for the faces on the stage and beside the words.
        let talk = TableEntry(id: 1, dm: true, text: PlayStageSample.talk.body, speech: PlayStageSample.talk.speech)
        let entries: [TableEntry] = [TableEntry(id: 0, dm: true, text: PlayStageSample.turns[0]), talk]
            + waiting.enumerated().map { TableEntry(id: $0.offset + 2, dm: false, text: $0.element) }
        var state = TableState(storyID: story, title: "The Lantern Road", chapter: 4, entries: entries, live: "", busy: false,
                               seats: [TableSeat(id: ana, name: "Anastasia", character: "Ser Aldous Brook", present: true, active: true,
                                                 declared: true, taken: true),
                                       TableSeat(id: me.id, name: "Ben", character: "Mira of the Fens", present: true, active: true,
                                                 declared: true, taken: true)],
                               mode: .narrative, spotlight: nil, reaction: nil, you: me, yourMove: nil, skipVote: nil)
        state.canPaint = true
        state.picturesOn = true
        func keep(_ picture: TablePicture, _ kind: Sample) {
            guard let jpeg = try? Data(contentsOf: LayoutGallery.sample(kind)) else { return }
            TablePictures.save(jpeg, for: picture, caption: nil, at: Date(), story: story)
        }
        for (entry, kind) in [Sample.square, .scene].enumerated() {
            let picture = TablePicture(id: "gallery-joined-\(entry)", entry: entry)
            keep(picture, kind)
            state.pictures.append(picture)
        }
        state.speakers = PlayStageSample.speakers
        var sheet = TablePicture(id: "gallery-joined-sheet")
        sheet.key = "mira"
        sheet.sheet = true
        keep(sheet, .sheet)
        state.pictures.append(sheet)
        g.state = state
        return g
    }()

    /// A story deep in a chapter of forty turns, saved and opened the way a played one is. The first two turns and the
    /// last have pictures.
    @MainActor private static let longChapter: GameSession = {
        // One id, so each run takes the last one's place.
        let story = StoryMeta(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C2")!, title: "The Lantern Road", chapter: 2)
        let store = StoryStore.shared
        store.delete(story)
        let count = 40
        var messages: [DMMessage] = []
        for i in 0..<count {
            messages.append(.table(i == 0 ? "Begin Chapter 2." : "I hold the lamp low and count the steps, \(i) so far."))
            let words = i == 0 ? PlayStageSample.turns[0]
                : i % 3 == 0 ? PlayStageSample.talkText : "Bell \(i) sounds. " + PlayStageSample.turns.joined(separator: "\n\n")
            messages.append(DMMessage(.dm, [.text(words)]))
        }
        try? FileManager.default.createDirectory(at: store.artDir(story), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: store.dir(story).appendingPathComponent("chapters"), withIntermediateDirectories: true)
        store.saveMessages(messages, for: story, chapter: 2)
        store.saveIllustrations([0, 1, count - 1].map { turn in
            let file = "sample-\(turn).png"
            try? FileManager.default.copyItem(at: sample(turn == 1 ? .scene : .square), to: store.imageURL(file, story: story))
            return Illustration(chapter: 2, turn: turn, scene: "A gate by the water", cast: [], place: nil, file: file, backend: "sample")
        }, for: story)
        // Apple's voices: the others would start a download in the middle of the test.
        let settings = AppSettings()
        settings.narratorProfile = VoiceProfile(engine: .apple, voice: settings.voiceID)
        settings.characterEngine = .apple
        return GameSession(story: story, settings: settings)
    }()

    /// Characters in every state: a voice still to be made, one that failed, one nobody knows yet, and a plain one.
    @MainActor private static let voicesSample: GameSession = {
        let story = StoryMeta(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!, title: "The Lantern Road", chapter: 1)
        let store = StoryStore.shared
        store.delete(story)
        try? FileManager.default.createDirectory(at: store.artDir(story), withIntermediateDirectories: true)
        let settings = AppSettings()
        settings.narratorProfile = VoiceProfile(engine: .apple, voice: settings.voiceID)
        settings.characterEngine = .apple
        let session = GameSession(story: story, settings: settings)
        let looks: JSON = [
            ["key": "mira", "kind": "character", "name": "Mira of the Lantern Road", "look": "a woman of forty in a grey coat", "voice": "low and dry, a little hoarse"],
            ["key": "bo", "kind": "character", "name": "Bo", "look": "a broad man of sixty in an apron", "voice": "warm and slow"],
        ]
        _ = session.runTool(DMToolCall(id: "gallery", name: "save_looks", input: ["entries": looks]), invalid: [], truncated: false)
        func waiting(_ tries: Int? = nil) -> VoiceProfile { VoiceProfile(engine: .custom, voice: UUID().uuidString, design: true, tries: tries) }
        session.setVoice(waiting(), for: "mira")
        session.setVoice(waiting(3), for: "bo")
        session.setVoice(waiting(), for: "a-voice-in-the-dark")
        session.setVoice(VoiceProfile(engine: .kokoro, voice: "bm_george"), for: "gatekeeper")
        return session
    }()

    private static func viewPlate(_ id: String, _ label: String, draft: Bool? = nil) -> Plate {
        Plate(id: id, role: .view, file: id + ".jpg", lookHash: "", label: label, draft: draft, engine: PlateRules.pcEngine, kept: Date())
    }

    // Made-up reference pictures, painted here and saved as files the way a story keeps them.
    private enum Sample: String { case sheet, tall, square, scene, missing }
    private static let longLook = "Lean build, oval face with defined cheekbones, short brown hair swept back with a side part, grey eyes, middle-aged, light stubble, a black leather riding coat under a grey surcoat with a white tower on it, a longsword at his hip."

    /// A picture file of that shape: a character sheet is 1248 by 832 with three standing figures, as the painter
    /// makes them. `missing` is a file that isn't there.
    private static func sample(_ kind: Sample) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("gallery-\(kind.rawValue).png")
        let size: CGSize
        switch kind {
        case .sheet: size = CGSize(width: 1248, height: 832)
        case .tall: size = CGSize(width: 832, height: 1248)
        case .square: size = CGSize(width: 1024, height: 1024)
        case .scene: size = CGSize(width: 1344, height: 768)
        case .missing: return url
        }
        if !FileManager.default.fileExists(atPath: url.path) {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let png = UIGraphicsImageRenderer(size: size, format: format).pngData { c in
                UIColor.darkGray.setFill()                    // any theme: a sample picture
                c.fill(CGRect(origin: .zero, size: size))
                let figures = kind == .sheet ? 3 : 1
                let w = size.width / CGFloat(figures)
                for i in 0..<figures {
                    UIColor.systemOrange.setFill()            // any theme: a sample picture
                    c.fill(CGRect(x: CGFloat(i) * w + w * 0.3, y: size.height * 0.1, width: w * 0.4, height: size.height * 0.85))
                    guard kind == .sheet else { continue }
                    UIColor.systemYellow.setFill()            // any theme: a sample picture (a head, for the round faces)
                    c.cgContext.fillEllipse(in: CGRect(x: CGFloat(i) * w + w * 0.38, y: size.height * 0.11, width: w * 0.24, height: w * 0.3))
                }
            }
            try? png.write(to: url)
        }
        return url
    }

    // Made-up description tips.
    private static let crown = "A stern old king with a long grey beard, an ermine cloak and an antlered crown of gold, with his hunting hound."
    private static let crownReview = DescriptionCheck.Review(tips: [
        .init(problem: "\"antlered crown\" may be painted as real antlers growing from his head.",
              fix: "Describe it by shape and material, such as \"a crown of branching gold spikes\"."),
        .init(problem: "The hound in his look can be painted merged into him, or into every picture of him.",
              fix: "Give the hound its own entry in Looks and leave it out of this one."),
    ], rewrite: "A stern old king with a long grey beard, an ermine cloak and a crown of branching gold spikes.")
    private static let storyReview = DescriptionCheck.Review(tips: [
        .init(problem: "The story notes say the old king died in chapter two, so bringing him back needs a reason.",
              fix: "Say how he returns (a twin, a ghost, a lie about his death), or let the DM find one."),
    ])

    // Made-up characters' reaction faces.
    private static let faces: [UUID: FaceRecipe] = [
        ana: FaceRecipe.read(look: "A tall woman with short spiky teal hair, freckles and a scar through her left eyebrow."),
        ben: FaceRecipe.read(look: "A wiry old gnome, bald, with a long white beard and brass goggles on his forehead."),
        cleo: FaceRecipe.read(look: "A red fox with a cream muzzle and a blue plaid scarf."),
    ]
    private static func face(_ player: String) -> FaceRecipe? { UUID(uuidString: player).flatMap { faces[$0] } }

    /// Reactions left on a turn's options outside a vote.
    private static var leftReactions: [String: [String]] {
        var r = OptionReactions()
        let stamp = OptionReactions.stamp(options.map { (letter: $0.letter, text: $0.text) })
        for (letter, emoji, who) in [("A", "😂", ben), ("A", "🤔", cleo), ("A", "😍", ana), ("B", "🙄", cleo), ("C", "😱", ben)] {
            _ = r.react(turn: 3, stamp: stamp, letter: letter, emoji: emoji, by: who)
        }
        return r.flat
    }

    /// A vote with several players' reactions on its options.
    private static var reactedChoice: PartyChoice {
        var c = PartyChoice.start(turn: 3, options: options, voters: [ana, ben, cleo], limitMinutes: nil, hidden: false)
        c.apply(.vote("A"), by: ben)
        c.apply(.react(option: "A", emoji: "😂"), by: cleo)
        c.apply(.react(option: "A", emoji: "🤨"), by: ana)
        c.apply(.react(option: "B", emoji: "😠"), by: ben)
        c.apply(.react(option: "B", emoji: "😭"), by: cleo)
        c.apply(.react(option: "C", emoji: "😏"), by: ana)
        return c
    }

    /// A table vote under way: one added option, one vote in, someone writing another option.
    private static var openChoice: PartyChoice {
        var c = PartyChoice.start(turn: 3, options: options, voters: [ana, ben, cleo], limitMinutes: nil, hidden: false)
        c.apply(.add("Cut the lights and go in loud"), by: cleo)
        c.apply(.vote("B"), by: ben)
        c.apply(.react(option: "B", emoji: "😂"), by: cleo)
        c.apply(.writing(true), by: ben)
        return c
    }

    /// A hidden vote, as one player sees it: who voted, their own emoji, and nothing of what the others think.
    private static var hiddenChoice: PartyChoice {
        var c = PartyChoice.start(turn: 3, options: options, voters: [ana, ben, cleo], limitMinutes: nil, hidden: true)
        c.apply(.vote("B"), by: ben)
        c.apply(.vote("A"), by: cleo)
        c.apply(.react(option: "A", emoji: "😂"), by: ana)
        c.apply(.react(option: "B", emoji: "😠"), by: ben)
        return c.visible(to: ana)
    }

    /// The same round closed on a tie that the player whose turn it is broke.
    private static var closedChoice: PartyChoice {
        var c = PartyChoice.start(turn: 3, options: options, voters: [ana, ben, cleo], limitMinutes: nil, hidden: false)
        c.apply(.add("Cut the lights and go in loud"), by: cleo)
        c.apply(.vote("A"), by: ana)
        if let d = c.added(by: cleo) { c.apply(.vote(d.id), by: cleo) }
        c.apply(.vote(PartyChoice.dmPicks), by: ben)
        c.apply(.react(option: "A", emoji: "🔥"), by: ben)
        c.apply(.react(option: "A", emoji: "🔥"), by: cleo)
        return c
    }

    /// Cleo's Spotlight, with Ben leaning.
    private static var spotlight: PartyChoice {
        var c = PartyChoice.start(turn: 3, options: options, voters: [ana, ben, cleo], limitMinutes: nil, hidden: false,
                                  decider: cleo)
        c.apply(.vote("C"), by: ben)
        return c
    }

    private static var spotlightDecided: PartyChoice {
        var c = spotlight
        c.apply(.vote("A"), by: cleo)
        return c
    }
}

/// The Play screen's page with made-up turns: the real stage and page (StoryPage), and a bar like PlayView's. It
/// opens jumped to a turn in the middle, the way the story does, so the jump's stop below the stage is checked.
private struct PlayStageSample: View {
    let screen: LayoutGallery.Screen
    let pictures: [URL]                 // the first turn's and the second's; the third has none of its own
    let sheet: URL                      // two of the speakers have one, the others show their letter

    static let turns = [
        "Rain drums on the **harbour roofs** as the last lantern on the quay goes out. Somewhere behind you a door closes, softly, the way a careful person closes it.",
        "Ser Aldous lifts his lamp. The gate stands open a hand's width, and the chain that held it lies cut on the stones. Nobody in the watch house has raised the alarm.",
        "Inside, the passage slopes down towards the water. You can hear the tide breathing in the dark, and under it something slower: a bell, wrapped in cloth, rung once.",
    ]

    /// Eight speakers, one of them someone the players don't know, with narration in between.
    static let talk = TurnParser.parse(talkText)
    static let newMove = "Wait for me at the gate, I call after them, and I run until the lamp goes out."
    static let talkText = """
        Ser Aldous lifts his lamp. The watch house is full, and everyone talks at once.

        {mira|low} "That chain was cut from the inside," Mira says. {narrator}She turns the link over. {mira} "Look at the edge."
        {aldous} "Then whoever did it is still here."
        {captain} "Nobody leaves until I've counted every lantern, every key and every boat on this quay. Twice."
        {ferryman} "My boat's been tied since noon!"
        {ferryman} "Ask anyone."
        {innkeeper} "I saw a light on the water."

        Something scrapes behind the stores door, and the room goes quiet.

        {stranger|whispered} "Don't open it."
        {clerk} "Who said that?"
        {bell_ringer} "Not me."
        """
    static let speakers = ["mira": "Mira of the Fens", "aldous": "Ser Aldous Brook", "captain": "Captain Theodora Wexcombe-Hallow",
                                   "ferryman": "Old Pell", "innkeeper": "Bettany", "clerk": "Ivo", "bell_ringer": "Sister Quill"]

    private let sections = SceneStageRules.sections(PlayStageSample.turns.indices.map { SceneStageRules.Row(id: $0, isDM: true, turn: $0) })

    @State private var atBottom = false
    private var sheets: [String: URL] { ["mira": sheet, "captain": sheet] }

    private func content(_ section: SceneStageRules.Section?) -> StageContent {
        var c = StageContent(title: "Chapter 4")
        let turn = SceneStageRules.pictureTurn(for: section, in: sections) { screen != .playNoPicture && pictures.indices.contains($0) }
        if let turn { c.picture = StageContent.Picture(url: pictures[turn], caption: SceneStageRules.caption(Self.turns[turn])) }
        c.status = screen == .play ? nil : "Painting on your PC, about 40 seconds"
        c.actions.paint = (title: "Paint again", run: {})
        if screen == .play { c.actions.compare = {} }
        if screen == .playSpeakers, section?.id == 1 {
            c.speakers = SpeechLines.speakers(Self.talk.speech, known: Self.speakers).map {
                StageContent.Speaker(id: $0, name: Self.speakers[$0] ?? "", sheet: sheets[$0], open: {})
            }
        }
        return c
    }

    var body: some View {
        VStack(spacing: 0) {
            StoryPage(sections: sections, resting: resting, typing: false, atBottom: atBottom, stage: { section, _ in content(section) }) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(Self.turns.indices, id: \.self) { i in
                                VStack(alignment: .leading, spacing: 10) {
                                    if screen == .playSpeakers && i == 1 {
                                        TurnText(text: Self.talk.body, speech: Self.talk.speech, names: Self.speakers, sheets: sheets,
                                                 narrator: LayoutGallery.session.phoneNarrator, active: false, identifier: "storyTurn1")
                                    } else {
                                        Text(.init(Self.turns[i])).accessibilityIdentifier("storyTurn\(i)")
                                    }
                                    TurnActionsMenu(ask: {}, copy: {}, pictures: content(nil).actions)
                                }
                                // Taller than the reading line is deep, so the turn jumped to is the one being read.
                                .frame(minHeight: 320, alignment: .top)
                                .id(i)
                                .stageRow(i)
                            }
                            // Room to scroll the middle turn up to the stage.
                            Color.clear.frame(height: 500)
                        }
                        .padding()
                        .storyEnds(atBottom: $atBottom)
                    }
                    .task {
                        try? await Task.sleep(for: .milliseconds(150))
                        proxy.scrollTo(1, anchor: .top)
                    }
                }
            } floating: {}
            if screen == .playGroup {
                PartyBar(session: LayoutGallery.session, invite: {}).padding()
            }
        }
        .navigationTitle("The Lantern Road")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Codex", systemImage: "books.vertical") {}
            Menu { Button("Undo last turn") {} } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("Story menu") }
        }
    }

    @Environment(\.dynamicTypeSize) private var textSize
    private var resting: SceneStageRules.Mode {
        SceneStageRules.restingMode(wanted: true, small: false, accessibilityText: textSize.isAccessibilitySize, gathering: false)
    }
}
#endif
