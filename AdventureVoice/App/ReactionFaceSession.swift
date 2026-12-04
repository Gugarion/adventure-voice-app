import CoreGraphics
import Foundation
import UIKit

/// Settings > Pictures: whether reaction faces are painted, and whether the six extra ones are too.
enum ReactionFaceArt {
    static let onKey = "picture.reactionFaces"
    static let extrasKey = "picture.moreReactionFaces"
    static var on: Bool { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }
    static var extras: Bool { UserDefaults.standard.bool(forKey: extrasKey) }
    /// Why no faces are painted with the current picture setup, and what to change.
    static let needsSetup = "Faces need a painter that keeps characters consistent: choose On this iPhone (with its picture model downloaded), or Your PC with \"Consistent characters (Qwen Image Edit)\", in Settings > Pictures. Until then reactions show as plain emoji."
    private static let toldKey = "picture.reactionFaces.toldSetup"
    /// Says it once at a table, not every time a story opens.
    static func tellOnce() -> Bool {
        guard !UserDefaults.standard.bool(forKey: toldKey) else { return false }
        UserDefaults.standard.set(true, forKey: toldKey)
        return true
    }
}

// MARK: Reaction faces
//
// Each player's character gets a set of small faces, one per reaction, painted from its current reference
// sheet (on the iPhone, or on the PC). A player can also have a set of their own, painted from a photo of
// their face, used until their character has faces. When the sheet changes the set is replaced; when a
// character stops being played or a player leaves, its set is deleted. The rules are in Core/ReactionFaces.swift.
extension GameSession {
    /// The picture a set is drawn from now: the character's reference picture, or the player's photo.
    func faceSourceFile(_ owner: String) -> String? {
        if owner.hasPrefix(ReactionFaceRules.ownPrefix) { return faceSets[owner]?.photo }
        return visualGuide.entry(owner)?.referenceImage
    }

    /// Paints the faces still missing for every player (story opened, or the visual guide changed).
    func makeMissingFaces() {
        linkCharacters()
        pruneFaces()
        cutOldFaces()
        guard ReactionFaceArt.on, party.isMultiplayer else { return }
        guard canMakeSheets else {
            if ReactionFaceArt.tellOnce() { notice = ReactionFaceArt.needsSetup }
            return
        }
        for p in party.players {
            if !p.characterKey.isEmpty { queueFaces(p.characterKey) }
            queueFaces(ReactionFaceRules.ownKey(p.id))
        }
    }

    /// Players whose character has a name but no link to its story-guide entry get linked by name, so its
    /// reference picture (and the faces painted from it) are found.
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

    /// The faces line on a player's page: how many are painted, or why none are yet.
    func faceStatus(_ id: UUID) -> String {
        guard let p = party.player(id) else { return "" }
        let entry = visualGuide.entry(p.characterKey)
        return ReactionFaceRules.waitingReason(on: ReactionFaceArt.on, table: party.isMultiplayer, canPaint: canMakeSheets,
                                               character: p.character, linked: entry != nil,
                                               hasReference: entry?.referenceImage != nil,
                                               painted: faceSets[p.characterKey]?.files.count ?? 0, total: faceSetSize)
    }

    /// Queues one owner's missing faces, after anything already waiting.
    func queueFaces(_ owner: String) {
        // Reactions are for tables with friends, so a story played alone paints none.
        guard ReactionFaceArt.on, canMakeSheets, party.isMultiplayer, let from = faceSourceFile(owner) else { return }
        if let set = faceSets[owner], set.from != from, set.photo == nil { removeFaces(owner) }
        var added = false
        for e in ReactionFaceRules.missing(faceSets[owner], extras: ReactionFaceArt.extras) {
            let queued = artJobs.contains { $0.faceOwner == owner && $0.face == e.rawValue && $0.faceFrom == from }
            if queued { continue }
            artJobs.append(PendingArt(faceOwner: owner, face: e.rawValue, faceFrom: from))
            added = true
        }
        if added { artChanged() }
    }

    /// A character's reference picture changed: its old faces go, and new ones are painted from the new picture.
    func facesFromChanged(_ key: String) {
        let now = faceSourceFile(key)
        if let set = faceSets[key], set.from != now { removeFaces(key) }
        for j in artJobs where j.faceOwner == key && j.faceFrom != now { cancelArt(j) }
        if party.players.contains(where: { $0.characterKey == key }) { queueFaces(key) }
    }

