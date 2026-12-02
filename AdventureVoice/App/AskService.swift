import CoreGraphics
import Foundation
import SwiftUI

// MARK: Ask the DM (read only) and the lore glossary

extension GameSession {
    /// Rules for the question-answering DM. It gets only what the players can already read (the story so far,
    /// the story notes without the DM Vault, the visual guide and the glossary) and no tools, so it can't
    /// give away secrets it doesn't have, and can't change anything.
    static let askRules = """
    You answer out-of-game questions about a story for one of its players, inside the Adventure Together app. You are read only: nothing you say changes the story or goes into it.
    - Answer only from what the player has seen, listed below: the story notes, the universe notes, the visual guide, the lore glossary, their own private messages if any, and the story so far. Treat that as everything that exists.
    - Never guess, hint at or invent secrets, twists, hidden motives, what is coming, or anything the story hasn't shown. If the answer isn't there, say kindly that they haven't learned that yet, and if it helps, how their character might find out in the story (asking someone, looking around), without hinting at the answer.
    - Recaps, who someone is, a clue they saw, what an option means, how the rules, the table or the app work: all fine.
    - If they ask to change the story or what happens in it, say you can't from here: their character can try it in the story, and for the shape of the story itself they can ask the host, who can suggest changes from this screen.
    - Be brief: 1 to 4 plain sentences, no markdown, no lists, written to be read aloud. Speak to the player as the DM, out of game.
    - Stay within the content settings in the story notes.
    """

    /// Everything the player can see, as one block (cached, so follow-up questions cost little).
    func askContext(asker: UUID?) -> String {
        var parts: [String] = []
        let notes = StoryStore.playerView(of: store.bible(for: story)).trimmingCharacters(in: .whitespacesAndNewlines)
        parts.append("# Story notes\n\n" + (notes.isEmpty ? "(none yet)" : notes))
        if let universe = store.universeContext(for: story) {
            parts.append("# Universe notes\n\n" + StoryStore.playerView(of: universe))
        }
        if !visualGuide.entries.isEmpty {
            parts.append("# Visual guide\n\n" + visualGuide.entries.map { "- \($0.name) (\($0.kind)): \($0.look)" }.joined(separator: "\n"))
        }
        if !lore.isEmpty {
            parts.append("# Lore glossary\n\n" + lore.map { "- \($0.term): \($0.description)" }.joined(separator: "\n"))
        }
        if let id = asker, let p = party.player(id) {
            let mine = p.inbox.filter { $0.question == nil }.suffix(12)
            if !mine.isEmpty {
                parts.append("# Private messages only \(p.name) has seen\n\n" + mine.map { "- " + $0.text }.joined(separator: "\n"))
            }
            parts.append("# Who is asking\n\n\(p.label), a player at the table.")
        } else if party.isMultiplayer {
            parts.append("# Who is asking\n\nThe host of the game.")
        }
        let transcript = entries.suffix(80).map { e in
            e.role == .dm ? "DM: " + (e.parsed?.body ?? e.text) : "Player: " + e.text
        }
        parts.append("# Chapter \(story.chapter) so far\n\n" + (transcript.isEmpty ? "(it hasn't started yet)" : transcript.joined(separator: "\n\n")))
        return parts.joined(separator: "\n\n")
    }

    /// Answers a question about the story, or looks up a term for the glossary, without touching the story:
    /// nothing goes into the conversation with the DM, and the turn doesn't move.
    func askDM(_ question: String, term: String? = nil, asker: UUID? = nil) async throws -> String {
        guard !settings.apiKey.isEmpty else { throw DMError(message: "Add your Anthropic API key in Settings first.") }
        let system: JSON = [
            ["type": "text", "text": .string(Self.askRules)],
            ["type": "text", "text": .string(askContext(asker: asker)), "cache_control": ["type": "ephemeral"]],
        ]
        let prompt = term.map {
            "Look up \"\($0)\" for the player's lore glossary. Reply with only 1 to 3 plain sentences on what the player knows about it, in-world, with no preamble. If it isn't in what the player has seen, reply with exactly UNKNOWN."
        } ?? question
        let messages: [JSON] = [["role": "user", "content": .string(prompt)]]
        let reply = try await settings.askClient.stream(system: system, messages: messages, tools: [], maxTokens: 1500) { _ in }
        if reply.stopReason == "refusal" { throw DMError(message: "The DM declined that question. Try asking it another way.") }
        let text = reply.content.filter { $0["type"]?.stringValue == "text" }
            .compactMap { $0["text"]?.stringValue }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let term else { return text.isEmpty ? "The DM has nothing to add." : text }
        if text.isEmpty || text.uppercased().hasPrefix("UNKNOWN") { return "The story hasn't told you about \(term) yet." }
        keepLore(term: term, description: text)
        return text
    }

