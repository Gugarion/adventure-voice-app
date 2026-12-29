import Foundation

// Test copies only: stories and universes from before one line per fact are converted on the player's PC. Only their
// look files go there and back. Nothing that comes back is saved before `problem` finds nothing wrong with it.

/// The look files of one story or universe, on their way to the PC or back.
struct LookParcel: Codable, Equatable {
    enum Kind: String, Codable { case story, universe }
    var id: UUID
    var kind: Kind
    var files: [String: Data]
    /// On the way back: the fingerprint of each file these were made from.
    var madeFrom: [String: String]? = nil
}

enum LookHandover {
    /// The names of the files that go, with those that come back, in the order they are saved: the one that makes the
    /// story readable last.
    static func names(_ kind: LookParcel.Kind) -> [(old: String, new: String)] {
        switch kind {
        case .story: [("base-looks.json", LookFile.base), (LookFile.olderStory, LookFile.story)]
        case .universe: [("timeline.json", "timeline.json"), ("looks.json", "looks.json")]
        }
    }

    struct Report: Equatable {
        var converted = 0
        /// Sent, and not converted yet.
        var sent = 0
        /// Came back wrong, and were left as they are.
        var refused = 0
        /// Came back right, but this device couldn't write them.
        var unsaved = 0
        var unreachable = 0

        static let noPC = "The app couldn't reach your PC. Check that the PC is on and that this device is connected to it, then try again."

        /// What to tell the player about all their old stories and universes.
        var line: String {
            func count(_ n: Int, _ one: String, _ more: String) -> String? { n == 0 ? nil : n == 1 ? "1 \(one)" : "\(n) \(more)" }
            let parts = [count(converted, "is converted.", "are converted."),
                         count(sent, "is on your PC but isn't ready yet. Try again later.", "are on your PC but aren't ready yet. Try again later."),
                         count(refused, "couldn't be converted, and hasn't been changed.", "couldn't be converted, and haven't been changed."),
                         count(unsaved, "couldn't be saved on this device. Free up some space, then try again.",
                               "couldn't be saved on this device. Free up some space, then try again."),
                         unreachable == 0 ? nil : Self.noPC].compactMap { $0 }
            return parts.isEmpty ? "Nothing needs converting." : parts.joined(separator: " ")
        }

        /// The same for the one story they are opening. Nothing when it worked: the story opens.
        var storyLine: String? {
            if unreachable > 0 { return Self.noPC }
            if sent > 0 { return "Your PC has this story but hasn't finished converting it. Try again later." }
            if refused > 0 { return "Your PC couldn't convert this story. It hasn't been changed." }
            if unsaved > 0 { return "The converted story couldn't be saved on this device. Free up some space, then try again." }
            return nil
        }
    }

    /// Everything that needs converting: what the PC has ready is taken back, the rest is sent, and taken back at once
    /// if the PC converted it on the spot. `only`: just that story or universe.
    /// `fetch` gives what the PC has for an id; `send` is true when the PC took it.
    static func run(_ store: StoryStore, only: UUID? = nil, fetch: (UUID) async -> Data?, send: (Data) async -> Bool) async -> Report {
        var report = Report()
        let places = store.stories().filter { store.looksState(of: $0) == .needsConverting }.map { (LookParcel.Kind.story, $0.id, store.dir($0)) }
            + store.universes().filter { store.seedState(of: $0) == .needsConverting }.map { (LookParcel.Kind.universe, $0.id, store.seedDir($0)) }
        for (kind, id, folder) in places where only == nil || only == id {
            // A PC that didn't answer isn't waited for again, story after story.
            if report.unreachable > 0 { report.unreachable += 1; continue }
            var taken = await ready(id, kind, in: folder, fetch)
            if taken == .changedSince || taken == .wrong {
                let parcel = LookParcel(id: id, kind: kind, files: files(kind, in: folder))
                guard let data = try? JSON.encoder.encode(parcel), await send(data) else { report.unreachable += 1; continue }
                taken = await ready(id, kind, in: folder, fetch)
            }
            switch taken {
            case .saved: report.converted += 1
            case .wrong: report.refused += 1
            case .unsaved: report.unsaved += 1
            case .changedSince: report.sent += 1
            }
        }
        return report
    }

