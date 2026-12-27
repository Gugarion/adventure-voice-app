import Foundation
import Network

/// Big downloads (voice models, the picture model) wait for Wi-Fi unless the player says otherwise: on mobile
/// data they're asked first, or allow it once in Settings > Storage.
final class DataSaver {
    static let shared = DataSaver()
    static let allowKey = "download.mobileData"

    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var expensive = false, lowData = false, connected = true

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock()
            self.expensive = path.isExpensive
            self.lowData = path.isConstrained
            self.connected = path.status == .satisfied
            self.lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "data-saver", qos: .utility))
    }

    /// On mobile data (or a hotspot) right now.
    static var onMobileData: Bool { shared.read(\.expensive) }
    /// The phone is in Low Data Mode here.
    static var isLowData: Bool { shared.read(\.lowData) }
    static var isConnected: Bool { shared.read(\.connected) }

    private func read(_ value: KeyPath<DataSaver, Bool>) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return self[keyPath: value]
    }

    /// Settings > Storage: download big files on mobile data too.
    static var allowsMobileData: Bool {
        get { UserDefaults.standard.bool(forKey: allowKey) }
        set { UserDefaults.standard.set(newValue, forKey: allowKey) }
    }

    /// A download over 100 MB may start now without asking.
    static var mayDownloadBig: Bool { !onMobileData || allowsMobileData }
}
