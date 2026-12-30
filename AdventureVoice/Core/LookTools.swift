import Foundation

// The DM's tools for looks (Core/Dossier.swift). save_looks adds or corrects entries one by one: what it leaves
// out stays as saved, so a look is never lost or reworded because the DM didn't send it again (the old
// save_visual_guide replaced the whole guide every time, and anything the DM forgot to resend was dropped).
// change_look puts a change in the story on someone's timeline from now on, and set_clock moves the in-world
// year. Parsing is plain rules, so it's under test; GameSession applies the results (DMToolRunner).

enum LookTools {
    static let saveLooks = "save_looks"
    static let changeLook = "change_look"
    static let setClock = "set_clock"

    // MARK: Reading the DM's input

    /// A whole number sent as a JSON number (or a numeric string).
    static func int(_ j: JSON?) -> Int? {
        if case .number(let n)? = j { return Int(n) }
        return j?.stringValue.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    static func strings(_ j: JSON?) -> [String]? {
        j?.arrayValue?.compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// {"eyes": "green eyes", ...} into named traits, in the usual order; nil when not sent. An empty one takes the trait away.
    static func traits(_ j: JSON?) -> [LookTrait]? {
        guard let o = j?.objectValue else { return nil }
        let list = o.compactMap { k, v -> LookTrait? in
            guard let t = v.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            return LookTrait(key: BodyFacts.name(k.lowercased().trimmingCharacters(in: .whitespaces)), text: t)
        }
        return list.sorted { (DossierRules.beingKeys.firstIndex(of: $0.key) ?? 99, $0.key) < (DossierRules.beingKeys.firstIndex(of: $1.key) ?? 99, $1.key) }
    }

    static func sets(_ j: JSON?) -> [String: String]? {
        guard let t = traits(j)?.filter({ !$0.text.isEmpty }), !t.isEmpty else { return nil }
        return Dictionary(t.map { ($0.key, $0.text) }, uniquingKeysWith: { a, _ in a })
    }

    /// A kind's card from save_looks, merged into the saved one. What makes members recognisable (must-show
    /// traits, what varies) is locked like the kind's look once written: only the host changes it. Life stages,
    /// forms, rules and questions the DM may add to; an answered question keeps its answer.
    static func card(_ e: JSON, old: KindCard?) -> (card: KindCard?, locked: Bool) {
        var c = old ?? KindCard()
        var locked = false
        if let s = e["source"]?.stringValue?.trimmingCharacters(in: .whitespaces), !s.isEmpty, c.source == nil { c.source = s }
        if let m = strings(e["must_show"]), !m.isEmpty {
            if !c.hasMarks { c.mustShow = m } else if c.mustShow != m { locked = true }
        }
        if let v = sets(e["varies"]) {
            if c.varies.isEmpty { c.varies = v } else if c.varies != v { locked = true }
        }
        if let l = e["lifespan"]?.stringValue, !l.isEmpty { c.lifespan = l }
        if let sp = e["speech"]?.stringValue, !sp.isEmpty { c.speech = sp }
        if let stages = e["life_stages"]?.arrayValue {
            let read = stages.compactMap { s -> KindCard.LifeStage? in
                guard let from = int(s["from_age"]) else { return nil }
                return KindCard.LifeStage(fromAge: from, label: s["label"]?.stringValue, sets: sets(s["sets"]) ?? [:])
            }
            if !read.isEmpty { c.stages = read.sorted { $0.fromAge < $1.fromAge } }
        }
        if let forms = e["forms"]?.arrayValue {
            for f in forms {
                guard let name = f["name"]?.stringValue, let text = f["text"]?.stringValue, !name.isEmpty, !text.isEmpty else { continue }
                let form = KindCard.KindForm(name: name, text: text, keeps: strings(f["keeps"]) ?? [], trigger: f["trigger"]?.stringValue)
                if let i = c.forms.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) { c.forms[i] = form } else { c.forms.append(form) }
            }
        }
        if let rules = e["rules"]?.objectValue {
            for (k, v) in rules { if let t = v.stringValue, !t.isEmpty { c.rules[k] = t } }
        }
        if let qs = e["questions"]?.arrayValue {
            for q in qs {
                guard let text = q["question"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
                var item = KindCard.KindQuestion(question: text)
                item.answer = q["answer"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
                item.by = q["decided_by"]?.stringValue.flatMap { KindCard.Decider(rawValue: $0) }
                item.secret = q["secret"]?.boolValue == true ? true : nil
                item.asks = q["ask_player"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
                if let i = c.questions.firstIndex(where: { $0.question.lowercased() == text.lowercased() }) {
                    if c.questions[i].answer != nil, item.answer == nil { item.answer = c.questions[i].answer }
                    c.questions[i] = item
                } else {
                    c.questions.append(item)
                }
            }
        }
        return (c == KindCard() ? nil : c, locked)
    }

    /// What save_looks says of single details of a saved kind; nil when it sent none. One that can't be read is left out.
    static func settles(_ e: JSON) -> [KindSplit.Settle]? {
        guard let sent = e["settle"]?.arrayValue, !sent.isEmpty else { return nil }
        return sent.compactMap { s in
            guard let trait = s["trait"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !trait.isEmpty,
                  let differs = s["differs"]?.boolValue else { return nil }
            return KindSplit.Settle(trait: trait, differs: differs, words: KindSplit.words(of: s["words"]?.stringValue ?? ""),
                                    range: s["range"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// An entry without what is locked, so a new design can't come along beside `settle`.
    static func withoutLocked(_ e: JSON) -> JSON {
        guard case .object(var o) = e else { return e }
        for k in ["look", "traits", "must_show", "varies"] { o[k] = nil }
        return .object(o)
    }

    /// What change_look asks for.
    enum Change: Equatable {
        case add(LookLayer)
        case end(id: String)
        case lasting(id: String, text: String?)
    }

    /// change_look's input as a change on the timeline of `key`, starting now; or a reason it can't be read.
    static func change(_ j: JSON, now: StoryMoment, existing: [LookLayer]) -> Result<Change, LookToolError> {
        let action = j["action"]?.stringValue ?? "add"
        let id = j["id"]?.stringValue?.trimmingCharacters(in: .whitespaces).lowercased()
        switch action {
        case "end", "lasting":
            guard let id, existing.contains(where: { $0.id == id }) else {
                let ids = existing.map(\.id).joined(separator: ", ")
                return .failure(LookToolError("No change with that id on this timeline." + (ids.isEmpty ? "" : " Its changes: \(ids).")))
            }
            return .success(action == "end" ? .end(id: id) : .lasting(id: id, text: j["text"]?.stringValue))
        default:
            guard let label = j["label"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else {
                return .failure(LookToolError("label is missing: a few words on what happened."))
            }
            let paint: LookLayer.Paint = switch j["paint"]?.stringValue ?? "on_top" {
            case "swap": .swap
            case "replace": .replace
            default: .onTop
            }
            var l = LookLayer(id: id ?? "", label: label, type: LookLayer.Kind(rawValue: j["type"]?.stringValue ?? "") ?? .other,
                              start: now, lasts: LookLayer.Lasting(rawValue: j["lasts"]?.stringValue ?? "") ?? .temporary, paint: paint)
            let text = j["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            switch paint {
            case .swap:
                guard let s = sets(j["sets"]) else { return .failure(LookToolError("A swap needs `sets`: the traits it replaces, such as {\"eyes\": \"amber wolf eyes\"}.")) }
                if let bad = BodyFacts.adultOnly.sorted().first(where: { k in s[k].map { BodyFacts.checked(k, $0) == nil } ?? false }) {
                    return .failure(LookToolError("The value for \(bad) isn't one of the allowed ones."))
                }
                l.sets = Dictionary(uniqueKeysWithValues: s.map { k, v in (k, BodyFacts.adultOnly.contains(k) ? BodyFacts.checked(k, v) ?? v : v) })
            case .replace, .onTop:
                guard let text, !text.isEmpty else { return .failure(LookToolError("`text` is missing: what shows, in plain words for the painter.")) }
                l.text = text
            }
            l.until = j["until"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            l.keeps = strings(j["keeps"]).flatMap { $0.isEmpty ? nil : $0.map { $0.lowercased() } }
            l.inOtherForms = j["in_other_forms"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            l.seenThroughBy = strings(j["seen_through_by"]).flatMap { $0.isEmpty ? nil : $0.map { $0.lowercased() } }
            l.leadsTo = j["leads_to"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            if let ch = int(j["leads_by_chapter"]) { l.leadsBy = StoryMoment(chapter: ch) }
            l.speech = j["speech"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            l.voice = j["voice"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            l.dropsDesigns = j["drops_designs"]?.boolValue == true ? true : nil
            l.secret = j["secret"]?.boolValue == true ? true : nil
            if let old = existing.first(where: { $0.id == l.id }) { l.start = old.start }   // an update keeps when it began
            return .success(.add(l))
        }
    }

    // MARK: The schemas

    static let traitsSchema: JSON = [
        "type": "object",
        "description": "The look as named parts, each a short phrase that names the part itself ('dark blue eyes', not 'dark blue'): age, gender, height, build, fitness, skin, face, eyes, hair, marks, clothing, footwear, carried (others allowed). Every character, of any kind, gets age ('19 years old'; '312 years old, looks about 30'), gender (with their kind when it has no species entry: 'woman', 'elf man', 'dwarf woman'), height ('172 cm tall'), build (lean, average, athletic, muscular, overweight or morbidly obese, then your own words) and skin; an adult also fitness for their kind (weak, average, fit or very fit) and chest (small, average or full, nothing else). Weight ('82 kg' or '180 lb') only once the story or a player says it. Under 18, or age in doubt: never fitness or chest. Named parts let a later change swap one part instead of adding a second, contradicting one. When sent, `look` is written from them.",
        "additionalProperties": ["type": "string"],
    ]

    static let saveLooksTool: JSON = [
        "name": .string(saveLooks),
        "description": "Add looks to the visual guide, or correct them. Send only the entries you're adding or correcting: every entry you leave out stays exactly as saved, so never send the whole guide. A correction rewrites the look as first met, for the whole story. A change in the story itself (an injury, a spell, a disguise, years passing, new clothes) never goes here: use change_look, which keeps the earlier look for earlier moments. The guide is visible to the players: only what they have seen, never anything from the DM Vault. Every made-up people, species or creature type gets its own `species` entry (what every member shares) with a key no character uses, and each member names it in `species`; a species' look, must-show traits and varying traits are locked once saved (`settle` moves one detail). Anything several entries share that must look the same every time (a house sigil, a uniform, a building style) gets a `design` entry, and each entry that wears or uses it lists it in `shares`.",
        "eager_input_streaming": true,
        "input_schema": [
            "type": "object",
            "properties": [
                "style": ["type": "string", "description": "Only to set the story's art style the first time: one fixed art direction, medium, lighting, mood, 10 to 25 words, no colours, nothing to show."],
                "entries": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "key": ["type": "string", "description": "Short lowercase id like mira or north-gate. Never change a key once used."],
                            "kind": ["type": "string", "enum": ["character", "species", "design", "place", "vehicle", "object"]],
                            "name": ["type": "string"],
                            "look": ["type": "string", "description": "Fixed visual description, 15 to 40 words, of things that show (build, age, hair, clothing, footwear or bare feet, paws or hooves, colours, marks), never personality, history or comparisons. A member of a species: only what is their own, and always their own pick of each of the species' varying traits. A species: only what every member shares. A design: the design itself by shape, colour and material, never letters. A place or vehicle: without people in it. Leave shared designs out of it. Keep counts to one to three of anything: bigger counts drift. Name an ornament by a body part only when its wearer really has it."],
                            "traits": traitsSchema,
                            "player_asked": ["type": "boolean", "description": "True when a player asked for this correction to a character, so it may replace what they set before (never for an age), or when the host has answered what a species' `settle` says."],
                            "species": ["type": "string", "description": "A member of a made-up kind: the key of its species entry."],
                            "born": ["type": "integer", "description": "The in-world year they were born, once the story has a year (set_clock). Their age, and their kind's life stages, follow from it."],
                            "age_hidden": ["type": "boolean", "description": "Characters only: true when how old they look isn't how old they are and the players don't know. The traits say only how old they look. Shown to nobody."],
                            "form": ["type": "string", "enum": ["emblem", "clothing", "building", "pattern"], "description": "Designs only: what the design is."],
                            "worn_by": ["type": "array", "items": ["type": "string", "enum": ["serves", "member", "rules", "part"]], "description": "Designs only: who wears it among those linked to its owner in the world record (a house's livery worn by those who serve it and its members, not by those merely sworn to it). Leave out for everyone linked."],
                            "setting": ["type": "string", "enum": ["exterior", "interior", "landscape", "settlement"], "description": "Places only: the outside of a building, a room or hall inside one, open country, or a town or city."],
                            "shares": [
                                "type": "array",
                                "description": "The design entries this entry wears or uses, each in its usual place unless `on` says where. Leave out to keep the saved ones; an empty list removes them all.",
                                "items": [
                                    "type": "object",
                                    "properties": ["key": ["type": "string"], "on": ["type": "string", "description": "Only when not the usual place: one place, such as 'shield'."]],
                                    "required": ["key"],
                                    "additionalProperties": false,
                                ],
                            ],
                            "voice": ["type": "string", "description": "Characters who speak, except player characters: how they sound in 5 to 15 words. Keep it once set."],
                            "source": ["type": "string", "description": "Species only: the established universe or tradition its rules follow (such as 'classic fantasy dwarves', 'slow, shambling film zombies'), or 'new' for one made for this story. Never assume one: ask whoever decides if it isn't clear."],
                            "must_show": ["type": "array", "items": ["type": "string"], "description": "Species only: every trait that marks a member as one of them, short phrases, skin or surface colour included unless it varies (long pointed ears, pale blue-grey skin, large silver eyes, a long thin tail ending in a tuft). A member's own picture carries the kind only through these words. Only what they have, never what they lack ('no tusks'), and never what any ordinary human has ('round ears'): the painter draws every word, so those come out as animal ears and stray tusks. Ordinary humans have no marks: give them 'an ordinary human face and body'."],
                            "varies": ["type": "object", "additionalProperties": ["type": "string"], "description": "Species only: what members differ in, by trait, with the range, such as {\"hair\": \"black, deep auburn, ash-blond or silver; cropped to waist-long\", \"build\": \"slight to broad\"}. Never what must_show or the look already fixes, so members don't all look the same."],
                            "settle": [
                                "type": "array", "description": "Saved species only: one detail that is in the shared look or must_show but differs between members, or that varies on paper while every member has it. Sent with it, look, must_show and varies are ignored.",
                                "items": ["type": "object", "properties": [
                                    "trait": ["type": "string", "description": "The part, named as in `varies` when it's there: hair, horns."],
                                    "differs": ["type": "boolean", "description": "true: members differ, so the words leave the shared look. false: all have it, so it leaves `varies`."],
                                    "words": ["type": "string", "description": "The describing words exactly as they stand before the part in the shared text, without the part: 'curled' of 'long curled horns'."],
                                    "range": ["type": "string", "description": "With true, for a trait not in `varies` yet: what members differ between. With false: the saved range without what all have; left out when nothing else in it varies."],
                                ], "required": ["trait", "differs", "words"], "additionalProperties": false],
                            ],
                            "lifespan": ["type": "string", "description": "Species only: how long they live and age, in a few words."],
                            "life_stages": [
                                "type": "array", "description": "Species only: how members look at each age, as traits that change (hair whitening, horns growing).",
                                "items": ["type": "object", "properties": ["from_age": ["type": "integer"], "label": ["type": "string"], "sets": traitsSchema], "required": ["from_age"], "additionalProperties": false],
                            ],
                            "forms": [
                                "type": "array", "description": "Species only: other forms members can take (a werewolf's wolf, a caterpillar's butterfly).",
                                "items": ["type": "object", "properties": ["name": ["type": "string"], "text": ["type": "string"], "keeps": ["type": "array", "items": ["type": "string"]], "trigger": ["type": "string"]], "required": ["name", "text"], "additionalProperties": false],
                            ],
                            "rules": ["type": "object", "additionalProperties": ["type": "string"], "description": "Species only: how they work in the story, by topic (speed, how it spreads, weaknesses)."],
                            "questions": [
                                "type": "array", "description": "Species only: what isn't decided yet about them and who decides it: the host, the player whose creation it is (ask_player), or you, kept secret until the story shows it.",
                                "items": ["type": "object", "properties": [
                                    "question": ["type": "string"], "answer": ["type": "string"],
                                    "decided_by": ["type": "string", "enum": ["host", "player", "dm"]],
                                    "ask_player": ["type": "string", "description": "The player who decides, by name, when it's their creation."],
                                    "secret": ["type": "boolean", "description": "True when you decide and keep it hidden until the story reveals it."],
                                ], "required": ["question"], "additionalProperties": false],
                            ],
                            "face": FaceRecipe.schema,
                        ],
                        "required": ["key", "kind", "name"],
                        "additionalProperties": false,
                    ],
                ],
            ],
            "required": ["entries"],
            "additionalProperties": false,
        ],
    ]

    static let changeLookTool: JSON = [
        "name": .string(changeLook),
        "description": "Record a change in the story to how someone or something looks, from this moment: an injury, illness, a spell or curse, a disguise, a transformation, new clothes, a scar, a burned building. The earlier look stays for earlier moments, and the app paints each moment with the changes in effect then. Call it in the same turn the change happens in the story, every time. End a change when it ends (healed, the spell wears off), or make it lasting when it leaves a permanent mark.",
        "input_schema": [
            "type": "object",
            "properties": [
                "key": ["type": "string", "description": "The visual guide key of who or what changes."],
                "action": ["type": "string", "enum": ["add", "end", "lasting"], "description": "add (default) a change or update one by its id; end one now; lasting: make one permanent from now (with `text` for how it looks from now, such as a pale scar where the wound was)."],
                "id": ["type": "string", "description": "The change's id, to update, end or make it lasting. Leave out when adding a new one."],
                "label": ["type": "string", "description": "A few words on what happened, such as 'wolf bite fever' or 'raven curse'."],
                "type": ["type": "string", "enum": ["injury", "illness", "ageing", "outfit", "disguise", "spell", "curse", "transformation", "form", "mark", "growth", "other"]],
                "lasts": ["type": "string", "enum": ["temporary", "until", "progressing", "permanent"], "description": "temporary: it ends by itself. until: until something happens (say what in `until`). progressing: it grows worse or better over time (update it as it does). permanent."],
                "until": ["type": "string", "description": "For lasts until: what ends it, such as 'the curse is lifted'."],
                "paint": ["type": "string", "enum": ["on_top", "swap", "replace"], "description": "on_top: something added to the look (a bandage, mud, a cloak). swap: some named parts of the look change (eyes, hair, skin), the rest stays exactly. replace: a whole different body (a raven, a statue), keeping only what `keeps` names."],
                "text": ["type": "string", "description": "For on_top: what's added. For replace: the whole new body. Plain words for the painter."],
                "sets": ["type": "object", "additionalProperties": ["type": "string"], "description": "For swap: each changed part with its new look, such as {\"eyes\": \"amber wolf eyes\", \"marks\": \"coarse grey fur along the jaw\"}."],
                "keeps": ["type": "array", "items": ["type": "string"], "description": "For replace: the parts of the old look that stay, such as [\"eyes\"]."],
                "in_other_forms": ["type": "string", "description": "For on_top: how it shows while a replace change is in effect (a sling becomes a drooping wing)."],
                "seen_through_by": ["type": "array", "items": ["type": "string"], "description": "For an illusion or disguise: the keys of characters who see through it."],
                "leads_to": ["type": "string", "description": "What it becomes if nothing is done (an untreated wound heals crooked)."],
                "leads_by_chapter": ["type": "integer", "description": "The chapter by which you must decide whether it led to that."],
                "speech": ["type": "string", "description": "How they speak while it lasts (slurred, only croaks), when that changes."],
                "voice": ["type": "string", "description": "How they sound while it lasts, when that changes."],
                "drops_designs": ["type": "boolean", "description": "True when their shared designs (a sigil, a uniform) no longer show, such as in disguise."],
                "secret": ["type": "boolean", "description": "True when the players don't know of it yet (a hidden curse): it doesn't paint until you end the secret by adding it again without `secret`."],
            ],
            "required": ["key"],
            "additionalProperties": false,
        ],
    ]

    static let setClockTool: JSON = [
        "name": .string(setClock),
        "description": "Set the in-world year from this chapter on: when the story first has a year, and at every time jump. Characters age from their `born` year by their kind's life stages, and pictures follow.",
        "input_schema": [
            "type": "object",
            "properties": ["year": ["type": "integer", "description": "The in-world year now."]],
            "required": ["year"],
            "additionalProperties": false,
        ],
    ]
}

struct LookToolError: Error, Equatable {
    var message: String
    init(_ m: String) { message = m }
}
