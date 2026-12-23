import Foundation

// MARK: Ask the DM (read only) and the host's changes

extension GameSession {
    /// Rules for the question-answering DM. It gets only what the players can already read (the story so far,
    /// the story notes without the DM Vault, the visual guide and the world as the asker knows it) and no tools, so it can't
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
        // The world as the asker's character knows it (the host's character when the host asks); never a secret.
        let cards = asker.flatMap { party.player($0) != nil ? worldCards(for: $0) : nil } ?? hostWorldCards
        let looks = self.looks(for: cards)
        if !looks.isEmpty {
            parts.append("# Visual guide\n\n" + looks.map { "- \($0.name) (\($0.kind)): \($0.look)" }.joined(separator: "\n"))
        }
        if !cards.isEmpty {
            parts.append("# Lore glossary\n\n" + cards.map { "- \($0.name): \($0.text)" }.joined(separator: "\n"))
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
        // Session zero's answers are in the story notes' Session zero settings: the transcript is the story itself.
        let transcript = Self.storyEntries(entries).suffix(80).map { e in
            e.role == .dm ? "DM: " + (e.parsed?.body ?? e.text) : "Player: " + e.text
        }
        let heading = sessionZero.isRunning ? "Session zero so far" : "Chapter \(story.chapter) so far"
        parts.append("# \(heading)\n\n" + (transcript.isEmpty ? "(it hasn't started yet)" : transcript.joined(separator: "\n\n")))
        return parts.joined(separator: "\n\n")
    }

    /// Answers a question about the story, or looks up a term for the glossary, without touching the story:
    /// nothing goes into the conversation with the DM, and the turn doesn't move.
    func askDM(_ typed: String, term typedTerm: String? = nil, asker: UUID? = nil) async throws -> String {
        guard !settings.apiKey.isEmpty else { throw DMError(message: "Add your Anthropic API key in Settings first.") }
        let question = TypedText.clean(typed), term = typedTerm.map(TypedText.clean)   // never one of the app's [[notes]]
        let instructions = DMInstructions([
            .init(text: Self.askRules),
            .init(text: askContext(asker: asker), reuse: .minutes),
        ])
        let prompt = term.map {
            "Look up \"\($0)\" for the player's lore glossary. Reply with only 1 to 3 plain sentences on what the player knows about it, in-world, with no preamble. If it isn't in what the player has seen, reply with exactly UNKNOWN."
        } ?? question
        let reply = try await settings.asker.stream(DMRequest(instructions: instructions, messages: [.table(prompt)], maxReply: 1500)) { _ in }
        if reply.stop == .refused { throw DMError(message: "The DM declined that question. Try asking it another way.") }
        let text = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let term else { return text.isEmpty ? "The DM has nothing to add." : text }
        if text.isEmpty || text.uppercased().hasPrefix("UNKNOWN") { return "The story hasn't told you about \(term) yet." }
        keepLookedUp(term: term, text: text, asker: asker)
        return text
    }

    /// A question from a player on their own phone. The answer goes to them alone, in their private messages.
    func answerQuestion(from id: UUID, _ question: String, term: String?) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = term.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)) }
        guard !q.isEmpty || !(t ?? "").isEmpty, party.player(id) != nil else { return }
        if answering.contains(id) { questionsWaiting[id, default: []].append((question, term)); return }     // its turn comes
        answering.insert(id)
        Task { [weak self] in
            guard let self else { return }
            let answer: String
            do { answer = try await self.askDM(q, term: (t ?? "").isEmpty ? nil : t, asker: id) }
            catch { answer = "The DM couldn't answer just now (\(error.localizedDescription)). Try again in a moment." }
            self.answering.remove(id)
            let beat = PrivateBeat(text: answer, read: true, question: t.map { "Look up: \($0)" } ?? q)
            self.keepParty { party in
                party.update(id) { p in
                    p.inbox.append(beat)
                    // Keep the last 20 answers.
                    let asked = p.inbox.filter { $0.question != nil }
                    if asked.count > 20 {
                        let drop = Set(asked.prefix(asked.count - 20).map(\.id))
                        p.inbox.removeAll { drop.contains($0.id) }
                    }
                }
            }
            if var more = self.questionsWaiting.removeValue(forKey: id) {
                let next = more.removeFirst()
                if !more.isEmpty { self.questionsWaiting[id] = more }
                self.answerQuestion(from: id, next.question, term: next.term)
            }
        }
    }

    // MARK: The host's changes

    /// The host, out of game, asks for a change to the story. It goes to the DM with the next turn.
    /// `typed`: a person's own words, which an undo doesn't lose.
    func addHostNote(_ text: String, typed: Bool = false) {
        let t = TypedText.clean(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        hostNotes.append(t)
        if typed {
            // Those on their way to the DM stay known too: they wait again if the turn fails.
            let going = pendingPoint?.point.typedNotes ?? []
            typedNotes = typedNotes.filter { hostNotes.contains($0) || going.contains($0) } + [t]
        }
        store.saveHostNotes(hostNotes, for: story)
    }

    func removeHostNote(_ text: String) {
        hostNotes.removeAll { $0 == text }
        store.saveHostNotes(hostNotes, for: story)
    }
}
