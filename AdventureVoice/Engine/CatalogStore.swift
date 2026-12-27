import Foundation

/// The library's list on this phone: the newest one we took, when, and its covers. The list is kept as it came and its
/// signature is checked again each time it's read, so a changed file on the phone counts for nothing.
@MainActor
final class CatalogStore: ObservableObject {
    enum Trouble: Equatable { case unreachable, unsafe, newerApp }

    @Published private(set) var catalog: UniverseCatalog?
    /// When our site last said that this list is the newest.
    @Published private(set) var checked: Date?
    /// Why the last try brought no list. The one here stays.
    @Published private(set) var trouble: Trouble?
    @Published private(set) var isAsking = false

    /// Nil in a build without a library address or without keys: nothing is ever asked.
    let address: LibraryAddress?
    private let site: CatalogSite
    private let keys: OfficialKeys
    private let folder: URL
    private let now: () -> Date
    private var saved = Saved()
    private var asked: Task<Void, Never>?

    private struct Saved: Codable {
        var envelope: Data?
        var etag: String?
        var checked: Date?
        /// The last try, whatever came of it.
        var asked: Date?
    }

    /// `keys` are the ones built into the app. `folder` is a place of its own that no story sync or backup looks at.
    init(address: LibraryAddress?, site: CatalogSite, keys: OfficialKeys = .built, folder: URL, now: @escaping () -> Date = Date.init) {
        self.address = keys.all.isEmpty ? nil : address
        self.site = site
        self.keys = keys
        self.folder = folder
        self.now = now
        guard self.address != nil else { return }
        if let d = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Saved.self, from: d) { saved = s }
        if let e = saved.envelope, let a = try? UniverseCatalog.accept(e, last: LibraryVerdicts.taken, keys: keys, retired: LibraryVerdicts.retired) {
            catalog = a.catalog
            checked = saved.checked
        } else {
            saved.envelope = nil
            saved.etag = nil
        }
    }

    private var file: URL { folder.appendingPathComponent("list.json") }
    private var covers: URL { folder.appendingPathComponent("covers", isDirectory: true) }

    // MARK: Asking

    /// Asks our site for the newest list. A second call while one is under way waits for the same answer.
    func refresh() async {
        guard let address else { return }
        if let asked { return await asked.value }
        let t = Task { await ask(address) }
        asked = t
        isAsking = true
        await t.value
        asked = nil
        isAsking = false
    }

    private func ask(_ address: LibraryAddress) async {
        saved.asked = now()
        save()
        switch await site.get(address.list, etag: saved.etag, limit: UniverseCatalog.maxBytes) {
        case .unchanged where catalog != nil:
            saved.checked = now()
            trouble = nil
        case .found(let data, let etag):
            do {
                let a = try await Self.accept(data, last: LibraryVerdicts.taken, keys: keys, retired: LibraryVerdicts.retired)
                saved.envelope = data
                saved.etag = etag
                saved.checked = now()
                catalog = a.catalog
                LibraryVerdicts.taken = a.taken
                LibraryVerdicts.retired = a.retired
                LibraryVerdicts.blocked = Set(a.catalog.blocked.keys)
                trouble = nil
                clearCovers()
            } catch UniverseCatalog.Refusal.newerApp {
                trouble = .newerApp
            } catch {
                trouble = .unsafe
            }
        case .unchanged, .refused, .unreachable:
            trouble = .unreachable
        }
        checked = catalog == nil ? nil : saved.checked
        save()
    }

    /// Away from the main thread: a full list takes a while to check and read.
    nonisolated private static func accept(_ d: Data, last: UniverseCatalog.Taken?, keys: OfficialKeys,
                                           retired: Set<String>) async throws -> UniverseCatalog.Accepted {
        try UniverseCatalog.accept(d, last: last, keys: keys, retired: retired)
    }

    private func save() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(saved).write(to: file, options: .atomic)
    }

    // MARK: The daily look

    /// What decides whether the app looks for updates by itself when Home opens.
    struct Moment {
        var switchedOn: Bool
        var hasOneOfOurs: Bool
        var firstStart: Bool
        var lowData: Bool
        var turnUnderWay: Bool
    }

    func isDue(_ m: Moment) -> Bool {
        guard address != nil, m.switchedOn, m.hasOneOfOurs, !m.firstStart, !m.lowData, !m.turnUnderWay else { return false }
        guard let last = saved.asked else { return true }
        let gone = now().timeIntervalSince(last)
        return gone >= 86_400 || gone < 0           // a clock that was set back doesn't stop it for good
    }

    // MARK: Covers

    /// The picture of a universe in the list, from this phone or else from our site. Nil when there is none to show.
    func cover(of e: UniverseCatalog.Entry) async -> Data? {
        guard let address, let c = e.cover else { return nil }
        let url = covers.appendingPathComponent(c.sha256 + ".jpg")
        if let d = await Self.kept(c, url) { return d }
        guard case .found(let d, _) = await site.get(address.cover(c.sha256), etag: nil, limit: c.bytes), await Self.fits(d, c) else { return nil }
        // A newer list may have come meanwhile, and it cleared the covers it doesn't have.
        guard wantedCovers.contains(url.lastPathComponent) else { return d }
        try? FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        try? d.write(to: url, options: .atomic)
        return d
    }

    nonisolated private static func fits(_ d: Data, _ c: UniverseCatalog.Cover) async -> Bool {
        d.count == c.bytes && UniversePackage.sha256(d) == c.sha256
    }

    nonisolated private static func kept(_ c: UniverseCatalog.Cover, _ url: URL) async -> Data? {
        guard let d = try? Data(contentsOf: url), await fits(d, c) else { return nil }
        return d
    }

    private var wantedCovers: Set<String> { Set((catalog?.universes ?? []).compactMap { $0.cover.map { $0.sha256 + ".jpg" } }) }

    private func clearCovers() {
        let wanted = wantedCovers
        for name in (try? FileManager.default.contentsOfDirectory(atPath: covers.path)) ?? [] where !wanted.contains(name) {
            try? FileManager.default.removeItem(at: covers.appendingPathComponent(name))
        }
    }
}

extension UniverseLibrary {
    /// What downloading a universe from the list would do here.
    static func plan(for e: UniverseCatalog.Entry, store: StoryStore, keys: OfficialKeys = .current) -> Plan {
        plan(id: e.id, version: e.update, ours: true, store: store, keys: keys)
    }
}
