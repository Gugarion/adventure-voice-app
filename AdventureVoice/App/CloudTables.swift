import CloudKit
import UIKit

/// Shared tables over iCloud. The host shares the table's zone; players accept the invite in iOS and play
/// from their shared database. iCloud's silent pushes bring changes to phones with the app running; "Your
/// turn" reaches a closed app as a nudge (TurnNudges.swift).
@MainActor
final class CloudTables {
    static let shared = CloudTables()

    lazy var container = CKContainer(identifier: "iCloud." + (Bundle.main.bundleIdentifier ?? ""))
    weak var host: CloudHost?             // the host's table, to pick up moves as soon as they arrive
    weak var guest: TableGuest?          // this phone at a table, to show changes as soon as they arrive
    private var subscribed = false

    static let unavailable = "Sharing over iCloud needs iCloud signed in on this iPhone (Settings > your name > iCloud)."

    /// This iPhone is signed in to iCloud.
    func isAvailable() async -> Bool {
        guard !TestLaunch.layoutGallery else { return false }       // the container would stop an unsigned test build
        return (try? await container.accountStatus()) == .available
    }

    /// Asks iCloud to wake this phone when anything changes: the host's own zones (players' moves, and stories
    /// synced from the owner's other devices) and the tables shared with it, with silent pushes; and to show
    /// the nudges addressed to this phone.
    func subscribe() async {
        guard !subscribed, await isAvailable() else { return }
        func subscription(_ id: String) -> CKDatabaseSubscription {
            let s = CKDatabaseSubscription(subscriptionID: id)
            let info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true
            s.notificationInfo = info
            return s
        }
        let mine = try? await container.privateCloudDatabase.modifySubscriptions(saving: [subscription("private-changes")], deleting: [])
        let theirs = try? await container.sharedCloudDatabase.modifySubscriptions(saving: [subscription("shared-changes")], deleting: [])
        let nudges = await subscribeToNudges()
        subscribed = mine != nil && theirs != nil && nudges
    }

    /// A push from iCloud: something changed at a table or in the synced stories.
    /// Only the work the push is for, and finished within iOS's time for it: a joined phone used to sync every
    /// story too on each push from the table, which could run past the limit, and iOS then sends that phone
    /// fewer pushes.
    func handlePush(_ userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard let note = CKNotification(fromRemoteNotificationDictionary: userInfo) else { return .noData }
        let work = CloudRules.pushWork(note.subscriptionID)
        host?.checkNow()
        if work.table, let guest, guest.usesCloud { await guest.refreshFromCloud() }
        if work.stories { await Self.wait(Task { await StorySync.shared.sync() }, upTo: 20) }   // the owner's own stories
        return .newData
    }

