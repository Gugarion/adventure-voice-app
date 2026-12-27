import Foundation

/// What happens to a picture when the phone can't reach the PC (Tailscale off on the PC or the iPhone, PC asleep,
/// no signal). The picture isn't dropped and nothing else paints it: it waits, at full quality, and goes to the PC
/// as soon as the phone can reach it again. Meanwhile the app says plainly why it's waiting.
enum PCReachRules {
    /// Beside the picture or sheet that's waiting (one line on a phone).
    static let short = "Can't reach your PC. Is Tailscale on?"
    /// At the top of Painting now, and in the status strip's longer line.
    static let long = "Can't reach your PC. Check that Tailscale is on, on the PC and on this iPhone. Waiting pictures go to the PC as soon as it answers."

    /// Network failures that mean "the PC isn't reachable right now", as opposed to the PC refusing the job.
    static let unreachableCodes: [URLError.Code] = [.cannotConnectToHost, .cannotFindHost, .timedOut, .notConnectedToInternet,
                                                    .networkConnectionLost, .dnsLookupFailed, .secureConnectionFailed]

    static func isUnreachable(_ error: Error) -> Bool {
        guard let e = error as? URLError else { return false }
        return unreachableCodes.contains(e.code)
    }

    /// True when a failed picture stays on the list to be tried again, rather than being dropped with an error.
    /// Only for the PC: the job keeps waiting for the same painter at the same quality.
    static func keepsWaiting(onPC: Bool, error: Error) -> Bool {
        onPC && isUnreachable(error)
    }

    /// An address as it's kept with a picture: only good for telling whether it's the same one, so a story's files
    /// never hold the address itself.
    static func mark(_ address: URL?) -> String? {
        address.map { String(RewindRules.digest($0.absoluteString).prefix(12)) }
    }

    /// The PC says it doesn't have a picture it was sent. At the address that took it, the picture is lost. At
    /// another one it may be another PC, so the picture is painted there from the start, as it is when something
    /// else paints now. Sent before the address was kept (nil): painted once more rather than lost.
    static func startsOver(sentTo: String?, onPC: Bool, now: URL?) -> Bool {
        guard onPC else { return true }
        guard let now = mark(now) else { return false }
        return sentTo != now
    }

    enum AfterFailure { case tryAgain, startOver, wait, drop }

    /// What happens to a picture whose painting failed. A change in Settings meanwhile comes first: what went wrong
    /// at the old address, or with the old painter, says nothing about the new one.
    /// `moved`: the PC's address changed since it started. `sent`: the PC took it.
    static func afterFailure(_ error: Error, sent: Bool, startedOnPC: Bool, onPC: Bool, moved: Bool) -> AfterFailure {
        if !onPC, sent { return .startOver }
        if !onPC, startedOnPC { return .tryAgain }
        if onPC, moved { return .tryAgain }
        // Not sent yet: it waits for the PC (never another painter, never a smaller picture).
        // Sent already: the PC has it, so it's collected once the phone can reach the PC again.
        return keepsWaiting(onPC: onPC, error: error) || (sent && error is CancellationError) ? .wait : .drop
    }

    /// The status strip's line for the painting queue.
    static func statusLine(count: Int, unreachable: Bool) -> String {
        let pictures = count == 1 ? "1 picture" : "\(count) pictures"
        return unreachable ? "Can't reach your PC: \(pictures) waiting. Is Tailscale on?" : "\(pictures) painting"
    }
}
