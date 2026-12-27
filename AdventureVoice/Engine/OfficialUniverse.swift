import Foundation

/// What adding a universe file does to this phone, worked out before it's added: the preview says it and the install
/// does it. A file that isn't ours never changes a universe that is.
extension UniverseLibrary {
    struct Plan: Equatable {
        enum Kind { case add, update, same, makeOfficial, older, yours }
        var kind: Kind
        /// The one it changes.
        var universe: UniverseMeta? = nil
        /// The number of the update that is here.
        var have: Int? = nil
        /// The file uses the id of one of ours without our signature, so it's kept apart from ours.
        var beside = false
        /// The id it's kept under here.
        var id: UUID
    }

    /// `curated`: it came inside the app, which makes it ours without a signature.
    static func plan(for o: Opened, store: StoryStore, curated: Bool = false, keys: OfficialKeys = .current) -> Plan {
        plan(id: o.manifest.id, version: o.manifest.version, ours: curated || o.mark == .official, store: store, keys: keys)
    }

    static func plan(id: UUID, version: Int, ours: Bool, store: StoryStore, keys: OfficialKeys) -> Plan {
        let found = store.universe(ofFile: id)
        if let u = found, store.origin(of: u).map({ $0.id != id }) ?? (store.libraryInfo(for: u)?.own == true) {
            return Plan(kind: .yours, universe: u, id: id)
        }
        if !ours {
            // Also when ours is gone since: the one kept apart gets its own updates.
            let apart = OfficialSeal.besideID(id), there = store.universe(ofFile: apart)
            if found.map({ store.isOfficial($0, keys: keys) }) ?? (there != nil) {
                return Self.plan(updating: there, to: version, id: apart, beside: true, store: store)
            }
        }
        var plan = Self.plan(updating: found, to: version, id: id, beside: false, store: store)
        // Whatever number the other one has: anybody can write a high one in a file, and that mustn't keep ours out.
        if ours, let u = found, !store.isOfficial(u, keys: keys) { plan.kind = .makeOfficial }
        return plan
    }

    /// True for a universe inside the app that this phone can still get something from: it isn't here, it's newer, or
    /// the copy here lost our mark (a restored backup) or never had it.
    static func isOffered(_ o: Opened, store: StoryStore, keys: OfficialKeys = .current) -> Bool {
        guard !LibraryVerdicts.blocked.contains(o.manifest.id) else { return false }
        switch plan(for: o, store: store, curated: true, keys: keys).kind {
        case .add, .update, .makeOfficial: return true
        case .same, .older, .yours: return false
        }
    }

    private static func plan(updating u: UniverseMeta?, to version: Int, id: UUID, beside: Bool, store: StoryStore) -> Plan {
        guard let u else { return Plan(kind: .add, beside: beside, id: id) }
        let have = store.version(ofFile: id) ?? 0
        return Plan(kind: version > have ? .update : version == have ? .same : .older, universe: u, have: have, beside: beside, id: id)
    }

    /// A file of a restored backup without our mark: nobody can check the rest of such a folder. Nil for a file to leave
    /// out. Our mark comes back when the universe is added again from a file of ours.
    static func withoutOurMark(_ path: String, _ data: Data) -> Data? {
        switch path.split(separator: "/").last?.lowercased() ?? "" {
        case OfficialSeal.path: return nil
        case "library.json", "info.json":
            guard var info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            info["curated"] = false
            return try? JSONSerialization.data(withJSONObject: info)
        default: return data
        }
    }
}

extension StoryStore {
    /// True for one of ours: it came inside the app, or the file it came from has our signature. Worked out each time
    /// and never stored, so a key that is taken back takes the mark with it.
    func isOfficial(_ u: UniverseMeta, keys: OfficialKeys = .current) -> Bool {
        guard let info = received(u) else { return false }
        if info.curated { return true }
        guard !keys.all.isEmpty, let signature = try? Data(contentsOf: seedDir(u).appendingPathComponent(OfficialSeal.path)),
              let manifest = try? Data(contentsOf: seedDir(u).appendingPathComponent(UniversePackage.manifestPath)),
              OfficialSeal.check(signature, kind: .universe, text: manifest, keys: keys) == .signed(.official) else { return false }
        // The signature is for this file, not for another one's details beside it.
        struct Head: Decodable { var id: UUID; var version: Int }
        guard let head = try? JSONDecoder().decode(Head.self, from: manifest) else { return false }
        return head.id == info.manifest.id && head.version == info.manifest.version
    }
}
