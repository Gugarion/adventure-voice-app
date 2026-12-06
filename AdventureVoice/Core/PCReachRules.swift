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

    /// The status strip's line for the painting queue.
    static func statusLine(count: Int, unreachable: Bool) -> String {
        let pictures = count == 1 ? "1 picture" : "\(count) pictures"
        return unreachable ? "Can't reach your PC: \(pictures) waiting. Is Tailscale on?" : "\(pictures) painting"
    }
}
