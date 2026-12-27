import Foundation

/// Same-room play on everyone's own phone. The host's phone runs the story (and talks to Claude); other
/// phones nearby join over MultipeerConnectivity (Wi-Fi or Bluetooth, no internet or accounts needed),
/// show the story, and send their player's moves. Each phone only ever receives its own player's secrets.
enum TableWire {
    static let service = "adv-table"           // also listed under NSBonjourServices in project.yml
    /// Raise when phones on different builds could misunderstand each other. Builds before this had none (1).
    static let version = 15                    // 3: planning rounds; 4: undo with objections; 6: character photos; 7: iCloud only; 8: undo asks the players it affects; 9: Party choice, Your call, arc cards; 10: reaction faces drawn from recipes; 11: a reaction face of the player themself; 12: reactions on options outside a vote; 13: the world record instead of the lore glossary, table rules, corrections, the display role, fate results, the Story so far page instead of the story notes; 14: moves over iCloud are sealed for the host; 15: finished chapters' pages
    static let mismatch = "The phones at this table have different versions of Adventure Together. Update every phone to the latest build so nothing goes missing."

    /// The oldest version that still plays at a table with this one. Raise it only when an older phone or host would
    /// go wrong instead of missing something; what an older one can ignore raises only `version`.
    static let oldestThatPlays = 1
    static let versionKey = "version"          // beside "story" in what a nearby table tells phones before they join
    static let phoneTooOld = "This table needs the newest Adventure Together. Update this phone to play."
    static let hostTooOld = "The host's app is older than yours. Ask them to update it."

    /// Whether a phone or a host on this version plays at a table with this one (nil: it doesn't say, so it's old).
    static func canPlay(_ version: Int?, floor: Int = oldestThatPlays) -> Bool { (version ?? 1) >= floor }

    /// What the host is told, once, about a phone that's too old. `player`: the one it plays, if any.
    static func oldPhoneLine(player: String?, phone: String, live: Bool) -> String {
        guard let player else { return "\(phone) needs the newest Adventure Together to join." }
        return live ? "\(player)'s phone needs the update; \(player)'s character is on autopilot until then."
                    : "\(player)'s phone needs the update; \(player)'s moves can't arrive until then."
    }

    /// What a phone says when it asks to join: its version, and its token when it has had a seat. A host that doesn't
    /// tell its own version only knows the bare token.
    static func joinContext(token: String?, host: Int?) -> Data? {
        guard host != nil else { return token.map { Data($0.utf8) } }
        return Data("\(version)|\(token ?? "")".utf8)
    }

    /// Reads it on the host. No version: a phone from before they were told.
    static func readJoinContext(_ data: Data?) -> (version: Int?, token: String?) {
        guard let text = data.flatMap({ String(data: $0, encoding: .utf8) }), !text.isEmpty else { return (nil, nil) }
        guard let bar = text.firstIndex(of: "|"), let version = Int(text[..<bar]) else { return (nil, text) }
        let token = String(text[text.index(after: bar)...])
        return (version, token.isEmpty ? nil : token)
    }

    /// Whether a host on this version opens sealed moves. An older one would throw them away, so they wait on the
    /// player's phone until it's updated; they are never sent unsealed.
    static func hostOpensMoves(_ hostVersion: Int?) -> Bool { (hostVersion ?? 1) >= 14 }

    /// Whether a host on this version sends a finished chapter's page when a phone asks for it.
    static func hostSendsChapters(_ hostVersion: Int?) -> Bool { (hostVersion ?? 1) >= 15 }

    /// The key a world entry's own picture goes by at the table.
    static func worldKey(_ id: String) -> String { "world:" + id }

    static func encode(_ m: TableMessage) -> Data? {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        return try? e.encode(m)
    }

    static func decode(_ d: Data) -> TableMessage? {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(TableMessage.self, from: d)
    }
}

struct TableOption: Codable, Hashable { var letter: String; var text: String }

/// A check-in the story is waiting on: one player's call before their character acts.
struct TableCall: Codable, Hashable {
    var player: UUID
    var name: String
    var character: String
    var text: String
    var alternatives: [TableOption]
}

