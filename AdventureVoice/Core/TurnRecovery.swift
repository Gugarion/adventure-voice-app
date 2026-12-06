import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Which failed DM turns are worth sending again by themselves: ones cut off by the connection (as happens
/// when iOS suspends the app in the background), not ones the API refused.
enum TurnRecovery {
    static func isConnectionLoss(_ error: Error) -> Bool {
        let codes: Set<URLError.Code> = [.networkConnectionLost, .notConnectedToInternet, .timedOut, .cannotConnectToHost,
                                         .cannotFindHost, .dnsLookupFailed, .secureConnectionFailed, .dataNotAllowed,
                                         .internationalRoamingOff, .callIsActive, .backgroundSessionWasDisconnected]
        if let u = error as? URLError { return codes.contains(u.code) }
        let ns = error as NSError
        return ns.domain == NSURLErrorDomain && codes.contains { $0.rawValue == ns.code }
    }
}
