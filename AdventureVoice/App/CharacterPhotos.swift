import Foundation
import UIKit

/// Characters drawn from a player's photo. The photo is kept on this phone only (about one megapixel, in the
/// story's art folder, never synced or shared). The PC draws the character's reference sheet from it, and
/// Claude looks at it once to write the character's fixed look to match, so pictures that use only the
/// description still resemble the person.
extension GameSession {
    /// The photo a character is drawn from, if there is one on this phone.
    func characterPhoto(_ e: VisualEntry) -> CGImage? {
        guard let file = e.photo else { return nil }
        return ImageFiles.cgImage(at: store.imageURL(file, story: story))
    }

    /// Keeps a photo for a character in the visual guide, rewrites its look from the photo and redraws its sheet.
    func setPhoto(_ jpeg: Data, forEntry key: String) {
        guard let file = savePhotoFile(jpeg), let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        deletePhotoFile(visualGuide.entries[i].photo)
        visualGuide.entries[i].photo = file
        store.saveVisualGuide(visualGuide, for: story)
        let e = visualGuide.entries[i]
        Task { [weak self] in
            guard let self else { return }
            if let look = await self.lookFromPhoto(jpeg, name: e.name, currentLook: e.look, kind: self.visualGuide.kind(of: e)?.name) {
                self.updateLook(key: key, look: look)
                self.addHostNote("\(e.name) is now drawn from a player's photo. Their fixed look is now: \(look). Use exactly this look for \(e.name) whenever you save the visual guide.")
            }
            self.redrawFromPhoto(key)
            self.offerRedraw(key: key)              // pictures drawn before the photo can be redrawn
        }
    }

    /// Draws the character's reference sheet again from its photo (PC with reference sheets only).
    func redrawFromPhoto(_ key: String) {
        guard canMakeSheets else {
            notice = "Painting from the photo needs On this iPhone pictures or your PC (ComfyUI with Qwen Edit). Pictures follow the description for now."
            return
        }
        sheetsTried.insert(key)
        queueSheet(key)
    }

    /// Forgets a character's photo. Its sheet and look stay as they are.
    func removePhoto(key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        deletePhotoFile(visualGuide.entries[i].photo)
        visualGuide.entries[i].photo = nil
        store.saveVisualGuide(visualGuide, for: story)
    }

    /// A photo for a player's character. When the character isn't in the visual guide yet, the photo waits
    /// with the player, and the DM is told what it shows so it writes the character to match.
    func setPhoto(_ jpeg: Data, forPlayer id: UUID) {
        guard let p = party.player(id) else { return }
        if !p.characterKey.isEmpty, visualGuide.entry(p.characterKey) != nil {
            setPhoto(jpeg, forEntry: p.characterKey)
            return
        }
        guard let file = savePhotoFile(jpeg) else { return }
        deletePhotoFile(p.photo)
        party.update(id) { $0.photo = file }
        saveParty()
        let who = p.character.isEmpty ? "\(p.name)'s character" : p.character
        Task { [weak self] in
            guard let self, let look = await self.lookFromPhoto(jpeg, name: who, currentLook: "") else { return }
            self.addHostNote("\(p.name) gave a photo for \(who). When you add \(who) to the visual guide, use this fixed look: \(look)")
        }
    }

    func removePhoto(forPlayer id: UUID) {
        guard let p = party.player(id) else { return }
        if !p.characterKey.isEmpty, visualGuide.entry(p.characterKey)?.photo != nil { removePhoto(key: p.characterKey) }
        deletePhotoFile(p.photo)
        party.update(id) { $0.photo = nil }
        saveParty()
    }

    /// A photo from a player's own phone: checked, made small again, then kept like one taken here.
    func receivePhoto(_ data: Data, from id: UUID) {
        guard party.player(id) != nil, let image = UIImage(data: data), let jpeg = PhotoPrep.jpeg(image) else { return }
        setPhoto(jpeg, forPlayer: id)
        if let p = party.player(id) { notice = "\(p.name) sent a photo for \(p.character.isEmpty ? "their character" : p.character)." }
    }

