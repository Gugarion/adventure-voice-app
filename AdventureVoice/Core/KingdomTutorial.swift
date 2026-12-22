import Foundation

// The second tutorial, "Your own kingdom": a made-up realm built with the player, one piece at a time, the way the
// DM keeps a world while it tells a story. It runs like the Clockwork Orchard (Core/TutorialStory.swift): the normal
// play screen, a scripted DM, no key, nothing sent, no pictures. What's new is that the scripted DM calls the real
// tools (save_looks, update_world, change_look, set_clock) before each scene, and the app runs them exactly as it
// runs a real DM's. So the player watches the real records fill in, done for them: the realm and its royal arms, the
// king, two lords' houses (one they make), the house seat and its hall, a people of the world with what every member
// shows and what varies, their own character, a wound that becomes a scar, and a spell that ends.
// Three looks are written badly on purpose (writing in the arms, an "antlered" crown, a red cloak over the house
// colours), so Review everything has something real to find; in the tutorial a scripted reviewer answers it
// (`review`), and Apply all and Undo work as in any story. Every name here is made up.

enum KingdomTutorial {
    static let title = "Your Own Kingdom"

    static let bible = """
    # Your Own Kingdom

    The kingdom tutorial. The Kingdom of Brennmark, its king, the lords' houses sworn to him, the castle of House \
    Ash, the Mossborn people and the player's character, Rowan, built one piece at a time. Every turn is written in \
    advance.
    """

    // MARK: Keys

    static let realm = "brennmark"
    static let arms = "realm-arms"
    static let stone = "realm-stone"
    static let king = "king-corvin"
    static let ash = "house-ash"
    static let ashSigil = "ash-sigil"
    static let ashLivery = "ash-livery"
    static let yours = "house-yours"
    static let yoursSigil = "yours-sigil"
    static let hold = "ash-hold"
    static let hall = "ash-hall"
    static let people = "mossborn"
    static let hero = "rowan"
    static let wound = "cut-arm"
    static let spell = "raven-spell"

    // MARK: The scripted DM's tool calls

    static func looks(_ entries: [JSON], style: String? = nil) -> TutorialTool {
        var input: [String: JSON] = ["entries": .array(entries)]
        if let style { input["style"] = .string(style) }
        return TutorialTool(name: LookTools.saveLooks, input: .object(input))
    }

    static func world(_ entries: [JSON]) -> TutorialTool {
        TutorialTool(name: WorldTool.name, input: ["entries": .array(entries)])
    }

    static func change(_ input: JSON) -> TutorialTool { TutorialTool(name: LookTools.changeLook, input: input) }

    static func links(_ pairs: [(String, String)]) -> JSON {
        .array(pairs.map { ["rel": .string($0.0), "to": .string($0.1)] })
    }

    /// The art style, set first, as a real DM sets it at the start of a story.
    static let style = "Epic painterly fantasy illustration, oil on canvas, soft golden-hour light, sweeping and hopeful mood"

    /// Written badly on purpose for Review everything: a motto (painters can't write) and five of something
    /// (counts above three drift).
    static let armsLook = "five crowned golden lions above the motto By Right and Steel, on crimson"
    static let armsFixed = "three crowned golden lions, one above the other, on crimson"

    static let kingTraits: JSON = [
        "age": "a man in his sixties",
        "build": "tall and broad-shouldered",
        "hair": "a short white beard and white hair",
        "eyes": "deep-set blue eyes",
        "clothing": "a heavy crimson cloak trimmed with white fur over a dark robe",
        "carried": "an antlered crown of gold",
    ]
    /// The king's look with the antlers gone (written from his traits in DossierRules' usual order).
    static let kingFixed = "a man in his sixties, tall and broad-shouldered, deep-set blue eyes, a short white beard and white hair, a heavy crimson cloak trimmed with white fur over a dark robe, a tall gold crown set with green stones"