    /// Takes back what the PC has for these looks. `.changedSince` also when it has nothing.
    private static func ready(_ id: UUID, _ kind: LookParcel.Kind, in folder: URL, _ fetch: (UUID) async -> Data?) async -> Taken {
        guard let data = await fetch(id), let back = try? JSONDecoder().decode(LookParcel.self, from: data), back.id == id, back.kind == kind else { return .changedSince }
        return takeBack(back, in: folder)
    }

    static func files(_ kind: LookParcel.Kind, in folder: URL) -> [String: Data] {
        var out: [String: Data] = [:]
        for (old, _) in names(kind) { out[old] = try? Data(contentsOf: folder.appendingPathComponent(old)) }
        return out
    }

    enum Taken { case saved, wrong, unsaved, changedSince }

    static func takeBack(_ parcel: LookParcel, in folder: URL) -> Taken {
        let here = files(parcel.kind, in: folder), madeFrom = parcel.madeFrom ?? [:]
        let pairs = names(parcel.kind).filter { here[$0.old] != nil }
        guard !pairs.isEmpty, Set(madeFrom.keys) == Set(pairs.map(\.old)) else { return .changedSince }
        for p in pairs {
            // One that was saved before the app was stopped halfway is as good as unchanged.
            guard let old = here[p.old], PlateRules.fingerprint(old) == madeFrom[p.old] || old == parcel.files[p.new] else { return .changedSince }
        }
        guard Set(parcel.files.keys) == Set(pairs.map(\.new)) else { return .wrong }
        let guide = pairs.last.flatMap { here[$0.old] }
        for p in pairs {
            guard let old = here[p.old], let new = parcel.files[p.new], old == new || problem(old: old, new: new, guide: guide) == nil else { return .wrong }
        }
        // All of it is on the disk before anything of the old kind goes.
        let fm = FileManager.default
        func part(_ name: String) -> URL { folder.appendingPathComponent(".\(name).part") }
        defer { for p in pairs { try? fm.removeItem(at: part(p.new)) } }
        do {
            for p in pairs { try parcel.files[p.new]?.write(to: part(p.new), options: .atomic) }
            if parcel.kind == .story { try clearOldLooks(in: folder) }
            for p in pairs {
                let to = folder.appendingPathComponent(p.new)
                // As old as what it was made from (and just newer, so it is synced): looks that were converted on
                // another device and played with since are newer than these.
                let made = (try? fm.attributesOfItem(atPath: folder.appendingPathComponent(p.old).path))?[.modificationDate] as? Date
                if fm.fileExists(atPath: to.path) { _ = try fm.replaceItemAt(to, withItemAt: part(p.new)) } else { try fm.moveItem(at: part(p.new), to: to) }
                if let made { try? fm.setAttributes([.modificationDate: made.addingTimeInterval(2 * SyncPlan.tolerance)], ofItemAtPath: to.path) }
            }
        } catch { return .unsaved }
        return .saved
    }

