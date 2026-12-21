import CloudKit
import UIKit
import UserNotifications

/// "Your turn" (and private message) notifications for iCloud tables that reach a phone even when the app was swiped away. A silent
/// push can't do that, and a shared database only allows whole-database subscriptions, which can't be aimed at
/// one player. So the host's phone leaves each player who is up a small `Nudge` record in the app's public
/// database (one per player per table, overwritten each turn), and each phone subscribes to the nudges
/// addressed to it, which iCloud shows as a normal notification. Anyone using the app can read the public
/// database, so a nudge holds nothing about the story: the app's name, a line like "Your turn", and the random
/// story and phone ids. Tapping it opens the table.
extension CloudTables {
    static let nudgeType = "Nudge"
    static let nudgeCategory = "nudge"

    /// Subscribes this phone to the nudges addressed to it. False when the subscription couldn't be saved.
    func subscribeToNudges() async -> Bool {
        let me = TableCodec.phoneID
        guard !me.isEmpty else { return false }          // woken before the phone's first unlock: at the next launch
        let predicate = NSPredicate(format: "to == %@", me)
        let s = CKQuerySubscription(recordType: Self.nudgeType, predicate: predicate, subscriptionID: "nudges",
                                    options: [.firesOnRecordCreation, .firesOnRecordUpdate])
        let info = CKSubscription.NotificationInfo()
        info.titleLocalizationKey = "%1$@"          // no strings file has these keys, so the record's own text is shown
        info.titleLocalizationArgs = ["title"]
        info.alertLocalizationKey = "%1$@"
        info.alertLocalizationArgs = ["body"]
        info.soundName = "default"
        info.desiredKeys = ["story"]
        info.category = Self.nudgeCategory
        s.notificationInfo = info
        return (try? await container.publicCloudDatabase.modifySubscriptions(saving: [s], deleting: [])) != nil
    }

    /// Asks once to show notifications, so "Your turn" can reach a player whose app is closed.
    static func askForNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: The host's phone

    /// After the host publishes the table: a nudge for each player who is up and hasn't been told about this turn.
    func sendNudges(_ table: SharedTable, story: String) async {
        let statuses = table.claims.mapValues { table.state.activityStatus(mine: $0) }
        let sentKey = "nudge.sent.\(story)"
        var sent = UserDefaults.standard.dictionary(forKey: sentKey) as? [String: String] ?? [:]
        // Players who left the table: their last nudge goes.
        let gone = sent.keys.filter { table.claims[$0] == nil }
        if !gone.isEmpty {
            let ids = gone.map { CKRecord.ID(recordName: NudgeRules.recordName(story: story, phone: $0)) }
            if (try? await container.publicCloudDatabase.modifyRecords(saving: [], deleting: ids)) != nil {
                for phone in gone { sent[phone] = nil }
                UserDefaults.standard.set(sent, forKey: sentKey)
            }
        }
        let last = table.state.entries.last
        var due = NudgeRules.due(statuses: statuses, chapter: table.state.chapter, lastEntry: last?.id, text: last?.text ?? "",
                                 anyoneCanAct: table.state.mode == .narrative,
                                 sent: sent, host: TableCodec.phoneID)
        if let undo = table.state.undo {
            let asked = table.claims.filter { undo.waitingOn.contains($0.value) }.map(\.key)
            due = NudgeRules.withUndoAsks(due, asked: asked, undo: undo.pointID, sent: sent)
        }
        guard !due.isEmpty else { return }
        let records = due.map { n -> CKRecord in
            let r = CKRecord(recordType: Self.nudgeType,
                             recordID: CKRecord.ID(recordName: NudgeRules.recordName(story: story, phone: n.phone)))
            r["to"] = n.phone as CKRecordValue
            r["story"] = story as CKRecordValue
            r["title"] = "Adventure Together" as CKRecordValue        // never the story's title: the public database is readable
            r["body"] = n.body as CKRecordValue
            return r
        }
        // Overwrite last turn's nudge without fetching it first.
        guard let result = try? await container.publicCloudDatabase.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys)
        else { return }
        for n in due where (try? result.saveResults[CKRecord.ID(recordName: NudgeRules.recordName(story: story, phone: n.phone))]?.get()) != nil {
            sent[n.phone] = n.key
        }
        UserDefaults.standard.set(sent, forKey: sentKey)
    }

    /// After the host publishes: a nudge for each player with a new private message or answer they haven't
    /// read, once per item. Players who left lose theirs.
    func sendPrivateNudges(_ unread: [NudgeRules.Unread], phones: Set<String>, story: String) async {
        let db = container.publicCloudDatabase
        let sentKey = "nudge.inbox.\(story)"
        var sent = UserDefaults.standard.dictionary(forKey: sentKey) as? [String: String] ?? [:]
        let gone = sent.keys.filter { !phones.contains($0) }
        if !gone.isEmpty {
            let ids = gone.map { CKRecord.ID(recordName: NudgeRules.privateRecordName(story: story, phone: $0)) }
            if (try? await db.modifyRecords(saving: [], deleting: ids)) != nil {
                for phone in gone { sent[phone] = nil }
                UserDefaults.standard.set(sent, forKey: sentKey)
            }
        }
        let due = NudgeRules.privateDue(unread, sent: sent, host: TableCodec.phoneID)
        guard !due.isEmpty else { return }
        let records = due.map { n -> CKRecord in
            let r = CKRecord(recordType: Self.nudgeType,
                             recordID: CKRecord.ID(recordName: NudgeRules.privateRecordName(story: story, phone: n.phone)))
            r["to"] = n.phone as CKRecordValue
            r["story"] = story as CKRecordValue
            r["title"] = "Adventure Together" as CKRecordValue        // generic: the public database is readable
            r["body"] = n.body as CKRecordValue
            return r
        }
        guard let result = try? await db.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys) else { return }
        for n in due where (try? result.saveResults[CKRecord.ID(recordName: NudgeRules.privateRecordName(story: story, phone: n.phone))]?.get()) != nil {
            sent[n.phone] = n.key
        }
        UserDefaults.standard.set(sent, forKey: sentKey)
    }

    /// The table ended: its nudges go too.
    func clearNudges(story: String, phones: [String]) async {
        UserDefaults.standard.removeObject(forKey: "nudge.sent.\(story)")
        UserDefaults.standard.removeObject(forKey: "nudge.inbox.\(story)")
        let ids = phones.flatMap { phone in
            [NudgeRules.recordName(story: story, phone: phone), NudgeRules.privateRecordName(story: story, phone: phone)]
                .map { CKRecord.ID(recordName: $0) }
        }
        guard !ids.isEmpty else { return }
        _ = try? await container.publicCloudDatabase.modifyRecords(saving: [], deleting: ids)
    }

    // MARK: A nudge arriving

    /// The story a nudge notification is about.
    nonisolated static func nudgeStory(_ userInfo: [AnyHashable: Any]) -> UUID? {
        guard let n = CKNotification(fromRemoteNotificationDictionary: userInfo) as? CKQueryNotification,
              n.subscriptionID == "nudges" else { return nil }
        return (n.recordFields?["story"] as? String).flatMap(UUID.init(uuidString:))
    }
}