    static let knightTraits: JSON = [
        "age": "in their early twenties",
        "build": "lean",
        "hair": "short dark hair",
        "eyes": "grey eyes",
        "clothing": "a red cloak over the house surcoat, dark mail",
        "footwear": "scuffed brown riding boots",
    ]
    static let knightFixed = "in their early twenties, lean, grey eyes, short dark hair, dark mail under the house surcoat, scuffed brown riding boots"

    static func knight(serving house: String) -> [TutorialTool] {
        [looks([["key": .string(hero), "kind": "character", "name": "Rowan", "traits": knightTraits]]),
         world([["id": .string(hero), "kind": "person", "name": "Rowan", "known": "A young knight, and the player's character.",
                 "revealed": true, "addLinks": links([("serves", house)])]])]
    }

    static let scoutTools: [TutorialTool] = [
        looks([["key": .string(hero), "kind": "character", "name": "Rowan", "species": .string(people), "traits": [
            "build": "wiry",
            "hair": "copper hair in two thick braids",
            "marks": "lichen-pale freckles across the nose",
            "clothing": "a hooded green cloak over patched leathers",
            "footwear": "bare feet",
        ]]]),
        world([["id": .string(hero), "kind": "person", "name": "Rowan", "known": "A Mossborn scout, and the player's character.",
                "revealed": true, "addLinks": links([("member of", people), ("located in", realm)])]]),
    ]

    static func yourHouse(name: String, sigil: String) -> [TutorialTool] {
        [looks([["key": .string(yoursSigil), "kind": "design", "name": .string("\(name) sigil"), "form": "emblem", "look": .string(sigil)]]),
         world([["id": .string(yours), "kind": "house", "name": .string(name), "known": "A young house, newly sworn to the king.",
                 "revealed": true, "addLinks": links([("sworn to", realm), ("flies", yoursSigil)])]])]
    }

    static func answer(_ text: String, by: String, secret: Bool = false) -> TutorialTool {
        var q: [String: JSON] = ["question": "Do they sleep?", "decided_by": .string(by)]
        if !text.isEmpty { q["answer"] = .string(text) }
        if secret { q["secret"] = true }
        return looks([["key": .string(people), "questions": [.object(q)]]])
    }

    // MARK: The story

    static let start = "source"

