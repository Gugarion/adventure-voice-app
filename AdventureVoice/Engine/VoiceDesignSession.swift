import Foundation

/// A character whose own voice is still to be made, as the voice designer gets it.
struct VoiceToDesign: Equatable {
    var key: String
    /// The voice's id once it's made; the character's profile already names it.
    var id: UUID
    var name: String
    var description: String
    var facts: AdultLooks.Facts
    /// 0 for the first try. Each try sounds different.
    var attempt: Int
}

/// A voice the player asked for by hand. Whoever has a voice keeps it until the new one is there.
struct VoiceRequest: Equatable {
    var key: String
    var id: UUID
    var replaces: VoiceProfile?
    var tries = 0
}

extension StoryStore {
    /// Which of these voices any story or universe still names: its characters, its narrator, what Undo would put
    /// back, and files set aside as unreadable. Nil when a file can't be read, so nothing is deleted then.
    func voicesNamed(among ids: Set<String>) -> Set<String>? {
        let fm = FileManager.default
        var named = Set<String>()
        func look(in folder: URL, for names: [String]) throws {
            for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            where names.contains(where: { file.lastPathComponent.hasPrefix($0) }) {
                let text = String(decoding: try Data(contentsOf: file), as: UTF8.self).uppercased()
                named.formUnion(ids.filter { text.contains($0.uppercased()) })
            }
        }
        func folders(_ parent: URL) throws -> [URL] {
            try fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isDirectoryKey])
                .filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }
        }
        do {
            for story in try folders(root) { try look(in: story, for: ["voices.json", "meta.json", "planting-undo.json"]) }
            for universe in try folders(universeRoot) {
                for seed in try folders(universe) where seed.lastPathComponent == "seed" { try look(in: seed, for: ["voices.json"]) }
            }
        } catch { return nil }
        return named
    }
}

// Designed voices for this story's characters: whose turn it is, and what comes of it. The device makes them
// between turns (App/SessionOnPhone.swift, Voice/NeuralTTS.swift).
extension GameSession {
    /// After this many voices that came out wrong, the app stops trying and leaves it to the player.
    static let designTries = 3

    /// Whether enough is known of the character to make a voice from.
    func canDesignVoice(_ key: String) -> Bool { designText(key) != nil }

    /// What the voice designer is told of a character. Nil while nothing is known.
    func designText(_ key: String) -> String? {
        let entry = visualGuide.entry(key)
        return VoiceCasting.designText(voice: entry?.voice ?? "", look: entry?.look ?? "")
    }

    /// The player wants voices made for these characters, now if nothing else is going on, else after the turn.
    func designVoices(_ keys: [String]) {
        for key in keys where canDesignVoice(key) {
            voiceRequests.removeAll { $0.key == key }
            var now = voices[key]
            if now?.isWaiting == true, now?.tries != nil {       // a new start for one that came out wrong
                now?.tries = nil
                setVoice(now!, for: key)
            }
            let id = now?.isWaiting == true ? now.flatMap { UUID(uuidString: $0.voice) } : nil
            voiceRequests.append(VoiceRequest(key: key, id: id ?? UUID(), replaces: now))
        }
        makeVoicesIfIdle()
    }

    /// The player pressed Stop. Characters without a voice still get theirs, later.
    func stopDesigningVoices() {
        voiceRequests = []
        platform.stopMakingVoices()
    }

    func makeVoicesIfIdle() {
        if phase == .idle { platform.makeVoices() }
    }

    /// The next character to make a voice for: the player's requests first. Someone of whom nothing is known waits.
    func nextVoiceToDesign() -> VoiceToDesign? {
        guard !closed else { return nil }
        voiceRequests.removeAll { !isWanted($0) }
        if let r = voiceRequests.first(where: { canDesignVoice($0.key) }) { return voiceToDesign(r.key, id: r.id, attempt: r.tries) }
        for (key, profile) in voices.sorted(by: { $0.key < $1.key }) where profile.isWaiting && (profile.tries ?? 0) < Self.designTries {
            if let id = UUID(uuidString: profile.voice), let v = voiceToDesign(key, id: id, attempt: profile.tries ?? 0) { return v }
        }
        return nil
    }

    private func voiceToDesign(_ key: String, id: UUID, attempt: Int) -> VoiceToDesign? {
        guard let text = designText(key) else { return nil }
        let entry = visualGuide.entry(key)
        return VoiceToDesign(key: key, id: id, name: speakers.first { $0.key == key }?.name ?? Speaker.unnamed, description: text,
                             facts: AdultLooks.facts(look: entry?.look ?? "", voice: entry?.voice), attempt: attempt)
    }

    /// A request ends when the player picks another voice for them meanwhile.
    private func isWanted(_ r: VoiceRequest) -> Bool {
        voices[r.key]?.engine == r.replaces?.engine && voices[r.key]?.voice == r.replaces?.voice
    }

    /// Whether the character still waits for this very voice: the player may have picked another meanwhile.
    func stillNeeds(_ v: VoiceToDesign) -> Bool {
        guard !closed else { return false }
        if let r = voiceRequests.first(where: { $0.id == v.id }) { return isWanted(r) }
        return voices[v.key]?.isWaiting == true && voices[v.key]?.voice == v.id.uuidString
    }

    /// The voice is saved on this device: the character speaks in it from now on.
    func voiceMade(_ v: VoiceToDesign) {
        guard stillNeeds(v) else { return }
        voiceRequests.removeAll { $0.id == v.id }
        setVoice(VoiceProfile(engine: .custom, voice: v.id.uuidString), for: v.key)
        if v.name != Speaker.unnamed { notice = "\(v.name) has a voice now." }
    }

    /// It came out wrong and wasn't kept. For a character without a voice it's counted with the story, so closing
    /// the app doesn't start the count again.
    func voiceCameOutWrong(_ v: VoiceToDesign) {
        guard stillNeeds(v) else { return }
        let tries = v.attempt + 1
        if let i = voiceRequests.firstIndex(where: { $0.id == v.id }) {
            voiceRequests[i].tries = tries
            if tries >= Self.designTries { voiceRequests.remove(at: i) }
        }
        if var profile = voices[v.key], profile.isWaiting {
            profile.tries = tries
            setVoice(profile, for: v.key)
        }
        if tries >= Self.designTries {
            let whose = v.name == Speaker.unnamed ? "A character's" : "\(v.name)'s"
            notice = "\(whose) voice didn't come out right. Under Voices you can design one or pick another."
        }
    }

    /// A few words on where a character's voice stands while they wait for it. `ready`: the designer is on this device.
    func waitingVoice(_ key: String, ready: Bool) -> String? {
        guard let profile = voices[key], profile.isWaiting else { return nil }
        if voiceBeingMade == key { return "Making the voice now" }
        if (profile.tries ?? 0) >= Self.designTries { return "The voice didn't come out right" }
        if !canDesignVoice(key) { return "Gets a voice once the story says more about them" }
        return ready ? "Voice is being made" : "Waiting for the voice designer"
    }
}
