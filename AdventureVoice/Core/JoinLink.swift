import Foundation

/// What a join link asks this phone to do. It is the same thing the app's own links have always carried:
/// look for a table in the room, accept a table shared over iCloud, or go back to a seat from a turn notice.
enum JoinTarget: Hashable {
    /// Look for the host's table nearby (same room, no internet needed).
    case nearby
    /// A table shared over iCloud: the iCloud invite to accept. Its token is the secret part of the link.
    case cloud(ICloudInvite)
    /// Straight back to this phone's own seat. Only ever in this phone's own notices, never shared.
    case rejoin(RejoinLink)

    /// Whether the link may be given to other people (a turn notice's rejoin link is this phone's alone).
    var isShareable: Bool {
        if case .rejoin = self { return false }
        return true
    }
}

/// An iCloud table invite, checked: https://www.icloud.com/share/<token>. The app only ever opens invites it has
/// rebuilt from a checked token, so a hostile link can't make it open any other address.
struct ICloudInvite: Hashable {
    let token: String

    static let maxToken = 128

    var url: URL { URL(string: "https://www.icloud.com/share/" + token)! }

    init?(token: String) {
        guard (1...Self.maxToken).contains(token.count), token.allSatisfy(JoinLink.isTokenCharacter) else { return nil }
        self.token = token
    }

    /// The invite link iCloud made. Its title (after #) and anything after ? are dropped: only the token matters.
    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), ["www.icloud.com", "icloud.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 2, parts[0] == "share" else { return nil }
        self.init(token: String(parts[1]))
    }
}

/// The web address join links live under, from the build setting JOIN_LINK_ADDRESS. Nil while the build still
/// has the placeholder (or anything that isn't a plain https address), so no player is ever shown a dead link.
struct JoinAddress: Hashable {
    /// The address without a trailing slash, e.g. https://play.example.org/at.
    let base: URL
    let host: String
    let path: String

    static let maxLength = 200
    /// Hosts that can never serve the app's file: the documentation placeholders and names reserved for testing.
    static let placeholderHosts: Set<String> = ["example.com", "example.org", "example.net", "localhost"]
    static let placeholderSuffixes = [".example.com", ".example.org", ".example.net", ".example", ".invalid", ".test", ".localhost", ".local"]

    init?(configured: String?) {
        guard var s = configured?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty, s.count <= Self.maxLength,
              !s.contains("$("), s.lowercased().hasPrefix("https://") else { return nil }
        while s.hasSuffix("/") { s.removeLast() }
        guard var c = URLComponents(string: s), let host = c.host?.lowercased(), host.contains("."),
              c.user == nil, c.password == nil, c.port == nil, c.query == nil, c.fragment == nil,
              !Self.placeholderHosts.contains(host), !Self.placeholderSuffixes.contains(where: { host.hasSuffix($0) }),
              host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }), host.allSatisfy(\.isASCII) else { return nil }
        c.host = host
        guard let url = c.url else { return nil }
        base = url
        self.host = host
        path = c.path
    }

    /// The page every join link opens: <address>/join.
    var joinPath: String { path + "/join" }
}

/// Building and reading join links. One https link is the way in for everything a player shares (tapped in a
/// chat app, a QR code of the same link, the share sheet). The app's own adventurevoice:// links keep working,
/// and are what the QR code shows while the build has no real web address.
///
/// The secret part (the iCloud invite token) always goes after #: browsers never send that part to the web
/// server, so the site that hands the link to the app never sees it.
///
/// Links:
/// - nearby: <address>/join, or adventurevoice://join
/// - iCloud: <address>/join#icloud=<token>, or adventurevoice://join#icloud=<token>; a bare iCloud invite link is read too
/// - back to a seat: adventurevoice://rejoin?table=<story id>&mode=<nearby|cloud> (never on the web)
enum JoinLink {
    static let scheme = "adventurevoice"
    /// Longer than any link the app makes, by far. Anything longer is refused unread.
    static let maxLength = 1024
    /// A pasted message can hold a sentence or two around the link.
    static let maxPasted = 4096
    static let maxFragmentPairs = 8