    static let scenes: [TutorialScene] = [
        TutorialScene(id: "source", text: """
        [This tutorial builds a small kingdom with you, the way the DM keeps a world while it tells a story. Each \
        turn, it saves what it makes: places, people, houses, their colours and how everyone looks. Nothing is sent \
        anywhere, and it costs nothing.]

        {narrator}Every world starts with one question: whose rules does it follow? A world of your own, or one you \
        already know, where peoples and creatures work the way they do there?
        """, options: [
            TutorialOption(letter: "A", text: "A world of our own", leadIn: "A world of your own, then. The DM will ask, or decide, how its peoples work.", next: "realm"),
            TutorialOption(letter: "B", text: "One I already know", leadIn: "[In a real story you'd name it, such as classic fantasy dwarves and elves, and the DM would follow how that universe's peoples and creatures work, and ask when it isn't sure. The tutorial uses a world of its own.]", next: "realm"),
            TutorialOption(letter: "C", text: "Let the DM choose", leadIn: "The DM chooses a world of its own.", next: "realm"),
        ], tools: [looks([], style: style)]),

        TutorialScene(id: "realm", text: """
        {narrator}The Kingdom of Brennmark spreads along a wide green valley, its towns of honey-coloured stone \
        under steep blue roofs. Crimson banners hang from every gate.

        [The DM just saved the kingdom in the world record, with two designs everything in it can share: the royal \
        arms, and the way its buildings look. Open the Codex, the books button at the top, to see them. The royal arms \
        are written badly on purpose; you'll fix them later.]
        """, options: [
            TutorialOption(letter: "A", text: "Ride to the capital to meet the king", leadIn: "The road climbs to the capital.", next: "king"),
            TutorialOption(letter: "B", text: "Ask about the crimson banners", leadIn: "{narrator}\"The royal arms,\" a carter tells you. \"The king's own.\"", next: "king"),
            TutorialOption(letter: "C", text: "Look out over the valley a while", leadIn: "The valley is quiet and gold in the evening. Then you ride on to the capital.", next: "king"),
        ], tools: [
            looks([["key": .string(arms), "kind": "design", "name": "Royal arms of Brennmark", "form": "emblem", "look": .string(armsLook)],
                   ["key": .string(stone), "kind": "design", "name": "Brennmark stonework", "form": "building",
                    "look": "honey-coloured stone walls, steep slate-blue roofs, round towers with pointed caps"]]),
            world([["id": .string(realm), "kind": "realm", "name": "Kingdom of Brennmark", "known": "A kingdom along a wide green valley.",
                    "revealed": true, "addLinks": links([("flies", arms), ("built in style", stone)])]]),
            TutorialTool(name: LookTools.setClock, input: ["year": 412]),
        ]),

        TutorialScene(id: "king", text: """
        {narrator}King Corvin receives you in a sunlit chamber. He is old, but his voice still fills the room.

        {corvin|warm} "Brennmark is held for me by my lords' houses. Every one of them is sworn to this crown."

        [The DM saved the king, and linked him to the kingdom he rules. Anyone linked that way shows the kingdom's \
        designs, so the royal arms reach his pictures without being written into his look.]
        """, options: [
            TutorialOption(letter: "A", text: "Ask which houses hold the land", leadIn: "{corvin} \"Let me tell you of them.\"", next: "houses"),
            TutorialOption(letter: "B", text: "Bow and offer your service", leadIn: "{corvin|pleased} \"Then you'll want to know the houses.\"", next: "houses"),
            TutorialOption(letter: "C", text: "Admire his crown", leadIn: "{corvin|amused} \"Heavy, too. Now, the houses.\"", next: "houses"),
        ], tools: [
            looks([["key": .string(king), "kind": "character", "name": "King Corvin", "traits": kingTraits,
                    "voice": "deep, slow and warm, with an old man's rasp"]]),
            world([["id": .string(king), "kind": "ruler", "name": "King Corvin", "known": "The old king of Brennmark.",
                    "revealed": true, "addLinks": links([("rules", realm)])]]),
        ]),

        TutorialScene(id: "houses", text: """
        {corvin}"House Ash holds the western hills. Grey and silver, and loyal to the bone."

        {narrator}The king turns to you.

        {corvin|warm}"And there is land in the east with no house to hold it. Raise one. What will it fly?"

        [House Ash is done for you: a sigil, a livery its people wear, and its oath to the king. Now pick the sigil \
        of a second house, your own.]
        """, options: [
            TutorialOption(letter: "A", text: "A white stag on green", leadIn: "House Hart is raised, its white stag bright on green.", next: "castle",
                           tools: yourHouse(name: "House Hart", sigil: "a white stag leaping, on deep green")),
            TutorialOption(letter: "B", text: "A red fox on gold", leadIn: "House Vixen is raised, its red fox bold on gold.", next: "castle",
                           tools: yourHouse(name: "House Vixen", sigil: "a red fox sitting upright, on gold")),
            TutorialOption(letter: "C", text: "A black tower on white", leadIn: "House Tor is raised, its black tower stark on white.", next: "castle",
                           tools: yourHouse(name: "House Tor", sigil: "a black square tower, on white")),
        ], tools: [
            looks([["key": .string(ashSigil), "kind": "design", "name": "House Ash sigil", "form": "emblem",
                    "look": "a silver ash tree with spreading roots, on charcoal grey"],
                   ["key": .string(ashLivery), "kind": "design", "name": "House Ash livery", "form": "clothing",
                    "look": "a charcoal grey surcoat with a silver border", "worn_by": ["serves", "member"]]]),
            world([["id": .string(ash), "kind": "house", "name": "House Ash", "known": "Holds the western hills, sworn to the king.",
                    "revealed": true, "addLinks": links([("sworn to", realm), ("flies", ashSigil), ("wears", ashLivery)])]]),
        ]),

        TutorialScene(id: "castle", text: """
        {narrator}The king sends you west, to Ashford, the seat of House Ash: a castle on a hill, and inside it a \
        great hall where the house eats and argues.

        [The DM saved the castle as the outside of a building and the hall as a room inside it. Both follow the \
        kingdom's stonework and fly House Ash's sigil, because the castle is the house's seat and the hall is part \
        of the castle.]
        """, options: [
            TutorialOption(letter: "A", text: "Walk into the great hall", leadIn: "The hall is warm and loud.", next: "people"),
            TutorialOption(letter: "B", text: "Climb the walls first", leadIn: "From the walls you see the hills roll away west. Then you go down to the hall.", next: "people"),
            TutorialOption(letter: "C", text: "Ask the gate guard who else lives here", leadIn: "{narrator}\"Folk of all kinds,\" the guard says, and nods toward the hall.", next: "people"),
        ], tools: [
            looks([["key": .string(hold), "kind": "place", "name": "Ashford Castle", "setting": "exterior",
                    "look": "a castle on a grassy hill, a tall square keep inside a ring of walls, a gatehouse with two round towers"],
                   ["key": .string(hall), "kind": "place", "name": "The great hall of Ashford", "setting": "interior",
                    "look": "a long hall with a high timber roof, a great stone hearth, long tables and benches, tall narrow windows"]]),
            world([["id": .string(hold), "kind": "place", "name": "Ashford Castle", "known": "The seat of House Ash.", "revealed": true,
                    "addLinks": links([("seat of", ash), ("located in", realm), ("built in style", stone)])],
                   ["id": .string(hall), "kind": "place", "name": "The great hall of Ashford", "known": "Where House Ash eats and argues.",
                    "revealed": true, "addLinks": links([("part of", hold)])]]),
        ]),

        TutorialScene(id: "people", text: """
        {narrator}At the long tables sit a dozen Mossborn: short, sturdy folk with green skin and little curled \
        horns, no two of them alike.

        [The DM saved the Mossborn as a people of this world. Their card lists what every one of them shows, which \
        their pictures always keep, and what varies from one to the next, so they never all look the same. One \
        question about them is still open, and the host decides it.]

        {narrator}Do the Mossborn sleep?
        """, options: [
            TutorialOption(letter: "A", text: "Yes, all winter long", leadIn: "[Saved on their card: they sleep through the winter.]", next: "you",
                           tools: [answer("They sleep through the winter, in burrows under the hills.", by: "host")]),
            TutorialOption(letter: "B", text: "Never, they rest standing", leadIn: "[Saved on their card: they never sleep.]", next: "you",
                           tools: [answer("They never sleep; they rest standing, eyes open.", by: "host")]),
            TutorialOption(letter: "C", text: "Let the DM decide, and keep it secret", leadIn: "[The DM will decide, and keep it to itself until the story shows it. You'll find out when the players do.]", next: "you",
                           tools: [answer("", by: "dm", secret: true)]),
        ], tools: [
            looks([["key": .string(people), "kind": "species", "name": "Mossborn",
                    "look": "short and sturdy folk with moss-green skin, small curled horns of pale bone and large amber eyes",
                    "source": "new",
                    "must_show": ["moss-green skin", "small curled horns of pale bone", "large amber eyes", "short and sturdy"],
                    "varies": ["hair": "black, copper, straw-blond or white; braided, cropped or wild",
                               "build": "wiry to stout",
                               "marks": "lichen-pale freckles, bark-brown stripes or none"],
                    "lifespan": "about two hundred years",
                    "questions": [["question": "Do they sleep?", "decided_by": "host"]]]]),
            world([["id": .string(people), "kind": "people", "name": "Mossborn", "known": "Short, sturdy, green-skinned folk of the hills.",
                    "revealed": true, "common": true, "addLinks": links([("located in", realm)])]]),
        ]),

        TutorialScene(id: "you", text: """
        {narrator}And now, you. Your name is Rowan. Who are you, here in Brennmark?

        [Pick who Rowan is. A knight wears their house's colours without them being written into Rowan's own look. \
        A Mossborn always shows what every Mossborn shows, with hair and build of their own.]
        """, options: [
            TutorialOption(letter: "A", text: "A knight of House Ash", leadIn: "You kneel before the lord of House Ash and rise a knight.", next: "review",
                           tools: knight(serving: ash)),
            TutorialOption(letter: "B", text: "A knight of my own house", leadIn: "You ride east and swear yourself to your own new house.", next: "review",
                           tools: knight(serving: yours)),
            TutorialOption(letter: "C", text: "A Mossborn scout", leadIn: "You pull up your hood and slip out to scout the hills, as Mossborn have for centuries.", next: "review",
                           tools: scoutTools),
        ]),

        TutorialScene(id: "review", text: """
        {narrator}Days pass at Ashford, and all is quiet.

        [Now try the review: the Codex (the books button at the top), then Looks, then Review everything. It reads every look \
        together, the way the painter will, and tells you what would come out wrong. In the tutorial a scripted \
        reviewer answers, so it costs nothing. Three looks here were written badly on purpose. Tap Apply all to fix \
        them in one go; Undo puts them back.]
        """, options: [
            TutorialOption(letter: "A", text: "Ride out to the border", leadIn: "You ride for the border with a handful of riders.", next: "wound"),
            TutorialOption(letter: "B", text: "Train in the yard", leadIn: "You're training in the yard when the alarm bell rings, and you ride out with the others.", next: "wound"),
            TutorialOption(letter: "C", text: "Follow a rumour of raiders", leadIn: "The rumour is true.", next: "wound"),
        ]),

        TutorialScene(id: "wound", text: """
        {narrator}Raiders burst from the trees. In the skirmish a blade opens a long cut across your left forearm \
        before they scatter.

        [The DM put the wound on Rowan's timeline: a temporary change, painted on top of Rowan's look, that could \
        heal into a scar. Earlier moments keep the old look. See it in the Codex: Looks, Rowan, Changes over time.]
        """, options: [
            TutorialOption(letter: "A", text: "Bind it and ride home", leadIn: "You bind it tight and ride home.", next: "scar"),
            TutorialOption(letter: "B", text: "Chase the raiders", leadIn: "They're gone into the hills. You ride home bleeding.", next: "scar"),
            TutorialOption(letter: "C", text: "Let the healer see to it", leadIn: "The healer stitches it and tuts at you.", next: "scar"),
        ], tools: [
            change(["key": .string(hero), "id": .string(wound), "label": "sword cut on the left forearm", "type": "injury",
                    "lasts": "temporary", "paint": "on_top", "text": "a linen bandage around the left forearm, spotted with blood",
                    "leads_to": "a thin pale scar across the left forearm"]),
        ]),

        TutorialScene(id: "scar", text: """
        {narrator}Weeks go by. The cut heals, but it leaves a thin pale line you'll carry for life.

        [The DM made the wound lasting: from now on Rowan has the scar, and the bandage is gone. Move through \
        Rowan's look over time in the Codex's Looks to see before, during and after.]
        """, options: [
            TutorialOption(letter: "A", text: "Visit the hedge witch in the woods", leadIn: "The hedge witch's hut leans in the woods.", next: "spell"),
            TutorialOption(letter: "B", text: "Thank the healer with a gift", leadIn: "The healer sends you to her sister, the hedge witch, with a basket of bread.", next: "spell"),
            TutorialOption(letter: "C", text: "Go looking for the raiders' camp", leadIn: "The trail leads to a hedge witch's hut in the woods.", next: "spell"),
        ], tools: [
            change(["key": .string(hero), "action": "lasting", "id": .string(wound), "text": "a thin pale scar across the left forearm"]),
        ]),

        TutorialScene(id: "spell", text: """
        {witch|sly} "Hold still." {narrator}She blows a pinch of black dust in your face, and the world grows huge. \
        You are a raven, with your own eyes still.

        {witch} "Three days. You'll see more from the sky than any scout."

        [A spell that replaces Rowan's whole body for a while, keeping only the eyes. Rowan's speech changes too. \
        When it ends, Rowan is painted as before, scar and all.]
        """, options: [
            TutorialOption(letter: "A", text: "Fly over the hills", leadIn: "You fly for three days. Then you wake on the witch's floor, yourself again.", next: "end"),
            TutorialOption(letter: "B", text: "Find the raiders' camp from above", leadIn: "From the sky you find their camp. On the third day you wake on the witch's floor, yourself again.", next: "end"),
            TutorialOption(letter: "C", text: "Caw at the witch", leadIn: "She laughs at you for three days. Then you wake, yourself again.", next: "end"),
        ], tools: [
            change(["key": .string(hero), "id": .string(spell), "label": "raven spell", "type": "spell", "lasts": "temporary",
                    "paint": "replace", "text": "a large black raven with glossy feathers", "keeps": ["eyes"], "speech": "only croaks and caws"]),
        ]),

        TutorialScene(id: "end", text: """
        {narrator}You walk back to Ashford under a wide evening sky. Brennmark is yours to play in now.

        [That's the kingdom tutorial. Everything you saw saved is in the Codex: the kingdom, its king, two \
        houses, a castle and its hall, the Mossborn and Rowan's timeline. When you leave, you can keep this kingdom \
        and start a real story in it with your own DM.]
        """, options: [], ownWords: """
        [The kingdom tutorial is over. Leave it to keep the kingdom for a real story.]
        """, tools: [
            change(["key": .string(hero), "action": "end", "id": .string(spell)]),
        ]),
    ]