    /// What the picture model is asked for one face, or nil when its picture has gone or changed.
    func facePrompt(_ job: PendingArt) -> ImagePrompt? {
        guard canMakeSheets, let owner = job.faceOwner, let raw = job.face, let e = FaceExpression(rawValue: raw),
              let from = job.faceFrom, faceSourceFile(owner) == from,
              let image = ImageFiles.cgImage(at: store.imageURL(from, story: story)) else { return nil }
        let own = owner.hasPrefix(ReactionFaceRules.ownPrefix)
        let entry = own ? nil : visualGuide.entry(owner)
        let name = entry?.name ?? ""
        let look = entry.map { visualGuide.pictureLook($0, $0.look) } ?? ""
        let style = visualGuide.style.isEmpty ? ImagePrompt.defaultStyle : visualGuide.style
        let text = ReactionFaceRules.prompt(name: name, look: look, style: style, expression: e, fromPhoto: own)
        return ImagePrompt(scene: text, style: style, looks: [(name, look)], references: [image], seed: 0, kind: .face)
    }

    /// Keeps a finished face, unless the picture it was drawn from has changed meanwhile.
    func keepFace(_ image: CGImage, job: PendingArt) throws {
        guard let owner = job.faceOwner, let raw = job.face, let e = FaceExpression(rawValue: raw),
              let from = job.faceFrom, faceSourceFile(owner) == from else { return }
        guard let round = FaceCutout.make(image), let png = ImageFiles.png(round) else {
            throw DMError(message: "Couldn't encode the picture.")
        }
        let file = ReactionFaceRules.cutPrefix + UUID().uuidString + ".png"
        try png.write(to: store.imageURL(file, story: story))
        var set = faceSets[owner] ?? FaceSet(from: from)
        if let old = set.file(e) { deleteFaceFile(old) }
        set.files[e.rawValue] = file
        faceSets[owner] = set
        store.saveFaces(faceSets, for: story)
    }

