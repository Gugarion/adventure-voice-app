#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// Plain rules for keeping files in iCloud (CloudKit): shared tables and story sync both store each file as
/// one record, named after its path. No CloudKit code here, so it's under test.
enum CloudRules {
    /// The one record type: a file, with its path, when it last changed, and its bytes (or an asset when big).
    static let recordType = "Item"
    /// Files up to this size go inside the record; bigger ones (pictures, voice clips) go as an asset.
    static let inlineLimit = 200_000
    /// The private zone holding the owner's stories and universes.
    static let libraryZone = "library"

    /// A record name for a path: the same on every phone, short, and only letters and digits.
    static func recordName(_ path: String) -> String {
        "f" + SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The folder a path is in ("" at the top).
    static func dir(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    /// The last part of a path.
    static func name(_ path: String) -> String {
        path.lastIndex(of: "/").map { String(path[path.index(after: $0)...]) } ?? path
    }

    /// When a player's move file was written, in seconds, from its name ("<phone>-<milliseconds>.json"). The
    /// move's own date is only to the second, so two moves in the same second (a vote and the "still here"
    /// signal sent every few seconds) looked like one, and the second was dropped as a copy.
    static func moveTime(_ name: String) -> Double? {
        guard name.hasSuffix(".json"), let dash = name.lastIndex(of: "-") else { return nil }
        let digits = name[name.index(after: dash)...].dropLast(5)
        return Double(digits).map { $0 / 1000 }
    }

    /// The name of a move's file: the phone that sends it, and when.
    static func moveFile(phone: String, at date: Date) -> String {
        "\(phone)-\(Int(date.timeIntervalSince1970 * 1000)).json"
    }

    /// The name of a finished chapter's page: its number and a mark of what's in it. A page that changes is a new file,
    /// so a phone sees by the name alone whether it has it.
    static func chapterFile(_ number: Int, _ data: Data) -> String {
        "\(number)-" + SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined() + ".json"
    }

    /// The chapter a page's file is of. A page from a host nearby has only the number ("3.json").
    static func chapter(ofFile name: String) -> Int? {
        name.hasSuffix(".json") ? Int(name.dropLast(5).prefix { $0 != "-" }) : nil
    }

    /// The shared pages to remove: of chapters that aren't finished any more, and older ones of a chapter whose page
    /// has been made since (`made`, its file by chapter).
    static func staleChapters(_ shared: Set<String>, finished: Set<Int>, made: [Int: String]) -> [String] {
        shared.filter { file in
            guard let n = chapter(ofFile: file), finished.contains(n) else { return true }
            return made[n].map { $0 != file } ?? false
        }.sorted()
    }

    /// The phone a move file is from: everything before the last dash of its name (a phone's id can hold dashes).
    /// Nil when the name has no time.
    static func moveSender(_ path: String) -> String? {
        let file = name(path)
        guard moveTime(file) != nil, let dash = file.lastIndex(of: "-"), dash > file.startIndex else { return nil }
        return String(file[..<dash])
    }

    /// Whether a player's phone may trust a file in a shared table's zone: only what the zone's owner, the host,
    /// wrote last. iCloud says who that was, not the app that wrote it. The owner's own phone (whose zones belong
    /// to `me`, iCloud's name for the signed-in user) reads files from everyone: moves are checked by signature.
    static func fromHost(editor: String?, zoneOwner: String, me: String) -> Bool {
        zoneOwner == me || editor == zoneOwner
    }

    /// What a push from iCloud is for, by the subscription that sent it: a table shared with this phone
    /// ("shared-changes"), or this phone's own zones, its hosted tables' moves and its synced stories
    /// ("private-changes"). An unknown one does both.
    static func pushWork(_ subscriptionID: String?) -> (table: Bool, stories: Bool) {
        (table: subscriptionID != "private-changes", stories: subscriptionID != "shared-changes")
    }

    /// Each shared table is its own zone, shared as a whole: "table-<story id>".
    static func zoneName(_ story: UUID) -> String { "table-" + story.uuidString }

    static func story(fromZone name: String) -> UUID? {
        guard name.hasPrefix("table-") else { return nil }
        return UUID(uuidString: String(name.dropFirst(6)))
    }

    /// Whether a file in the stories folders is synced: not undo history (it stays with the phone it was
    /// made on), files kept aside after a read error, or bookkeeping.
    static func syncs(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard let last = parts.last, parts.count >= 2 else { return false }
        if parts.contains("rewind") { return false }
        if parts.contains(where: { $0.hasPrefix(".") }) { return false }      // a universe being replaced
        if last == "unsent.json" { return false }          // goes with the restore points, which stay on the phone
        if last.contains(".bad-") || last.hasPrefix(".") || last == "format.json" { return false }
        if CharacterPhotoRules.isPhotoFile(String(last)) { return false }      // players' photos stay on the phone
        if SheetFixRules.isDraftFile(String(last)) || last == SheetFixRules.draftsFile { return false }   // the host's drafts
        if last == FailedSheet.fileName { return false }        // about this phone's painter
        return true
    }
}

/// What a story sync does, worked out from the files on this phone, the files in iCloud (each with when it
/// last changed) and the paths both had after the last sync. The newer copy wins; a file missing on one side
/// that both had last time was deleted there, so it's deleted on the other.
struct SyncPlan: Equatable {
    var upload: [String] = []
    var download: [String] = []
    var deleteLocal: [String] = []
    var deleteRemote: [String] = []

    /// Copies whose dates are this close are the same copy (file systems round dates differently).
    static let tolerance: TimeInterval = 1

    static func plan(local: [String: Date], remote: [String: Date], base: Set<String>) -> SyncPlan {
        var p = SyncPlan()
        for path in Set(local.keys).union(remote.keys).sorted() {
            switch (local[path], remote[path]) {
            case let (l?, r?):
                if l.timeIntervalSince(r) > tolerance { p.upload.append(path) }
                else if r.timeIntervalSince(l) > tolerance { p.download.append(path) }
            case (.some, nil):
                if base.contains(path) { p.deleteLocal.append(path) } else { p.upload.append(path) }
            case (nil, .some):
                if base.contains(path) { p.deleteRemote.append(path) } else { p.download.append(path) }
            case (nil, nil):
                break
            }
        }
        return p
    }

    /// The paths to remember for next time: only those now on both sides. A failed upload or download
    /// is left out, so next time it's tried again instead of being taken for a deletion.
    static func base(local: Set<String>, remote: Set<String>) -> Set<String> { local.intersection(remote) }
}
