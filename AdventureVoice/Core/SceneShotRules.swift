import Foundation

/// How a scene picture is framed. Painted with every character in view and their reference sheets, the PC drew
/// the same posed lineup every turn: the action was the last 25 words of a 400-word prompt, five or six people
/// had to fit, and the edit model copied the sheets' standing poses. Now the DM names a shot and the one or two
/// people the moment is about ("focus"), only they get reference pictures, the action comes first, and anyone
/// else is left to the DM's own few words in the scene. Tested on the PC with the app's model, 2026-12-06.
enum SceneShotRules {
    enum Shot: String { case closeUp = "close-up", medium, wide }

    /// At most this many people get reference pictures: more, and the model lines them up again.
    static let maxFocus = 2

    /// The DM's shot word, read leniently ("close up", "Closeup", "medium shot"). Medium when missing.
    static func shot(_ word: String?) -> Shot {
        let w = (word ?? "").lowercased().filter(\.isLetter)
        if w.hasPrefix("close") { return .closeUp }
        if w.hasPrefix("wide") || w.hasPrefix("establishing") { return .wide }
        return .medium
    }

    /// The camera, first in the prompt after the art style.
    static func camera(_ shot: Shot) -> String {
        switch shot {
        case .closeUp: "Tight close-up, the face fills most of the frame, seen from a slight angle and never straight on, shallow depth of field"
        case .medium: "Medium shot, the people this moment is about large in the foreground"
        case .wide: "Wide cinematic shot that still shows the people's faces and actions clearly"
        }
    }

    /// Who gets a reference picture: the DM's focus keys, or, when it named none (a wide view, or a scene line
    /// from before shots), the first of the cast, which the DM lists most important first. Without references
    /// a wide view painted the party as strangers. One for a close-up.
    static func focus(_ scene: SceneLine) -> [String] {
        let named = scene.focus.isEmpty ? scene.cast : scene.focus
        return Array(named.prefix(shot(scene.shot) == .closeUp ? 1 : maxFocus))
    }

    /// A third person the DM put in focus, painted on the PC in a second pass. Three reference people in one pass
    /// got 8 of 12 clean and the wrong one did the action; the first two painted, then the third added with that
    /// picture as picture 1, got 10 of 12 with the right roles (picture-foundation step 3d, 2026-12-14). Only a
    /// focus the DM named, never in a close-up; the phone paints one pass with two (its model wasn't tested).
    static func third(_ scene: SceneLine) -> String? {
        guard scene.focus.count > maxFocus, shot(scene.shot) != .closeUp else { return nil }
        let key = scene.focus[maxFocus]
        return scene.focus.prefix(maxFocus).contains { $0.caseInsensitiveCompare(key) == .orderedSame } ? nil : key
    }

    /// The scene in two parts for the two passes: the sentences without the third person's mark, then the ones
    /// with it. Nil when either part would be empty (one sentence for all three): then the third is left to the
    /// scene's words, as before.
    static func split(_ scene: String, third key: String) -> (first: String, then: String)? {
        let mark = try? NSRegularExpression(pattern: "@" + NSRegularExpression.escapedPattern(for: key) + #"(?![\w-])"#,
                                            options: .caseInsensitive)
        var first: [String] = [], then: [String] = []
        for s in sentences(scene) {
            let found = mark?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
            if found { then.append(s) } else { first.append(s) }
        }
        guard !first.isEmpty, !then.isEmpty else { return nil }
        let head = first.joined(separator: " ")
        return (".!?".contains(head.last ?? ".") ? head : head + ".", then.joined(separator: " "))
    }

    static func sentences(_ text: String) -> [String] {
        // A run of marks ("lands..." or "?!") ends one sentence; pieces without a letter are dropped.
        var out: [String] = [], current = "", ended = false
        func flush() {
            let t = current.trimmingCharacters(in: .whitespaces)
            if t.contains(where: \.isLetter) { out.append(t) }
            current = ""
        }
        for ch in text {
            let mark = ".!?".contains(ch)
            if ended && !mark { flush() }
            current.append(ch)
            ended = mark
        }
        flush()
        return out
    }

