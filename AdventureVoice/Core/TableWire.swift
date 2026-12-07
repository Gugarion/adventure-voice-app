import Foundation

/// Same-room play on everyone's own phone. The host's phone runs the story (and talks to Claude); other
/// phones nearby join over MultipeerConnectivity (Wi-Fi or Bluetooth, no internet or accounts needed),
/// show the story, and send their player's moves. Each phone only ever receives its own player's secrets.
enum TableWire {
    static let service = "adv-table"           // also listed under NSBonjourServices in project.yml
    /// Raise when phones on different builds could misunderstand each other. Builds before this had none (1).
    static let version = 12                    // 3: planning rounds; 4: undo with objections; 6: character photos; 7: iCloud only; 8: undo asks the players it affects; 9: Party choice, Your call, arc cards; 10: reaction faces drawn from recipes; 11: a reaction face of the player themself; 12: reactions on options outside a vote
    static let mismatch = "The phones at this table have different versions of Adventure Together. Update every phone to the latest build so nothing goes missing."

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
    var lore: [LoreEntry]? = nil       // the story's lore glossary (nothing from the DM Vault)
    var voices: TableVoiceSet? = nil   // the host's voices, and whether players may change them
    var pronunciations: [Pronunciation]? = nil   // the story's pronunciation guide, so every phone says names the same
    var version: Int? = nil                      // the host's TableWire.version
    var notes: String? = nil                     // the story notes without the DM Vault; sent between turns only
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
    var takeBack: Bool? = nil                    // this player has a move they can take back now
}

enum TableMessage: Codable {
    // host -> phone
    case state(TableState)
    case notice(String)
    case picture(id: String, jpeg: Data)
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
    case wantVoices([String])
    case ask(question: String, term: String?)   // a question for the DM (or a lore look-up), answered privately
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
    case leave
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
}

/// A picture at a table shared over iCloud: the JPEG rides inside a small JSON file (base64).
struct SharedPicture: Codable {
    var jpeg: Data
}

/// One entry in the story's lore glossary: a name or term from the world, with what the player has
/// learned about it. It never holds anything from the DM Vault, so everyone at the table can read it.
struct LoreEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var term: String
    var aliases: [String]? = nil          // other ways the story refers to it ("the Reach")
    var description: String
    var key: String? = nil                // its visual guide entry, when it has one
    var picture: String? = nil            // a picture painted for it (file in the story's art folder)
    var updated = Date()

    /// Every name it's linked by in the story text, longest first.
    var names: [String] {
        ([term] + (aliases ?? [])).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 3 }.sorted { $0.count > $1.count }
    }
}
