import Foundation

/// What the voices do with double brackets while a turn streams in. Most hold a line for the app, some are the
/// story's own words.
enum SpokenMarkers {
    enum Step: Equatable {
        /// There are none: the text can be told.
        case tell
        /// They aren't closed yet: what stands before them can be told, the rest waits for more.
        case wait(before: String, rest: String)
        /// They are dealt with: this is what's left to tell.
        case goOn(String)
        /// One player's options start.
        case options(key: String, before: String, rest: String)
        /// A check-in: read out, with its alternatives, so a player listening hears the question.
        case yourCall(before: String, rest: String)
        /// The scene line: nothing from here on is told.
        case end(before: String)
    }

    /// What to do about the first brackets in the text.
    static func next(in text: String) -> Step {
        guard let open = text.range(of: "[[") else { return .tell }
        let before = String(text[..<open.lowerBound]), after = text[open.upperBound...]
        let closing = after.range(of: "]]")
        if let next = after.range(of: "[["), next.lowerBound < (closing?.lowerBound ?? after.endIndex),
           !isSceneLine(after[..<next.lowerBound]) {
            // The first ones never close: a marker ends with its line then, and other words are the story's.
            let words = after[..<next.lowerBound], marker = markerName(words)
            if marker == "options" { return .end(before: before) }      // one player's: nobody else hears them
            return .goOn("\(before)\(marker == nil ? words : words.drop { !$0.isNewline })\(after[next.lowerBound...])")
        }
        guard let close = closing else {
            return isSceneLine(after) ? .end(before: before) : .wait(before: before, rest: String(text[open.lowerBound...]))
        }
        let inside = after[..<close.lowerBound], rest = String(after[close.upperBound...])
        let marker = "[[\(inside)]]"
        if let key = TurnParser.optionsMarker(marker) { return .options(key: key, before: before, rest: rest) }
        if YourCallRules.marker(marker) != nil { return .yourCall(before: before, rest: rest) }
        if isSilent(marker) { return .goOn(before + rest) }
        if isSceneLine(inside) { return .end(before: before) }
        return .goOn(markerName(inside) == nil ? "\(before)\(inside)\(rest)" : before + rest)
    }

    /// Markers nobody hears: a Snap, a story clock, the start of the interviews, what's at stake, and a clash between
    /// two moves (the line after it is read as story).
    private static func isSilent(_ marker: String) -> Bool {
        TurnParser.isSnapMarker(marker) || TogetherRules.clockMarker(marker) != nil || LobbyRules.isInterviewsMarker(marker)
            || FateCheck.stakesMarker(marker) != nil || TogetherRules.reconcileMarker(marker) != nil
    }

    private static let markers = ["options", "your call", "snap", "reconcile", "clock", "interviews", "at stake"]

    /// Which marker the brackets hold, also when it's written too badly to be read.
    private static func markerName(_ inside: Substring) -> String? {
        let start = inside.drop { $0.isWhitespace }.lowercased()
        return markers.first { name in
            guard start.hasPrefix(name) else { return false }
            guard let next = start.dropFirst(name.count).first(where: { $0 != " " }) else { return true }
            return next == ":" || next.isNewline
        }
    }

    private static let sceneParts = ["scene", "shot", "focus", "cast", "place", "view"]

    /// The scene line has at least one of its parts, "scene: a road"; "[[Beware: wolves]]" is the story's.
    private static func isSceneLine(_ inside: Substring) -> Bool {
        inside.split(separator: "|").contains { part in
            guard let colon = part.firstIndex(of: ":") else { return false }
            let words = part[..<colon].split { !$0.isLetter }
            return words.count == 1 && sceneParts.contains(words[0].lowercased())
        }
    }
}