    /// Ends the first pass's scene, so the third person has somewhere to go.
    static let roomForOneMore = "Leave open space in the picture where one more person will stand later."

    /// The second pass: the first pass's picture as picture 1, the third person's front view as picture 2, and
    /// the sentences about them. In the tested wording; the rest is kept exactly.
    static func addPrompt(style: String, then: String, thirdKey: String, look: String) -> String {
        func sentence(_ t: String) -> String { t.hasSuffix(".") ? t : t + "." }
        let added = plain(then.replacingOccurrences(of: #"\s*@"# + NSRegularExpression.escapedPattern(for: thirdKey) + #"(?![\w-])"#,
                                                    with: " from picture 2", options: [.regularExpression, .caseInsensitive]))
        return [sentence(style),
                "Picture 1 is the scene: keep everything in it exactly as it is, the same people, their faces, clothes and poses, the same place, light and framing.",
                "Add one more person to it: the person from picture 2, \(sentence(withoutExpression(look)))",
                sentence(added),
                "Picture 2 only shows what this person looks like; draw them in a new pose that fits the moment, in the light of the scene.",
                "They appear exactly once. Nobody else is added."].joined(separator: " ")
    }

    /// A wide shot the DM gave no focus describes every cast member in view ("Also in front: <look>"), since the
    /// scene's own words ("the crew scramble") made the model invent six to ten strangers. Otherwise people
    /// outside the focus are only the DM's few words.
    static func describesEveryone(_ scene: SceneLine) -> Bool {
        scene.focus.isEmpty && shot(scene.shot) == .wide
    }

    /// After the action: what makes it a moment and not a group portrait. Each referenced person once, since a
    /// reference the model can't place in front gets painted twice.
    static let moment = "Cinematic film still of this one moment, caught mid-action: the people interact with each other at different distances from the camera, overlapping, turned toward one another, with strong readable emotion on their faces and in their body language. Not a group portrait, not a lineup, nobody posing for the camera, one single continuous picture with no panels. The pictures only show what each person looks like; draw them in new poses that fit the moment."

    /// `moment` for one referenced person with nobody else described in front. "The people interact with each
    /// other at different distances" made the model invent a partner: Qwen painted the person a second time
    /// (standing, in the sheet's pose) to kneel before, and FLUX.2 klein added ten villagers. Centred on one
    /// person, it leaves people the DM names in the scene (two guards on the wall) to the scene's own words.
    static let soloMoment = "Cinematic film still of this one moment, caught mid-action and centred on one person, with strong readable emotion on their face and in their body language. Not a portrait, nobody posing for the camera, one single continuous picture with no panels. The picture only shows what this person looks like; draw them a single time, in a new pose that fits the moment."

    /// After `soloMoment`, in place of `once`: with only the plain sentence, people the scene names (two guards)
    /// were sometimes painted as look-alikes of the referenced person, down to her surcoat.
    static let soloOnce = "The person from picture 1 appears exactly once, and nobody else in the scene looks like them."

    /// After `moment`: each referenced person once. In a medium shot with two people the plain sentence still
    /// let one lead be painted twice; naming both pictures and saying nobody else looks like them stopped it on
    /// the PC, in exactly this wording ("Pictures 1 and 2" did not). With one or three people, and in wide shots,
    /// the named form made it worse, so those keep the plain sentence.
    static func once(people: Int, shot: Shot) -> String? {
        switch (people, shot) {
        case (0, _), (_, .closeUp): nil
        case (2, .medium): "Picture 1 and picture 2 show two different people: each appears exactly once, and nobody else in the scene looks like either of them."
        default: "Each person from the pictures appears exactly once."
        }
    }

