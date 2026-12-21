import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// What players' phones and the host's phone write for each other at a table shared over iCloud, where everyone
/// with the invite link can read and write every file. A move is sealed so only the host's phone opens it and
/// signed so nobody else can act as its player; a player's own file is sealed so only that player's phone opens
/// it. The design is in docs/decisions/0001-seal-moves-to-the-host.md. Keys are passed in; the phone's own are in
/// TableIdentity (TableCrypto.swift).
enum TableSeal {
    typealias SigningKey = Curve25519.Signing.PrivateKey
    typealias AgreementKey = Curve25519.KeyAgreement.PrivateKey

    // MARK: Names

    /// A phone's id: "<signing public key>.<agreement public key>", URL-safe base64, usable in file names.
    static func phoneID(signing: Curve25519.Signing.PublicKey, agreement: Curve25519.KeyAgreement.PublicKey) -> String {
        b64(signing.rawRepresentation) + "." + b64(agreement.rawRepresentation)
    }

    /// The host key as table.json carries it.
    static func hostKey(_ agreement: Curve25519.KeyAgreement.PublicKey) -> String { b64(agreement.rawRepresentation) }

    static func isHostKey(_ text: String) -> Bool { agreementKey(text) != nil }

    private static func b64(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func unb64(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        guard let d = Data(base64Encoded: t), d.count == 32 else { return nil }
        return d
    }

    private static func agreementKey(_ text: String) -> Curve25519.KeyAgreement.PublicKey? {
        unb64(text).flatMap { try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: $0) }
    }

    /// The public keys a phone's id is made of.
    private static func publicKeys(_ phone: String) -> (sign: Curve25519.Signing.PublicKey, agree: Curve25519.KeyAgreement.PublicKey)? {
        let p = phone.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 2, let raw = unb64(p[0]), let sign = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              let agree = agreementKey(p[1]) else { return nil }
        return (sign, agree)
    }

    private static func encode<T: Encodable>(_ v: T) -> Data? {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        return try? e.encode(v)
    }

    // MARK: Moves (player -> host)

    /// A move as it goes in iCloud.
    struct SealedMove: Codable, Equatable {
        var to: String          // the host key it is sealed for
        var key: Data           // HPKE's encapsulated key, new for every move
        var sealed: Data
        var signature: Data     // the sender's, over the context, `key` and `sealed`
    }

    /// What the host found in a move file.
    enum Opened: Equatable {
        case move(phone: String, body: Data)
        case otherKey(phone: String)    // really from that phone, but sealed for a host key this phone doesn't have
        case unknown                    // not a sealed move, or one this build can't open
        case forged                     // not from the phone its name says, or moved from another place or time
    }

    private static let suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly

    /// Ties a move to its file (story, sender and time) and to the host key it is for.
    private static func moveContext(path: String, to: String) -> Data {
        Data("adventure-together move 1\n\(path)\n\(to)".utf8)
    }

    private static func signedBytes(_ context: Data, key: Data, sealed: Data) -> Data {
        context + Data("\n".utf8) + key + sealed
    }

    /// The file for a move, or nil when the host key isn't a real one.
    static func sealMove(_ body: Data, path: String, to hostKey: String, signing: SigningKey) -> Data? {
        let context = moveContext(path: path, to: hostKey)
        guard let host = agreementKey(hostKey),
              var sender = try? HPKE.Sender(recipientKey: host, ciphersuite: suite, info: context),
              let sealed = try? sender.seal(body),
              let signature = try? signing.signature(for: signedBytes(context, key: sender.encapsulatedKey, sealed: sealed))
        else { return nil }
        return encode(SealedMove(to: hostKey, key: sender.encapsulatedKey, sealed: sealed, signature: signature))
    }

    /// Opens a move file on the host's phone. The sender is the one in the file's name.
    static func openMove(_ data: Data, path: String, agreement: AgreementKey) -> Opened {
        guard let move = try? JSONDecoder().decode(SealedMove.self, from: data) else { return .unknown }
        // Whole keys only: otherwise bytes could shift from one signed part to the next and still match the signature.
        guard move.key.count == 32, isHostKey(move.to) else { return .forged }
        let context = moveContext(path: path, to: move.to)
        guard let phone = CloudRules.moveSender(path), let sender = publicKeys(phone),
              sender.sign.isValidSignature(move.signature, for: signedBytes(context, key: move.key, sealed: move.sealed))
        else { return .forged }
        guard move.to == hostKey(agreement.publicKey) else { return .otherKey(phone: phone) }
        guard var recipient = try? HPKE.Recipient(privateKey: agreement, ciphersuite: suite, info: context, encapsulatedKey: move.key),
              let body = try? recipient.open(move.sealed) else { return .unknown }
        return .move(phone: phone, body: body)
    }

    // MARK: A player's own file (host -> player)

    private struct SealedSeat: Codable { var sealed: Data }

    private static func seatKey(_ mine: AgreementKey, _ theirs: Curve25519.KeyAgreement.PublicKey) -> SymmetricKey? {
        guard let shared = try? mine.sharedSecretFromKeyAgreement(with: theirs) else { return nil }
        return shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("adventure-voice-seat".utf8),
                                              sharedInfo: Data(), outputByteCount: 32)
    }

    /// The host seals a player's file for that player's phone.
    static func sealSeat(_ data: Data, for phone: String, agreement: AgreementKey) -> Data? {
        guard let player = publicKeys(phone), let key = seatKey(agreement, player.agree),
              let box = try? ChaChaPoly.seal(data, using: key) else { return nil }
        return encode(SealedSeat(sealed: box.combined))
    }

    /// The player's phone opens it with the host key from table.json.
    static func openSeat(_ data: Data, hostKey: String, agreement: AgreementKey) -> Data? {
        guard let seat = try? JSONDecoder().decode(SealedSeat.self, from: data), let host = agreementKey(hostKey),
              let key = seatKey(agreement, host), let box = try? ChaChaPoly.SealedBox(combined: seat.sealed) else { return nil }
        return try? ChaChaPoly.open(box, using: key)
    }
}
