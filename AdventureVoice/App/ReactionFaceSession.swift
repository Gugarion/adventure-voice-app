import Foundation

// MARK: Reaction faces
//
// At a table with two or more players, each player's reactions show as their own face, drawn by the app from
// a short recipe (skin, hair, ears, beard, one item: Core/FaceRecipe.swift). The recipe is the player's own
// when they made one, else the DM's for their character, else read from the character's written look. A player can
// have their reactions show themself instead: read from how they describe themself, or from their photo's description.
// Nothing is painted or stored as pictures, so every reaction is there the moment a player joins.
extension GameSession {
    /// Players whose character has a name but no link to its story-guide entry get linked by name, so the
    /// character's look (and the DM's face recipe for it) is found.
    func linkCharacters() {
        let entries = visualGuide.entries.filter { $0.kind == "character" }.map { (key: $0.key, name: $0.name) }
        var changed = false
        for p in party.players where !p.character.isEmpty && visualGuide.entry(p.characterKey) == nil {
            if let key = ReactionFaceRules.characterKey(for: p.character, entries: entries) {
                party.update(p.id) { $0.characterKey = key }
                changed = true
            }
        }
        if changed { saveParty() }
    }

    /// The recipe a player's reaction faces are drawn from (nil in a story played alone).
    func faceRecipe(player id: UUID) -> FaceRecipe? { party.player(id).flatMap { faceRecipe(for: $0) } }

    func faceRecipe(player: String) -> FaceRecipe? { UUID(uuidString: player).flatMap { faceRecipe(player: $0) } }

    /// The same for a player as given, which may be a page's unsaved draft of them: the player's own face
    /// when they chose that and there's something to draw it from, else their character's.
    func faceRecipe(for p: PartyPlayer) -> FaceRecipe? {
        guard party.isMultiplayer else { return nil }
        if p.faceOfPlayer, let own = ReactionFaceRules.playerRecipe(made: p.myFace, about: p.aboutMe, photoLook: photoLook(p)) {
            return own
        }
        let entry = visualGuide.entry(p.characterKey)
        let look = entry.map { visualGuide.pictureLook($0, $0.look, designs: false) } ?? ""
        return ReactionFaceRules.recipe(own: p.face, character: entry?.face, look: look, table: true)
    }

    /// Whether the face that shows for them was made by hand (so there's an automatic one to go back to).
    func faceIsHandMade(_ p: PartyPlayer) -> Bool {
        if p.faceOfPlayer, ReactionFaceRules.playerRecipe(made: p.myFace, about: p.aboutMe, photoLook: photoLook(p)) != nil {
            return p.myFace != nil
        }
        return p.face != nil
    }

    /// Their character's look when it was written from the player's photo: it describes the player.
    private func photoLook(_ p: PartyPlayer) -> String? {
        guard let entry = visualGuide.entry(p.characterKey), entry.photo != nil else { return nil }
        return entry.look
    }

    /// Every player's recipe, for the other phones.
    var faceRecipes: [String: FaceRecipe] {
        var out: [String: FaceRecipe] = [:]
        for p in party.players { out[p.id.uuidString] = faceRecipe(player: p.id) }
        return out
    }

    /// A player made the face that shows for them by hand (nil: back to the automatic one). It's kept for
    /// whichever they show, themself or their character. Any player can, from their own phone.
    func setFace(_ recipe: FaceRecipe?, forPlayer id: UUID) {
        guard let p = party.player(id) else { return }
        let ofPlayer = p.faceOfPlayer && (recipe != nil || p.myFace != nil)
        party.update(id) { if ofPlayer { $0.myFace = recipe?.normalized() } else { $0.face = recipe?.normalized() } }
        saveParty()
    }

    /// A player chose whose face their reactions show, themself or their character, and how they describe
    /// themself. A new description replaces a face of themself made by hand from the old one.
    func setFaceSource(ofPlayer: Bool, about: String, forPlayer id: UUID) {
        guard let p = party.player(id) else { return }
        let about = ReactionFaceRules.cleanAboutMe(about)
        party.update(id) {
            $0.faceOfPlayer = ofPlayer
            if about != p.aboutMe { $0.aboutMe = about; $0.myFace = nil }
        }
        saveParty()
    }

    /// Reaction faces used to be painted. What that left in this story's art folder (the faces, the photos
    /// players gave for their own, the list of them) is deleted when the story opens.
    func removePaintedFaces() {
        for key in ["picture.reactionFaces", "picture.moreReactionFaces", "picture.reactionFaces.toldSetup"] {
            UserDefaults.standard.removeObject(forKey: key)        // their settings went with them
        }
        let dir = store.imageURL("", story: story)
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        let list = try? Data(contentsOf: dir.appendingPathComponent("faces.json"))
        for file in ReactionFaceRules.paintedLeftovers(files: files, facesJSON: list) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(file))
        }
    }
}
