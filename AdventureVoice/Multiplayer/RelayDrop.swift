import Foundation

/// The table relay running on the host's computer (tools/table-relay), reached over https,
/// for example through Tailscale Funnel. Lets friends anywhere play live on their own phones.
struct RelayDrop: TableDrop {
    let base: URL
    let code: String

    /// "my-pc.tailnet.ts.net" or "https://my-pc.tailnet.ts.net/" -> a relay, or nil if it doesn't look like an address.
    init?(address: String, code: String) {
        var a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, c.count >= 12, c.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }), c.allSatisfy(\.isASCII) else { return nil }
        if !a.lowercased().hasPrefix("http") { a = "https://" + a }
        while a.hasSuffix("/") { a.removeLast() }
        guard let url = URL(string: a), url.host != nil else { return nil }
        base = url
        self.code = c
    }

    /// A new random table code, like "k7pf-3xq9-m2vd-wr6h".
    static func newCode() -> String {
        let letters = Array("abcdefghjkmnpqrstuvwxyz23456789")
        return (0..<4).map { _ in String((0..<4).map { _ in letters.randomElement()! }) }.joined(separator: "-")
    }

    private func url(_ path: String, query: String? = nil) -> URL {
        var u = base.appendingPathComponent("t").appendingPathComponent(code)
        for part in path.split(separator: "/") { u.appendPathComponent(String(part)) }
        if let query, var c = URLComponents(url: u, resolvingAgainstBaseURL: false) {
            c.path += "/"
            c.percentEncodedQuery = query
            return c.url ?? u
        }
        return u
    }

    private func call(_ method: String, _ url: URL, body: Data? = nil) async -> (Data, Int)? {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        r.httpMethod = method
        if let body { r.httpBody = body; r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        guard let result = try? await URLSession.shared.data(for: r),
              let status = (result.1 as? HTTPURLResponse)?.statusCode else { return nil }
        return (result.0, status)
    }

    func read(_ path: String) async -> Data? {
        guard let r = await call("GET", url(path)), r.1 == 200 else { return nil }
        return r.0
    }

    func write(_ path: String, _ data: Data) async { _ = await call("PUT", url(path), body: data) }

    func remove(_ path: String) async { _ = await call("DELETE", url(path)) }

    func list(_ dir: String) async -> [String] {
        guard let r = await call("GET", url(dir, query: "list")), r.1 == 200 else { return [] }
        return (try? JSONDecoder().decode([String].self, from: r.0)) ?? []
    }

    func stories() async -> [String] {
        guard let r = await call("GET", url("", query: "stories")), r.1 == 200 else { return [] }
        return (try? JSONDecoder().decode([String].self, from: r.0)) ?? []
    }

    /// Whether the relay answers at all, for a quick check when connecting.
    func reachable() async -> Bool { await call("GET", url("", query: "stories"))?.1 == 200 }
}

extension GameSession {
    /// Starts sharing this story live through the relay on the host's computer.
    func useRelay(address: String, code: String) async -> String? {
        guard let r = RelayDrop(address: address, code: code) else {
            return "That address or code doesn't look right. The code needs at least 12 letters, numbers or dashes."
        }
        guard await PCHelper.wake("relay", near: r.base) else {
            return "The PC helper couldn't start the relay within two minutes. Its log on the computer says why."
        }
        guard await r.reachable() else {
            return "Couldn't reach the relay at \(r.base.absoluteString). Check that relay.py and Tailscale are running on the computer."
        }
        updateParty { $0.relayAddress = r.base.absoluteString; $0.relayCode = r.code }
        relay.connect(r, name: r.base.host ?? r.base.absoluteString)
        return nil
    }

    func forgetRelay() {
        relay.disconnect()
        updateParty { $0.relayAddress = nil; $0.relayCode = nil }
    }

    func resumeRelay() {
        guard !relay.isConnected, let a = party.relayAddress, let c = party.relayCode, let r = RelayDrop(address: a, code: c) else { return }
        relay.connect(r, name: r.base.host ?? a)
        Task { _ = await PCHelper.wake("relay", near: r.base) }      // the helper may have stopped it while nobody played
    }
}

extension TableGuest {
    static var savedRelay: (address: String, code: String) {
        get { (UserDefaults.standard.string(forKey: "table.relayAddress") ?? "", UserDefaults.standard.string(forKey: "table.relayCode") ?? "") }
        set {
            UserDefaults.standard.set(newValue.address, forKey: "table.relayAddress")
            UserDefaults.standard.set(newValue.code, forKey: "table.relayCode")
        }
    }

    func openRelay(address: String, code: String, rejoining story: String? = nil) {
        guard let r = RelayDrop(address: address, code: code) else {
            notice = "That address or code doesn't look right. Ask the host to share them again."
            return
        }
        Self.savedRelay = (address, code)
        open(r, live: true, rejoining: story)
    }
}
