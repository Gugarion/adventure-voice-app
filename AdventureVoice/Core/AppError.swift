import Foundation

/// The app's error for problems it explains itself: the message is shown (and, hands-free, read out) as it is.
struct DMError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}
