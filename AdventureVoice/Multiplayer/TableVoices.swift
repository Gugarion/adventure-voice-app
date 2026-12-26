import AVFoundation
import Foundation

enum TableVoices {
    private static let fm = FileManager.default

    // MARK: Host side

    static func clip(_ id: String) -> TableVoiceClip? {
        guard let v = CustomVoices.voice(id), let uuid = UUID(uuidString: id), let audio = CustomVoices.load(uuid),
              let data = compressed(audio) else { return nil }
        return TableVoiceClip(voice: v.untied, audio: data)
    }

    /// The clip as AAC (small), trying lower bit rates if the encoder refuses one, else as 16-bit WAV.
    private static func compressed(_ a: TTSHost.Audio) -> Data? {
        guard !a.samples.isEmpty,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(a.sampleRate), channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(a.samples.count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(a.samples.count)
        a.samples.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { buffer.floatChannelData![0].update(from: base, count: a.samples.count) }
        }
        for rate in [96_000, 64_000, 48_000] {
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Double(a.sampleRate),
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: rate,
            ]
            if let data = write(buffer, settings: settings, ext: "m4a"), !data.isEmpty { return data }
        }
        let pcm: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Double(a.sampleRate), AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        return write(buffer, settings: pcm, ext: "wav")
    }

    private static func write(_ buffer: AVAudioPCMBuffer, settings: [String: Any], ext: String) -> Data? {
        let url = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
        defer { try? fm.removeItem(at: url) }
        do {
            // The file is finished when it goes out of scope, so it's written in its own block.
            let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        } catch {
            return nil
        }
        return try? Data(contentsOf: url)
    }

    // MARK: Joined phones

    /// Voices from a table are kept only for that table: hidden from this phone's My voices, and deleted
    /// when the player leaves.
    static func has(_ id: String) -> Bool { CustomVoices.voice(id) != nil }

    static func keep(_ c: TableVoiceClip, story: UUID) {
        let id = c.voice.id.uuidString
        guard !has(id) else { return }
        let wav = c.audio.prefix(4) == Data("RIFF".utf8)       // sent uncompressed when the phone couldn't make AAC
        let url = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + (wav ? ".wav" : ".m4a"))
        defer { try? fm.removeItem(at: url) }
        guard (try? c.audio.write(to: url)) != nil, let a = try? CustomVoices.readMono(url, maxSeconds: 30) else { return }
        var v = c.voice
        v.kind = .anchor              // hidden from the voice library
        v.fromTable = true            // left out of backups, and deleted when this phone leaves or restarts
        guard (try? CustomVoices.save(v, samples: a.samples, sampleRate: a.sampleRate)) != nil else { return }
        UserDefaults.standard.set(owned(story) + [id], forKey: ownedKey(story))
    }

    static func forget(_ story: UUID) {
        for id in owned(story) { if let u = UUID(uuidString: id) { CustomVoices.delete(u) } }
        UserDefaults.standard.removeObject(forKey: ownedKey(story))
    }

    /// Deletes every host's voice kept on this phone: when it stops playing at a table, and at launch in case
    /// the app closed while at one.
    static func purgeLeftovers() {
        let d = UserDefaults.standard
        for (key, value) in d.dictionaryRepresentation() where key.hasPrefix("table.voices.") {
            for id in (value as? [String]) ?? [] { if let u = UUID(uuidString: id) { CustomVoices.delete(u) } }
            d.removeObject(forKey: key)
        }
        let dirs = (try? fm.contentsOfDirectory(at: CustomVoices.root, includingPropertiesForKeys: nil)) ?? []
        for dir in dirs {
            guard let u = UUID(uuidString: dir.lastPathComponent), CustomVoices.voice(u.uuidString)?.fromTable == true else { continue }
            CustomVoices.delete(u)
        }
    }

    /// Whether a voice folder holds a host's voice kept for a table (left out of backups).
    static func isTableCopy(_ folder: URL) -> Bool {
        guard let u = UUID(uuidString: folder.lastPathComponent) else { return false }
        return CustomVoices.voice(u.uuidString)?.fromTable == true
    }

    private static func ownedKey(_ story: UUID) -> String { "table.voices.\(story.uuidString)" }
    private static func owned(_ story: UUID) -> [String] { UserDefaults.standard.stringArray(forKey: ownedKey(story)) ?? [] }

    static func overrides(_ story: UUID) -> VoiceOverrides {
        guard let d = UserDefaults.standard.data(forKey: "table.voiceOverrides.\(story.uuidString)") else { return VoiceOverrides() }
        return (try? JSONDecoder().decode(VoiceOverrides.self, from: d)) ?? VoiceOverrides()
    }

    /// Every voice this phone's player picked for someone at any table.
    static func pickedVoices() -> Set<String> {
        let all = UserDefaults.standard.dictionaryRepresentation().filter { $0.key.hasPrefix("table.voiceOverrides.") }
        let kept = all.values.compactMap { ($0 as? Data).flatMap { try? JSONDecoder().decode(VoiceOverrides.self, from: $0) } }
        return Set(kept.flatMap(\.voiceIDs))
    }

    static func saveOverrides(_ o: VoiceOverrides, story: UUID) {
        UserDefaults.standard.set(o.isEmpty ? nil : try? JSONEncoder().encode(o), forKey: "table.voiceOverrides.\(story.uuidString)")
    }

    /// "Read the story aloud" on a joined phone.
    static var readAloud: Bool {
        get { UserDefaults.standard.object(forKey: "table.readAloud") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "table.readAloud") }
    }
}

