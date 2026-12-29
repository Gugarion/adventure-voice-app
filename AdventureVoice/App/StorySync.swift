import CloudKit
import Foundation

/// Keeps the owner's stories and universes the same on all their devices, through a private zone in their
/// iCloud. Each file is one record; the newer copy wins, and a deletion on one device
/// follows on the others (SyncPlan in Core/CloudRules.swift). Undo history stays with each device. Backups
/// still work as before.
actor StorySync {
    static let shared = StorySync()
    static let changed = Notification.Name("StorySync.changed")      // files on this phone changed: refresh lists
    static let enabledKey = "storySync.enabled"
    nonisolated static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// The story open on the play screen: its files aren't replaced or deleted underneath it.
    @MainActor static var openStory: UUID?

    private struct State: Codable {
        var token: Data?
        var remote: [String: Date] = [:]          // every synced file in iCloud: path -> when it changed
        var names: [String: String] = [:]         // record name -> path
        var base: Set<String> = []                // paths on both sides after the last sync
    }

    private let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private let folders = ["Stories", "Universes", ThemeStore.folder]      // the player's own themes go with their stories
    private var state: State
    private var running = false
    private var zoneReady = false

    init() {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StorySync/state.json")
        state = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private var stateURL: URL { support.appendingPathComponent("StorySync/state.json") }
    private func url(_ path: String) -> URL { support.appendingPathComponent(path) }

    func sync() async {
        guard Self.enabled, !running else { return }
        guard await CloudTables.shared.isAvailable() else { return }
        let db = await CloudTables.shared.container.privateCloudDatabase
        running = true
        defer { running = false }
        let zone = CKRecordZone.ID(zoneName: CloudRules.libraryZone, ownerName: CKCurrentUserDefaultName)
        if !zoneReady {
            guard (try? await db.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: [])) != nil else { return }
            zoneReady = true
        }
        guard await fetchChanges(db, zone) else { return }      // never plan from a half-known iCloud

        let openID = await Self.openStory
        let open = openID.map { "Stories/\($0.uuidString)/" }
        func isOpen(_ path: String) -> Bool { open.map { path.hasPrefix($0) } ?? false }
        let local = scan()
        let plan = SyncPlan.plan(local: local, remote: state.remote, base: state.base)
        var changedHere = false

        // Up
        for chunk in plan.upload.chunked(20) {
            var records: [CKRecord] = [], temps: [URL] = [], sent: [CKRecord.ID: (path: String, date: Date)] = [:]
            for p in chunk {
                guard let data = try? Data(contentsOf: url(p)), let date = local[p],
                      let (record, temp) = CloudItem.record(p, data, updated: date, zone: zone) else { continue }
                records.append(record)
                if let temp { temps.append(temp) }
                sent[record.recordID] = (p, date)
            }
            if let result = try? await db.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys, atomically: false) {
                for (id, r) in result.saveResults {
                    if case .success = r, let s = sent[id] { state.remote[s.path] = s.date; state.names[id.recordName] = s.path }
                }
            }
            for t in temps { try? FileManager.default.removeItem(at: t) }
        }
        // Down
        for chunk in plan.download.filter({ !isOpen($0) }).chunked(20) {
            guard let results = try? await db.records(for: chunk.map { CloudItem.id($0, zone: zone) }) else { continue }
            for (_, r) in results {
                guard case .success(let record) = r, let p = CloudItem.path(record), CloudRules.syncs(p),
                      let data = CloudItem.data(record) else { continue }
                let target = url(p)
                try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard (try? data.write(to: target, options: .atomic)) != nil else { continue }
                let date = CloudItem.updated(record) ?? Date()
                try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: target.path)
                state.remote[p] = date
                changedHere = true
            }
        }
        // Deleted on another device
        var keptForNow: Set<String> = []
        for p in plan.deleteLocal {
            let waits = LookFile.successor(of: p).map { !FileManager.default.fileExists(atPath: url($0).path) } ?? false
            if isOpen(p) || waits { keptForNow.insert(p); continue }
            try? FileManager.default.removeItem(at: url(p))
            changedHere = true
        }
        // Deleted on this device
        for chunk in plan.deleteRemote.chunked(50) {
            let ids = chunk.map { CloudItem.id($0, zone: zone) }
            guard let result = try? await db.modifyRecords(saving: [], deleting: ids, savePolicy: .allKeys, atomically: false) else { continue }
            for (id, r) in result.deleteResults {
                if case .success = r, let p = state.names.removeValue(forKey: id.recordName) { state.remote[p] = nil }
            }
        }

        state.base = SyncPlan.base(local: Set(scan().keys), remote: Set(state.remote.keys)).union(keptForNow)
        save()
        if changedHere {
            await MainActor.run { NotificationCenter.default.post(name: Self.changed, object: nil) }
        }
    }

    /// Catches up with what changed in iCloud since last time. False if it couldn't.
    private func fetchChanges(_ db: CKDatabase, _ zone: CKRecordZone.ID) async -> Bool {
        var token = state.token.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        while true {
            do {
                let c = try await db.recordZoneChanges(inZoneWith: zone, since: token, desiredKeys: ["path", "updated"], resultsLimit: nil)
                for (id, r) in c.modificationResultsByID {
                    if case .success(let m) = r, let p = CloudItem.path(m.record) {
                        state.remote[p] = CloudItem.updated(m.record) ?? Date()
                        state.names[id.recordName] = p
                    }
                }
                for d in c.deletions {
                    if let p = state.names.removeValue(forKey: d.recordID.recordName) { state.remote[p] = nil }
                }
                token = c.changeToken
                if !c.moreComing { break }
            } catch let e as CKError where e.code == .changeTokenExpired {
                token = nil
                state.remote = [:]
                state.names = [:]
            } catch {
                return false
            }
        }
        state.token = token.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
        return true
    }

    /// The synced files on this phone, with when each last changed.
    private func scan() -> [String: Date] {
        var out: [String: Date] = [:]
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        for folder in folders {
            let root = support.appendingPathComponent(folder, isDirectory: true).resolvingSymlinksInPath()
            guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { continue }
            for case let file as URL in files {
                guard let v = try? file.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
                let full = file.resolvingSymlinksInPath().path
                guard full.hasPrefix(root.path + "/") else { continue }
                let path = folder + "/" + full.dropFirst(root.path.count + 1)
                if CloudRules.syncs(path) { out[path] = v.contentModificationDate ?? .distantPast }
            }
        }
        return out
    }

    private func save() {
        try? FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: stateURL, options: .atomic) }
    }
}

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
