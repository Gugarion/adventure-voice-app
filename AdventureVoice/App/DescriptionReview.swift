import Foundation

// Description tips: when the host saves a look, a kind, the art style or a change to the story, the asking model
// (Haiku unless changed in Settings) reads it with the story around it and suggests what might go wrong, with a
// rewrite to use or ignore (DescriptionCheck has the rules). Only the host's phone has the API key; joined
// phones get the quick checks. Advice only: if the reviewer is slow, offline or has no key, the quick checks
// stand in, and nothing waits longer than `reviewSeconds`.
extension GameSession {
    /// The longest a save waits for the reviewer.
    static let reviewSeconds: UInt64 = 15

    /// Tips on one piece of writing. `key` is the visual guide entry it belongs to, if any.
    func reviewDescription(_ text: String, field: DescriptionCheck.Field, key: String? = nil) async -> DescriptionCheck.Review {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let quick = DescriptionCheck.quick(t, field: field)
        guard !t.isEmpty, !settings.apiKey.isEmpty else { return DescriptionCheck.Review(tips: quick) }
        let request = DescriptionCheck.request(t, field: field, name: key.flatMap { visualGuide.entry($0)?.name },
                                               quick: quick, context: reviewContext(field: field, key: key))
        let system: JSON = [["type": "text", "text": .string(DescriptionCheck.reviewerRules)]]
        let messages: [JSON] = [["role": "user", "content": .string(request)]]
        let client = settings.askClient
        let call = Task { try await client.stream(system: system, messages: messages, tools: [], maxTokens: 1500) { _ in } }
        let timer = Task {
            try await Task.sleep(nanoseconds: Self.reviewSeconds * 1_000_000_000)
            call.cancel()
        }
        defer { timer.cancel() }
        guard let reply = try? await call.value, reply.stopReason != "refusal" else { return DescriptionCheck.Review(tips: quick) }
        let answer = reply.content.filter { $0["type"]?.stringValue == "text" }.compactMap { $0["text"]?.stringValue }.joined()
        return DescriptionCheck.parse(answer, original: t, field: field, quick: quick)
    }

    /// What the reviewer reads alongside the writing: the style, the kind it belongs to, the other looks, and
    /// for the style or a story change, the story notes the players can see (never the DM Vault).
    func reviewContext(field: DescriptionCheck.Field, key: String?) -> String {
        var parts: [String] = []
        if field != .style, !visualGuide.style.isEmpty { parts.append("Art style: " + visualGuide.style) }
        if let e = key.flatMap({ visualGuide.entry($0) }), let k = visualGuide.kind(of: e), !k.look.isEmpty {
            parts.append("They are one of the \(k.name), who all look like this: \(k.look)")
        }
        if let e = key.flatMap({ visualGuide.entry($0) }) {
            let shown = visualGuide.designUses(e).filter { !$0.design.look.isEmpty }
                .map { "- \($0.design.name)\($0.on.map { " (on: \($0))" } ?? ""): \($0.design.look)" }
            if !shown.isEmpty { parts.append("Shared designs added after this look in every picture:\n" + shown.joined(separator: "\n")) }
        }
        let others = visualGuide.entries.filter { $0.key != key && !$0.look.isEmpty }.prefix(30)
            .map { "- \($0.name) (\($0.kind == KindRules.kind ? "a made-up people" : $0.kind == SharedDesignRules.kind ? "a shared design" : $0.kind)): \(String($0.look.prefix(240)))" }
        if !others.isEmpty { parts.append("Other looks in the story:\n" + others.joined(separator: "\n")) }
        if field == .style || field == .storyChange {
            let notes = StoryStore.playerView(of: store.bible(for: story)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !notes.isEmpty { parts.append("Story notes (what the players have seen):\n" + String(notes.prefix(9000))) }
        }
        if field == .storyChange {
            let recent = entries.suffix(6).map { e in
                (e.role == .dm ? "DM: " : "Player: ") + String((e.role == .dm ? (e.parsed?.body ?? e.text) : e.text).prefix(600))
            }
            if !recent.isEmpty { parts.append("The story just now:\n" + recent.joined(separator: "\n")) }
        }
        return parts.joined(separator: "\n\n")
    }

    /// "Check every look": the art style and every look are reviewed together, and the ones with tips are marked
    /// in Looks until they're changed or the tips are dismissed.
    func checkAllLooks() {
        guard !checkingLooks else { return }
        checkingLooks = true
        var targets: [(key: String, text: String, field: DescriptionCheck.Field, entry: String?)] = []
        if !visualGuide.style.isEmpty { targets.append((key: DescriptionCheck.styleKey, text: visualGuide.style, field: DescriptionCheck.Field.style, entry: nil)) }
        for e in visualGuide.entries.prefix(40) where !e.look.isEmpty {
            targets.append((key: e.key, text: e.look, field: DescriptionCheck.Field.look(kind: e.kind), entry: e.key))
        }
        Task {
            // All at once: each waits on the network, so they overlap.
            let jobs = targets.map { t in
                Task { (t.key, t.text, await self.reviewDescription(t.text, field: t.field, key: t.entry)) }
            }
            var found: [String: DescriptionCheck.Checked] = [:]
            for job in jobs {
                let (key, text, review) = await job.value
                if !review.isEmpty { found[key] = DescriptionCheck.Checked(text: text, review: review) }
            }
            lookTips = found
            checkingLooks = false
            notice = found.isEmpty ? "Every look reads well for the painter."
                : "\(found.count) look\(found.count == 1 ? " has" : "s have") tips. They're marked in Looks."
        }
    }

    /// Tips from "Check every look" that still apply to what's written now.
    func lookTip(_ key: String) -> DescriptionCheck.Review? {
        guard let c = lookTips[key] else { return nil }
        let current = key == DescriptionCheck.styleKey ? visualGuide.style : visualGuide.entry(key)?.look ?? ""
        return c.applies(to: current) ? c.review : nil
    }
}
