import ActivityKit
import Foundation

/// Starts, updates and ends the table's Live Activity on this phone. Updates are bunched up (a streaming DM
/// reply changes the table many times a second) and only sent when what's shown changes. Does nothing in a
/// build without the widget extension (the AltStore build leaves it out) or when Live Activities are off.
@MainActor
final class TableActivityController {
    static let shared = TableActivityController()

    private var activity: Activity<TableActivityAttributes>?
    private var shown: TableActivityStatus?
    private var pending: (() -> (status: TableActivityStatus, attributes: TableActivityAttributes)?)?
    private var scheduled = false

    /// The widget extension is in the app (it carries the Live Activity's look).
    static let hasWidget: Bool = {
        guard let plugins = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) else { return false }
        return items.contains { $0.pathExtension == "appex" }
    }()

    static var available: Bool { hasWidget && ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Ends any activity left over from before the app was closed.
    func start() {
        guard Self.hasWidget else { return }
        for a in Activity<TableActivityAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Asks for an update; `make` is called a moment later with the table as it is then (nil: no activity).
    func refresh(_ make: @escaping () -> (status: TableActivityStatus, attributes: TableActivityAttributes)?) {
        guard Self.available else { return }
        pending = make
        guard !scheduled else { return }
        scheduled = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            scheduled = false
            guard let make = pending else { return }
            pending = nil
            if let next = make() { show(next.status, next.attributes) } else { end() }
        }
    }

    private func show(_ status: TableActivityStatus, _ attributes: TableActivityAttributes) {
        if let a = activity, a.attributes.tableID == attributes.tableID {
            guard status != shown else { return }
            shown = status
            Task { await a.update(ActivityContent(state: status, staleDate: nil)) }
            return
        }
        end()
        // Starting one only works while the app is on screen; it's tried again on the next change.
        guard let a = try? Activity.request(attributes: attributes, content: ActivityContent(state: status, staleDate: nil), pushType: nil) else { return }
        activity = a
        shown = status
    }

    func end() {
        pending = nil
        guard let a = activity else { return }
        activity = nil
        shown = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }
}