    /// What else of a story holds looks of the old kind: the points to step back to, the undo of a universe's update, the
    /// notes on failed sheets, and what a turn on its way had changed. That turn's words and all else in it stay, with
    /// the notes it began with: they go back when the story is opened.
    private static func clearOldLooks(in folder: URL) throws {
        let fm = FileManager.default, rewind = folder.appendingPathComponent("rewind")
        var pending: String?
        let unsent = folder.appendingPathComponent("unsent.json")
        if let data = try? Data(contentsOf: unsent), case .object(var words)? = JSON.parse(data), case .object(var turn)? = words["turn"],
           case .object(var changes)? = turn["changes"] {
            if let id = turn["id"]?.stringValue.flatMap(UUID.init(uuidString:)) {
                let point = rewind.appendingPathComponent("\(id.uuidString).json")
                if let data = try? Data(contentsOf: point), case .object(var o)? = JSON.parse(data) {
                    // Only its notes are used: it has no looks, so nobody can step back to it.
                    o["guide"] = JSON.parse(try JSON.encoder.encode(VisualGuide()))
                    try JSON.encoder.encode(JSON.object(o)).write(to: point, options: .atomic)
                    turn["listed"] = .bool(false)
                    pending = point.lastPathComponent
                }
            }
            changes["looks"] = .object([:])
            turn["changes"] = .object(changes)
            words["turn"] = .object(turn)
            try JSON.encoder.encode(JSON.object(words)).write(to: unsent, options: .atomic)
        }
        if let pending {
            for name in (try? fm.contentsOfDirectory(atPath: rewind.path)) ?? [] where name != pending && name != "texts" {
                try? fm.removeItem(at: rewind.appendingPathComponent(name))
            }
        } else {
            try? fm.removeItem(at: rewind)
        }
        for name in ["planting-undo.json", FailedSheet.fileName] { try? fm.removeItem(at: folder.appendingPathComponent(name)) }
    }

