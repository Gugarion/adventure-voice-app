import Foundation

/// Talks to the small helper on the player's PC (tools/pc-helper in the repository), which starts ComfyUI
/// and the table relay only when the app asks, and stops them after they sit idle. Without a helper, or
/// when it can't be reached, the app talks to ComfyUI and the relay directly, as before.
enum PCHelper {
    static let port = 8444
    private static var lastMiss: Date?

    /// What the player typed in Settings. Empty means "the same computer as ComfyUI (or the relay), port 8444".
    static var address: String {
        get { UserDefaults.standard.string(forKey: "pcHelper") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "pcHelper") }
    }

    /// The helper's address: the one in Settings, or the given service's computer on port 8444.
    static func base(near service: URL?) -> URL? {
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return URL(string: typed.contains("://") ? typed : "https://" + typed) }
        guard let service, var c = URLComponents(url: service, resolvingAgainstBaseURL: false), c.host != nil else { return nil }
        c.port = port
        c.path = ""
        c.query = nil
        return c.url
    }

    /// Asks the helper to start a service ("comfy" or "relay") and waits until it runs, up to two minutes.
    /// Returns false only when a helper answered but the service didn't come up in time.
    /// `waiting` is called once if the service wasn't running yet, so the app can say it's waking the PC.
    static func wake(_ what: String, near service: URL?, waiting: @MainActor () -> Void = {}) async -> Bool {
        guard let helper = base(near: service) else { return true }
        // No helper there a moment ago: talk to the service directly without waiting on it again.
        if let miss = lastMiss, Date().timeIntervalSince(miss) < 600, address.isEmpty { return true }
        guard let first = await call(helper, "start", what) else { lastMiss = Date(); return true }
        lastMiss = nil
        if first[what]?.stringValue == "running" { return true }
        await waiting()
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if Task.isCancelled { return false }
            if let s = await call(helper, "status", nil), s[what]?.stringValue == "running" { return true }
        }
        return false
    }

    /// Tells the helper a service is still in use, so it isn't stopped while a table is open.
    static func touch(_ what: String, near service: URL?) async {
        guard let helper = base(near: service) else { return }
        _ = await call(helper, "touch", what)
    }

    private static func call(_ helper: URL, _ action: String, _ what: String?) async -> JSON? {
        guard var c = URLComponents(url: helper.appendingPathComponent(action), resolvingAgainstBaseURL: false) else { return nil }
        if let what { c.queryItems = [URLQueryItem(name: "what", value: what)] }
        guard let url = c.url else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = action == "status" ? "GET" : "POST"
        req.timeoutInterval = 6
        guard let reply = try? await URLSession.shared.data(for: req),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return JSON.parse(reply.0)
    }
}