    /// Introduces the place's reference picture. The edit model keeps a reference's framing, so a medium shot
    /// painted the whole gate as on its sheet with the person small in front (asking for a closer camera alone
    /// barely changed it). A medium shot says the camera is much nearer than in that picture.
    static func setting(picture n: Int, shot: Shot?) -> String {
        shot == .medium
            ? "Picture \(n) shows the setting from far away; this picture is much closer, so only the part right behind the people shows:"
            : "Picture \(n) shows the setting:"
    }

    /// Last for medium and wide shots. Any line about other people (even "everyone else is an ordinary-looking
    /// person") made the model add four to eight strangers; people the DM describes, such as guards, still appear.
    static let onlyDescribed = "Only the people described here appear."

    /// A wide shot painted from a place's view (picture 1) uses these instead of `moment`, `once` and `onlyDescribed`:
    /// with them both engines invented people the scene never named (Qwen 4/9, klein 1/9 clean; "centred on one
    /// person" put a rider on a lone wyvern, picture-foundation 4.6). With these: Qwen 8/9, klein 8/9 clean.
    static let viewMoment = "Cinematic film still of this one moment, caught mid-action, with strong readable emotion in every pose. Not a group portrait, nobody posing for the camera, one single continuous picture with no panels. The pictures only show what each one looks like; draw them in new poses that fit the moment."
    static let viewEmptyMoment = "Cinematic film still of this one moment, one single continuous picture with no panels."
    static let viewOnce = "Each one from the pictures appears exactly once."
    static let viewSoloOnce = "The one from picture 2 appears exactly once, and nothing else in the scene looks like it."
    static let viewOnlyDescribed = "Only the people and creatures described here appear."

    /// A close-up has one person, so it asks for the feeling in the face instead of people interacting.
    static let closeUpMoment = "Cinematic film still of this one moment: one face fills the picture, with strong readable emotion in the eyes, brows and mouth. Nobody posing for the camera, one single continuous picture with no panels. The picture only shows what this person looks like; draw them with the expression and pose of this moment."

    /// The DM marks each focus person in the scene with @ and their key ("the captain @rook grabs the boy @pip";
    /// braces would be taken for a voice tag). For the picture model each mark becomes "from picture N",
    /// which is what ties a figure to its reference; marks without a picture just go. Keys never reach the
    /// prompt, since names get painted.
    static func linked(_ scene: String, pictureKeys: [String]) -> String {
        var t = scene
        for (i, key) in pictureKeys.enumerated() {
            t = t.replacingOccurrences(of: #"\s*@"# + NSRegularExpression.escapedPattern(for: key) + #"(?![\w-])"#,
                                       with: " from picture \(i + 1)", options: [.regularExpression, .caseInsensitive])
        }
        return plain(t)
    }

