import Foundation

/// The player's own computer, typed once in Settings > Your PC. Pictures (ComfyUI), the PC helper and the
/// table relay all run there, each on its own port, so every address in the app comes from this one name.
enum YourPC {
    static let defaultComfyPort = 8443
    static let defaultHelperPort = 8444
    static let defaultRelayPort = 443

    private static var d: UserDefaults { .standard }
    static let hostKey = "pc.host", comfyPortKey = "pc.comfyPort", helperPortKey = "pc.helperPort", relayPortKey = "pc.relayPort"

    /// What the player typed, like "my-pc.tailnet.ts.net" (or "http://192.168.1.20" on a home network).
    static var host: String {
        get { d.string(forKey: hostKey) ?? "" }
        set { d.set(clean(newValue), forKey: hostKey) }
    }
    static var comfyPort: Int { port(comfyPortKey, defaultComfyPort) }
    static var helperPort: Int { port(helperPortKey, defaultHelperPort) }
    static var relayPort: Int { port(relayPortKey, defaultRelayPort) }

    static var isSet: Bool { url(port: nil) != nil }
    static var comfyURL: URL? { url(port: comfyPort) }
    static var helperURL: URL? { url(port: helperPort) }
    static var relayURL: URL? { url(port: relayPort) }
    /// The name to show, without "https://".
    static var displayName: String { url(port: nil)?.host ?? host }

    private static func port(_ key: String, _ fallback: Int) -> Int {
        let p = d.integer(forKey: key)
        return (1...65535).contains(p) ? p : fallback
    }

    /// Keeps the scheme only when it isn't https, and drops any port, path or trailing slash.
    static func clean(_ typed: String) -> String {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let c = URLComponents(string: t.contains("://") ? t : "https://" + t), let h = c.host, !h.isEmpty else { return t }
        return c.scheme == "http" ? "http://" + h : h
    }

    /// The address with a port. The scheme's own port (443 for https, 80 for http) is left out.
    static func url(port: Int?) -> URL? {
        let t = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, var c = URLComponents(string: t.contains("://") ? t : "https://" + t), c.host?.isEmpty == false else { return nil }
        let plain = c.scheme == "http" ? 80 : 443
        c.port = (port == nil || port == plain) ? nil : port
        c.path = ""
        c.query = nil
        return c.url
    }

    /// Earlier versions had a separate address for pictures, the PC helper and (per story) the relay.
    /// The first one found becomes the PC's name; a port that isn't the usual one is kept as an override.
    static func migrate() {
        guard d.object(forKey: hostKey) == nil else { return }
        let old = [(d.string(forKey: "comfyURL"), comfyPortKey, defaultComfyPort),
                   (d.string(forKey: "pcHelper"), helperPortKey, defaultHelperPort)]
        for (value, key, usual) in old {
            let t = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, let c = URLComponents(string: t.contains("://") ? t : "https://" + t), c.host?.isEmpty == false else { continue }
            if d.object(forKey: hostKey) == nil { host = t }
            if let p = c.port, p != usual { d.set(p, forKey: key) }
        }
        if d.object(forKey: hostKey) == nil { d.set("", forKey: hostKey) }
    }
}
