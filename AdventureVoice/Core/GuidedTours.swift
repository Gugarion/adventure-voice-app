import Foundation

// Guided tours: short, skippable walk-throughs that point at parts of a screen one step at a time.
// Five today: the basics (played in the bundled tutorial story, TutorialStory.swift), building a kingdom (in the
// kingdom tutorial, KingdomTutorial.swift), one for hosts the first time they host, and one for players the first
// time they join someone's table, and one the first time a shared universe opens. The rules here are plain Swift so
// every platform shares them; each platform's shell only draws the card and the highlight (Views/TourViews.swift
// on iPhone) and reports what happened.

/// The tours there are.
enum TourID: String, Codable, CaseIterable, Hashable {
    case basics, host, player, kingdom, universes
}

/// What can start a tour. Each tour starts from one of these, once, until it's finished or skipped (or the player
/// asks to see it again from Settings > Guided tours).
enum TourTrigger: String, Codable, Hashable {
    case openedTutorial          // the tutorial story opened
    case openedKingdomTutorial   // the kingdom tutorial opened
    case startedHosting          // a story on this phone opened a table for friends (or a lobby)
    case joinedTable             // this phone took a seat at someone else's table
    case openedUniverse          // a shared universe's page opened (a file from a friend, or a curated one)
}

/// Something the player did that a step can wait for, instead of a Next button ("Tap an option").
enum TourEvent: String, Codable, Hashable {
    case pickedOption            // sent one of the A) B) C) options
    case sentOwnWords            // sent a move of their own words, typed or spoken
    case turnArrived             // a new DM turn finished arriving
}

/// The parts of a screen a step can point at. Each platform marks the matching view; a step whose spot isn't on
/// screen still shows its card, so a missing mark never blocks a tour.
enum TourSpot: String, Codable, CaseIterable, Hashable {
    case story                   // the latest DM turn
    case options                 // the A) B) C) options of the latest turn
    case typeBox                 // the box for typing a move
    case mic                     // the mic button (tap to talk, hands-free)
    case storyMenu               // the story's menu
    case codex                   // the Codex button at the top
    case invite                  // the host's Invite button
    case partyBar                // who's at the table and whose turn it is
}

struct TourStep: Hashable, Codable {
    var id: String
    var title: String
    var text: String
    var spot: TourSpot? = nil
    /// When set, the step goes on by itself once the player does this. Next still works, so nobody is held up.
    var waitsFor: TourEvent? = nil
}

struct Tour: Hashable, Codable {
    var id: TourID
    var title: String
    var trigger: TourTrigger
    var steps: [TourStep]
}

/// How a tour ended on this device, so it isn't shown again by itself.
enum TourEnd: String, Codable, Hashable {
    case finished, skipped
}

/// Which tours this device has been through. Kept per device (Engine/TourStore.swift), not per story: a player
/// who learned the basics on this phone doesn't need them again in the next story.
struct TourProgress: Codable, Hashable {
    var ended: [String: TourEnd] = [:]          // tour id -> how it ended (string keys keep the file a plain object)

    func hasEnded(_ id: TourID) -> Bool { ended[id.rawValue] != nil }
}

/// A tour being shown: which one, and which step.
struct TourRun: Hashable {
    let tour: Tour
    private(set) var index = 0

    init(_ tour: Tour) { self.tour = tour }

    var step: TourStep { tour.steps[index] }
    var isFirst: Bool { index == 0 }
    var isLast: Bool { index == tour.steps.count - 1 }
    /// "2 of 6", for the card.
    var position: String { "\(index + 1) of \(tour.steps.count)" }

    /// Next step; false when this was the last (the tour is finished).
    mutating func next() -> Bool {
        guard !isLast else { return false }
        index += 1
        return true
    }

    mutating func back() {
        if index > 0 { index -= 1 }
    }

    /// The player did something. If the step was waiting for it, the tour goes on; returns false when that
    /// finished the tour.
    mutating func happened(_ event: TourEvent) -> Bool {
        guard step.waitsFor == event else { return true }
        return next()
    }
}

enum TourRules {
    /// The tour a trigger starts on this device, if it hasn't been finished or skipped here.
    static func tour(for trigger: TourTrigger, progress: TourProgress, catalog: [Tour] = TourCatalog.all) -> Tour? {
        catalog.first { $0.trigger == trigger && !progress.hasEnded($0.id) }
    }

    /// What a move the player sent counts as: one of the options they were offered, or their own words.
    static func event(forMove move: String, offered: [TurnOption]) -> TourEvent {
        TurnOption.picked(offered, reply: move) != nil ? .pickedOption : .sentOwnWords
    }

    /// Home offers the tutorial until the basics have been finished or skipped on this device.
    static func offersTutorial(_ progress: TourProgress) -> Bool { !progress.hasEnded(.basics) }

    static func ended(_ id: TourID, _ end: TourEnd, in progress: TourProgress) -> TourProgress {
        var p = progress
        p.ended[id.rawValue] = end
        return p
    }

    /// Settings > Guided tours: show one again the next time its moment comes (or all of them).
    static func showAgain(_ ids: [TourID], in progress: TourProgress) -> TourProgress {
        var p = progress
        for id in ids { p.ended[id.rawValue] = nil }
        return p
    }
}

