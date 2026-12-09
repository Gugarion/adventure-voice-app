import Foundation

// The tutorial's story: a short made-up adventure with every turn written in advance, played through the normal
// play screen by a scripted DM (Engine/TutorialDM.swift) instead of a real one. Nothing goes to any AI service,
// so it needs no key and costs nothing, and it draws no pictures. Its turns use the same format as a real DM's
// (speaker tags, A) B) C) options), so the screen, the narrator and the voices all behave as in a real story.

struct TutorialScene: Hashable {
    var id: String
    /// The turn's narration, with speaker tags.
    var text: String
    var options: [TutorialOption]
    /// The answer to anything the player types or says that isn't one of the options: a bracketed note that this
    /// DM only knows a few lines, then the same options again. An empty list of options ends the story.
    var ownWords: String = TutorialStory.ownWordsNote
    /// What the DM saves with its tools before it tells this scene (the kingdom tutorial builds its world this way).
    var tools: [TutorialTool] = []
}

/// One tool call the scripted DM makes, run by the real tool runner, exactly as a real DM's would be.
struct TutorialTool: Hashable {
    var name: String
    var input: JSON
}

struct TutorialOption: Hashable {
    var letter: String
    var text: String
    /// What happens first, in the next turn, because of this choice, before the scene it leads to.
    var leadIn: String
    var next: String
    /// What the DM saves because of this choice, before the scene it leads to.
    var tools: [TutorialTool] = []
}

/// A tutorial story: its scenes, written in advance, and how a move leads from one to the next. The scripted DM
/// (Engine/TutorialDM.swift) plays any of them.
struct TutorialScript {
    var title: String
    /// The story notes it's made with. Never sent anywhere: the scripted DM doesn't read them.
    var bible: String
    var start: String
    var scenes: [TutorialScene]

    func scene(_ id: String) -> TutorialScene? { scenes.first { $0.id == id } }

    /// The opening turn.
    var opening: String {
        let s = scene(start)!
        return TutorialStory.turn(s.text, options: s.options)
    }

    /// Where a move leads from a scene: the next scene, the turn that tells it and the tool calls made first; or
    /// the same scene with the own-words note, the same options again and no tool calls.
    func answer(_ move: String, in scene: TutorialScene) -> (scene: TutorialScene, turn: String, tools: [TutorialTool]) {
        guard let o = TutorialStory.picked(move, in: scene), let next = self.scene(o.next) else {
            return (scene, TutorialStory.turn(scene.ownWords, options: scene.options), [])
        }
        return (next, TutorialStory.turn(o.leadIn + "\n\n" + next.text, options: next.options), o.tools + next.tools)
    }

    /// Plays the moves from the opening in order, and gives the reply to the last one (the opening when there are
    /// none) with the tool calls the DM makes before it. The scripted DM works out each reply from the whole
    /// conversation this way, so undo, step back and "new reply" all come out the same as a real story's; the
    /// tools only add or correct, so making a call again changes nothing.
    func reply(after moves: [String]) -> (turn: String, tools: [TutorialTool]) {
        var scene = scene(start)!
        var last = (turn: opening, tools: scene.tools)
        for m in moves {
            let a = answer(m, in: scene)
            scene = a.scene
            last = (a.turn, a.tools)
        }
        return last
    }
}

enum TutorialStory {
    static let title = "The Clockwork Orchard"

    /// The story notes the tutorial story is made with. Never sent anywhere: the scripted DM doesn't read them.
    static let bible = """
    # The Clockwork Orchard

    The tutorial story. A short, gentle adventure for learning how to play: an apprentice tinkerer, a brass fox \
    named Pip, and an orchard of clockwork trees that has stopped ticking. Every turn is written in advance.
    """

    static let ownWordsNote = """
    [In a real story the DM plays out exactly what you said, whatever it is. The tutorial's DM only knows a few \
    lines, so here it keeps to the story. Pick an option to go on.]
    """

    static let start = "gate"

