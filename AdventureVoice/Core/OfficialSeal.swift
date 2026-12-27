import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Our signature on a universe file, and later on the library's list. It travels inside the file as `signature.json`,
/// so the file proves itself wherever it goes. The app only checks signatures; it holds no private key.
enum OfficialSeal {
    static let path = "signature.json"
    private static let maxBytes = 4_096

    /// What was signed. Each kind starts with words of its own, so one can't be used as the other.
    enum Kind: String, Codable, CaseIterable { case list, universe }

    /// What the signature says about the file. One this version doesn't know gives the file no mark.
    enum Mark: String { case official }

    struct Signature: Codable, Hashable {
        var kind: String
        var mark: String
        var signature: Data              // base64 in the JSON
    }

    enum Result: Equatable {
        case none, broken
        case signed(Mark?)
    }

    /// The bytes that are signed: what it is, the mark, and then the text exactly as it is in the file.
    static func message(_ kind: Kind, mark: String, text: Data) -> Data {
        Data("adventure-together \(kind.rawValue) v1 \(mark)\n".utf8) + text
    }

    /// `file` is the signature.json that came with `text`. A build without keys can't tell, so it takes no notice.
    static func check(_ file: Data?, kind: Kind, text: Data, keys: OfficialKeys) -> Result {
        guard let file, !keys.all.isEmpty else { return .none }
        guard file.count <= maxBytes, let s = try? JSONDecoder().decode(Signature.self, from: file) else { return .broken }
        return check(s, kind: kind, text: text, keys: keys)
    }

    static func check(_ s: Signature, kind: Kind, text: Data, keys: OfficialKeys) -> Result {
        // Only plain letters in a mark, so where it ends and the text begins is never in doubt.
        guard s.kind == kind.rawValue, !s.mark.isEmpty, s.mark.utf8.allSatisfy({ (97...122).contains($0) }) else { return .broken }
        let signed = message(kind, mark: s.mark, text: text)
        guard keys.all.contains(where: { $0.isValidSignature(s.signature, for: signed) }) else { return .broken }
        return .signed(Mark(rawValue: s.mark))
    }

    // MARK: Our name

    /// Letters of other alphabets, and digits, that look like the ones in our name.
    private static let lookalikes: [Unicode.Scalar: Unicode.Scalar] = [
        "\u{0430}": "a", "\u{03B1}": "a", "\u{0501}": "d", "\u{0435}": "e", "\u{03B5}": "e", "\u{0433}": "r",
        "\u{04BB}": "h", "\u{043D}": "h", "\u{03B7}": "n", "\u{0578}": "n", "\u{043E}": "o", "\u{03BF}": "o",
        "\u{0585}": "o", "\u{0442}": "t", "\u{03C4}": "t", "\u{03C5}": "u", "\u{057D}": "u", "\u{03BD}": "v",
        "\u{0475}": "v", "\u{0456}": "i", "\u{03B9}": "i", "\u{0131}": "i", "\u{0441}": "c", "\u{03F2}": "c",
        "\u{0261}": "g", "0": "o", "1": "i", "3": "e", "4": "a",
    ]

    /// True for a pen name that says it's us, however it's written.
    static func isOurName(_ pen: String?) -> Bool {
        guard let pen else { return false }
        // By scalar: an invisible joiner is part of the letter before it, and would hide that letter from us.
        var plain = ""
        for s in pen.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).unicodeScalars
        where s.properties.isAlphabetic || s.properties.numericType != nil {
            plain.unicodeScalars.append(lookalikes[s] ?? s)
        }
        return plain.contains("adventuretogether") || plain == "official"
    }

    /// The id of an unsigned file that uses the id of one of ours: always the same one, so its updates find it.
    static func besideID(_ id: UUID) -> UUID {
        let h = Array(SHA256.hash(data: Data("adventure-together beside \(id.uuidString)".utf8)))
        return UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
    }
}

/// The public halves of our keys, put in when the app is built. The spare is for when the main one is lost or stolen.
struct OfficialKeys {
    var main: Curve25519.Signing.PublicKey?
    var spare: Curve25519.Signing.PublicKey?

    /// Each is 32 bytes in base64. Anything else, such as the empty setting of an ordinary build, is no key.
    init(main: String?, spare: String?) {
        func key(_ s: String?) -> Curve25519.Signing.PublicKey? {
            guard let s, let d = Data(base64Encoded: s), d.count == 32 else { return nil }
            return try? Curve25519.Signing.PublicKey(rawRepresentation: d)
        }
        self.main = key(main)
        self.spare = key(spare)
    }

    var all: [Curve25519.Signing.PublicKey] { [main, spare].compactMap { $0 } }
    var mainText: String? { main?.rawRepresentation.base64EncodedString() }
    var spareText: String? { spare?.rawRepresentation.base64EncodedString() }

    /// Without a main key that was taken back. Only the spare can do that, so the spare itself stays.
    func without(_ retired: Set<String>) -> OfficialKeys {
        var k = self
        if let t = mainText, retired.contains(t) { k.main = nil }
        return k
    }

    /// The keys that count on this phone now.
    static var current: OfficialKeys { built.without(LibraryVerdicts.retired) }

    static let built = OfficialKeys(main: Bundle.main.object(forInfoDictionaryKey: "LibraryKey") as? String,
                                    spare: Bundle.main.object(forInfoDictionaryKey: "LibraryKeySpare") as? String)
}