    /// Waits for a task, but no longer than `seconds` (it carries on after that if the app keeps running).
    private static func wait(_ task: Task<Void, Never>, upTo seconds: Double) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let once = OnceContinuation(c)
            Task { await task.value; once.resume() }
            Task { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)); once.resume() }
        }
    }

    /// A shared table ended (sharing stopped, or the story was deleted): its zone, invite and nudges leave iCloud.
    func endTable(_ story: UUID, phones: [String]) async {
        guard await isAvailable() else { return }
        await clearNudges(story: story.uuidString, phones: phones)
        let zone = CKRecordZone.ID(zoneName: CloudRules.zoneName(story), ownerName: CKCurrentUserDefaultName)
        _ = try? await container.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [zone])
    }

    // MARK: Joining (player's phone)

    /// An iCloud invite that came inside a join link or was pasted: iCloud is asked about it, then it is accepted
    /// just like an invite tapped in Messages. Returns a problem to show, or nil.
    func open(_ invite: ICloudInvite) async -> String? {
        guard await isAvailable() else { return Self.unavailable }
        let metadata: CKShare.Metadata
        do {
            metadata = try await container.shareMetadata(for: invite.url)
        } catch {
            return "Couldn't open this invite. Ask the host to send it again."
        }
        return await accept(metadata)
    }

    /// The player accepted an invite: join the shared zone, remember it, and go to the table.
    /// Returns a problem to show, or nil (also told to the table screen, if one is open).
    @discardableResult
    func accept(_ metadata: CKShare.Metadata) async -> String? {
        do {
            _ = try await container.accept(metadata)
        } catch {
            let problem = "Couldn't accept the invite: \(error.localizedDescription)"
            guest?.notice = problem
            return problem
        }
        let zone = metadata.share.recordID.zoneID
        guard let story = CloudRules.story(fromZone: zone.zoneName) else { return "This invite isn't for an Adventure Together table." }
        Self.saveZone(zone, for: story)
        Self.askForNotifications()
        await subscribe()
        _ = await UIApplication.shared.open(RejoinLink(table: story, mode: .cloud).url)
        return nil
    }

    private static let zonesKey = "cloud.tables"          // story id -> the host's iCloud user (zone owner)

    static func savedZone(_ story: UUID) -> CKRecordZone.ID? {
        let owners = UserDefaults.standard.dictionary(forKey: zonesKey) as? [String: String] ?? [:]
        return owners[story.uuidString].map { CKRecordZone.ID(zoneName: CloudRules.zoneName(story), ownerName: $0) }
    }

    static func saveZone(_ zone: CKRecordZone.ID, for story: UUID) {
        var owners = UserDefaults.standard.dictionary(forKey: zonesKey) as? [String: String] ?? [:]
        owners[story.uuidString] = zone.ownerName
        UserDefaults.standard.set(owners, forKey: zonesKey)
    }

    static func forgetZone(_ story: UUID) {
        var owners = UserDefaults.standard.dictionary(forKey: zonesKey) as? [String: String] ?? [:]
        owners[story.uuidString] = nil
        UserDefaults.standard.set(owners, forKey: zonesKey)
    }

    /// Every table shared with this phone, with its title, from iCloud (also finds ones accepted on the web).
    func sharedTables() async -> [CloudTableFound] {
        guard await isAvailable(), let zones = try? await container.sharedCloudDatabase.allRecordZones() else { return [] }
        var found: [CloudTableFound] = []
        for zone in zones {
            guard let story = CloudRules.story(fromZone: zone.zoneID.zoneName) else { continue }
            Self.saveZone(zone.zoneID, for: story)
            let files = CloudDrop(db: container.sharedCloudDatabase, zone: zone.zoneID)
            if let t = TableCodec.decode(SharedTable.self, await files.read("\(story.uuidString)/table.json")) {
                found.append(CloudTableFound(story: story.uuidString, title: t.state.title))
            }
        }
        return found
    }
}

// MARK: Hosting (the host's phone)

extension GameSession {
    private var cloudZone: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: CloudRules.zoneName(story.id), ownerName: CKCurrentUserDefaultName)
    }

    /// Shares this table over iCloud: a zone of its own in the host's iCloud, shared as a whole with anyone
    /// who has the invite link. Returns a problem to show, or nil.
    func useCloudTable() async -> String? {
        let cloudTables = CloudTables.shared
        guard await cloudTables.isAvailable() else { return CloudTables.unavailable }
        let db = cloudTables.container.privateCloudDatabase
        let zone = cloudZone
        do {
            _ = try await db.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: [])
            var share = (try? await db.record(for: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone))) as? CKShare
            if share == nil {
                let new = CKShare(recordZoneID: zone)
                new[CKShare.SystemFieldKey.title] = story.title as CKRecordValue
                new.publicPermission = .readWrite         // anyone with the link can join; seats work as before
                let result = try await db.modifyRecords(saving: [new], deleting: [])
                share = try result.saveResults[new.recordID]?.get() as? CKShare
            }
            guard let url = share?.url else { return "iCloud didn't make an invite link. Try again in a moment." }
            updateParty { $0.cloudShareURL = url.absoluteString }
            phoneCloud.connect(CloudDrop(db: db, zone: zone), name: "iCloud")
            cloudTables.host = phoneCloud
            await cloudTables.subscribe()
            return nil
        } catch {
            return "Couldn't share this table over iCloud: \(error.localizedDescription)"
        }
    }

    /// Stops sharing: the table's zone (and the invite) is deleted from iCloud. The story stays on this phone.
    func stopCloudTable() async {
        phoneCloud.disconnect()
        updateParty { $0.cloudShareURL = nil }
        await CloudTables.shared.endTable(story.id, phones: party.players.compactMap(\.deviceID))
    }

    /// Picks the shared table back up when the story opens.
    func resumeCloud() {
        guard party.cloudShareURL != nil, !cloud.isConnected else { return }
        phoneCloud.connect(CloudDrop(db: CloudTables.shared.container.privateCloudDatabase, zone: cloudZone), name: "iCloud")
        CloudTables.shared.host = phoneCloud
        Task { await CloudTables.shared.subscribe() }
    }
}
