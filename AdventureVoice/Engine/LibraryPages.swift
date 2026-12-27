import Foundation

/// What Browse universes and its windows say, worked out from the library's list, the universes inside the app and what
/// is on this phone. Nothing here is stored.
enum LibraryPages {
    // MARK: The page

    struct Item: Identifiable, Equatable {
        enum Source: Equatable {
            case app
            case site(UniverseCatalog.Entry)
        }

        var id: UUID
        var title: String
        var line: String
        var status: String
        var source: Source
        /// The number of an update that's waiting for the copy on this phone.
        var update: Int? = nil
        var whatsNew: String? = nil
        /// Nil when nothing has to be fetched.
        var bytes: Int? = nil
    }

    /// The site's universes in its order, then the ones only the app has. When both have a universe, the newer one
    /// shows; without a connection the app's, for a phone that doesn't have it yet.
    static func items(catalog: UniverseCatalog?, inApp: [UniverseManifest], appVersion: String, online: Bool,
                      plan: (UUID, Int) -> UniverseLibrary.Plan) -> [Item] {
        var out: [Item] = [], rest = inApp
        for e in catalog?.universes ?? [] {
            let there = rest.firstIndex { $0.id == e.id }.map { rest.remove(at: $0) }
            let file = e.file(appVersion: appVersion), p = plan(e.id, e.update)
            if let m = there, m.version >= e.update || file == nil || (!online && p.universe == nil) {
                out.append(item(m, plan(m.id, m.version)))
                continue
            }
            var i = Item(id: e.id, title: e.title, line: e.line, status: status(p, e.update, bytes: file?.bytes, inApp: false),
                         source: .site(e), whatsNew: e.whatsNew, bytes: file?.bytes)
            if isUpdate(p), file != nil { i.update = e.update }
            out.append(i)
        }
        return out + rest.map { item($0, plan($0.id, $0.version)) }
    }

    private static func item(_ m: UniverseManifest, _ p: UniverseLibrary.Plan) -> Item {
        Item(id: m.id, title: m.title, line: UniversePages.line(blurb: m.blurb, notes: "") ?? "",
             status: status(p, m.version, bytes: nil, inApp: true), source: .app, update: isUpdate(p) ? m.version : nil, whatsNew: m.whatsNew)
    }

    /// A copy from a person isn't one: making it ours is asked in its window, with what that means.
    private static func isUpdate(_ p: UniverseLibrary.Plan) -> Bool { p.kind == .update }

    private static func status(_ p: UniverseLibrary.Plan, _ update: Int, bytes: Int?, inApp: Bool) -> String {
        let fits = inApp || bytes != nil
        switch p.kind {
        case .yours: return "You made this one"
        case .same, .older: return "On this iPhone"
        case .add where !fits: return "Needs a newer Adventure Together"
        case .add: return "Official \u{00B7} " + (bytes.map(size) ?? "In the app")
        case .update: return "On this iPhone \u{00B7} Update \(update) " + (fits ? "is available" : "needs a newer Adventure Together")
        case .makeOfficial: return "You have this one from a person"
        }
    }

    /// The line above the cards when the newest list isn't there. `day` is when the one shown was the newest.
    static func words(_ t: CatalogStore.Trouble, day: String?) -> String {
        switch t {
        case .unreachable:
            return "The library can't be reached right now. Universes on this iPhone still work." + (day.map { " This is the list from \($0)." } ?? "")
        case .unsafe: return "The newest list didn't pass our safety check, so it isn't shown."
        case .newerApp: return "This page needs a newer Adventure Together. Update the app to see it."
        }
    }

    /// Under the Browse universes row in the universe list.
    static func browseLine(online: Bool, updates: Int) -> String {
        if updates > 0 { return updates == 1 ? "1 update is available" : "\(updates) updates are available" }
        return online ? "Finished universes to download" : "Universes that come with the app"
    }

    static let empty = "Nothing here yet. New universes will appear on this page."
    static let privacy = "Downloaded from our website. Like any website, it sees your IP address. Nothing about you or your stories is sent."

