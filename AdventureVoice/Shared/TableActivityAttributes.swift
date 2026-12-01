import ActivityKit
import Foundation

/// The Live Activity for an open table, shared by the app (which starts and updates it on the phone) and the
/// widget extension (which draws it). Updated locally only: no push server.
struct TableActivityAttributes: ActivityAttributes {
    typealias ContentState = TableActivityStatus
    var tableID: UUID
    var table: String          // the story's title
    var link: String           // adventurevoice://rejoin?... opened by tapping it
}