/// The tours' steps. Words follow the app's voice: short, plain, second person. Card text is read on a small card
/// at large text sizes, so each step stays at or under `TourCatalog.maxWords` (GuidedToursTests checks).
enum TourCatalog {
    static let maxWords = 45

    static let all: [Tour] = [basics, host, player, kingdom, universes]

    static func tour(_ id: TourID) -> Tour { all.first { $0.id == id }! }

    static let basics = Tour(id: .basics, title: "The basics", trigger: .openedTutorial, steps: [
        TourStep(id: "welcome", title: "Welcome to the tutorial",
                 text: "This is a short made-up story, played just like a real one. It runs on your phone, so it needs no API key and costs nothing."),
        TourStep(id: "story", title: "The DM tells the story",
                 text: "Each turn appears here and is read aloud. Characters speak in their own voices.", spot: .story),
        TourStep(id: "options", title: "Choose what you do",
                 text: "Tap one of the options, or say its letter when the mic is open. Try one now.",
                 spot: .options, waitsFor: .pickedOption),
        TourStep(id: "own-words", title: "Or do anything you like",
                 text: "The options are only ideas. Type anything you want to try and send it. Try it now.",
                 spot: .typeBox, waitsFor: .sentOwnWords),
        TourStep(id: "mic", title: "Speak instead of typing",
                 text: "Tap the mic to say your move. Touch and hold it to turn on hands-free: the mic then opens by itself after each turn, so you can play without touching the phone.",
                 spot: .mic),
        TourStep(id: "menu", title: "Everything else",
                 text: "The story menu has undo, voices and settings. The books button next to it opens the Codex: the story so far, names and pictures.", spot: .storyMenu),
        TourStep(id: "done", title: "That's the basics",
                 text: "Play on to the end of this little story, or leave any time. You can play the tutorial again from Settings > Guided tours."),
    ])

    static let host = Tour(id: .host, title: "Hosting", trigger: .startedHosting, steps: [
        TourStep(id: "welcome", title: "You're the host",
                 text: "Your phone runs the story for everyone at the table, with your DM. Friends join from their own phones and need no API key."),
        TourStep(id: "invite", title: "Invite friends",
                 text: "Invite more players at any time, nearby or with a link. The button stays at the end of the players' row.", spot: .invite),
        TourStep(id: "table", title: "The table",
                 text: "This shows who's here and whose turn it is. Players can come and go; the story waits for big personal choices.",
                 spot: .partyBar),
        TourStep(id: "menu", title: "Host controls",
                 text: "In the story menu: players under Table, table rules and the story's theme under Settings. Only you can change them.",
                 spot: .storyMenu),
        TourStep(id: "done", title: "Have fun",
                 text: "Keep the story open while you play together. You can see this tour again from Settings > Guided tours."),
    ])

    static let player = Tour(id: .player, title: "Joining a table", trigger: .joinedTable, steps: [
        TourStep(id: "welcome", title: "You're at the table",
                 text: "The host's phone runs the story, so you need no API key. Your character's moves are yours to make."),
        TourStep(id: "options", title: "Your turn",
                 text: "When the story waits on you, your phone chimes and glows. Pick or vote for an option here.",
                 spot: .options),
        TourStep(id: "own-words", title: "Your own move",
                 text: "Type or speak anything your character does or says.", spot: .typeBox),
        TourStep(id: "menu", title: "Your menu",
                 text: "Your character, private messages and secret moves are in the menu. The books button next to it opens the Codex: the story so far, names and pictures.", spot: .storyMenu),
        TourStep(id: "done", title: "Enjoy the story",
                 text: "You can see this tour again from Settings > Guided tours."),
    ])

    static let kingdom = Tour(id: .kingdom, title: "Build a kingdom", trigger: .openedKingdomTutorial, steps: [
        TourStep(id: "welcome", title: "Build a kingdom",
                 text: "The DM builds a small kingdom with you, one piece a turn, and saves each piece as it goes. It runs on your phone: no API key, no cost and no pictures."),
        TourStep(id: "saved", title: "What the DM saved",
                 text: "Notes in brackets say what the DM just saved, and why. Pick an option to build the next piece.",
                 spot: .options, waitsFor: .pickedOption),
        TourStep(id: "guide", title: "See it all",
                 text: "The Codex, the books button at the top, shows everything saved: the story so far, the world, looks, peoples and changes over time.",
                 spot: .codex),
        TourStep(id: "done", title: "It's yours",
                 text: "Play to the end. When you leave, you can keep this kingdom, start a real story in it, and later share it with friends as a universe from All stories."),
    ])

    static let universes = Tour(id: .universes, title: "Shared universes", trigger: .openedUniverse, steps: [
        TourStep(id: "welcome", title: "A shared universe",
                 text: "A universe is a world made ready for stories: its peoples, places, houses, looks, voices and art style. Add it, and every story you start in it begins from all of that."),
        TourStep(id: "inside", title: "No spoilers",
                 text: "This page shows only the setting. Surprises stay sealed for the DM, and nobody's story, players or photos are ever inside."),
        TourStep(id: "pictures", title: "Ready to play",
                 text: "Pictures that come with it are painted already, so characters look the same in every story and nobody waits."),
        TourStep(id: "share", title: "Share your own",
                 text: "To share a world you made, open All stories from Home and choose Share universe from its menu. You pick what goes in."),
    ])
}
