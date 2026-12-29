import Foundation
import CoreGraphics

/// Talks to the small helper on the player's PC (tools/pc-helper in the repository), which starts ComfyUI
/// only when the app asks, and stops it after it sits idle. Without a helper, or when it can't be reached,
/// the app talks to ComfyUI directly.
enum PCHelper {
    private static var lastMiss: (helper: URL, at: Date)?

    /// The shared secret the helper checks (its --token), sent in the X-Adventure-Token header. Empty: none.
    static let tokenHeader = "X-Adventure-Token"
    static var token: String {
        get { (UserDefaults.standard.string(forKey: "pcHelperToken") ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "pcHelperToken") }
    }

    /// A request to the helper, carrying the token when there is one.
    static func request(_ url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: tokenHeader) }
        return req
    }

    /// The helper on Your PC, or, before that's set, on the given service's computer at the helper's port.
    static func base(near service: URL?) -> URL? {
        if let pc = YourPC.helperURL { return pc }
        guard let service, var c = URLComponents(url: service, resolvingAgainstBaseURL: false), c.host != nil else { return nil }
        c.port = YourPC.helperPort
        c.path = ""
        c.query = nil
        return c.url
    }

    /// Asks the helper to start a service ("comfy") and waits until it runs, up to two minutes.
    /// Returns false only when a helper answered but the service didn't come up in time.
    /// `waiting` is called once if the service wasn't running yet, so the app can say it's waking the PC.
    static func wake(_ what: String, near service: URL?, waiting: @MainActor () -> Void = {}) async -> Bool {
        guard let helper = base(near: service) else { return true }
        // No helper there a moment ago: talk to the service directly without waiting on it again.
        if let miss = lastMiss, miss.helper == helper, Date().timeIntervalSince(miss.at) < 600 { return true }
        guard let first = await call(helper, "start", what) else { lastMiss = (helper, Date()); return true }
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

    /// What the helper on Your PC says is running ("comfy": "running" or "stopped"), or nil when
    /// no helper answers. For Settings > Pictures on my PC > Your PC > Test connection.
    static func status() async -> JSON? {
        guard let helper = base(near: nil) else { return nil }
        return await call(helper, "status", nil)
    }

    /// Tells the helper a service is still in use, so it isn't stopped while pictures are painting.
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

    private static func pictureURL(_ name: String, near service: URL?) -> URL? {
        guard let helper = base(near: service),
              var c = URLComponents(url: helper.appendingPathComponent("picture"), resolvingAgainstBaseURL: false) else { return nil }
        c.queryItems = [URLQueryItem(name: "name", value: name)]
        return c.url
    }

    private static func pictureData(_ name: String, near service: URL?) async -> Data? {
        guard let url = pictureURL(name, near: service) else { return nil }
        var req = request(url)
        req.timeoutInterval = 30
        guard let reply = try? await URLSession.shared.data(for: req),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return reply.0
    }

    static func picture(_ name: String, near service: URL?) async -> CGImage? {
        await pictureData(name, near: service).flatMap(ImageFiles.cgImage(from:))
    }

    /// A small copy of a picture on the PC, for the list of them. Tried up to three times, since a dozen
    /// load at once over the tailnet. nil if it still couldn't be loaded.
    static func thumbnail(_ name: String, near service: URL?, side: Int) async -> CGImage? {
        for attempt in 0..<3 {
            if Task.isCancelled { return nil }
            if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000) }
            if let data = await pictureData(name, near: service), let image = ImageFiles.thumbnail(from: data, side: side) {
                return image
            }
        }
        return nil
    }

    /// A picture the app asked for, found by the tag in its file name.
    static func picture(tagged tag: String, near service: URL?) async -> CGImage? {
        guard let match = await pictures(near: service).first(where: { $0.name.hasPrefix("adventure_\(tag)_") }) else { return nil }
        return await picture(match.name, near: service)
    }

    /// Has the helper look at a finished sheet, found by its tag, and waits for the answer: the faults, or nil when it
    /// couldn't be looked at. It first waits until the PC has painted what was queued. Counted in questions, not in
    /// time, so a phone that slept meanwhile still gets the answer. `wanted`: false ends the wait.
    static func checkSheet(tag: String, wants: [String: String], near service: URL?, wanted: @MainActor () -> Bool) async -> [String]? {
        guard let helper = base(near: service),
              var c = URLComponents(url: helper.appendingPathComponent("check"), resolvingAgainstBaseURL: false) else { return nil }
        c.queryItems = [URLQueryItem(name: "tag", value: tag)]
            + wants.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = c.url else { return nil }
        var missed = 0
        for turn in 0..<SheetCheckRules.questions {
            if turn > 0 { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            guard !Task.isCancelled, await wanted() else { return nil }
            var req = request(url)
            // Asked the same way every time: a helper that was restarted meanwhile starts over.
            req.httpMethod = "POST"
            req.timeoutInterval = 10
            guard let reply = try? await URLSession.shared.data(for: req) else {
                missed += 1
                if missed > 5 { return nil }
                continue
            }
            missed = 0
            guard (reply.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }      // a helper from before this, or no such sheet
            switch SheetCheckRules.answer(JSON.parse(reply.0)) {
            case .notYet: continue
            case .unchecked: return nil
            case .faults(let found): return found
            }
        }
        return nil
    }

    /// What the helper gives for a path, or nil when it has nothing or can't be reached.
    static func get(_ path: String, query: [URLQueryItem], near service: URL?) async -> Data? {
        guard let helper = base(near: service),
              var c = URLComponents(url: helper.appendingPathComponent(path), resolvingAgainstBaseURL: false) else { return nil }
        c.queryItems = query
        guard let url = c.url else { return nil }
        var req = request(url)
        req.timeoutInterval = 30
        guard let reply = try? await URLSession.shared.data(for: req), (reply.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return reply.0
    }

    /// Sends a JSON body to the helper (with the token). True when it answered 200. For the debug mirror
    /// (DebugMirrorRules): a failure is only reported, never thrown.
    @discardableResult
    static func post(_ path: String, query: [URLQueryItem] = [], json body: Data, near service: URL?,
                     timeout: TimeInterval = 30) async -> Bool {
        guard let helper = base(near: service),
              var c = URLComponents(url: helper.appendingPathComponent(path), resolvingAgainstBaseURL: false) else { return false }
        if !query.isEmpty { c.queryItems = query }
        guard let url = c.url else { return false }
        var req = request(url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = timeout
        guard let reply = try? await URLSession.shared.upload(for: req, from: body) else { return false }
        return (reply.1 as? HTTPURLResponse)?.statusCode == 200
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