struct TableEntry: Codable, Identifiable, Hashable {
    var id: Int
    var dm: Bool
    var text: String
    var options: [TableOption] = []
    var spoken: String? = nil      // the latest DM turn with its speaker tags, for reading it aloud in each voice
    var result: ChoiceResult? = nil  // a closed Party choice, shown as its options rather than as text
    var fate: FateOutcome? = nil     // the fate check drawn for this turn, when there was one
    var notes: [String]? = nil       // the DM's short answers to Apply now, shown under the turn (nil: none)
    var speech: [SpeechMark]? = nil  // who says which words of `text`; only speakers the whole table may know keep their key

    /// The table's turns with a player's own latest one in place of the table's (only when both are the same turn).
    static func overlay(_ mine: TableEntry?, on entries: [TableEntry]) -> [TableEntry] {
        guard let mine else { return entries }
        return entries.map { $0.id == mine.id && $0.dm == mine.dm && $0.text == mine.text ? mine : $0 }
    }
}

/// A place at the table, as other phones see it.
struct TableSeat: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var character: String
    var present: Bool
    var active: Bool
    var declared: Bool
    var taken: Bool              // the host or another phone is playing them
    var host: Bool? = nil        // the table's host
    var ownTime: Bool? = nil     // playing on their own time
}

/// Everything one joined phone needs to show the table. Built separately for each phone.
struct TableState: Codable {
    var storyID: UUID?
    var title: String
    var chapter: Int
    var entries: [TableEntry]
    var live: String
    var busy: Bool
    var seats: [TableSeat]
    var mode: Party.Mode
    var spotlight: UUID?
    var reaction: ReactionBeat?
    var you: PartyPlayer?        // only this phone's own player, with their private messages
    var yourMove: String?        // encounter mode: their declared move this round
    var skipVote: SkipVote?      // an open vote to skip the current moment
    var rejoinToken: String? = nil   // lets this phone come straight back after a dropped connection
    var pictures: [TablePicture] = []  // the scene pictures and reference sheets to show
    var world: WorldUpdate? = nil      // the world as this phone may see it (WorldWire); nil: nothing changed
    var voices: TableVoiceSet? = nil   // the host's voices, and whether players may change them
    var pronunciations: [Pronunciation]? = nil   // the story's pronunciation guide, so every phone says names the same
    var version: Int? = nil                      // the host's TableWire.version
    var storySoFar: StorySoFar.Page? = nil       // the Story so far page, built on the host (never the notes); between turns only
    var planSpan: String? = nil                  // planning round: the stretch of story time it covers
    var planEnds: Date? = nil                    // planning round: when the DM gets the plans that are in
    var undo: UndoProposal? = nil                // the host wants to step back past these players' turns
    var notices: [TableNotice]? = nil            // recent joins and leaves, shown briefly on every phone
    var removed: Bool? = nil                     // the host took this phone off the table
    var choice: PartyChoice? = nil               // an open Party choice round, as this phone may see it
    var call: TableCall? = nil                   // a check-in waiting on one player
    var yourCall: Bool? = nil                    // Your call is on (check-ins and Retouch)
    var retouched: [Int]? = nil                  // entries revised by a Retouch
    var outcomeEntry: Int? = nil                 // the entry whose outcome a Retouch can still change
    var snapFor: UUID? = nil                     // a Snap: only this player answers the latest turn
    var lobby: Bool? = nil                       // waiting in the lobby for the host to start
    var interview: [InterviewLine]? = nil        // this player's private character interview, while it runs
    var interviewThinking: Bool? = nil           // the DM is writing this player's next interview question
    var creating: [UUID]? = nil                  // players still making their character
    var arcSuggestion: ArcCard? = nil            // the arc card this player's interview suggests
    var confessions: [String]? = nil             // this player's confessionals this chapter, between turns
    var clock: String? = nil                     // a split scene's story-time countdown
    var reconciling: [UUID]? = nil               // two moves clashed: only these players answer
    var tableMood: Bool? = nil                   // the host lets players react to the DM's turns
    var mood: [String: [String]]? = nil          // this turn's emoji, by player
    var crawl: [String]? = nil                   // the chapter's Crawl, once it has ended
    var style: TableStyle? = nil                 // the table style
    var styleVote: SkipVote? = nil               // an open vote on switching to `proposedStyle`
    var proposedStyle: TableStyle? = nil
    var faces: [String: FaceRecipe]? = nil       // how each player's reaction faces are drawn, by player
    var reactTurn: Int? = nil                    // the turn whose options can be reacted to outside a vote (the whole party's options)
    var optionReactions: [String: [String]]? = nil   // emoji left on turns' options outside a vote: "<turn>:<letter>" -> "<player>|<emoji>" taps
    var voteLimit: Int? = nil                    // the host's time limit for votes, in minutes (nil: wait for everyone)
    var hiddenVotes: Bool? = nil                 // votes stay hidden until everyone has voted
    var ceiling: [String: Int]? = nil            // the host's content limits for the whole table
    var canPaint: Bool? = nil                    // the host's phone paints pictures by itself, so a player can ask for one
    var speakers: [String: String]? = nil        // the names of the speakers in `entries` and `live`, by key
    var liveSpeech: [SpeechMark]? = nil          // who says which words of `live`
    var settingUp: Bool? = nil                   // session zero is running, on whichever phone (nil: no)
    var picturesOn: Bool? = nil                  // the story gets pictures by itself (nil: an older host, which doesn't say)
    var takeBack: Bool? = nil                    // this player has a move they can take back now
    var tableRules: TableRules? = nil            // the story's table rules, Open world included (read-only here)
    var corrections: [String]? = nil             // this player's "That's not right" notes still waiting for the DM
    var display: Bool? = nil                     // this device is the room's shared screen (TableWire.forDisplay)
    var screenPlaysSound: Bool? = nil            // a shared screen in the room plays every sound: phones in the room stay silent (SharedScreen)
    var theme: TableTheme? = nil                 // the story's theme and whether the host suggests or locks it (ThemeChoice)
    var turn: Int? = nil                         // the latest DM turn's number in this chapter, -1 before the first (nil: an older host)
    var chapters: [ChapterPages.Row]? = nil      // the chapters begun, each cover by its picture's id (nil: an older host)
}

