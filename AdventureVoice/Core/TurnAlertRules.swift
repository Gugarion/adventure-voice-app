import Foundation

/// Why a player is being told the table needs them. The alert text never says more than this.
enum TurnAlertReason: String, Codable {
    case turn, vote, privateMessage, answer, reminder, test
}

/// Rules for turn alerts sent through ntfy when a player's app is closed or in the background: a private,
/// unguessable topic per player, short generic messages with no story text, and no more than one alert
/// every two minutes (plus one "still waiting" reminder after half an hour).
enum TurnAlertRules {
    static let minimumGap: TimeInterval = 120
    static let reminderAfter: TimeInterval = 30 * 60
    static let defaultServer = "https://ntfy.sh"

    /// A new private topic: 24 random letters and digits (about 124 bits), so nobody can guess it.
    static func newTopic() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        var rng = SystemRandomNumberGenerator()
        return "av" + String((0..<22).map { _ in chars[Int(rng.next(upperBound: UInt64(chars.count)))] })
    }

    /// Topics from other phones are only accepted when they look like ones this app makes.
    static func isValidTopic(_ t: String) -> Bool {
        (16...64).contains(t.count) && t.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// The host's name for the table, as it appears in alerts: one short line.
    static func tableName(_ raw: String) -> String {
        let line = raw.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return line.isEmpty ? "your table" : String(line.prefix(40))
    }

    /// The whole alert. Only fixed words and the table's name: never story text, names or private messages.
    static func message(_ reason: TurnAlertReason, table: String) -> (title: String, body: String) {
        let at = tableName(table)
        switch reason {
        case .turn: return ("Adventure Together", "Your turn at \(at)")
        case .vote: return ("Adventure Together", "A quick vote is open at \(at)")
        case .privateMessage: return ("Adventure Together", "You have a private message at \(at)")
        case .answer: return ("Adventure Together", "The DM answered your question at \(at)")
        case .reminder: return ("Adventure Together", "Still waiting for you at \(at)")
        case .test: return ("Adventure Together", "Turn alerts are working.")
        }
    }

    /// At most one alert per player every two minutes. Reminders don't count against this.
    static func canSend(_ reason: TurnAlertReason, lastSent: Date?, now: Date) -> Bool {
        guard reason != .reminder, reason != .test, let last = lastSent else { return true }
        return now.timeIntervalSince(last) >= minimumGap
    }

    /// The "still waiting" reminder goes once, half an hour after an alert, if the player hasn't come back since.
    static func reminderDue(alertedAt: Date, waitingSince: Date?, now: Date) -> Bool {
        waitingSince == alertedAt && now.timeIntervalSince(alertedAt) >= reminderAfter
    }

    /// Where an alert is posted: the server, then the topic.
    static func url(server: String, topic: String) -> URL? {
        let base = server.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard isValidTopic(topic), base.hasPrefix("https://") || base.hasPrefix("http://") else { return nil }
        return URL(string: base + "/" + topic)
    }
}
