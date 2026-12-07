import CoreGraphics
import Foundation
import SwiftUI

// MARK: Lore pictures and links (the questions themselves are in Engine/AskSession.swift)

extension GameSession {
    var canPaintLore: Bool { settings.backendKind.isAutomatic && settings.hasBackend }
    var lorePainting: Set<UUID> { Set(artJobs.compactMap(\.lore)) }

    func paintLore(_ id: UUID) {
        guard canPaintLore, let l = lore.first(where: { $0.id == id }), !lorePainting.contains(id) else { return }
        var job = PendingArt(scene: l.term)
        job.lore = id
        addArt(job)
    }

    func lorePrompt(_ l: LoreEntry) -> ImagePrompt {
        var prompt = ImagePrompt(scene: l.description, style: visualGuide.style,
                                 looks: [], references: [], seed: Int.random(in: 1..<900_000_000))
        if let k = l.key, let e = visualGuide.entry(k) {
            prompt.looks = [(e.name, e.look)]
            if let file = e.referenceImage, let image = ImageFiles.cgImage(at: store.imageURL(file, story: story)) {
                prompt.references = [image]
                prompt.referenceLooks = [(e.name, e.look)]
            }
        }
        return prompt
    }

    func keepLorePicture(_ image: CGImage, for id: UUID) throws {
        guard let i = lore.firstIndex(where: { $0.id == id }) else { return }
        guard let png = ImageFiles.png(image) else { throw DMError(message: "Couldn't encode the picture.") }
        let file = "lore-\(UUID().uuidString).png"
        try png.write(to: store.imageURL(file, story: story))
        if let old = lore[i].picture { try? FileManager.default.removeItem(at: store.imageURL(old, story: story)) }
        lore[i].picture = file
        store.saveLore(lore, for: story)
    }

    /// Story text with each lore term linked (its first mention in the passage), as lore://<id>.
    static func linked(_ text: String, lore: [LoreEntry]) -> AttributedString {
        var a = AttributedString(text)
        guard !lore.isEmpty else { return a }
        var taken: [Range<AttributedString.Index>] = []
        var done: Set<UUID> = []
        let names = lore.flatMap { l in l.names.map { (name: $0, id: l.id) } }.sorted { $0.name.count > $1.name.count }
        func edge(_ c: Character?) -> Bool { c.map { !$0.isLetter && !$0.isNumber } ?? true }
        for n in names where !done.contains(n.id) {
            var from = a.startIndex
            while from < a.endIndex,
                  let r = a[from..<a.endIndex].range(of: n.name, options: [.caseInsensitive, .diacriticInsensitive]) {
                let before: Character? = r.lowerBound == a.startIndex ? nil : a.characters[a.characters.index(before: r.lowerBound)]
                let after: Character? = r.upperBound == a.endIndex ? nil : a.characters[r.upperBound]
                if edge(before) && edge(after) && !taken.contains(where: { $0.overlaps(r) }),
                   let url = URL(string: "lore://\(n.id.uuidString)") {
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

    nonisolated static func loreID(_ url: URL) -> UUID? {
        guard url.scheme == "lore", let host = url.host else { return nil }
        return UUID(uuidString: host)
    }
}