    static let scenes: [TutorialScene] = [
        TutorialScene(id: "gate", text: """
        Dusk settles over the hill. Below you, rows of brass trees glint in the last light, their leaves turning \
        with a soft tick, tick, tick. Or they should be. Tonight the orchard is silent.

        Pip, your clockwork fox, sits up on your shoulder and flicks a copper ear.

        {pip|curious} "Something's wrong down there. Trees don't just stop."

        {narrator}The orchard gate is locked, and a narrow gap shows in the hedge to your left.
        """, options: [
            TutorialOption(letter: "A", text: "Climb over the gate", leadIn: "You haul yourself up the cold iron bars and drop down on the far side. Pip lands neatly beside you.", next: "tree"),
            TutorialOption(letter: "B", text: "Ask Pip what could stop a tree", leadIn: "{pip|thoughtful} \"A tree stops when its heart runs down. Someone has to wind it.\" {narrator}Pip leads you through a gap in the hedge.", next: "tree"),
            TutorialOption(letter: "C", text: "Squeeze through the gap in the hedge", leadIn: "Twigs catch at your sleeves, but you wriggle through with only a scratch or two.", next: "tree"),
        ]),
        TutorialScene(id: "tree", text: """
        In the middle of the orchard stands the oldest tree, its trunk wider than a cart. Its leaves hang still. \
        Low on the bark you find a small keyhole, ringed with worn brass.

        You pat your coat pocket. Your tinkerer's key is still there.

        {pip|whispering} "Listen. Can you hear it? Something inside is still trying."
        """, options: [
            TutorialOption(letter: "A", text: "Wind the tree with your key", leadIn: "The key turns, stiff at first, then smooth. Deep inside the trunk, a spring sighs.", next: "keeper"),
            TutorialOption(letter: "B", text: "Press your ear to the trunk", leadIn: "Under the bark you hear the faintest whirr, like a heartbeat a long way off. You slide your key into the lock and turn it.", next: "keeper"),
            TutorialOption(letter: "C", text: "Let Pip take a look first", leadIn: "Pip sniffs the keyhole, sneezes out a puff of dust, and nods. {pip|pleased} \"Clear now. Go on.\" {narrator}You turn the key.", next: "keeper"),
        ]),
        TutorialScene(id: "keeper", text: """
        Tick. Tick. Tick. The old tree wakes, and one by one the trees around it follow, until the whole orchard \
        hums. Golden apples glow among the leaves.

        A lantern bobs toward you. An old woman in a patched apron peers at you over her spectacles.

        {keeper|warm} "Well now. I've wound these trees for sixty years, and tonight my hands wouldn't manage it. \
        Who might you be?"
        """, options: [
            TutorialOption(letter: "A", text: "Tell her the truth: you heard the silence and came to help", leadIn: "She listens, and her face softens.", next: "end"),
            TutorialOption(letter: "B", text: "Offer to come back and help her every week", leadIn: "{keeper|delighted} \"Every week? Oh, I'd like that very much.\"", next: "end"),
            TutorialOption(letter: "C", text: "Bow, and let Pip do the talking", leadIn: "{pip|proud} \"We fix things,\" {narrator}Pip announces. The old woman laughs.", next: "end"),
        ]),
        TutorialScene(id: "end", text: """
        {keeper|warm} "Then you'd better have this." {narrator}She presses a single brass seed into your palm. It \
        ticks, very softly, like a pocket watch.

        {keeper} "Plant it wherever you end up. Something good will grow."

        {narrator}Pip curls around your neck as you walk home under the humming trees. Your first adventure is done.

        [This is the end of the tutorial story. Leave it whenever you like.]
        """, options: [], ownWords: """
        [The tutorial story is over. In a real story the DM would play out what you said and carry on.]
        """),
    ]

    static let script = TutorialScript(title: title, bible: bible, start: start, scenes: scenes)

    static func scene(_ id: String) -> TutorialScene? { script.scene(id) }

    /// A turn as the DM would write it: the narration, then the options on their own lines.
    static func turn(_ text: String, options: [TutorialOption]) -> String {
        guard !options.isEmpty else { return text }
        return text + "\n\n" + options.map { "\($0.letter)) \($0.text)" }.joined(separator: "\n")
    }

    /// The opening turn.
    static var opening: String { script.opening }

    /// The option a move picks: "B) Ask Pip...", as the app sends a tapped or spoken option, or just its letter
    /// ("b", "option B"). Anything else is the player's own words.
    static func picked(_ move: String, in scene: TutorialScene) -> TutorialOption? {
        let said = move.trimmingCharacters(in: .whitespacesAndNewlines)
        if let o = scene.options.first(where: { said.hasPrefix("\($0.letter)) ") || said.contains("\($0.letter)) \($0.text)") }) { return o }
        let bare = said.lowercased()
            .replacingOccurrences(of: "option ", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!)"))
        return scene.options.first { $0.letter.lowercased() == bare }
    }

    /// Where a move leads from a scene (TutorialScript.answer).
    static func answer(_ move: String, in scene: TutorialScene) -> (scene: TutorialScene, turn: String) {
        let a = script.answer(move, in: scene)
        return (a.scene, a.turn)
    }

    /// The reply to the last of these moves, played from the opening (TutorialScript.reply).
    static func reply(after moves: [String]) -> String { script.reply(after: moves).turn }
}
