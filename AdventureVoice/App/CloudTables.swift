import CloudKit
import UIKit

/// Shared tables over iCloud (signed build only). The host shares the table's zone; players accept the
/// invite in iOS and play from their shared database. iCloud pushes every change to the other phones, which
/// wakes a closed app (unless it was swiped away) so it can say "Your turn" itself.
@MainActor
final class CloudTables {
    static let shared = CloudTables()

    lazy var container = CKContainer(identifier: "iCloud." + (Bundle.main.bundleIdentifier ?? ""))
    weak var host: DropHost?             // the host's table, to pick up moves as soon as they arrive
    weak var guest: TableGuest?          // this phone at a table, to show changes as soon as they arrive
    private var subscribed = false

    static let unavailable = "Sharing over iCloud needs iCloud signed in on this iPhone (Settings > your name > iCloud)."

    /// The build has iCloud and this iPhone is signed in.
    func isAvailable() async -> Bool {
        guard SignedBuild.isSigned else { return false }
        return (try? await container.accountStatus()) == .available
    }

    /// Asks iCloud to wake this phone when anything changes: the host's own zones (players' moves, and stories
    /// synced from the owner's other devices) and the tables shared with it. Silent pushes; the app decides
    /// what to tell the player.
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
        subscribed = mine != nil && theirs != nil
    }

    /// A push from iCloud: something changed at a table or in the synced stories.
    func handlePush(_ userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard CKNotification(fromRemoteNotificationDictionary: userInfo) != nil else { return .noData }
        host?.checkNow()
        if let guest, guest.usesDrop { await guest.refreshFromDrop() }
        await notifyTurns()
        await StorySync.shared.sync()
        return .newData
    }

    // MARK: Joining (player's phone)

    /// The player accepted an invite: join the shared zone, remember it, and go to the table.
    func accept(_ metadata: CKShare.Metadata) async {
        do {
            _ = try await container.accept(metadata)
        } catch {
            guest?.notice = "Couldn't accept the invite: \(error.localizedDescription)"
            return
        }
        let zone = metadata.share.recordID.zoneID
        guard let story = CloudRules.story(fromZone: zone.zoneName) else { return }
        Self.saveZone(zone, for: story)
        await subscribe()
        _ = await UIApplication.shared.open(RejoinLink(table: story, mode: .cloud).url)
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
    func sharedTables() async -> [DropFound] {
        guard await isAvailable(), let zones = try? await container.sharedCloudDatabase.allRecordZones() else { return [] }
        var found: [DropFound] = []
        for zone in zones {
            guard let story = CloudRules.story(fromZone: zone.zoneID.zoneName) else { continue }
            Self.saveZone(zone.zoneID, for: story)
            let drop = CloudDrop(db: container.sharedCloudDatabase, zone: zone.zoneID)
            if let t = TableCodec.decode(FolderTable.self, await drop.read("\(story.uuidString)/table.json")) {
                found.append(DropFound(story: story.uuidString, title: t.state.title))
            }
        }
        return found
    }

    // MARK: "Your turn" while the app is closed

    /// After a push with the app not on screen: for each table this phone has a seat at (and isn't showing
    /// right now), says so when it's this player's turn or a vote is open. Once per turn.
    func notifyTurns() async {
        guard UIApplication.shared.applicationState != .active else { return }
        let owners = UserDefaults.standard.dictionary(forKey: Self.zonesKey) as? [String: String] ?? [:]
        for (storyText, _) in owners {
            guard let story = UUID(uuidString: storyText), story.uuidString != TableGuest.activeStory,
                  let zone = Self.savedZone(story) else { continue }
            let drop = CloudDrop(db: container.sharedCloudDatabase, zone: zone)
            guard let table = TableCodec.decode(FolderTable.self, await drop.read("\(storyText)/table.json")),
                  let mine = table.claims[TableCodec.phoneID] else { continue }
            let status = table.state.activityStatus(mine: mine)
            guard status.phase == .yourTurn || status.phase == .vote else { continue }
            let key = "\(table.state.chapter):\(table.state.entries.last?.id ?? 0):\(status.phase.rawValue)"
            let toldKey = "cloud.told.\(storyText)"
            guard UserDefaults.standard.string(forKey: toldKey) != key else { continue }
            UserDefaults.standard.set(key, forKey: toldKey)
            StayActive.alert(table.state.title, status.headline, id: "cloud-\(storyText)",
                             link: RejoinLink(table: story, mode: .cloud).url)
        }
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
            cloud.connect(CloudDrop(db: db, zone: zone), name: "iCloud")
            cloudTables.host = cloud
            await cloudTables.subscribe()
            return nil
        } catch {
            return "Couldn't share this table over iCloud: \(error.localizedDescription)"
        }
    }

    /// Stops sharing: the table's zone (and the invite) is deleted from iCloud. The story stays on this phone.
    func stopCloudTable() async {
        cloud.disconnect()
        updateParty { $0.cloudShareURL = nil }
        _ = try? await CloudTables.shared.container.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [cloudZone])
    }

    /// Picks the shared table back up when the story opens.
    func resumeCloud() {
        guard SignedBuild.isSigned, party.cloudShareURL != nil, !cloud.isConnected else { return }
        cloud.connect(CloudDrop(db: CloudTables.shared.container.privateCloudDatabase, zone: cloudZone), name: "iCloud")
        CloudTables.shared.host = cloud
        Task { await CloudTables.shared.subscribe() }
    }
}
