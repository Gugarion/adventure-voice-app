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
        guard let close = after.range(of: "]]") else {
            return mayBeMarker(after) || !isSceneLine(after) ? .wait(before: before, rest: String(text[open.lowerBound...]))
                : .end(before: before)
        }
        let inside = after[..<close.lowerBound], rest = String(after[close.upperBound...])
        let marker = "[[\(inside)]]"
        if let key = TurnParser.optionsMarker(marker) { return .options(key: key, before: before, rest: rest) }
        if YourCallRules.marker(marker) != nil { return .yourCall(before: before, rest: rest) }
        if isSilent(marker) { return .goOn(before + rest) }
        return isSceneLine(inside) ? .end(before: before) : .goOn("\(before)\(inside)\(rest)")
    }

    /// Markers nobody hears: a Snap, a story clock, the start of the interviews, what's at stake, and a clash between
    /// two moves (the line after it is read as story).
    private static func isSilent(_ marker: String) -> Bool {
        TurnParser.isSnapMarker(marker) || TogetherRules.clockMarker(marker) != nil || LobbyRules.isInterviewsMarker(marker)
            || FateCheck.stakesMarker(marker) != nil || TogetherRules.reconcileMarker(marker) != nil
    }

    private static let markers = ["options", "your call", "snap", "reconcile", "clock", "interviews", "at stake"]

    private static func mayBeMarker(_ unclosed: Substring) -> Bool {
        let start = unclosed.drop { $0 == " " }.lowercased()
        return markers.contains { start.hasPrefix($0) || $0.hasPrefix(start) }
    }

    /// The scene line has parts; words of the story in brackets don't.
    private static func isSceneLine(_ inside: Substring) -> Bool {
        inside.contains { $0 == ":" || $0 == "|" || $0.isNewline }
    }
}