    static func isTokenCharacter(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == "_")
    }

    // MARK: Building

    /// The app's own link for a target. Always works once the app is installed.
    static func appLink(_ target: JoinTarget) -> URL {
        var c = URLComponents()
        c.scheme = scheme
        switch target {
        case .nearby:
            c.host = "join"
        case .cloud(let invite):
            c.host = "join"
            c.percentEncodedFragment = "icloud=" + invite.token
        case .rejoin(let link):
            c.host = "rejoin"
            c.queryItems = [URLQueryItem(name: "table", value: link.table.uuidString), URLQueryItem(name: "mode", value: link.mode.rawValue)]
        }
        return c.url ?? URL(string: "\(scheme)://join")!
    }

    /// The https link for a target, or nil without a real address, or for a rejoin link (never shared).
    static func webLink(_ target: JoinTarget, at address: JoinAddress?) -> URL? {
        guard let address, target.isShareable, var c = URLComponents(url: address.base, resolvingAgainstBaseURL: false) else { return nil }
        c.path = address.joinPath
        if case .cloud(let invite) = target { c.percentEncodedFragment = "icloud=" + invite.token }
        return c.url
    }

    /// The link the QR code shows: the https link when there is a real address. Without one, what the app showed
    /// before: its own link for a table nearby, iCloud's own invite link for a table shared over iCloud.
    static func linkToShow(_ target: JoinTarget, address: JoinAddress?) -> URL {
        if let web = webLink(target, at: address) { return web }
        if case .cloud(let invite) = target { return invite.url }
        return appLink(target)
    }

    /// The link a Share button sends: only a link that opens when tapped in a chat app. An adventurevoice:// link
    /// doesn't, so a table nearby has nothing to share until there is a real address.
    static func linkToShare(_ target: JoinTarget, address: JoinAddress?) -> URL? {
        if let web = webLink(target, at: address) { return web }
        if case .cloud(let invite) = target { return invite.url }
        return nil
    }

    // MARK: Reading

    /// What a link asks for, or nil when it isn't a join link or anything about it is wrong.
    /// `address`: the build's web address; https links under any other address are refused.
    static func parse(_ url: URL, address: JoinAddress?) -> JoinTarget? {
        let text = url.absoluteString
        guard text.count <= maxLength, !text.contains(where: { $0.isWhitespace || $0.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }),
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false), c.user == nil, c.password == nil, c.port == nil
        else { return nil }
        let linkScheme = c.scheme?.lowercased()
        if linkScheme == scheme {
            switch c.host?.lowercased() {
            case "join":
                guard c.path.isEmpty || c.path == "/" else { return nil }
                return target(fragment: c.percentEncodedFragment)
            case "rejoin":
                guard c.path.isEmpty || c.path == "/", c.percentEncodedFragment == nil else { return nil }
                return rejoin(c.queryItems ?? [])
            default:
                return nil
            }
        }
        guard linkScheme == "https" else { return nil }
        if let invite = ICloudInvite(url) { return .cloud(invite) }
        guard let address, c.host?.lowercased() == address.host else { return nil }
        var path = c.path
        if path.hasSuffix("/") { path.removeLast() }
        guard path == address.joinPath else { return nil }
        // Anything after ? (a chat app's tracking tag) is ignored: nothing of the invite ever goes there.
        return target(fragment: c.percentEncodedFragment)
    }

    /// What a person pasted: a link on its own, or a whole message with the link in it.
    static func parse(pasted: String, address: JoinAddress?) -> JoinTarget? {
        guard pasted.count <= maxPasted else { return nil }
        let words = pasted.split(whereSeparator: { $0.isWhitespace })
        for word in words {
            let w = word.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]\"'.,;!?"))
            guard w.contains("://"), let url = URL(string: w), let t = parse(url, address: address) else { continue }
            return t
        }
        return nil
    }

    /// The part after #: nothing for a table nearby, icloud=<token> for one over iCloud. Pairs the app doesn't
    /// know yet are skipped, so a newer link still opens in an older app; anything malformed refuses the link.
    private static func target(fragment: String?) -> JoinTarget? {
        guard let fragment, !fragment.isEmpty else { return .nearby }
        let pairs = fragment.split(separator: "&", omittingEmptySubsequences: false)
        guard pairs.count <= maxFragmentPairs else { return nil }
        var invite: ICloudInvite?
        for pair in pairs {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard kv.count == 2, (1...16).contains(kv[0].count), kv[0].allSatisfy(isTokenCharacter),
                  kv[1].count <= ICloudInvite.maxToken, kv[1].allSatisfy(isTokenCharacter) else { return nil }
            if kv[0] == "icloud" {
                guard invite == nil, let i = ICloudInvite(token: String(kv[1])) else { return nil }
                invite = i
            }
        }
        return invite.map { .cloud($0) } ?? .nearby
    }

    private static func rejoin(_ items: [URLQueryItem]) -> JoinTarget? {
        func one(_ name: String) -> String? {
            let found = items.filter { $0.name == name }
            return found.count == 1 ? found[0].value : nil
        }
        guard items.count == 2, let t = one("table").flatMap(UUID.init(uuidString:)),
              let m = one("mode").flatMap(RejoinMode.init(rawValue:)) else { return nil }
        return .rejoin(RejoinLink(table: t, mode: m))
    }
}

