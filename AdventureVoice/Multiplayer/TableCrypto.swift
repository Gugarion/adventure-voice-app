import CryptoKit
import Foundation
import os

/// Who this phone is when playing over iCloud: two keys of its own, kept in its Keychain. What they seal and sign
/// is in Core/TableSeal.swift.
/// - the signing key signs every move it sends, so no one else can act as its player;
/// - the key-agreement key opens what is sealed for it: a player's own file, or the moves sent to a host.
/// The phone's id is made of the two public keys, so nothing secret is ever written to the table.
enum TableIdentity {
    private struct Keys: Sendable {
        var signing: TableSeal.SigningKey
        var agreement: TableSeal.AgreementKey
    }

    private static let loaded = OSAllocatedUnfairLock<Keys?>(initialState: nil)

    /// Nil only while the Keychain can't be read: iOS can wake the app for a push before the first unlock after a
    /// restart. New keys are made only when there are none, never then, because a phone that loses its keys loses
    /// its seat, and a host the moves waiting for it.
    private static var keys: Keys? {
        loaded.withLock { stored in
            if let stored { return stored }
            guard let s = key("table.signing"), let signing = try? TableSeal.SigningKey(rawRepresentation: s),
                  let a = key("table.agreement"), let agreement = try? TableSeal.AgreementKey(rawRepresentation: a) else { return nil }
            stored = Keys(signing: signing, agreement: agreement)
            return stored
        }
    }

    private static func key(_ name: String) -> Data? {
        switch Keychain.read(name) {
        case .unreadable: return nil
        case .value(let s): if let d = Data(base64Encoded: s), d.count == 32 { return d }
        case .missing: break
        }
        let d = Data(SymmetricKey(size: .bits256).withUnsafeBytes { Array($0) })
        return Keychain.set(d.base64EncodedString(), for: name) ? d : nil      // unsaved, it would be another phone next time
    }

    /// This phone's id; empty while the Keychain can't be read.
    static var phoneID: String {
        keys.map { TableSeal.phoneID(signing: $0.signing.publicKey, agreement: $0.agreement.publicKey) } ?? ""
    }

    /// The key a host publishes in table.json, for players' phones to seal their moves for.
    static var hostKey: String? { keys.map { TableSeal.hostKey($0.agreement.publicKey) } }

    static func sealMove(_ body: Data, path: String, to hostKey: String) -> Data? {
        keys.flatMap { TableSeal.sealMove(body, path: path, to: hostKey, signing: $0.signing) }
    }

    /// Nil while the Keychain can't be read: the file stays for the next check.
    static func openMove(_ data: Data, path: String) -> TableSeal.Opened? {
        keys.map { TableSeal.openMove(data, path: path, agreement: $0.agreement) }
    }

    static func sealSeat(_ data: Data, for phone: String) -> Data? {
        keys.flatMap { TableSeal.sealSeat(data, for: phone, agreement: $0.agreement) }
    }

    static func openSeat(_ data: Data, hostKey: String) -> Data? {
        keys.flatMap { TableSeal.openSeat(data, hostKey: hostKey, agreement: $0.agreement) }
    }
}