    /// The scene without the DM's key marks, for anything a person reads or a painter without references.
    static func plain(_ scene: String) -> String {
        scene.replacingOccurrences(of: #"\s*@[\w-]+"#, with: "", options: .regularExpression)
    }

    /// Expressions written into a look ("gentle smile") would win over the moment, so scene pictures leave them out.
    private static let expression = #"\b(smil\w*|grin\w*|smirk\w*|frown\w*|scowl\w*|glar\w*|sneer\w*|pout\w*|expression|look of)\b"#

    static func withoutExpression(_ look: String) -> String {
        let parts = look.components(separatedBy: ",")
        let kept = parts.filter { $0.range(of: expression, options: [.regularExpression, .caseInsensitive]) == nil }
        guard kept.count < parts.count else { return look }
        return kept.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// How much a scene prompt gives up to fit the phone's picture model, which reads only the first 512 tokens
    /// (KleinTokenizer, chat template included) and silently drops the rest: a two-person scene with a kind's
    /// crowd line came to 500-540 tokens, so the setting and "Only the people described here appear." were cut
    /// (picture-foundation step 3a, 2026-12-13). Each step gives up more, in this order; the camera, the action,
    /// the people's looks and the style are never dropped.
    enum Trim: Int, CaseIterable, Comparable {
        case full
        case crowds            // the kinds' crowd lines
        case settingWords      // the words of a setting that has its own picture (the picture still shows it)
        case shortMoment       // `moment` for `shortMoment`
        case shortPeople       // people without a picture of their own, and the long words for an adult's body
        static func < (a: Trim, b: Trim) -> Bool { a.rawValue < b.rawValue }
    }

    /// `moment` in fewer words, only when the prompt is too long for the phone's model.
    static let shortMoment = "Cinematic film still of this one moment, caught mid-action: the people turned toward one another, with strong readable emotion. Not a group portrait, nobody posing, one single picture with no panels. The pictures only show what each person looks like; draw them in new poses."

    /// The first of `build`'s prompts, from no trim to the most, that `fits`; the most trimmed when none does.
    static func fitted(_ fits: (String) -> Bool, build: (Trim) -> String) -> String {
        var last = ""
        for trim in Trim.allCases {
            last = build(trim)
            if fits(last) { return last }
        }
        return last
    }

    /// A scene's prompt for the PC: the camera and the action first, then who the pictures show, then anyone in
    /// front without a picture yet, then the setting, then the kinds' crowd lines. People in the background are
    /// only the DM's few words in the scene, and `bystanders` (AdultLooks.bystander). Looks are described, not named, since a name beside a figure gets
    /// painted on as a label. A lore picture (no shot) is just its description and pictures. PictureWords cleans
    /// it afterwards. `trim` shortens it for the phone (`Trim`).
    static func prompt(style: String, shot: Shot?, scene: String, pictured: [(name: String, look: String)],
                       pictureKeys: [String] = [], unpictured: [(name: String, look: String)], placeName: String?,
                       crowds: [String] = [], bystanders: [String] = [], fromView: Bool = false, trim: Trim = .full) -> String {
        func sentence(_ t: String) -> String { t.hasSuffix(".") ? t : t + "." }
        func look(_ l: (name: String, look: String)) -> String { l.look.isEmpty ? l.name : withoutExpression(l.look) }
        let people = pictured.filter { $0.name != placeName }.count
        let solo = people == 1 && !unpictured.contains { $0.name != placeName }
        var parts = [sentence(style)]
        if let shot { parts.append(sentence(camera(shot))) }
        // A view is picture 1 and is introduced before the moment, as tested (step 3c P1); its words aren't repeated.
        let view = fromView && pictured.first?.name == placeName && placeName != nil
        if view { parts.append(PlateRules.viewClause) }
        parts.append(sentence(linked(scene, pictureKeys: pictureKeys)))
        if view {
            let nobody = people == 0 && !unpictured.contains { $0.name != placeName }
            parts.append(nobody ? viewEmptyMoment : viewMoment)
            if people > 0 { parts.append(solo ? viewSoloOnce : viewOnce) }
        } else {
            if let shot { parts.append(shot == .closeUp ? closeUpMoment : solo ? soloMoment : trim >= .shortMoment ? shortMoment : moment) }
            if let shot, let once = solo && shot != .closeUp ? soloOnce : Self.once(people: people, shot: shot) { parts.append(once) }
        }
        for (i, l) in pictured.enumerated() {
            if view && i == 0 { continue }
            if l.name == placeName {
                let intro = setting(picture: i + 1, shot: shot)
                parts.append(trim >= .settingWords ? String(intro.dropLast()) + "." : intro + " \(look(l)).")
            } else {
                parts.append("Picture \(i + 1): \(look(l)).")
            }
        }
        for l in unpictured {
            parts.append(l.name == placeName ? "Setting: \(look(l))." : "Also in front: \(look(l)).")
        }
        if trim < .shortPeople { parts += bystanders }
        if let shot, shot != .closeUp { parts.append(view ? viewOnlyDescribed : onlyDescribed) }
        if trim < .crowds { parts += crowds }
        let text = parts.joined(separator: " ")
        return trim >= .shortPeople ? AdultLooks.shortened(text) : text
    }
}