// MARK: Host

extension GameSession {
    /// A Qwen3 voice the host's phone speaks through its locked clip goes to other phones as that clip,
    /// so it sounds the same there.
    static func shareable(_ p: VoiceProfile) -> VoiceProfile {
        guard p.engine == .qwen3, VoiceAnchors.enabled, VoiceAnchors.exists(p) else { return p.forTable }
        return VoiceProfile(engine: .custom, voice: VoiceAnchors.id(p).uuidString, speed: p.speed, pitch: p.pitch)
    }

    func makeTableVoices(narrator hostNarrator: VoiceProfile) -> TableVoiceSet {
        var chars: [String: VoiceProfile] = [:], names: [String: String] = [:]
        for (key, p) in voices {
            chars[key] = Self.shareable(p)
            names[key] = visualGuide.entry(key)?.name ?? key
        }
        var narrator = Self.shareable(hostNarrator)
        // A recorded voice the host hasn't chosen to share stays on this phone; other phones skip those lines.
        func allowed(_ p: VoiceProfile) -> VoiceProfile {
            guard p.engine == .custom, let v = CustomVoices.voice(p.voice), !v.shareable else { return p }
            return VoiceProfile(engine: .apple, voice: "")
        }
        narrator = allowed(narrator)
        chars = chars.mapValues(allowed)
        let clips = Set(([narrator] + Array(chars.values)).filter { $0.engine == .custom }.map(\.voice))
            .filter { TableVoices.has($0) }
        return TableVoiceSet(locked: party.voicesLocked, narrator: narrator, characters: chars, names: names, clips: clips.sorted())
    }

    /// The voices one reader gets: none of a character their cards leave out (the voice list would name them), unless
    /// the story has let that character speak. Then the voice goes, so their lines sound, without the name, and under
    /// an alias unless `speakers` (the ones the text names to every phone) has them. Every
    /// clip is listed from the start (an id says nothing), so it's on the phone before the first line that needs it;
    /// only one that says a hidden character's name waits until they speak.
    func tableVoices(for cards: [WorldCard], told: [String], withheld: Set<String>, speakers: [String: String]) -> TableVoiceSet {
        var set = tableVoices, naming = Set<String>()
        let looks = Set(self.looks(shown: Set(cards.map(\.id)), withheld: withheld).map(\.key))
        let hidden = Set(world.entries.filter { $0.kind != .design && !$0.isLookUp }.map(\.id)).subtracting(cards.map(\.id))
        let listed = Array(set.characters.keys)
        let heard = Set(listed.filter { Self.hasSpoken($0, in: told) })
        set.addAliases(for: heard.filter { speakers[$0.lowercased()] == nil }, story: story.id)
        for key in listed {
            let known = visualGuide.entry(key) != nil ? looks.contains(key)
                : !hidden.contains(key) && !withheld.contains(WorldRules.fold(key.replacingOccurrences(of: "-", with: " ")))
            guard !known else { continue }
            let name = set.names[key] ?? key
            set.names[key] = nil
            if heard.contains(key), speakers[key.lowercased()] != nil { continue }      // the text has this key
            guard let voice = set.characters.removeValue(forKey: key), !heard.contains(key) else { continue }
            if let clip = CustomVoices.voice(voice.voice),
               withheld.union([name]).contains(where: { WorldRules.says(clip.transcript, $0) }) {
                naming.insert(voice.voice)
            }
        }
        if !naming.isEmpty {
            let used = Set(([set.narrator] + Array(set.characters.values)).map(\.voice))
            set.clips.removeAll { naming.contains($0) && !used.contains($0) }
        }
        return set
    }

    /// How to say names, for one reader: none of a name their cards leave out, unless the story has used it.
    func tablePronunciations(told: [String], withheld: Set<String>) -> [Pronunciation]? {
        let list = Pronunciation.effective(pronunciations, ours: universePronunciations).filter { p in
            !WorldRules.givesAway(p.term, withheld) || told.contains { $0.range(of: p.term, options: .caseInsensitive) != nil }
        }
        return list.isEmpty ? nil : list
    }

    /// A voice clip for a joined phone, only when this table's voices use it.
    func tableVoiceClip(_ id: String) -> TableVoiceClip? {
        guard tableVoices.clips.contains(id), let v = CustomVoices.voice(id), v.shareable, let c = TableVoices.clip(id) else { return nil }
        var sent = c
        sent.voice.shareWithTable = nil         // the owner's choice isn't the guest's to pass on
        sent.voice.name = "Table voice"         // whose voice it is comes with the voice list, once this player may know
        sent.voice.description = ""
        return sent
    }