    /// A question from a player on their own phone. The answer goes to them alone, in their private messages.
    func answerQuestion(from id: UUID, _ question: String, term: String?) {
        let q = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        let t = term.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)) }
        guard !q.isEmpty || !(t ?? "").isEmpty, party.player(id) != nil, !answering.contains(id) else { return }
        answering.insert(id)
        Task { [weak self] in
            guard let self else { return }
            let answer: String
            do { answer = try await self.askDM(q, term: (t ?? "").isEmpty ? nil : t, asker: id) }
            catch { answer = "The DM couldn't answer just now (\(error.localizedDescription)). Try again in a moment." }
            self.answering.remove(id)
            self.party.update(id) { p in
                p.inbox.append(PrivateBeat(text: answer, read: true, question: t.map { "Look up: \($0)" } ?? q))
                // Keep the last 20 answers.
                let asked = p.inbox.filter { $0.question != nil }
                if asked.count > 20 {
                    let drop = Set(asked.prefix(asked.count - 20).map(\.id))
                    p.inbox.removeAll { drop.contains($0.id) }
                }
            }
            self.saveParty()
            self.alertAway([id], .answer)
        }
    }

    // MARK: The host's changes

    /// The host, out of game, asks for a change to the story. It goes to the DM with the next turn.
    func addHostNote(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        hostNotes.append(t)
        store.saveHostNotes(hostNotes, for: story)
    }

    func removeHostNote(_ text: String) {
        hostNotes.removeAll { $0 == text }
        store.saveHostNotes(hostNotes, for: story)
    }

    // MARK: Lore

    func keepLore(term: String, description: String, aliases: [String]? = nil, key: String? = nil) {
        if let i = lore.firstIndex(where: { $0.term.caseInsensitiveCompare(term) == .orderedSame }) {
            lore[i].description = description
            if let aliases { lore[i].aliases = aliases }
            if let key { lore[i].key = key }
            lore[i].updated = Date()
        } else {
            lore.append(LoreEntry(term: term, aliases: aliases, description: description, key: key))
        }
        store.saveLore(lore, for: story)
    }

    func removeLore(_ id: UUID) {
        if let file = lore.first(where: { $0.id == id })?.picture {
            try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
        }
        lore.removeAll { $0.id == id }
        store.saveLore(lore, for: story)
    }

    /// The picture for a lore entry: its own painted one, else its visual guide entry's reference picture.
    func lorePictureURL(_ l: LoreEntry) -> URL? {
        let file = l.picture ?? l.key.flatMap { visualGuide.entry($0)?.referenceImage }
        return file.map { store.imageURL($0, story: story) }
    }

    var canPaintLore: Bool { settings.backendKind.isAutomatic && settings.backend != nil }
    var lorePainting: Set<UUID> { Set(artJobs.compactMap(\.lore)) }

    func paintLore(_ id: UUID) {
        guard canPaintLore, let l = lore.first(where: { $0.id == id }), !lorePainting.contains(id) else { return }
        var job = PendingArt(scene: l.term)
        job.lore = id
        addArt(job)
    }

    func lorePrompt(_ l: LoreEntry) -> ImagePrompt {
        var prompt = ImagePrompt(scene: "\(l.term): \(l.description) No text, letters or signs.", style: visualGuide.style,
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
