import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Asks our website for a part of the universe library. Tests answer from memory.
protocol CatalogSite: Sendable {
    /// `etag` is the mark of the copy already here; `limit` is the most bytes that are taken.
    func get(_ url: URL, etag: String?, limit: Int) async -> SiteAnswer
}

enum SiteAnswer: Equatable {
    case found(Data, etag: String?)
    /// The copy already here is still the newest.
    case unchanged
    /// The site answered, but not with this: gone, refused, moved or too big.
    case refused
    /// No answer: no connection, or it broke off.
    case unreachable
}

/// The real website. A request says nothing about the player: no cookie, no id, no language and no app version.
final class WebCatalogSite: CatalogSite {
    private let session: URLSession
    private let receiver = Receiver()

    init(configuration: URLSessionConfiguration = .ephemeral) {
        let c = configuration
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 300
        session = URLSession(configuration: c, delegate: receiver, delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    static func request(_ url: URL, etag: String?) -> URLRequest {
        var r = URLRequest(url: url)
        // Set here, or the system fills in the phone's languages and the app's version.
        r.setValue("*", forHTTPHeaderField: "Accept-Language")
        r.setValue("AdventureTogether", forHTTPHeaderField: "User-Agent")
        if let etag { r.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        return r
    }

    func get(_ url: URL, etag: String?, limit: Int) async -> SiteAnswer {
        guard url.scheme == "https" else { return .refused }
        let task = session.dataTask(with: Self.request(url, etag: etag))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                receiver.wait(for: task, limit: limit, done)
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    /// Collects each answer and stops one that grows past its limit.
    private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private struct Waiting {
            var limit: Int
            var data = Data()
            var answer: SiteAnswer?
            var done: CheckedContinuation<SiteAnswer, Never>
        }
        private let lock = NSLock()
        private var waiting: [Int: Waiting] = [:]
        /// Requests that were cancelled before anyone waited for them.
        private var over: Set<Int> = []

        func wait(for task: URLSessionTask, limit: Int, _ done: CheckedContinuation<SiteAnswer, Never>) {
            lock.lock()
            let late = over.remove(task.taskIdentifier) != nil
            if !late { waiting[task.taskIdentifier] = Waiting(limit: limit, done: done) }
            lock.unlock()
            if late { done.resume(returning: .unreachable) }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            lock.lock()
            var tooBig = false
            if var w = waiting[dataTask.taskIdentifier], w.answer == nil {
                waiting[dataTask.taskIdentifier] = nil          // one owner, so the data grows in place
                tooBig = w.data.count + data.count > w.limit
                if tooBig { w.answer = .refused; w.data = Data() } else { w.data.append(data) }
                waiting[dataTask.taskIdentifier] = w
            }
            lock.unlock()
            if tooBig { dataTask.cancel() }
        }

        /// Our site never sends us elsewhere, so another address isn't followed.
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.lock()
            let w = waiting.removeValue(forKey: task.taskIdentifier)
            if w == nil { over.insert(task.taskIdentifier) }
            lock.unlock()
            guard let w else { return }
            w.done.resume(returning: w.answer ?? Self.answer(task.response as? HTTPURLResponse, w.data, failed: error != nil))
        }

        private static func answer(_ r: HTTPURLResponse?, _ data: Data, failed: Bool) -> SiteAnswer {
            guard !failed, let r else { return .unreachable }
            switch r.statusCode {
            case 200: return .found(data, etag: r.value(forHTTPHeaderField: "ETag"))
            case 304: return .unchanged
            case 500...599: return .unreachable
            default: return .refused
            }
        }
    }
}