/// A short table code a person can read out or type: six characters from an alphabet with no look-alikes
/// (no I, L, O or U), shown as K7M-P3X. What a person types is forgiven: any case, spaces and dashes, and
/// O, I, L and U read as 0, 1, 1 and V.
///
/// Not shown to players yet: a code needs a lookup service (TableCodeLookup) to find the table, and there is
/// no free one yet.
struct TableCode: Hashable, CustomStringConvertible {
    /// Crockford's base 32: digits and letters, without I, L, O and U.
    static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let length = 6
    /// Typed text longer than this isn't a code, however many spaces it has.
    static let maxTyped = 32
    private static let lookAlikes: [Character: Character] = ["O": "0", "I": "1", "L": "1", "U": "V"]
    private static let separators: Set<Character> = [" ", "-", ".", "_", "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2014}", "\u{2212}"]

    /// The six characters, upper case, no dash.
    let value: String

    /// A code as a person typed or pasted it, or nil when it can't be one.
    init?(typed: String) {
        guard typed.count <= Self.maxTyped else { return nil }
        var out = ""
        for ch in typed.trimmingCharacters(in: .whitespacesAndNewlines) {
            if Self.separators.contains(ch) || ch.isWhitespace { continue }
            guard ch.isASCII else { return nil }
            let up = Character(ch.uppercased())
            let c = Self.lookAlikes[up] ?? up
            guard Self.alphabet.contains(c) else { return nil }
            out.append(c)
        }
        guard out.count == Self.length else { return nil }
        value = out
    }

    /// A fresh random code.
    static func random<G: RandomNumberGenerator>(using rng: inout G) -> TableCode {
        // 32 symbols: any random number's low five bits pick one evenly.
        let s = String((0..<length).map { _ in alphabet[Int(rng.next() & 31)] })
        return TableCode(typed: s)!
    }

    static func random() -> TableCode {
        var g = SystemRandomNumberGenerator()
        return random(using: &g)
    }

    /// For the screen: two groups of three, K7M-P3X.
    var display: String { String(value.prefix(3)) + "-" + String(value.suffix(3)) }

    /// For a voice to read out one character at a time, with a pause between the halves: "K, 7, M. P, 3, X."
    var spoken: String {
        func half(_ s: Substring) -> String { s.map(String.init).joined(separator: ", ") }
        return half(value.prefix(3)) + ". " + half(value.suffix(3)) + "."
    }

    var description: String { display }
}
