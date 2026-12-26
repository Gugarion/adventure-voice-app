import CoreGraphics
import Foundation
import SwiftUI

// MARK: World pictures and links (the questions themselves are in Engine/AskSession.swift)

extension GameSession {
    var canPaintLore: Bool { settings.backendKind.isAutomatic && settings.hasBackend }
    var lorePainting: Set<String> { Set(artJobs.compactMap(\.world)) }

    /// Paints a card for a world entry the host can see.
    func paintLore(_ id: String) {
        guard canPaintLore, let e = world.entry(id), !lorePainting.contains(id) else { return }
        var job = PendingArt(scene: e.name)
        job.world = id
        addArt(job)
    }

    /// Whether a world entry may have a picture at all, by the same rule as a scene; when not, a notice says there's none.
    func allowsLorePicture(_ w: WorldEntry) -> Bool {
        let people = visualGuide.entry(w.id).flatMap { e in
            e.kind == "character" ? [visualGuide.person(e, look: visualGuide.pictureLook(e, world: world), at: storyNow)] : nil
        } ?? []
        if IntimateSceneRules.allowsPicture(w.known.isEmpty ? w.name : w.known, people: people) { return true }
        notice = "This entry gets no picture."
        return false
    }

    /// The picture of a world entry from what the players know of it (never its secret), with its visual guide
    /// look and reference picture when it has one.
    func lorePrompt(_ w: WorldEntry) -> ImagePrompt {
        var prompt = ImagePrompt(scene: w.known.isEmpty ? w.name : w.known, style: visualGuide.style,
                                 looks: [], references: [], seed: Int.random(in: 1..<900_000_000))
        if let e = visualGuide.entry(w.id) {
            var look = visualGuide.pictureLook(e, world: world)
            if e.kind == "character" {
                let p = visualGuide.person(e, look: look, at: storyNow)
                let told = AdultLooks.scene(prompt.scene, people: [p])
                prompt.scene = told.text
                look = AdultLooks.look(look, facts: p.facts, calledChild: told.calledChildren.contains(p.key))
            }
            prompt.looks = [(e.name, look)]
            if let file = e.referenceImage, let image = ImageFiles.cgImage(at: store.imageURL(file, story: story)) {
                prompt.references = [image]
                prompt.referenceLooks = [(e.name, look)]
            }
        }
        return prompt
    }

    func keepLorePicture(_ image: CGImage, for id: String) throws {
        guard let i = world.entries.firstIndex(where: { $0.id == id }) else { return }
        guard let png = ImageFiles.png(image) else { throw DMError(message: "Couldn't encode the picture.") }
        let file = "lore-\(UUID().uuidString).png"
        try png.write(to: store.imageURL(file, story: story))
        if let old = world.entries[i].picture { try? FileManager.default.removeItem(at: store.imageURL(old, story: story)) }
        world.entries[i].picture = file
        store.saveWorld(world, for: story)
    }

    /// Story text with each world name this phone may see linked (its first mention in the passage), as
    /// lore://<entry id>.
    static func linked(_ text: String, links: [NameLink]) -> AttributedString {
        var a = AttributedString(text)
        guard !links.isEmpty else { return a }
        var taken: [Range<AttributedString.Index>] = []
        var done: Set<String> = []
        let names = links.flatMap { l in l.names.map { (name: $0, id: l.id) } }.sorted { $0.name.count > $1.name.count }
        func edge(_ c: Character?) -> Bool { c.map { !$0.isLetter && !$0.isNumber } ?? true }
        for n in names where !done.contains(n.id) {
            var from = a.startIndex
            while from < a.endIndex,
                  let r = a[from..<a.endIndex].range(of: n.name, options: [.caseInsensitive, .diacriticInsensitive]) {
                let before: Character? = r.lowerBound == a.startIndex ? nil : a.characters[a.characters.index(before: r.lowerBound)]
                let after: Character? = r.upperBound == a.endIndex ? nil : a.characters[r.upperBound]
                if edge(before) && edge(after) && !taken.contains(where: { $0.overlaps(r) }),
                   let host = n.id.addingPercentEncoding(withAllowedCharacters: Self.linkSafe),
                   let url = URL(string: "lore://\(host)") {
                    a[r].link = url
                    a[r].underlineStyle = Text.LineStyle(pattern: .dot)
                    taken.append(r)
                    done.insert(n.id)
                    break
                }
                from = r.upperBound
            }
        }
        return a
    }

    /// Entry ids go in a link's host as they are when they're plain (most are slugs), percent-encoded otherwise.
    nonisolated static let linkSafe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")

    /// The world entry a link in the story opens.
    nonisolated static func loreID(_ url: URL) -> String? {
        guard url.scheme == "lore", let host = url.host(percentEncoded: true), !host.isEmpty else { return nil }
        return host.removingPercentEncoding
    }
}
