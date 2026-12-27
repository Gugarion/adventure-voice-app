import Combine
import Foundation

/// The universe library on this phone: our site's list, the one download, and what's inside the app. Home owns the
/// windows; this carries on when they close.
@MainActor
final class LibraryOnPhone: ObservableObject {
    static let shared = LibraryOnPhone()
    /// Settings > Storage: look for universe updates once a day.
    static let looksKey = "library.looksForUpdates"

    let catalog: CatalogStore
    /// Nil in a build without a library address.
    let download: CatalogDownload?
    /// What Browse shows, read again by `read()`.
    @Published private(set) var items: [LibraryPages.Item] = []
    /// What the pages of the universes here say, by the universe's id on this phone.
    @Published private var updates: [UUID: LibraryPages.Item] = [:]
    @Published private var notes: [UUID: String] = [:]

    private var inApp: [UniverseManifest]?
    private var watching: Set<AnyCancellable> = []
    private var background: BackgroundTime?
    private var willRead = false, isLooking = false
    let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    private init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("UniverseLibrary", isDirectory: true)
        let work = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("UniverseLibrary", isDirectory: true)
        let site = WebCatalogSite(), version = appVersion
        let list = CatalogStore(address: .current, site: site, folder: support)
        catalog = list
        download = list.address.map {
            CatalogDownload(address: $0, site: site, store: .shared, work: work,
                            phone: DownloadPhone(appVersion: version,
                                                 freeBytes: { let mb = ThisPhone.freeStorageMB(); return mb > 0 ? mb * 1_048_576 : nil },
                                                 waitForConnection: Self.connection))
        }
        // It says that something is about to change, so what it is now is read a moment later. The download's progress
        // isn't passed on: only its own window follows it, not everything behind it.
        catalog.objectWillChange.sink { [weak self] in self?.readSoon() }.store(in: &watching)
        download?.$phase.sink { [weak self] phase in self?.moved(to: phase) }.store(in: &watching)
    }

    var isOnline: Bool { catalog.address != nil }

    // MARK: What there is

    /// Reads again what's on the phone. The universes inside the app are opened only the first time.
    func read() {
        if inApp == nil { inApp = CuratedUniverses.bundled().map(\.manifest) }
        let blocked = LibraryVerdicts.blocked, version = appVersion, store = StoryStore.shared, keys = OfficialKeys.current
        // Which files the universes here came from, read once: most of a long list isn't here.
        let here = store.universes().map { u in (universe: u, origin: store.origin(of: u)?.id, file: store.libraryInfo(for: u)?.manifest.id) }
        let known = Set(here.flatMap { [$0.origin, $0.file].compactMap { $0 } })
        let new = LibraryPages.items(catalog: catalog.catalog, inApp: (inApp ?? []).filter { !blocked.contains($0.id) }, appVersion: version,
                                     online: isOnline && catalog.trouble != .unreachable) { id, number in
            guard known.contains(id) else { return UniverseLibrary.Plan(kind: .add, id: id) }
            return UniverseLibrary.plan(id: id, version: number, ours: true, store: store, keys: keys)
        }
        let waiting = Dictionary(new.filter { $0.update != nil }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let ids = Set((inApp ?? []).map(\.id))
        var newUpdates: [UUID: LibraryPages.Item] = [:], newNotes: [UUID: String] = [:]
        for h in here {
            guard let origin = h.origin else { continue }
            newUpdates[h.universe.id] = waiting[origin]
            newNotes[h.universe.id] = LibraryPages.note(origin: origin, official: store.isOfficial(h.universe, keys: keys), catalog: catalog.catalog,
                                                        inApp: ids, blocked: blocked)
        }
        // Home follows this: it's only told when something is different.
        if new != items { items = new }
        if newUpdates != updates { updates = newUpdates }
        if newNotes != notes { notes = newNotes }
    }

    /// The list says several times in a row that it changes: one read does for them all.
    private func readSoon() {
        guard !willRead else { return }
        willRead = true
        Task {
            willRead = false
            read()
        }
    }

    /// The update waiting for a universe on this phone.
    func update(for u: UniverseMeta) -> LibraryPages.Item? { updates[u.id] }
    /// It was taken out of the library.
    func note(for u: UniverseMeta) -> String? { notes[u.id] }

    func step(for e: UniverseCatalog.Entry) -> LibraryPages.Step {
        LibraryPages.step(e, plan: UniverseLibrary.plan(for: e, store: .shared), phase: download?.phase ?? .idle, current: download?.entry,
                          appVersion: appVersion)
    }

    // MARK: The daily look

    /// Asks our site for the newest list at most once a day, when one of our universes is here and nothing is being played.
    func lookForUpdates(firstStart: Bool, playing: @escaping () -> Bool) {
        guard isOnline, !isLooking else { return }
        isLooking = true
        Task {
            for _ in 0..<10 where !DataSaver.isKnown { try? await Task.sleep(nanoseconds: 500_000_000) }
            if DataSaver.isKnown { await look(firstStart: firstStart, playing: playing()) }
            isLooking = false
        }
    }

    private func look(firstStart: Bool, playing: Bool) async {
        let store = StoryStore.shared
        let on = UserDefaults.standard.object(forKey: Self.looksKey) as? Bool ?? true
        let moment = CatalogStore.Moment(switchedOn: on, hasOneOfOurs: on && store.universes().contains { store.isOfficial($0) },
                                         firstStart: firstStart, lowData: DataSaver.isLowData, turnUnderWay: playing)
        guard catalog.isDue(moment) else { return }
        await catalog.refresh()
    }

    // MARK: The download

    private func moved(to phase: CatalogDownload.Phase) {
        switch phase {
        case .fetching, .adding:
            if background == nil { background = BackgroundTime.begin("Universe download") }
        case .paused, .idle, .failed:
            background?.end()
            background = nil
        case .added(let id, _):
            if let u = StoryStore.shared.universe(id) { UniverseVoices.adopt(from: u) }
            background?.end()
            background = nil
            NotificationCenter.default.post(name: StorySync.changed, object: nil)       // Home shows it, whatever is open
        }
    }

    /// Returns once there's a connection again, or after half a minute when the phone thinks it has one.
    private static func connection() async {
        for _ in 0..<15 where DataSaver.isConnected { await wait() }
        while !DataSaver.isConnected, !Task.isCancelled { await wait() }
    }

    private static func wait() async { try? await Task.sleep(nanoseconds: 2_000_000_000) }
}