    static let script = TutorialScript(title: title, bible: bible, start: start, scenes: scenes)

    // MARK: The scripted reviewer

    /// What a reviewer would say about the three looks written badly on purpose, from what Review everything
    /// sends (LookReview.request): only those still written that way, so a second review after Apply all finds
    /// nothing. The same JSON shape a real reviewer replies with.
    static func review(_ request: String) -> String {
        let request = request.lowercased()                 // looks written from traits are sentences
        var items: [JSON] = []
        if request.contains("by right and steel") {
            items.append(["key": .string(arms), "tips": [
                ["problem": "Painters can't write: the motto would come out as scribbles.", "fix": "Leave the motto out of the look. It can stay in the story."],
                ["problem": "Five of anything is more than a painter keeps count of, so the number will change from picture to picture.", "fix": "Use three or fewer."],
            ], "rewrite": .string(armsFixed)])
        }
        if request.contains("antlered crown") {
            items.append(["key": .string(king), "tips": [
                ["problem": "\"Antlered\" can give the king antlers of his own.", "fix": "Describe the crown by its shape and stones instead."],
            ], "rewrite": .string(kingFixed)])
        }
        if request.contains("a red cloak over the house surcoat") {
            items.append(["key": .string(hero), "tips": [
                ["problem": "Rowan's own red cloak covers the house surcoat, so their colours won't show.", "fix": "Leave the cloak out and let the house livery show."],
            ], "rewrite": .string(knightFixed)])
        }
        let reply: JSON = ["items": .array(items), "new_kinds": []]
        return (try? JSON.encoder.encode(reply)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