extension TableWire {
    /// The state for a shared screen (the display role): a device in the room with no player of its own that shows
    /// the story to everyone. It keeps the public story, pictures, whose turn it is, the options and votes, and
    /// the world as the whole table knows it; everything that belongs to one player is taken out, whatever the
    /// state was built with. Whether it plays the sound is the host's choice (`screenPlaysSound`, SharedScreen).
    static func forDisplay(_ s: TableState, world: WorldUpdate?) -> TableState {
        var d = s
        d.you = nil
        d.yourMove = nil
        d.rejoinToken = nil
        d.storySoFar = nil
        d.interview = nil
        d.interviewThinking = nil
        d.arcSuggestion = nil
        d.confessions = nil
        d.takeBack = nil
        d.corrections = nil
        d.removed = nil
        d.choice = s.choice?.visible(to: nil)
        d.world = world
        d.display = true
        return d
    }
}

enum TableMessage: Codable {
    // host -> phone
    case state(TableState)
    case notice(String)
    case picture(id: String, jpeg: Data)
    case chapter(TableChapter)                   // a finished chapter's page, asked for with wantChapter
    case voiceClip(TableVoiceClip)
    // phone -> host
    case claim(UUID)
    case newPlayer(String)
    case say(String)
    case secret(String)
    case react(String)
    case skip
    case skipVote(Bool)
    case wantPictures([String])
    case wantChapter(Int)                        // this finished chapter's page, please
    case wantVoices([String])
    case ask(question: String, term: String?)   // a question for the DM (or a look-up of a name), answered privately
    case readInbox
    case present(Bool)
    case limits(dials: [String: Int], hardLines: String, autopilot: String)
    case objectUndo                              // don't step the story back
    case agreeUndo                               // yes, step the story back past my turn
    case characterPhoto(Data)                    // a photo (JPEG, about 1 MP) to draw this player's character from
    case characterLook(String, changed: Bool)    // how their character looks now: changed in the story, or a fix
    case choice(ChoiceAction)                    // Party choice: a vote, reaction, added option, stance or Meanwhile move
    case retouch(entry: Int, fix: String, outcome: Bool)   // "that's not what my character would do"
    case arc(ArcCard?)                           // this player's arc card (nil: skipped for now)
    case confess(String)                         // a Confessional: what their character really thinks, for the DM alone
    case interview(String)                       // an answer in their private character interview
    case mood(String)                            // an emoji on the DM's latest turn (table mood)
    case reactOption(turn: Int, letter: String, emoji: String)   // an emoji on one of a turn's options
    case proposeStyle(String)                    // a table style to vote on
    case styleVote(Bool)                         // a vote on the proposed table style
    case face(FaceRecipe?)                       // how my reaction faces are drawn; nil goes back to the automatic one
    case faceSource(ofPlayer: Bool, about: String)   // my reactions show me or my character, and how I describe myself
    case takeBack                                // take back my last move
    case wantPicture(Int)                        // please paint this turn
    case pronounce(String)                       // how my character's name is said
    case correct(String)                         // "That's not right" on the Story so far page, for the DM's next turn
    case display                                 // this device joins as the room's shared screen, with no player
    case leave

