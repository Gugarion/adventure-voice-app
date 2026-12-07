import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A table kept by the table service someone runs on their own computer (host/table-service in this repo),
/// so phones without iCloud, Android and desktop players can share it too. The service keeps bytes by path;
/// the app has already signed and sealed what it writes.
actor HTTPDrop: TableDrop {
    let base: URL
    private let token: String
    private let session: URLSession

    /// `base` is the service's address, such as http://127.0.0.1:8790; `token` is the one it printed on first start.
    init(base: URL, token: String, session: URLSession = .shared) {
        self.base = base
        self.token = token
        self.session = session
    }

    /// The service's own path rules, checked here too so a bad path never leaves the phone: 1 to 16 parts,
    /// each 1 to 128 of letters, digits, ".", "_" and "-", not starting with a dot; 512 characters at most.
    static func isValid(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard path.utf8.count <= 512, (1...16).contains(parts.count) else { return false }
        return parts.allSatisfy { part in
            (1...128).contains(part.utf8.count) && part.first != "."
                && part.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0)) }
        }
    }

    func read(_ path: String) async -> Data? {
        guard Self.isValid(path), let (data, status) = await send("GET", "files/" + path) else { return nil }
        return status == 200 ? data : nil
    }

    /// False when the service didn't take it (not reachable, refused), so the caller can try again.
    @discardableResult
    func write(_ path: String, _ data: Data) async -> Bool {
        guard Self.isValid(path), let (_, status) = await send("PUT", "files/" + path, body: data) else { return false }
        return (200..<300).contains(status)
    }

    func remove(_ path: String) async {
        guard Self.isValid(path) else { return }
        _ = await send("DELETE", "files/" + path)
    }

    func list(_ dir: String) async -> [String] {
        guard dir.isEmpty || Self.isValid(dir),
              let (data, status) = await send("GET", "list", query: [URLQueryItem(name: "dir", value: dir)]),
              status == 200, let listing = try? JSONDecoder().decode(Listing.self, from: data) else { return [] }
        return listing.files.map(\.name).filter { $0.hasSuffix(".json") }.sorted()
    }

    /// What /list answers. `updated` (seconds since 1970) and `size` are there for callers that want them.
    struct Listing: Decodable {
        struct File: Decodable { let name: String; let size: Int?; let updated: Double? }
        let files: [File]
    }

    /// One request; nil when the service couldn't be reached at all.
    private func send(_ method: String, _ route: String, query: [URLQueryItem] = [], body: Data? = nil) async -> (Data, Int)? {
        guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        parts.path = (parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path) + "/" + route
        if !query.isEmpty { parts.queryItems = query }
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            request.setValue(String(body.count), forHTTPHeaderField: "Content-Length")
        }
        guard let (data, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
        return (data, status)
    }
}