    /// What the universe's own page says when it was taken out of the library.
    static func note(origin: UUID?, official: Bool, catalog: UniverseCatalog?, inApp: Set<UUID>, blocked: Set<UUID>) -> String? {
        guard let origin else { return nil }
        if blocked.contains(origin) { return LibraryVerdicts.blockedNotice + " It stays on this iPhone, but can't be shared." }
        guard official, let catalog, !inApp.contains(origin), !catalog.universes.contains(where: { $0.id == origin }),
              !catalog.unread.contains(origin) else { return nil }
        return "No longer in the library. It stays on this iPhone."
    }

    // MARK: One universe's window

    /// Where its download stands.
    enum Step: Equatable {
        case offer(bytes: Int, update: Int?, fromPerson: Bool)
        case needsNewerApp
        case here(UUID)
        case yours
        case fetching(done: Int, of: Int, paused: Bool)
        case adding
        case added(UUID, update: Int?)
        case failed(CatalogDownload.Problem)
        /// Another universe is being fetched.
        case waiting(String)
    }

    /// `current` is the universe `phase` is about.
    static func step(_ e: UniverseCatalog.Entry, plan: UniverseLibrary.Plan, phase: CatalogDownload.Phase, current: UniverseCatalog.Entry?,
                     appVersion: String) -> Step {
        let mine = current?.id == e.id && current?.update == e.update
        var other: String?
        switch phase {
        case .fetching(let done, let total): if mine { return .fetching(done: done, of: total, paused: false) } else { other = current?.title }
        case .paused(let done, let total): if mine { return .fetching(done: done, of: total, paused: true) } else { other = current?.title }
        case .adding: if mine { return .adding } else { other = current?.title }
        case .idle, .added, .failed: break
        }
        switch plan.kind {
        case .yours: return .yours
        case .same, .older:
            let id = plan.universe?.id ?? plan.id
            // Added just now. After that universe is deleted, it's simply on offer again.
            if mine, case .added(id, let updated) = phase { return .added(id, update: updated ? e.update : nil) }
            return .here(id)
        case .add, .update, .makeOfficial: break
        }
        guard let file = e.file(appVersion: appVersion) else { return .needsNewerApp }
        if let other { return .waiting(other) }
        if mine, case .failed(let p) = phase { return .failed(p) }
        return .offer(bytes: file.bytes, update: plan.kind == .update ? e.update : nil, fromPerson: plan.kind == .makeOfficial)
    }

    static func words(_ p: CatalogDownload.Problem) -> String {
        switch p {
        case .needsNewerApp: return needsNewerApp
        case .noSpace(let needed): return "Not enough space. Adding this universe needs about \(Int((Double(needed) / 1_000_000).rounded(.up))) MB free."
        case .unreachable: return "The library can't be reached right now. Universes on this iPhone still work."
        case .didntMatch: return "This download didn't match what we published, so it was deleted. Nothing on this iPhone changed."
        case .notAdded(let why): return why
        case .notSaved: return "This iPhone couldn't save it. Check the free space, then try again."
        }
    }

    static let needsNewerApp = "Needs a newer Adventure Together. Update the app to use this one."
    static let fromPerson = "You have this one from a person. Downloading makes it the official one. Your stories in it stay."
    static let paused = "Paused: no connection. It goes on by itself."
    static let carriesOn = "You can leave this page or play on. It carries on by itself."
    static func updated(_ n: Int) -> String {
        "Now at update \(n). New stories start from it. Stories already under way stay as they are."
    }

    // MARK: Sizes

    static func size(_ bytes: Int) -> String { number(bytes) + " MB" }
    static func progress(_ done: Int, of total: Int) -> String { "\(number(done)) of \(size(total))" }

    private static func number(_ bytes: Int) -> String {
        let tenths = bytes <= 0 ? 0 : max(1, Int((Double(bytes) / 100_000).rounded()))       // something is never nothing
        return "\(tenths / 10).\(tenths % 10)"
    }
}