    /// Faces kept square before they were cut round are cut now, once, off the main thread; the square files go.
    func cutOldFaces() {
        let old = ReactionFaceRules.uncut(faceSets)
        guard !old.isEmpty, !cuttingFaces else { return }
        cuttingFaces = true
        let storyID = story.id
        let dir = store.imageURL("", story: story)
        Task {
            // The new file's name for each old face, or nil when it couldn't be cut (that face is painted again).
            let cut: [String?] = await Task.detached {
                old.map { o in
                    guard let image = ImageFiles.cgImage(at: dir.appendingPathComponent(o.file)),
                          let round = FaceCutout.make(image), let png = ImageFiles.png(round) else { return nil }
                    let name = ReactionFaceRules.cutPrefix + UUID().uuidString + ".png"
                    return (try? png.write(to: dir.appendingPathComponent(name))) != nil ? name : nil
                }
            }.value
            cuttingFaces = false
            guard story.id == storyID else {
                for n in cut.compactMap({ $0 }) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) }
                return
            }
            for (o, new) in zip(old, cut) {
                // The set may have changed while cutting: only a face still pointing at the old file is swapped.
                guard var set = faceSets[o.owner], set.files[o.expression] == o.file else {
                    if let new { deleteFaceFile(new) }
                    continue
                }
                if let new { set.files[o.expression] = new } else { set.files.removeValue(forKey: o.expression) }
                faceSets[o.owner] = set
                deleteFaceFile(o.file)
            }
            store.saveFaces(faceSets, for: story)
            makeMissingFaces()
        }
    }

    /// Deletes a set, its files and any of its faces still waiting to be painted.
    func removeFaces(_ owner: String) {
        for j in artJobs where j.faceOwner == owner { cancelArt(j) }
        guard let set = faceSets.removeValue(forKey: owner) else { return }
        set.allFiles.forEach(deleteFaceFile)
        store.saveFaces(faceSets, for: story)
    }

    /// Sets of characters nobody plays any more, and of players who left.
    func pruneFaces() {
        let players = party.players.map { (id: $0.id, characterKey: $0.characterKey) }
        for owner in ReactionFaceRules.unused(faceSets, players: players) { removeFaces(owner) }
    }

    private func deleteFaceFile(_ file: String) {
        guard ReactionFaceRules.isFaceFile(file) || CharacterPhotoRules.isPhotoFile(file) else { return }
        try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
    }

    // MARK: A player's own faces

    /// A photo of a player's face, to paint their own set from. It stays on this phone (never synced or sent).
    func setOwnFace(_ jpeg: Data, forPlayer id: UUID) {
        guard party.player(id) != nil else { return }
        let owner = ReactionFaceRules.ownKey(id)
        removeFaces(owner)
        let file = CharacterPhotoRules.filePrefix + UUID().uuidString + ".jpg"
        let url = store.imageURL(file, story: story)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try jpeg.write(to: url, options: .atomic) } catch {
            self.error = "Couldn't keep that photo: \(error.localizedDescription)"
            return
        }
        faceSets[owner] = FaceSet(from: file, photo: file)
        store.saveFaces(faceSets, for: story)
        if canMakeSheets && ReactionFaceArt.on {
            queueFaces(owner)
        } else {
            notice = "The faces are painted once reaction faces are on and On this iPhone pictures or your PC with Qwen Edit are set up (Settings > Pictures)."
        }
    }

    func removeOwnFaces(forPlayer id: UUID) { removeFaces(ReactionFaceRules.ownKey(id)) }

    // MARK: Painting one face again

    /// The set a player's face for a reaction comes from: their character's, else their own.
    func faceOwner(player id: UUID, _ e: FaceExpression) -> String? {
        guard let p = party.player(id) else { return nil }
        if !p.characterKey.isEmpty, faceSets[p.characterKey]?.file(e) != nil { return p.characterKey }
        let own = ReactionFaceRules.ownKey(id)
        return faceSets[own]?.file(e) != nil ? own : nil
    }

    /// Whether faces can be painted again here now.
    var canRedoFaces: Bool { ReactionFaceArt.on && canMakeSheets && party.isMultiplayer }

    /// One face that came out badly is painted again: its picture is deleted at once (nothing left behind)
    /// and a new one is queued. Any player can ask for their own, from their own phone.
    func redoFace(_ e: FaceExpression, player id: UUID) {
        guard canRedoFaces, let owner = faceOwner(player: id, e), var set = faceSets[owner], let old = set.file(e) else { return }
        set.files[e.rawValue] = nil
        faceSets[owner] = set
        deleteFaceFile(old)
        store.saveFaces(faceSets, for: story)
        queueFaces(owner)
    }

    /// A player's faces waiting to be painted (again), as emoji.
    func redoingFaces(_ id: UUID) -> [String] {
        guard let p = party.player(id) else { return [] }
        let owners = [p.characterKey, ReactionFaceRules.ownKey(id)].filter { !$0.isEmpty }
        let waiting = artJobs.compactMap { j in j.faceOwner.flatMap { owners.contains($0) ? j.face : nil } }
        return FaceExpression.allCases.filter { waiting.contains($0.rawValue) && faceFile(player: id, emoji: $0.emoji) == nil }.map(\.emoji)
    }

    /// From a player's own phone: a photo for their faces (checked and made small again here), or nil to delete them.
    func receiveOwnFace(_ data: Data?, from id: UUID) {
        guard let data else { removeOwnFaces(forPlayer: id); return }
        guard let image = UIImage(data: data), let jpeg = PhotoPrep.jpeg(image) else { return }
        setOwnFace(jpeg, forPlayer: id)
    }

    /// How many of a player's own faces are painted (nil: they have no set).
    func ownFaceCount(_ id: UUID) -> Int? { faceSets[ReactionFaceRules.ownKey(id)]?.files.count }

    /// How many faces a full set has.
    var faceSetSize: Int { ReactionFaceRules.wanted(extras: ReactionFaceArt.extras).count }

    // MARK: Showing them

    /// The face a player reacts with for an emoji, if one is painted.
    func faceFile(player id: UUID, emoji: String) -> String? {
        guard let e = FaceExpression.from(emoji: emoji), let p = party.player(id) else { return nil }
        return ReactionFaceRules.face(e, player: id, characterKey: p.characterKey, sets: faceSets)
    }

    func faceURL(player: String, emoji: String) -> URL? {
        guard let id = UUID(uuidString: player), let file = faceFile(player: id, emoji: emoji) else { return nil }
        return store.imageURL(file, story: story)
    }

    /// Every player's faces, for the other phones (found there by player and emoji).
    func facePictures() -> [TablePicture] {
        var out: [TablePicture] = []
        for p in party.players {
            for e in FaceExpression.allCases {
                guard let file = faceFile(player: p.id, emoji: e.emoji) else { continue }
                out.append(TablePicture(id: Self.pictureID(file), key: ReactionFaceRules.pictureKey(player: p.id, e)))
            }
        }
        return out
    }

    var faceFiles: [String] { faceSets.values.flatMap { Array($0.files.values) } }
}
