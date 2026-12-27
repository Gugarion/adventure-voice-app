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

    private var inApp: [UniverseManifest]?
    private var watching: Set<AnyCancellable> = []
    private var background: BackgroundTime?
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
        catalog.objectWillChange.sink { [weak self] in Task { @MainActor in self?.read() } }.store(in: &watching)
        download?.$phase.sink { [weak self] phase in self?.moved(to: phase) }.store(in: &watching)
    }

    var isOnline: Bool { catalog.address != nil }

    // MARK: What there is

    /// Reads again what's on the phone. The universes inside the app are opened only the first time.
    func read() {
        if inApp == nil { inApp = CuratedUniverses.bundled().map(\.manifest) }
        let blocked = LibraryVerdicts.blocked, version = appVersion
        let new = LibraryPages.items(catalog: catalog.catalog, inApp: (inApp ?? []).filter { !blocked.contains($0.id) }, appVersion: version,
                                     online: isOnline && catalog.trouble != .unreachable) {
            UniverseLibrary.plan(id: $0, version: $1, ours: true, store: .shared, keys: .current)
        }
        if new != items { items = new } else { objectWillChange.send() }
    }

    /// The update waiting for a universe on this phone.
    func update(for u: UniverseMeta) -> LibraryPages.Item? {
        guard items.contains(where: { $0.update != nil }), let origin = StoryStore.shared.origin(of: u)?.id else { return nil }
        return items.first { $0.id == origin && $0.update != nil }
    }

    func note(for u: UniverseMeta) -> String? {
        let store = StoryStore.shared
        return LibraryPages.note(origin: store.origin(of: u)?.id, official: store.isOfficial(u), catalog: catalog.catalog,
                                 inApp: Set((inApp ?? []).map(\.id)), blocked: LibraryVerdicts.blocked)
    }

    func step(for e: UniverseCatalog.Entry) -> LibraryPages.Step {
        LibraryPages.step(e, plan: UniverseLibrary.plan(for: e, store: .shared), phase: download?.phase ?? .idle, current: download?.entry,
                          appVersion: appVersion)
    }

    // MARK: The daily look

    /// Asks our site for the newest list at most once a day, when one of our universes is here and nothing is being played.
    func lookForUpdates(firstStart: Bool, playing: Bool) {
        guard isOnline else { return }
        let store = StoryStore.shared
        let on = UserDefaults.standard.object(forKey: Self.looksKey) as? Bool ?? true
        let moment = CatalogStore.Moment(switchedOn: on, hasOneOfOurs: on && store.universes().contains { store.isOfficial($0) },
                                         firstStart: firstStart, lowData: DataSaver.isLowData, turnUnderWay: playing)
        guard catalog.isDue(moment) else { return }
        Task { await catalog.refresh() }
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
