import Foundation

/// A reaction face: the emoji a player taps, painted as their character's (or their own) face.
enum FaceExpression: String, CaseIterable, Codable {
    // The core set, painted for everyone
    case tearsOfJoy, smiling, loudlyCrying, thinking, holdingBackTears, melting
    case rollingEyes, unamused, amused, raisedEyebrow, smirking, clown
    // More faces (Settings > Pictures > More reaction faces)
    case screaming, skull, heartEyes, angry, facepalm, party

    static let core: [FaceExpression] = [.tearsOfJoy, .smiling, .loudlyCrying, .thinking, .holdingBackTears, .melting,
                                         .rollingEyes, .unamused, .amused, .raisedEyebrow, .smirking, .clown]
    static let extras: [FaceExpression] = [.screaming, .skull, .heartEyes, .angry, .facepalm, .party]

    var emoji: String {
        switch self {
        case .tearsOfJoy: "😂"
        case .smiling: "🙂"
        case .loudlyCrying: "😭"
        case .thinking: "🤔"
        case .holdingBackTears: "🥹"
        case .melting: "🫠"
        case .rollingEyes: "🙄"
        case .unamused: "😒"
        case .amused: "😆"
        case .raisedEyebrow: "🤨"
        case .smirking: "😏"
        case .clown: "🤡"
        case .screaming: "😱"
        case .skull: "💀"
        case .heartEyes: "😍"
        case .angry: "😠"
        case .facepalm: "🤦"
        case .party: "🥳"
        }
    }

    /// For menus and VoiceOver.
    var label: String {
        switch self {
        case .tearsOfJoy: "Tears of joy"
        case .smiling: "Smiling"
        case .loudlyCrying: "Crying"
        case .thinking: "Thinking"
        case .holdingBackTears: "Holding back tears"
        case .melting: "Melting"
        case .rollingEyes: "Rolling eyes"
        case .unamused: "Unamused"
        case .amused: "Amused"
        case .raisedEyebrow: "Raised eyebrow"
        case .smirking: "Smirking"
        case .clown: "Clown"
        case .screaming: "Screaming in fear"
        case .skull: "Skull"
        case .heartEyes: "Heart eyes"
        case .angry: "Angry"
        case .facepalm: "Facepalm"
        case .party: "Party"
        }
    }

    /// How the face is described to the picture model.
    var look: String {
        switch self {
        case .tearsOfJoy: "laughing so hard that tears of joy stream from their squeezed-shut eyes, mouth wide open"
        case .smiling: "a calm, warm, gentle closed-mouth smile"
        case .loudlyCrying: "sobbing loudly, mouth open in a wail, streams of tears pouring down both cheeks"
        case .thinking: "thinking hard, one hand on their chin, eyes glancing up, brow slightly furrowed"
        case .holdingBackTears: "moved and holding back tears, big shining watery eyes, a trembling small smile"
        case .melting: "melting with embarrassment, an awkward wobbly smile, the face sagging and sliding down like warm wax"
        case .rollingEyes: "rolling their eyes upward in exasperation, mouth flat"
        case .unamused: "unamused and deadpan, eyes half-lidded and looking sideways, mouth a flat line"
        case .amused: "grinning broadly with eyes squeezed shut in delight"
        case .raisedEyebrow: "sceptical, one eyebrow raised high, the other lowered, mouth pressed flat"
        case .smirking: "a sly, knowing smirk with one corner of the mouth raised, eyes narrowed"
        case .clown: "wearing clown make-up: white face paint, a round red nose and a painted grin"
        case .screaming: "screaming in terror, hands pressed to their cheeks, eyes wide, face pale"
        case .skull: "dead from laughter, drawn as a cartoon skull that keeps their hair and recognisable features"
        case .heartEyes: "adoring, a big smile with glowing red hearts for eyes"
        case .angry: "furious, a deep scowl, brows drawn down, teeth clenched, face flushed red"
        case .facepalm: "facepalming, one hand over their eyes in disbelief"
        case .party: "celebrating, wearing a party hat and blowing a party horn, confetti around them"
        }
    }

    var isExtra: Bool { Self.extras.contains(self) }

    static func from(emoji: String) -> FaceExpression? {
        let e = emoji.replacingOccurrences(of: "\u{FE0F}", with: "")
        return allCases.first { $0.emoji == e }
    }
}

/// One owner's painted faces: a player character's (drawn from its current reference sheet) or a player's own
/// (drawn from their photo). `from` is the picture they were drawn from; when it changes the set is replaced.
struct FaceSet: Codable, Hashable {
    var from: String
    var files: [String: String] = [:]      // expression -> file in the story's art folder
    var photo: String? = nil               // a player's own set: their photo (stays on this phone)

    func file(_ e: FaceExpression) -> String? { files[e.rawValue] }
    var allFiles: [String] { Array(files.values) + [photo].compactMap { $0 } }
}

/// Plain rules for reaction faces. No image code, so it's under test.
enum ReactionFaceRules {
    /// Faces are kept small: they're shown at emoji size.
    static let side = 256
    /// They're painted larger and scaled down, since the picture model draws faces poorly at 256.
    static let paintSide = 512
    static let filePrefix = "face-"
    /// A face cut round and transparent (FaceCutout). Older square faces lack it and are cut again once.
    static let cutPrefix = "face-cut-"
    /// The owner key of a player's own set (a character's set uses its visual guide key).
    static let ownPrefix = "player:"

