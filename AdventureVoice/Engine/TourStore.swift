import Foundation

/// Which guided tours this device has finished or skipped (Device/tours.json). Per device, never synced: someone
/// who learned the basics on their phone may still want them on a new tablet.
final class TourStore {
    static let shared = TourStore(url: RecordFile<TourProgress>.appFile("tours.json"))
    private let file: RecordFile<TourProgress>

    init(url: URL) { file = RecordFile(url: url, empty: TourProgress()) }

    var progress: TourProgress { file.read() }

    /// The tour a trigger starts now, if any.
    func tour(for trigger: TourTrigger) -> Tour? { TourRules.tour(for: trigger, progress: progress) }

    func ended(_ id: TourID, _ end: TourEnd) {
        file.change { $0 = TourRules.ended(id, end, in: $0) }
    }

    func showAgain(_ ids: [TourID]) {
        file.change { $0 = TourRules.showAgain(ids, in: $0) }
    }
}
