import Foundation
import CoreGraphics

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

    /// The shared secret the helper checks (its --token), sent in the X-Adventure-Token header. Empty: none.
    static let tokenHeader = "X-Adventure-Token"
    static var token: String {
        get { UserDefaults.standard.string(forKey: "pcHelperToken") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "pcHelperToken") }
    }

    /// A request to the helper, carrying the token when there is one.
    static func request(_ url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: tokenHeader) }
        return req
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

    struct PCPicture: Identifiable, Hashable {
        var name: String
        var modified: Date
        var id: String { name }
    }

    /// The newest pictures in ComfyUI's output folder on the PC, newest first (from the helper).
    static func pictures(near service: URL?) async -> [PCPicture] {
        guard let helper = base(near: service) else { return [] }
        var req = request(helper.appendingPathComponent("pictures"))
        req.timeoutInterval = 10
        guard let reply = try? await URLSession.shared.data(for: req), let list = JSON.parse(reply.0)?["pictures"]?.arrayValue else { return [] }
        return list.compactMap { p in
            guard let name = p["name"]?.stringValue else { return nil }
            let secs: Double
            if case .number(let n)? = p["modified"] { secs = n } else { secs = 0 }
            return PCPicture(name: name, modified: Date(timeIntervalSince1970: secs))
        }
        .sorted { $0.modified > $1.modified }
    }

    static func pictureURL(_ name: String, near service: URL?) -> URL? {
        guard let helper = base(near: service),
              var c = URLComponents(url: helper.appendingPathComponent("picture"), resolvingAgainstBaseURL: false) else { return nil }
        c.queryItems = [URLQueryItem(name: "name", value: name)]
        // For showing it straight from the URL (no headers there), the helper also takes the token here.
        if !token.isEmpty { c.queryItems?.append(URLQueryItem(name: "token", value: token)) }
        return c.url
    }

    static func picture(_ name: String, near service: URL?) async -> CGImage? {
        guard let url = pictureURL(name, near: service) else { return nil }
        var req = request(url)
        req.timeoutInterval = 30
        guard let reply = try? await URLSession.shared.data(for: req),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return ImageFiles.cgImage(from: reply.0)
    }

    /// A picture the app asked for, found by the tag in its file name.
    static func picture(tagged tag: String, near service: URL?) async -> CGImage? {
        guard let match = await pictures(near: service).first(where: { $0.name.hasPrefix("adventure_\(tag)_") }) else { return nil }
        return await picture(match.name, near: service)
    }

    private static func call(_ helper: URL, _ action: String, _ what: String?) async -> JSON? {
        guard var c = URLComponents(url: helper.appendingPathComponent(action), resolvingAgainstBaseURL: false) else { return nil }
        if let what { c.queryItems = [URLQueryItem(name: "what", value: what)] }
        guard let url = c.url else { return nil }
        var req = request(url)
        req.httpMethod = action == "status" ? "GET" : "POST"
        req.timeoutInterval = 6
        guard let reply = try? await URLSession.shared.data(for: req),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return JSON.parse(reply.0)
    }
}
