import CloudKit
import CryptoKit
import Foundation

/// One file as a CloudKit record (CloudRules.recordType): its path, when it changed, and its bytes, kept
/// encrypted inside the record when small, or as an asset when big.
enum CloudItem {
    static func id(_ path: String, zone: CKRecordZone.ID) -> CKRecord.ID {
        CKRecord.ID(recordName: CloudRules.recordName(path), zoneID: zone)
    }

    /// A record holding `data`, or nil when a big file couldn't be put in one (the phone is full). The asset's
    /// temporary file, if any, is to be removed once the record is saved.
    static func record(_ path: String, _ data: Data, updated: Date, zone: CKRecordZone.ID) -> (record: CKRecord, temp: URL?)? {
        let r = CKRecord(recordType: CloudRules.recordType, recordID: id(path, zone: zone))
        r["path"] = path as CKRecordValue
        r["updated"] = updated as CKRecordValue
        guard data.count > CloudRules.inlineLimit else {
            r.encryptedValues["data"] = data as CKRecordValue
            return (r, nil)
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard (try? data.write(to: temp)) != nil else { return nil }
        r["file"] = CKAsset(fileURL: temp)
        return (r, temp)
    }

    static func data(_ r: CKRecord) -> Data? {
        if let d = r.encryptedValues["data"] as? Data { return d }
        if let url = (r["file"] as? CKAsset)?.fileURL { return try? Data(contentsOf: url) }
        return nil
    }

    static func path(_ r: CKRecord) -> String? { r["path"] as? String }
    static func updated(_ r: CKRecord) -> Date? { r["updated"] as? Date }
}

/// A shared table in iCloud: the host's phone and players' phones read and write the same files
/// (CloudHost.swift), as records in the table's zone. The host's copy is in their private
/// database; players reach it through their shared database once they've accepted the invite.
actor CloudDrop: TableDrop {
    let db: CKDatabase
    let zone: CKRecordZone.ID
    private var token: CKServerChangeToken?
    private var paths: [String: String] = [:]          // record name -> path, for every file in the zone
    private var written: [String: SHA256Digest] = [:]  // what this phone last wrote, so unchanged files aren't sent again

    init(db: CKDatabase, zone: CKRecordZone.ID) {
        self.db = db
        self.zone = zone
    }

    /// On a player's phone, only files the host wrote: anyone at the table can overwrite any file, and a table.json
    /// with another key in it would have players seal their moves for whoever put it there.
    func read(_ path: String) async -> Data? {
        guard let r = try? await db.record(for: CloudItem.id(path, zone: zone)),
              CloudRules.fromHost(editor: r.lastModifiedUserRecordID?.recordName, zoneOwner: zone.ownerName,
                                  me: CKCurrentUserDefaultName) else { return nil }
        return CloudItem.data(r)
    }

    /// Puts a file in iCloud. False when iCloud didn't take it (no signal, busy), so the caller can try again.
    @discardableResult
    func write(_ path: String, _ data: Data) async -> Bool {
        let digest = SHA256.hash(data: data)
        if written[path] == digest { return true }
        guard let (record, temp) = CloudItem.record(path, data, updated: Date(), zone: zone) else { return false }
        defer { if let temp { try? FileManager.default.removeItem(at: temp) } }
        guard let result = try? await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys),
              case .success = result.saveResults[record.recordID] else { return false }
        written[path] = digest
        paths[record.recordID.recordName] = path
        return true
    }

    func remove(_ path: String) async {
        let id = CloudItem.id(path, zone: zone)
        _ = try? await db.modifyRecords(saving: [], deleting: [id])
        paths[id.recordName] = nil
        written[path] = nil
    }

    func list(_ dir: String) async -> [String] {
        await catchUp()
        return paths.values.filter { CloudRules.dir($0) == dir && $0.hasSuffix(".json") }.map(CloudRules.name).sorted()
    }

    /// Brings the list of files up to date with the zone's changes since last time (paths only).
    private func catchUp() async {
        while true {
            do {
                let changes = try await db.recordZoneChanges(inZoneWith: zone, since: token, desiredKeys: ["path"], resultsLimit: nil)
                for (id, result) in changes.modificationResultsByID {
                    if case .success(let m) = result, let p = CloudItem.path(m.record) { paths[id.recordName] = p }
                }
                for d in changes.deletions { paths[d.recordID.recordName] = nil }
                token = changes.changeToken
                if !changes.moreComing { return }
            } catch let e as CKError where e.code == .changeTokenExpired {
                token = nil
                paths = [:]
            } catch {
                return
            }
        }
    }
}
