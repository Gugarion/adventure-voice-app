import Foundation

/// What a download needs to know about the phone.
struct DownloadPhone {
    var appVersion: String
    /// Nil when the phone doesn't say.
    var freeBytes: () -> Int? = { nil }
    /// Returns when it's worth trying again: a connection is back, or some time has gone by. Never at once, and early
    /// when the task is cancelled.
    var waitForConnection: () async -> Void
    /// The pause before another try.
    var pause: (_ tries: Int) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0) * 2_000_000_000) }
}

/// Fetches one universe of the library, piece by piece, and adds it to this phone. Everything happens in a work folder
/// until the whole file is checked: its hash, our signature, its id and its number. Only then does the universe change,
/// in one go. Finished pieces are kept for a week, so a download that broke off goes on where it was.
@MainActor
final class CatalogDownload: ObservableObject {
    enum Phase: Equatable {
        case idle
        case fetching(done: Int, of: Int)
        /// No connection. It goes on by itself.
        case paused(done: Int, of: Int)
        case adding
        case added(UUID, updated: Bool)
        case failed(Problem)
    }

    enum Problem: Error, Equatable {
        case needsNewerApp
        case noSpace(needed: Int)
        case unreachable
        /// It isn't what the list promised. What was fetched is gone.
        case didntMatch
        /// It can't be added to this phone, for this reason. What was fetched is gone.
        case notAdded(String)
        /// The phone couldn't write it. What was fetched stays, so another try is quick.
        case notSaved
    }

    @Published private(set) var phase: Phase = .idle
    /// The universe it's about, until the next one starts.
    @Published private(set) var entry: UniverseCatalog.Entry?

    private let address: LibraryAddress
    private let site: CatalogSite
    private let store: StoryStore
    private let keys: () -> OfficialKeys
    private let work: URL
    private let phone: DownloadPhone
    private var task: Task<Void, Never>?

    static let keptFor: TimeInterval = 7 * 86_400
    static let tries = 3
    /// While it's added, the file, its unpacked parts and the new universe exist at once.
    static let spaceNeeded = 3

    /// `work` is a folder of its own that iOS may clear, outside the stories and the universes.
    init(address: LibraryAddress, site: CatalogSite, store: StoryStore, keys: @escaping () -> OfficialKeys = { .current },
         work: URL, phone: DownloadPhone, now: Date = Date()) {
        self.address = address
        self.site = site
        self.store = store
        self.keys = keys
        self.work = work
        self.phone = phone
        clearOld(now)
    }

    var isBusy: Bool {
        switch phase {
        case .fetching, .paused, .adding: return true
        case .idle, .added, .failed: return false
        }
    }

    // MARK: Start and stop

    /// Starts fetching. False when another one is under way.
    @discardableResult
    func start(_ e: UniverseCatalog.Entry) -> Bool {
        guard !isBusy, task == nil else { return false }
        entry = e
        guard let f = e.file(appVersion: phone.appVersion) else { phase = .failed(.needsNewerApp); return true }
        let needed = f.bytes * Self.spaceNeeded
        if let free = phone.freeBytes(), free < needed { phase = .failed(.noSpace(needed: needed)); return true }
        phase = .fetching(done: 0, of: f.bytes)
        let wasHere = store.universe(ofFile: e.id) != nil
        task = Task(priority: .utility) {
            do {
                let u = try await run(e, f, wasHere: wasHere)
                phase = .added(u.universe.id, updated: u.updated)
            } catch let p as Problem {
                phase = .failed(p)
            } catch {                               // stopped
                try? FileManager.default.removeItem(at: folder(f))
                phase = .idle
            }
            task = nil
        }
        return true
    }

    /// Stops and deletes what was fetched, also after a failure. Once it's being added there's nothing left to stop.
    func stop() async {
        if let task {
            guard phase != .adding else { return }
            task.cancel()
            await task.value                        // it clears up by itself: another one may start right after
        } else if case .failed = phase {
            if let f = entry?.file(appVersion: phone.appVersion) { try? FileManager.default.removeItem(at: folder(f)) }
            phase = .idle
        }
    }

    /// Waits until the download under way has ended.
    func finish() async { await task?.value }

    // MARK: Fetching

    private func folder(_ f: UniverseCatalog.File) -> URL { work.appendingPathComponent(f.sha256, isDirectory: true) }
    nonisolated private static func name(_ i: Int) -> String { "piece-\(i)" }