    /// Photos that waited with a player move to their character once the DM has written it.
    func adoptPlayerPhotos() {
        var changed = false
        for p in party.players {
            guard let file = p.photo, !p.characterKey.isEmpty,
                  let i = visualGuide.entries.firstIndex(where: { $0.key == p.characterKey }) else { continue }
            deletePhotoFile(visualGuide.entries[i].photo)
            visualGuide.entries[i].photo = file
            party.update(p.id) { $0.photo = nil }
            staleSheets.insert(p.characterKey)          // its sheet gets drawn again from the photo
            changed = true
        }
        guard changed else { return }
        store.saveVisualGuide(visualGuide, for: story)
        saveParty()
    }

    /// Claude's description of the person in the photo, as the character's look. Nil without an API key
    /// or when it couldn't say.
    func lookFromPhoto(_ jpeg: Data, name: String, currentLook: String, kind: String? = nil) async -> String? {
        await describePicture(jpeg, system: "You describe people in photos so an illustrator can draw them as story characters.",
                              prompt: CharacterPhotoRules.describePrompt(name: name, currentLook: currentLook, kind: kind))
    }

    /// Claude's description of a shared design from a picture the player picked (a sigil, a uniform, a building).
    /// Only the words are kept; the picture isn't stored anywhere.
    func designLookFromPicture(_ jpeg: Data, name: String, form: SharedDesignRules.Form, currentLook: String) async -> String? {
        await describePicture(jpeg, system: "You describe designs in pictures so an illustrator can paint them the same way every time.",
                              prompt: SharedDesignRules.describePrompt(form: form, name: name, currentLook: currentLook))
    }

    /// One picture and one question to Claude; the reply cleaned into one line. Nil without an API key, on a
    /// refusal, or when the reply was empty.
    private func describePicture(_ jpeg: Data, system text: String, prompt: String) async -> String? {
        guard !settings.apiKey.isEmpty else { return nil }
        let content: JSON = [
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": .string(jpeg.base64EncodedString())]],
            ["type": "text", "text": .string(prompt)],
        ]
        let system: JSON = [["type": "text", "text": .string(text)]]
        let messages: [JSON] = [["role": "user", "content": content]]
        guard let reply = try? await settings.askClient.stream(system: system, messages: messages, tools: [], maxTokens: 1500, onText: { _ in }),
              reply.stopReason != "refusal" else { return nil }
        let words = reply.content.filter { $0["type"]?.stringValue == "text" }.compactMap { $0["text"]?.stringValue }.joined()
        let look = CharacterPhotoRules.cleanLook(words)
        return look.isEmpty ? nil : look
    }

    private func savePhotoFile(_ jpeg: Data) -> String? {
        let file = CharacterPhotoRules.filePrefix + UUID().uuidString + ".jpg"
        let url = store.imageURL(file, story: story)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try jpeg.write(to: url, options: .atomic) } catch {
            self.error = "Couldn't keep that photo: \(error.localizedDescription)"
            return nil
        }
        return file
    }

    private func deletePhotoFile(_ file: String?) {
        guard let file, CharacterPhotoRules.isPhotoFile(file) else { return }
        try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
    }
}

/// Turns a picked or taken photo into the kept copy: upright, about one megapixel, JPEG.
enum PhotoPrep {
    static func jpeg(_ image: UIImage) -> Data? {
        let w = Int(image.size.width * image.scale), h = Int(image.size.height * image.scale)
        let size = CharacterPhotoRules.fittedSize(width: w, height: h)
        guard size.width > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size.width, height: size.height), format: format)
        let small = renderer.image { _ in image.draw(in: CGRect(x: 0, y: 0, width: size.width, height: size.height)) }
        return small.jpegData(compressionQuality: 0.85)
    }
}
