import Foundation

/// The rules behind the tools the DM calls, kept apart from the app so the unit tests can check them.
/// Nothing here saves anything; the tool runner applies the results to the story.
enum DMToolRules {
    /// The result answering one tool call.
    static func result(id: String, _ text: String, error: Bool = false) -> DMToolResult {
        DMToolResult(callID: id, text: text, isError: error)
    }

    /// What the DM is told when a save_table_rules call answers a message from a joined phone.
    static let onlyHostChangesRules = "Only the host can change the table rules, so nothing was saved. If a player asked for a change, carry on with the story and leave the rules to the host, who can change them in the app."

    /// A long saved document replaced by one less than two fifths its size is almost always a partial copy.
    static func looksPartial(old: String, new: String) -> Bool {
        old.count > 2000 && new.count < old.count * 2 / 5
    }

    struct LoreItem: Equatable {
        var term: String
        var description: String
        var aliases: [String]?
        var key: String?
    }

    /// The usable entries of a save_lore call (key lower-cased; checked against the visual guide by the caller).
    static func loreItems(_ input: JSON) -> [LoreItem]? {
        guard let raw = input["entries"]?.arrayValue else { return nil }
        return raw.compactMap { e in
            guard let term = e["term"]?.stringValue?.trimmingCharacters(in: .whitespaces), !term.isEmpty,
                  let text = e["description"]?.stringValue, !text.isEmpty else { return nil }
            let aliases = (e["aliases"]?.arrayValue ?? []).compactMap(\.stringValue).filter { !$0.isEmpty }
            return LoreItem(term: term, description: text, aliases: aliases.isEmpty ? nil : aliases,
                            key: e["key"]?.stringValue?.lowercased())
        }
    }

    /// A save_pronunciations call merged into the list: same term and scope updates, otherwise it's added.
    /// Invented names go to the universe when there is one. Returns nil when `entries` is missing.
    static func mergePronunciations(_ input: JSON, into list: [Pronunciation], inUniverse: Bool) -> (list: [Pronunciation], saved: Int)? {
        guard let raw = input["entries"]?.arrayValue else { return nil }
        var list = list, saved = 0
        for e in raw {
            guard let term = e["term"]?.stringValue?.trimmingCharacters(in: .whitespaces), !term.isEmpty,
                  let sounds = e["sounds_like"]?.stringValue?.trimmingCharacters(in: .whitespaces), !sounds.isEmpty else { continue }
            let ipa = e["ipa"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            var scope = Pronunciation.Scope(rawValue: e["scope"]?.stringValue ?? "") ?? (inUniverse ? .universe : .story)
            if scope == .universe && !inUniverse { scope = .story }
            if let i = list.firstIndex(where: { $0.term == term && $0.where_ == scope }) {
                list[i].sounds = sounds
                if ipa != nil { list[i].ipa = ipa }
            } else {
                list.append(Pronunciation(term: term, sounds: sounds, ipa: ipa, scope: scope))
            }
            saved += 1
        }
        return (list, saved)
    }

    struct PartyUpdate {
        var summary: String
        var changed: Bool              // false: nothing to save (a one-player story)
        var clearDeclarations: Bool    // the mode stopped collecting moves, so this round's declared moves go
    }

    /// The DM's update_party call applied to the party.
    static func applyPartyUpdate(_ input: JSON, to party: inout Party) -> PartyUpdate {
        guard party.isMultiplayer else {
            return PartyUpdate(summary: "This story has one player, so there is no party to update.", changed: false, clearDeclarations: false)
        }
        var done: [String] = [], unknown: [String] = [], clear = false
        func player(_ item: JSON) -> PartyPlayer? {
            guard let n = item["player"]?.stringValue else { return nil }
            if let p = party.find(n) { return p }
            unknown.append(n)
            return nil
        }
        if let m = input["mode"]?.stringValue.flatMap(Party.Mode.init(rawValue:)) {
            party.mode = m
            if !m.collectsMoves { clear = true }
            if !m.isOneShot { party.planSpan = nil }
            done.append("mode \(m.rawValue)")
        }
        if let s = input["table_style"]?.stringValue.flatMap(TableStyle.named) {
            party.style = s
            done.append("table style \(s.label)")
        }
        if let span = input["plan_span"]?.stringValue, !span.isEmpty {
            party.planSpan = span
            done.append("plan covers \(span)")
        }
        for item in input["activities"]?.arrayValue ?? [] {
            guard let p = player(item), let a = item["activity"]?.stringValue else { continue }
            party.update(p.id) { $0.activity = a }
            done.append(a.isEmpty ? "\(p.name) is free" : "\(p.name) is busy")
        }
        if let n = input["spotlight"]?.stringValue {
            if let p = party.find(n) {
                party.spotlightID = p.id
                if p.present { party.activeID = p.id }
                done.append("spotlight on \(p.name)")
            } else { unknown.append(n) }
        }
        if let r = input["reaction_beat"], let proposal = r["proposal"]?.stringValue {
            let ids = (r["players"]?.arrayValue ?? []).compactMap { j -> UUID? in
                guard let n = j.stringValue else { return nil }
                if let p = party.find(n) { return p.id }
                unknown.append(n)
                return nil
            }
            if !ids.isEmpty {
                party.reaction = ReactionBeat(proposal: proposal, players: ids)
                done.append("reaction beat")
            }
        }
        for item in input["held_decisions"]?.arrayValue ?? [] {
            guard let p = player(item), let d = item["decision"]?.stringValue, !d.isEmpty else { continue }
            party.update(p.id) { if !$0.held.contains(d) { $0.held.append(d) } }
            done.append("held a decision for \(p.name)")
        }
        for item in input["resolved_decisions"]?.arrayValue ?? [] {
            guard let p = player(item), let d = item["decision"]?.stringValue?.lowercased() else { continue }
            party.update(p.id) { pl in
                pl.held.removeAll { h in
                    let h = h.lowercased()
                    return h == d || h.contains(d) || d.contains(h)
                }
            }
            done.append("resolved a decision for \(p.name)")
        }
        for item in input["profiles"]?.arrayValue ?? [] {
            guard let p = player(item), let text = item["profile"]?.stringValue, !text.isEmpty else { continue }
            party.update(p.id) { $0.profile = text }
            done.append("profile for \(p.name)")
        }
        for item in input["characters"]?.arrayValue ?? [] {
            guard let p = player(item), let c = item["character"]?.stringValue, !c.isEmpty else { continue }
            party.update(p.id) {
                $0.character = c
                if let k = item["key"]?.stringValue?.lowercased(), !k.isEmpty { $0.characterKey = k }
            }
            done.append("\(p.name) plays \(c)")
        }
        var out = done.isEmpty ? "Nothing changed." : "Updated: " + done.joined(separator: ", ") + "."
        if !unknown.isEmpty {
            out += " No player called \(unknown.joined(separator: ", ")). The players are: \(party.players.map(\.name).joined(separator: ", "))."
        }
        return PartyUpdate(summary: out, changed: true, clearDeclarations: clear)
    }
}