    private func run(_ e: UniverseCatalog.Entry, _ f: UniverseCatalog.File, wasHere: Bool) async throws -> UniverseLibrary.Installed {
        let folder = folder(f)
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        catch { throw Problem.notSaved }
        var done = 0
        for (i, p) in f.pieces.enumerated() {
            let url = folder.appendingPathComponent(Self.name(i))
            if await !Self.isWhole(url, p) {
                try await fetch(p, to: url, done: done, of: f.bytes, folder)
            }
            try Task.checkCancellation()
            done += p.bytes
            phase = .fetching(done: done, of: f.bytes)
        }
        phase = .adding
        do {
            let u = try await add(e, f, from: folder, wasHere: wasHere)
            try? FileManager.default.removeItem(at: folder)
            return u
        } catch let p as Problem {
            try? FileManager.default.removeItem(at: folder)
            throw p
        } catch let error as DMError {
            try? FileManager.default.removeItem(at: folder)
            throw Problem.notAdded(error.message)
        } catch {
            throw Problem.notSaved                  // such as a full phone
        }
    }

    private func fetch(_ p: UniverseCatalog.Piece, to url: URL, done: Int, of total: Int, _ folder: URL) async throws {
        var tries = 0, wrong = 0
        while true {
            try Task.checkCancellation()
            let answer = await site.get(address.piece(p.sha256), etag: nil, limit: p.bytes)
            try Task.checkCancellation()
            switch answer {
            case .found(let d, _):
                do { if try await Self.keep(d, p, at: url) { return } }
                catch { throw Problem.notSaved }
                wrong += 1
                if wrong == Self.tries {
                    try? FileManager.default.removeItem(at: folder)
                    throw Problem.didntMatch
                }
            case .refused, .unchanged:
                // The site is there but doesn't have it, so waiting for a connection wouldn't help.
                tries += 1
                if tries == Self.tries { throw Problem.unreachable }
            case .unreachable:
                tries += 1
                if tries == Self.tries {
                    phase = .paused(done: done, of: total)
                    await phone.waitForConnection()
                    try Task.checkCancellation()
                    phase = .fetching(done: done, of: total)
                    tries = 0
                    continue
                }
            }
            await phone.pause(max(tries, wrong))
        }
    }

    nonisolated private static func isWhole(_ url: URL, _ p: UniverseCatalog.Piece) async -> Bool {
        guard let d = try? Data(contentsOf: url) else { return false }
        return fits(d, p)
    }

    nonisolated private static func fits(_ d: Data, _ p: UniverseCatalog.Piece) -> Bool {
        d.count == p.bytes && UniversePackage.sha256(d) == p.sha256
    }

    /// Away from the main thread, like everything else that takes a piece whole. False when it isn't the right one.
    nonisolated private static func keep(_ d: Data, _ p: UniverseCatalog.Piece, at url: URL) async throws -> Bool {
        guard fits(d, p) else { return false }
        try d.write(to: url, options: .atomic)
        return true
    }

    // MARK: Adding

    /// Everything slow is done away from the main thread and changes nothing. The change itself is made on it, where nothing
    /// else can start a story, delete the universe or add another file in between.
    private func add(_ e: UniverseCatalog.Entry, _ f: UniverseCatalog.File, from folder: URL, wasHere: Bool) async throws -> UniverseLibrary.Installed {
        let store = store, keys = keys()
        let opened = try await Task.detached(priority: .utility) { try Self.open(e, f, from: folder, keys: keys) }.value
        var tries = 0
        while true {
            if wasHere, store.universe(ofFile: e.id) == nil {
                throw DMError(message: "This universe was deleted while its update was on the way.")
            }
            let ready = try await Task.detached(priority: .utility) { try UniverseLibrary.prepare(opened, store: store, keys: keys) }.value
            do { return try UniverseLibrary.add(ready, store: store, keys: keys) }
            catch is UniverseLibrary.PlanChanged {
                tries += 1
                if tries == Self.tries { throw Problem.notAdded("This universe changed while its download was being added. Try again.") }
            }
        }
    }

    nonisolated private static func open(_ e: UniverseCatalog.Entry, _ f: UniverseCatalog.File, from folder: URL,
                                         keys: OfficialKeys) throws -> UniverseLibrary.Opened {
        var data = Data(capacity: f.bytes)
        for i in f.pieces.indices {
            // A piece that iOS cleared meanwhile shows in the hash of the whole.
            if let d = try? Data(contentsOf: folder.appendingPathComponent(name(i))) { data.append(d) }
        }
        guard data.count == f.bytes, UniversePackage.sha256(data) == f.sha256,
              let o = try? UniverseLibrary.open(data, keys: keys), o.mark == .official,
              o.manifest.id == e.id, o.manifest.version == e.update,
              UniversePackage.sha256(o.files[UniversePackage.manifestPath] ?? Data()) == f.manifest else { throw Problem.didntMatch }
        return o
    }

    // MARK: Leftovers

    private func clearOld(_ now: Date) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: work.path)) ?? [] {
            let url = work.appendingPathComponent(name)
            let changed = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
            // One from the future was made before the phone's clock was set back: nobody knows how old it is.
            let fresh = changed.map { (-86_400...Self.keptFor).contains(now.timeIntervalSince($0)) } ?? false
            if !fresh { try? fm.removeItem(at: url) }
        }
    }
}
