import Foundation

// MARK: Reaction faces
//
// At a table with two or more players, each player's reactions show as their own face, drawn by the app from
// a short recipe (skin, hair, ears, beard, one item: Core/FaceRecipe.swift). The recipe is the player's own
// when they made one, else the DM's for their character, else read from the character's written look.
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
    func faceRecipe(player id: UUID) -> FaceRecipe? {
        guard let p = party.player(id) else { return nil }
        let entry = visualGuide.entry(p.characterKey)
        let look = entry.map { visualGuide.pictureLook($0, $0.look) } ?? ""
        return ReactionFaceRules.recipe(own: p.face, character: entry?.face, look: look, table: party.isMultiplayer)
    }

    func faceRecipe(player: String) -> FaceRecipe? { UUID(uuidString: player).flatMap { faceRecipe(player: $0) } }

    /// The face a player would have without one of their own: from their character.
    func automaticFace(player id: UUID) -> FaceRecipe {
        let entry = party.player(id).flatMap { visualGuide.entry($0.characterKey) }
        let look = entry.map { visualGuide.pictureLook($0, $0.look) } ?? ""
        return (entry?.face ?? FaceRecipe.read(look: look)).normalized()
    }

    /// Every player's recipe, for the other phones.
    var faceRecipes: [String: FaceRecipe] {
        var out: [String: FaceRecipe] = [:]
        for p in party.players { out[p.id.uuidString] = faceRecipe(player: p.id) }
        return out
    }

    /// A player made their own face (nil: back to the one from their character). Any player can, from their
    /// own phone.
    func setFace(_ recipe: FaceRecipe?, forPlayer id: UUID) {
        guard party.player(id) != nil else { return }
        party.update(id) { $0.face = recipe?.normalized() }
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