    static func isFaceFile(_ name: String) -> Bool { name.hasPrefix(filePrefix) }
    static func isCutFace(_ name: String) -> Bool { name.hasPrefix(cutPrefix) }

    /// The faces still square from before they were cut round: (owner, expression, file).
    static func uncut(_ sets: [String: FaceSet]) -> [(owner: String, expression: String, file: String)] {
        sets.sorted { $0.key < $1.key }.flatMap { owner, set in
            set.files.sorted { $0.key < $1.key }.filter { !isCutFace($0.value) }
                .map { (owner: owner, expression: $0.key, file: $0.value) }
        }
    }
    static func ownKey(_ player: UUID) -> String { ownPrefix + player.uuidString }

    /// The faces to paint, in order.
    static func wanted(extras: Bool) -> [FaceExpression] { FaceExpression.core + (extras ? FaceExpression.extras : []) }

    /// The faces a set still needs.
    static func missing(_ set: FaceSet?, extras: Bool) -> [FaceExpression] {
        wanted(extras: extras).filter { set?.file($0) == nil }
    }

    /// The emoji a player can react with: the core faces, then the extra ones when they're on.
    static func reactions(extras: Bool) -> [String] { wanted(extras: extras).map(\.emoji) }

    /// A reaction in a menu: "😂 Tears of joy".
    static func menuTitle(_ emoji: String) -> String {
        FaceExpression.from(emoji: emoji).map { "\(emoji) \($0.label)" } ?? emoji
    }

    /// How a table picture of a face is labelled, so other phones find a player's face for an emoji.
    static func pictureKey(player: UUID, _ e: FaceExpression) -> String { "face:\(player.uuidString):\(e.rawValue)" }
    static func isPictureKey(_ key: String?) -> Bool { key?.hasPrefix("face:") == true }

    /// Sets nobody can use any more: characters no player plays, and players who left the table.
    static func unused(_ sets: [String: FaceSet], players: [(id: UUID, characterKey: String)]) -> [String] {
        let keep = Set(players.map { ownKey($0.id) } + players.map(\.characterKey).filter { !$0.isEmpty })
        return sets.keys.filter { !keep.contains($0) }.sorted()
    }

    /// Whose face a player reacts with: their character's when it has this one, else their own.
    static func face(_ e: FaceExpression, player: UUID, characterKey: String, sets: [String: FaceSet]) -> String? {
        (characterKey.isEmpty ? nil : sets[characterKey]?.file(e)) ?? sets[ownKey(player)]?.file(e)
    }

    /// The picture prompt for one face. Picture 1 is the character's reference sheet, or the player's photo.
    static func prompt(name: String, look: String, style: String, expression e: FaceExpression, fromPhoto: Bool) -> String {
        let who = fromPhoto
            ? "the person in picture 1, drawn as a character in this style; keep their face shape, hair, skin tone and features so they're clearly recognisable"
            : "\(name) from picture 1\(look.isEmpty ? "" : " (\(look))"); keep their face, hair, colouring and any distinctive features exactly as in picture 1"
        return "\(style). A reaction portrait: the head and shoulders of \(who). Expression: \(e.look). A big, clear, exaggerated expression that reads at a glance at a small size, like an emoji. Centred, the whole head in frame, facing the viewer. One plain, flat background in a single soft colour. No text."
    }
}

extension ReactionFaceRules {
    /// The story-guide entry a player's character is, when the player has a character's name but no link to
    /// its entry (a character made in an interview, or named by the DM without a key). Faces are painted from
    /// that entry's reference picture, so without the link none were. Matches the whole name first, then a
    /// unique first name ("Mara" for "Mara Voss"); nil when it's unclear.
    static func characterKey(for character: String, entries: [(key: String, name: String)]) -> String? {
        let name = character.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty else { return nil }
        if let e = entries.first(where: { $0.name.lowercased() == name || $0.key == name }) { return e.key }
        let first = name.split(separator: " ").first.map(String.init) ?? name
        let byFirst = entries.filter { ($0.name.lowercased().split(separator: " ").first.map(String.init) ?? "") == first }
        return byFirst.count == 1 ? byFirst[0].key : nil
    }

    /// Why a player's character has no faces yet, or how many are painted, in plain words.
    static func waitingReason(on: Bool, table: Bool, canPaint: Bool, character: String, linked: Bool,
                              hasReference: Bool, painted: Int, total: Int) -> String {
        if !on { return "Reaction faces are off (Settings > Pictures)." }
        if !table { return "Faces are painted at tables with two or more players." }
        if !canPaint { return "Your picture setup can't paint faces. Choose On this iPhone, or Your PC with Consistent characters (Qwen Image Edit), in Settings > Pictures." }
        if character.isEmpty { return "No character yet." }
        if !linked { return "\(character) isn't in the story's character list yet, so there's no picture to paint faces from." }
        if !hasReference { return "Waiting for \(character)'s reference picture; the faces are painted from it." }
        if painted >= total { return "All \(total) faces are painted." }
        return "\(painted) of \(total) faces painted. The rest are on the picture list."
    }
}