    private static func lines(_ texts: String...) -> String {
        texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// What the player wrote in it, so it can go back to them when it isn't used.
    var words: String? {
        let text: String
        switch self {
        case .say(let t), .secret(let t), .confess(let t), .interview(let t), .pronounce(let t), .correct(let t): text = t
        case .ask(let q, _): text = q
        case .characterLook(let t, _): text = t
        case .retouch(_, let fix, _): text = fix
        case .choice(.add(let t)), .choice(.meanwhile(let t)), .choice(.assist(_, let t)): text = t
        case .limits(_, let hard, let autopilot): text = Self.lines(hard, autopilot)
        case .arc(let card): text = card.map { Self.lines($0.want, $0.flaw, $0.line, $0.bonds.values.sorted().joined(separator: "\n")) } ?? ""
        case .faceSource(_, let about): text = about
        // One by one, so a new message has to say which it is.
        case .state, .notice, .picture, .chapter, .voiceClip, .claim, .newPlayer, .react, .skip, .skipVote, .wantPictures, .wantChapter,
             .wantVoices, .readInbox, .present, .objectUndo, .agreeUndo, .characterPhoto, .choice, .mood, .reactOption, .proposeStyle,
             .styleVote, .face, .takeBack, .wantPicture, .display, .leave: return nil
        }
        return text.isEmpty ? nil : text
    }
}

/// A picture the host's phone shares with everyone at the table: a scene's picture, or the reference
/// sheet of a character, place or vehicle from the visual guide (which players can already see).
/// Only the host draws; other phones fetch what they don't have yet, so phones that join late or come
/// back get the current pictures too, and a re-rolled picture arrives under a new id.
struct TablePicture: Codable, Hashable, Identifiable {
    var id: String               // the picture's file name on the host, without the extension
    var entry: Int?              // the scene it belongs to (TableEntry id)
    var key: String?             // the visual guide entry it shows, for reference sheets
    var name: String?            // that entry's name
    var sheet: Bool? = nil       // it's a character's sheet, so their face can be cut from it (FaceCropRules)
    var chapter: Int? = nil      // a scene picture's place in the story (nil: an older host, or not a scene)
    var turn: Int? = nil
    var shows: [String]? = nil   // the world cards of the people and the place in it, of those this reader may know
}

/// A finished chapter as other phones get it: its page, with each picture named by its id (TablePicture) and not by
/// the host's file. It holds only what the whole table read as it played.
struct TableChapter: Codable, Equatable {
    var page: ChapterPages.Page
    var speakers: [String: String]? = nil    // the names of the speakers in its words, by key
    var shows: [String: [String]]? = nil     // by picture id: the world cards of who and where it shows, as in TablePicture
}

/// A picture at a table shared over iCloud: the JPEG rides inside a small JSON file (base64).
struct SharedPicture: Codable {
    var jpeg: Data
}
