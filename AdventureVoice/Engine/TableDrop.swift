import Foundation

/// Where a shared table's files live. The host's device and each player's device read and write the same small
/// files by path, each file written by one device only; that is all a table needs from the outside world.
/// iCloud is one such place (CloudDrop on Apple devices). A folder is another (FolderDrop), and so is any
/// service that can keep files by path.
protocol TableDrop: Sendable {
    func read(_ path: String) async -> Data?
    /// False when the file couldn't be stored just now, so the caller can try again.
    @discardableResult func write(_ path: String, _ data: Data) async -> Bool
    func remove(_ path: String) async
    /// The names of the .json files directly in a folder, in order.
    func list(_ dir: String) async -> [String]
}

/// A table kept in a folder on disk. Used by tests, and by anything that serves a table from its own storage.
actor FolderDrop: TableDrop {
    let root: URL
    private let fm = FileManager.default

    init(root: URL) {
        self.root = root
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// A path stays inside the table's folder: no empty parts, no "." or "..", no backslashes.
    private func url(_ path: String) -> URL? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, !path.contains("\\"),
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
        return parts.reduce(root) { $0.appendingPathComponent(String($1)) }
    }

    func read(_ path: String) async -> Data? {
        guard let u = url(path) else { return nil }
        return try? Data(contentsOf: u)
    }

    @discardableResult
    func write(_ path: String, _ data: Data) async -> Bool {
        guard let u = url(path) else { return false }
        do {
            try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: u, options: .atomic)      // a reader never sees half a file
            return true
        } catch {
            return false
        }
    }

    func remove(_ path: String) async {
        guard let u = url(path) else { return }
        try? fm.removeItem(at: u)
    }

    func list(_ dir: String) async -> [String] {
        guard let folder = dir.isEmpty ? root : url(dir) else { return [] }
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.sorted()
    }
}
