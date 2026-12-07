import Foundation

/// A reaction face: the emoji a player taps, drawn by the app as their character's face (FaceArt).
enum FaceExpression: String, CaseIterable, Codable {
    case tearsOfJoy, smiling, loudlyCrying, thinking, holdingBackTears, melting
    case rollingEyes, unamused, amused, raisedEyebrow, smirking, clown
    case screaming, skull, heartEyes, angry, facepalm, party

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

    static func from(emoji: String) -> FaceExpression? {
        let e = emoji.replacingOccurrences(of: "\u{FE0F}", with: "")
        return allCases.first { $0.emoji == e }
    }
}

/// Plain rules for reaction faces. No drawing code, so it's under test.
enum ReactionFaceRules {
    /// A reaction in a menu: "😂 Tears of joy".
    static func menuTitle(_ emoji: String) -> String {
        FaceExpression.from(emoji: emoji).map { "\(emoji) \($0.label)" } ?? emoji
    }

    /// The recipe a player's faces are drawn from: the one they made themselves, else the DM's for their
    /// character, else one read from how the character (and its kind) is described. Faces are for tables with
    /// friends, so a story played alone has none (reactions stay plain emoji).
    static func recipe(own: FaceRecipe?, character: FaceRecipe?, look: String, table: Bool) -> FaceRecipe? {
        guard table else { return nil }
        return (own ?? character ?? FaceRecipe.read(look: look)).normalized()
    }

    /// The longest a player's description of their own face may be.
    static let maxAboutMe = 200

    /// The face of the player themself, for a player who chose that over their character's: the one they made
    /// by hand, else read from how they describe themself, else read from their character's look when that
    /// was written from their photo. Nil when there's none of these yet (their character's face shows).
    static func playerRecipe(made: FaceRecipe?, about: String, photoLook: String?) -> FaceRecipe? {
        if let made { return made.normalized() }
        let about = about.trimmingCharacters(in: .whitespacesAndNewlines)
        if !about.isEmpty { return FaceRecipe.readPerson(look: about) }
        if let photoLook, !photoLook.isEmpty { return FaceRecipe.readPerson(look: photoLook) }
        return nil
    }

    /// A description as it's kept: trimmed, one line, not too long.
    static func cleanAboutMe(_ text: String) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(maxAboutMe))
    }

    /// The files painted reaction faces left in a story's art folder, to delete now that faces are drawn:
    /// the faces themselves, and the photos players gave for their own (listed in the old faces.json).
    static func paintedLeftovers(files: [String], facesJSON: Data?) -> [String] {
        var out = files.filter { $0.hasPrefix("face-") || $0 == "faces.json" }
        if let facesJSON, let sets = JSON.parse(facesJSON)?.objectValue {
            out += sets.values.compactMap { $0["photo"]?.stringValue }.filter { CharacterPhotoRules.isPhotoFile($0) && files.contains($0) }
        }
        return out.sorted()
    }

    /// The saved list of pictures still owed, without the reaction faces an older build was waiting to paint.
    static func withoutFaceJobs(_ pending: Data) -> Data {
        guard let jobs = JSON.parse(pending)?.arrayValue else { return pending }
        let kept = jobs.filter { $0["faceOwner"]?.stringValue == nil }
        guard kept.count != jobs.count, let data = try? JSON.encoder.encode(JSON.array(kept)) else { return pending }
        return data
    }
}

extension ReactionFaceRules {
    /// The story-guide entry a player's character is, when the player has a character's name but no link to
    /// its entry (a character made in an interview, or named by the DM without a key). Their reaction faces are
    /// drawn from that entry, so without the link they'd be a guess. Matches the whole name first, then a
    /// unique first name ("Mara" for "Mara Linden"); nil when it's unclear.
    static func characterKey(for character: String, entries: [(key: String, name: String)]) -> String? {
        let name = character.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty else { return nil }
        if let e = entries.first(where: { $0.name.lowercased() == name || $0.key == name }) { return e.key }
        let first = name.split(separator: " ").first.map(String.init) ?? name
        let byFirst = entries.filter { ($0.name.lowercased().split(separator: " ").first.map(String.init) ?? "") == first }
        return byFirst.count == 1 ? byFirst[0].key : nil
    }
}
