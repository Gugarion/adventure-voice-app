import CryptoKit
import Foundation

/// Who a phone is when playing through a shared folder or the relay, where anyone with the folder or the table
/// code can read and write files. Each phone has two keys of its own, kept in its Keychain:
/// - a signing key: every move it sends is signed, so no one else can act as its player;
/// - a key-agreement key: the host seals that player's file (their private messages) so only that phone opens it.
/// The phone's id is made of the two public keys, so nothing secret is ever written to the folder.
enum TableIdentity {
    private static func key(_ name: String) -> Data {
        if let s = Keychain.get(name), let d = Data(base64Encoded: s), d.count == 32 { return d }
        let d = Data(SymmetricKey(size: .bits256).withUnsafeBytes { Array($0) })
        Keychain.set(d.base64EncodedString(), for: name)
        return d
    }

    static let signing: Curve25519.Signing.PrivateKey =
        (try? Curve25519.Signing.PrivateKey(rawRepresentation: key("table.signing"))) ?? Curve25519.Signing.PrivateKey()

    static let agreement: Curve25519.KeyAgreement.PrivateKey =
        (try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: key("table.agreement"))) ?? Curve25519.KeyAgreement.PrivateKey()

    /// "<signing public key>.<agreement public key>", URL-safe base64, usable in file names.
    static let phoneID: String =
        b64(signing.publicKey.rawRepresentation) + "." + b64(agreement.publicKey.rawRepresentation)

    /// Phone ids from before signed moves were plain random ids.
    static func isSigned(_ id: String) -> Bool { id.split(separator: ".").count == 2 }

    static func b64(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func unb64(_ s: Substring) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }

    private static func parts(_ phone: String) -> (sign: Data, agree: Data)? {
        let p = phone.split(separator: ".")
        guard p.count == 2, let s = unb64(p[0]), let a = unb64(p[1]) else { return nil }
        return (s, a)
    }

    // MARK: Moves

    /// A move as it goes in the folder: the move's bytes and the sending phone's signature over them.
    struct Signed: Codable {
        var phone: String
        var body: Data
        var signature: Data
    }

    static func sign(_ body: Data) -> Data? {
        guard let sig = try? signing.signature(for: body) else { return nil }
        return TableCodec.encode(Signed(phone: phoneID, body: body, signature: sig))
    }

    /// The move inside a signed file, if the signature is good and it's from the phone it says.
    static func verify(_ data: Data?) -> FolderMove? {
        guard let signed = TableCodec.decode(Signed.self, data), let keys = parts(signed.phone),
              let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: keys.sign),
              pub.isValidSignature(signed.signature, for: signed.body),
              let move = TableCodec.decode(FolderMove.self, signed.body), move.phone == signed.phone else { return nil }
        return move
    }

    // MARK: A player's own file

    struct Sealed: Codable { var sealed: Data }

    private static func symmetric(_ mine: Curve25519.KeyAgreement.PrivateKey, _ theirs: Data) -> SymmetricKey? {
        guard let pub = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: theirs),
              let shared = try? mine.sharedSecretFromKeyAgreement(with: pub) else { return nil }
        return shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("adventure-voice-seat".utf8),
                                              sharedInfo: Data(), outputByteCount: 32)
    }

    /// The host seals a player's file for that player's phone.
    static func seal(_ data: Data, for phone: String) -> Data? {
        guard let keys = parts(phone), let key = symmetric(agreement, keys.agree),
              let box = try? ChaChaPoly.seal(data, using: key) else { return nil }
        return TableCodec.encode(Sealed(sealed: box.combined))
    }

    /// The player's phone opens it with the host's public key from table.json.
    static func open(_ data: Data?, hostKey: String) -> Data? {
        guard let sealed = TableCodec.decode(Sealed.self, data), let host = unb64(Substring(hostKey)),
              let key = symmetric(agreement, host), let box = try? ChaChaPoly.SealedBox(combined: sealed.sealed) else { return nil }
        return try? ChaChaPoly.open(box, using: key)
    }

    /// This phone's agreement public key, published by a host in table.json.
    static var hostKey: String { b64(agreement.publicKey.rawRepresentation) }
}