    /// The old files stay until the converted story is opened.
    static func dropOldFiles(in folder: URL) {
        guard LookFile.state(in: folder) == .ready else { return }
        for (old, new) in names(.story) where LookFile.reads(folder.appendingPathComponent(new)) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
        }
    }

    // MARK: Is what came back the same?

    /// What the converter may change in an entry. Everything else has to come back as it was.
    private static let changed: Set<String> = ["look", "traits", "guessed", "since", "earlier", "anchorShares", "layers", "approved", "bornBy"]
    /// Looks once kept by chapter: the first of them, with its picture, is the look now.
    private static let changedWithChapters: Set<String> = ["referenceImage", "sheet", "firstMet"]

    /// What is wrong with a converted file, or nil. Never a word of a look. `guide`: the looks the eras of a timeline go with.
    static func problem(old: Data, new: Data, guide: Data?) -> String? {
        guard let a = JSON.parse(old)?.objectValue, let b = JSON.parse(new)?.objectValue else { return "not a file of looks" }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let others = guide.flatMap { JSON.parse($0)?.objectValue?["entries"]?.arrayValue } ?? []
        if let was = a["eras"]?.arrayValue {
            guard let now = b["eras"]?.arrayValue, let timeline = try? decoder.decode(UniverseTimeline.self, from: new),
                  now.count == was.count, timeline.eras.count == was.count, without(["eras"], a) == without(["eras"], b) else { return "the eras" }
            let clock = guide.flatMap { try? decoder.decode(Clock.self, from: $0) }?.clock
            for i in was.indices {
                guard without(["looks"], was[i].objectValue ?? [:]) == without(["looks"], now[i].objectValue ?? [:]) else { return "an era" }
                if let p = problem(was[i]["looks"]?.arrayValue ?? [], now[i]["looks"]?.arrayValue ?? [], timeline.eras[i].looks, others, clock) { return p }
            }
            return nil
        }
        guard LookFile.state(of: new) == .ready, let read = try? decoder.decode(VisualGuide.self, from: new) else { return "not the format" }
        guard without(["entries", "format"], a) == without(["entries", "format"], b) else { return "the style or the calendar" }
        return problem(a["entries"]?.arrayValue ?? [], b["entries"]?.arrayValue ?? [], read.entries, others, read.clock)
    }

    private struct Clock: Decodable { var clock: StoryClock? }

    private static func without(_ keys: Set<String>, _ o: [String: JSON]) -> [String: JSON] {
        o.filter { !keys.contains($0.key) && $0.value != .null }
    }

    private static func problem(_ old: [JSON], _ new: [JSON], _ entries: [VisualEntry], _ others: [JSON], _ clock: StoryClock?) -> String? {
        // What the peoples among them say their members differ in.
        let own = Set((others + new).flatMap { ($0["card"]?["varies"]?.objectValue ?? [:]).keys.map { $0.lowercased() } })
        guard old.count == new.count, new.count == entries.count else { return "entries" }
        for i in old.indices {
            guard let a = old[i].objectValue, let b = new[i].objectValue else { return "an entry" }
            let chapters = !(a["earlier"]?.arrayValue ?? []).isEmpty
            let may = chapters ? changed.union(changedWithChapters) : changed
            guard without(may, a) == without(may, b) else { return "a field" }
            if let p = lines(a, entries[i], own) ?? age(a, entries[i], clock) ?? marks(a, b, entries[i]) { return p }
        }
        return nil
    }

    private static func lines(_ old: [String: JSON], _ e: VisualEntry, _ own: Set<String>) -> String? {
        let keys = e.traits.map(\.key)
        guard Set(keys).count == keys.count, !e.traits.contains(where: { $0.text.trimmingCharacters(in: .whitespaces).isEmpty }) else { return "a line" }
        let known: Set<String> = e.kind == "character" ? own.union(LookFacts.keys).union(BodyFacts.keys) : [LookFacts.prose]
        guard known.isSuperset(of: keys) else { return "a line that is none" }
        return e.look.isEmpty && !words(old).isEmpty ? "no look" : nil
    }

    /// The look of an old entry as the old app read it.
    private static func words(_ old: [String: JSON]) -> String {
        if let first = old["earlier"]?.arrayValue?.first?["look"]?.stringValue { return first }
        let traits = (old["traits"]?.arrayValue ?? []).compactMap { t -> LookTrait? in
            guard let key = t["key"]?.stringValue, let text = t["text"]?.stringValue else { return nil }
            return LookTrait(key: key, text: text)
        }
        return traits.isEmpty ? old["look"]?.stringValue ?? "" : LookFacts.text(traits)
    }

    /// Nobody becomes a known adult by being converted, and no child stops being one.
    private static func age(_ old: [String: JSON], _ e: VisualEntry, _ clock: StoryClock?) -> String? {
        guard e.kind == "character" else { return nil }
        let years = e.age(by: clock), look = words(old)
        let looks = [look, old["earlier"] == nil ? old["look"]?.stringValue : nil].compactMap { $0 }
        if looks.contains(where: { AdultLooks.facts(look: $0, voice: e.voice, age: years).stage == .child }), !e.readsAsChild(clock), e.wasChild != true {
            return "an age"
        }
        let unsure: [JSON?] = [.string(LookBy.app.rawValue), .string(LookBy.unconfirmed.rawValue)]
        // Also one that was converted before: its marks are on the lines.
        let marked = unsure.contains(old["bornBy"]) || (old["traits"]?.arrayValue ?? []).contains { $0["key"] == .string("age") && unsure.contains($0["by"]) }
        let guessed = marked || (old["guessed"]?.arrayValue ?? []).contains(.string("age")) || e.ageHidden == true || e.wasChild == true
        let was = AdultLooks.isKnownAdult(.init(key: e.key, look: look, voice: e.voice, age: years, ageGuessed: guessed))
        return !was && e.isKnownAdult(clock) ? "an age" : nil
    }

    /// Pictures and approvals that held still hold, and every change over time is there.
    private static func marks(_ old: [String: JSON], _ new: [String: JSON], _ e: VisualEntry) -> String? {
        let first = old["earlier"]?.arrayValue?.first?["look"]?.stringValue
        let was = PlateRules.lookHash(first ?? old["look"]?.stringValue ?? words(old))
        func held(_ o: [String: JSON], _ key: String, _ hash: String) -> Int {
            (o[key]?.arrayValue ?? []).filter { $0["lookHash"]?.stringValue == hash }.count
        }
        for key in ["plates", "approved"] where held(old, key, was) > held(new, key, e.pictureHash) { return "an approval" }
        let layers = new["layers"]?.arrayValue ?? []
        let sheets = Set(layers.compactMap { $0["sheet"]?.stringValue })
        let all = (old["layers"]?.arrayValue ?? []).allSatisfy { l in
            l["paint"]?.stringValue == "restated" ? l["sheet"]?.stringValue.map(sheets.contains) ?? true : layers.contains(l)
        }
        return all ? nil : "a change over time"
    }
}
