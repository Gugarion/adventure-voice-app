import CJNI
import Foundation
@testable import AdventureCore   // the test reaches the rules as they are; the rework gives them a public door

/// The narrow door between a screen and the shared rules: intents in, state out, both as JSON.
/// Intents: {"type":"start","text":"<a DM turn>"} and {"type":"vote","voter":0,"letter":"B"}.
final class Door: @unchecked Sendable {
    static let shared = Door()
    static let names = ["Kit", "Sam", "Ana"]

    private let lock = NSLock()
    private let voters = [UUID(), UUID(), UUID()]
    private var choice: PartyChoice?

    func send(_ intent: String) -> String {
        lock.lock(); defer { lock.unlock() }
        let json = (try? JSONSerialization.jsonObject(with: Data(intent.utf8))) as? [String: Any] ?? [:]
        switch json["type"] as? String {
        case "start":
            let text = json["text"] as? String ?? ""
            let options = text.components(separatedBy: "\n").compactMap { line in
                OptionLine.match(line).map { TurnOption(letter: $0.letter, text: $0.text) }
            }
            choice = PartyChoice.start(turn: 1, options: options, voters: voters, limitMinutes: nil, hidden: false)
        case "vote":
            if let i = json["voter"] as? Int, voters.indices.contains(i), let letter = json["letter"] as? String {
                _ = choice?.apply(.vote(letter), by: voters[i])
            }
        default:
            break
        }
        return state()
    }

    private func state() -> String {
        var out: [String: Any] = ["engine": Door.platform]
        if let c = choice {
            let here = Set(voters)
            out["options"] = c.options.map { o in
                ["letter": o.letter, "text": o.text, "votes": c.votes.values.filter { $0 == o.id }.count] as [String: Any]
            }
            out["waiting"] = c.waitingOn(here: here).compactMap { id in voters.firstIndex(of: id).map { Door.names[$0] } }
            let done = c.isComplete(here: here)
            out["complete"] = done
            if done, let w = c.winner(turns: [:]) { out["winner"] = w }
        }
        let data = (try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    static var platform: String {
        #if os(Android)
        return "Swift on Android"
        #elseif os(Linux)
        return "Swift on Linux"
        #else
        return "Swift"
        #endif
    }
}

/// What the C side calls. The caller frees the returned text.
@_cdecl("adventure_bridge_send")
public func adventureBridgeSend(_ intent: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>? {
    cjni_anchor()
    return strdup(Door.shared.send(String(cString: intent)))
}
