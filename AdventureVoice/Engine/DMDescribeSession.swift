import Foundation

// "Let the DM describe it" (the rules are in Core/DMDescribeRules.swift). Only the host's phone has the API key,
// and only the host edits looks, so this runs there. The writer is the asking model (Ask the DM's), which reads
// what the whole table can see and nothing secret. What it writes is a suggestion in the editor: the player
// edits it, asks again or saves it, and saving goes through the usual description tips.
extension GameSession {
    /// What the writer reads with every request: only what the table can see (never the DM Vault or a secret).
    func describeContext() -> String {
        var parts: [String] = []
        if !visualGuide.style.isEmpty { parts.append("# Art style\n\n" + visualGuide.style) }
        let notes = StoryStore.playerView(of: store.bible(for: story)).trimmingCharacters(in: .whitespacesAndNewlines)
        parts.append("# Story notes\n\n" + (notes.isEmpty ? "(none yet)" : String(notes.prefix(9000))))
        if let universe = store.universeContext(for: story) {
            parts.append("# Universe notes\n\n" + String(StoryStore.playerView(of: universe).prefix(4000)))
        }
        let known = worldCards(for: nil)
        let cards = known.filter { !$0.text.isEmpty }.prefix(60)
        if !cards.isEmpty { parts.append("# Lore the table knows\n\n" + cards.map { "- \($0.name): \($0.text)" }.joined(separator: "\n")) }
        let looks = self.looks(for: known).filter { !$0.look.isEmpty }.prefix(40).map { e -> String in
            let what = e.kind == KindRules.kind ? "a made-up people" : e.kind == SharedDesignRules.kind ? "a shared design" : e.kind
            let kind = visualGuide.kind(of: e).map { ", one of the \($0.name)" } ?? ""
            return "- \(e.name) (\(what)\(kind)): \(String(e.look.prefix(240)))"
        }
        if !looks.isEmpty { parts.append("# Looks already in the visual guide\n\n" + looks.joined(separator: "\n")) }
        return parts.joined(separator: "\n\n")
    }

    private func describeInstructions() -> DMInstructions {
        DMInstructions([.init(text: DMDescribe.writerRules), .init(text: describeContext(), reuse: .minutes)])
    }

    /// One look written by the DM, or nil (no key, offline, refused, empty). `key` is the entry's when it has one
    /// (a new design doesn't yet); `tried` holds suggestions the player asked to replace.
    func describeLook(name: String, kind: String, form: String?, current: String, tried: [String] = []) async -> String? {
        guard !settings.apiKey.isEmpty else { return nil }
        let prompt = DMDescribe.request(name: name, kind: kind, form: form, current: current, tried: tried)
        let ask = DMRequest(instructions: describeInstructions(), messages: [.table(prompt)], maxReply: 800)
        guard let reply = try? await settings.asker.stream(ask, onText: { _ in }), reply.stop != .refused else { return nil }
        let look = DMDescribe.clean(reply.text)
        return look.isEmpty ? nil : look
    }

    /// The looks "Describe the empty looks" would write: every empty or thin one, kinds and designs first (other
    /// looks build on them), at most a batch.
    var thinLooks: [VisualEntry] {
        let thin = visualGuide.entries.filter { DMDescribe.isThin($0.look) }
        let first = thin.filter { $0.kind == KindRules.kind || $0.kind == SharedDesignRules.kind }
        return Array((first + thin.filter { $0.kind != KindRules.kind && $0.kind != SharedDesignRules.kind }).prefix(DMDescribe.batchLimit))
    }

    /// Writes every empty or thin look in one request and keeps them, like a player's fix for the whole story.
    /// The quick description checks run on each, and any with hints are marked in Looks.
    func describeEmptyLooks() {
        let targets = thinLooks
        guard !describingLooks, !targets.isEmpty else { return }
        guard !settings.apiKey.isEmpty else { tell("Add your Anthropic API key in Settings first.", opens: .settings); return }
        describingLooks = true
        let items = targets.map { DMDescribe.Item(key: $0.key, name: $0.name, kind: $0.kind, form: $0.form, current: $0.look) }
        let ask = DMRequest(instructions: describeInstructions(), messages: [.table(DMDescribe.batchRequest(items))],
                            maxReply: 300 + 160 * items.count)
        let asker = settings.asker
        Task {
            let reply = try? await asker.stream(ask, onText: { _ in })
            describingLooks = false
            guard let reply, reply.stop != .refused else {
                notice = "The DM couldn't write the looks just now. Try again in a moment."
                return
            }
            let looks = DMDescribe.parseBatch(reply.text, keys: items.map(\.key), cutOff: reply.stop == .cutOff)
            for item in items {
                guard let look = looks[item.key] else { continue }
                reimagineLook(key: item.key, to: look, asked: true, offerRedraw: false)
                let quick = DescriptionCheck.quick(look, field: .look(kind: item.kind))
                lookTips[item.key] = quick.isEmpty ? nil : DescriptionCheck.Checked(text: look, review: DescriptionCheck.Review(tips: quick))
            }
            notice = looks.isEmpty ? "The DM couldn't write the looks just now. Try again in a moment."
                : "The DM wrote \(looks.count) look\(looks.count == 1 ? "" : "s"). Tap one to change it or ask again."
                    + (reply.stop == .cutOff && looks.count < items.count ? " The last one ran out of room: ask again for it." : "")
        }
    }

    // MARK: World entries

    /// The note that asks the DM to describe a world entry.
    func describeNote(_ id: String) -> String? {
        world.entry(id).map { DMDescribe.worldNote(name: $0.name, id: $0.id) }
    }

    /// The host asked the DM to describe this entry, and it hasn't gone yet.
    func describeAsked(_ id: String) -> Bool { describeNote(id).map(hostNotes.contains) ?? false }

    /// Asks the DM to describe a world entry nothing is known about yet. It goes with the next turn, batched with
    /// the host's other changes (Apply now sends them at once).
    func askDMToDescribe(_ id: String) {
        guard let note = describeNote(id), !hostNotes.contains(note) else { return }
        addHostNote(note)
    }
}