    func setVoicesLocked(_ locked: Bool) {
        updateParty { $0.voicesLocked = locked }
    }
}

// MARK: Joined phones

extension TableGuest {
    /// The host's voices this phone doesn't have yet.
    var missingVoices: [String] {
        (state?.voices?.clips ?? []).filter { !TableVoices.has($0) }
    }

    /// How many of the host's voices this phone has, of how many, and how many couldn't be sent at all.
    var voiceProgress: (have: Int, total: Int, failed: Int) {
        let total = state?.voices?.clips.count ?? 0
        let missing = missingVoices
        return (total - missing.count, total, missing.filter { voiceTries.gaveUp($0) }.count)
    }

    func keepVoice(_ c: TableVoiceClip) {
        guard let story = state?.storyID, state?.voices?.clips.contains(c.voice.id.uuidString) == true else { return }
        TableVoices.keep(c, story: story)
        if TableVoices.has(c.voice.id.uuidString) { voiceTries.done(c.voice.id.uuidString) }
        objectWillChange.send()                  // the progress bar moves on
        if !usesCloud { askForVoices() }
    }

    /// Asks the host for a couple of missing clips at a time; ones that don't arrive are asked for again
    /// later, and given up on after a few tries (those parts are skipped).
    func askForVoices() {
        let ids = voiceTries.next(from: missingVoices, limit: 2)
        guard !ids.isEmpty else { return }
        send(.wantVoices(ids))
    }

    /// The voice this phone uses for a speaker: the host's, or this player's own when the host allows it.
    func voice(for key: String?) -> VoiceProfile {
        let set = state?.voices
        let mine = (set?.locked ?? true) ? nil : state?.storyID.map(TableVoices.overrides)
        guard let key else { return mine?.narrator ?? set?.narrator ?? VoiceProfile(engine: .apple, voice: "") }
        return mine?.characters[key] ?? set?.characters[key] ?? voice(for: nil)
    }

    /// Reads a finished DM turn aloud (not the turns already there on joining).
    func readNewTurn(_ s: TableState) {
        guard !s.busy, let last = s.entries.last(where: \.dm) else { return }
        let mark = "\(s.chapter):\(last.id)"
        defer { lastRead = mark }
        guard let before = lastRead, before != mark else { return }
        if let b = before.split(separator: ":").first.flatMap({ Int($0) }), b == s.chapter,
           let id = before.split(separator: ":").last.flatMap({ Int($0) }), id > last.id { return }
        guard TableVoices.readAloud else {
            if talk.handsFree && s.you != nil { talk.listenAutomatically() }     // nothing to wait for
            return
        }
        prepareNarrator()
        narrator.speakAll(last.spoken ?? last.text)
    }

    func prepareNarrator() {
        let d = UserDefaults.standard
        narrator.narratorProfile = voice(for: nil)
        narrator.resolveVoice = { [weak self] key in self?.voice(for: key) ?? VoiceProfile(engine: .apple, voice: "") }
        // Each joined phone reads only its own player's options aloud.
        narrator.optionsHeader = { [weak self] key in
            guard let me = self?.state?.you, me.optionKeys.contains(key) else { return nil }
            return me.character.isEmpty ? me.name : me.character
        }
        narrator.repos = AppSettings.savedRepos
        narrator.pronunciations = state?.pronunciations ?? []
        let id = d.string(forKey: "voiceID") ?? ""
        narrator.voiceIdentifier = id.isEmpty ? nil : id
        if let rate = d.object(forKey: "speechRate") as? Double { narrator.rate = Float(rate) }
        narrator.readOptions = d.object(forKey: "readOptions") as? Bool ?? true
        AudioSessionSetup.configure()
        var engines: Set<TTSEngine> = [narrator.narratorProfile.engine]
        for p in (state?.voices?.characters ?? [:]).values { engines.insert(p.engine) }
        narrator.castUsesNeural = engines.contains { $0.isNeural }
        for engine in engines where engine.isNeural {
            if let repo = narrator.repos[engine] { narrator.prepareInBackground(engine, repo: repo) }
        }
    }
}

// MARK: Voices for joined phones

extension GameSession {
    /// The host's voices as other phones get them, worked out again only when something changed
    /// (or every half minute, to pick up newly locked Qwen3 clips).
    var tableVoices: TableVoiceSet {
        var h = Hasher()
        h.combine(voices); h.combine(narratorProfile); h.combine(party.voicesLocked)
        h.combine(Int(Date().timeIntervalSince1970 / 30))
        let key = h.finalize()
        if let c = voiceSetCache, c.key == key { return c.set }
        let set = makeTableVoices(narrator: narratorProfile)
        voiceSetCache = (set, key)
        return set
    }
}
