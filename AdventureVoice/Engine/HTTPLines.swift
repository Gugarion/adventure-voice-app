import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A web reply read line by line as it arrives. It uses a session delegate, which every platform's Foundation
/// has (URLSession's own `bytes(for:)` exists only on Apple platforms).
enum HTTPLines {
    /// Sends the request and returns once the reply's status is known. The lines then arrive as the server
    /// sends them. Cancelling the task that reads them cancels the request.
    static func open(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, Error>) {
        let reader = Reader()
        let session = URLSession(configuration: .default, delegate: reader, delegateQueue: nil)
        let task = session.dataTask(with: request)
        reader.lines = AsyncThrowingStream { continuation in
            reader.continuation = continuation
            continuation.onTermination = { _ in task.cancel() }
        }
        let status: Int = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (waiting: CheckedContinuation<Int, Error>) in
                reader.waiting = waiting
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        session.finishTasksAndInvalidate()      // lets go of the reader when the reply ends
        return (status, reader.lines)
    }

    /// Splits what has arrived into whole lines, keeping an unfinished one for the next piece. Lines end
    /// with a line feed, with or without a carriage return before it.
    struct Splitter {
        private var buffer = Data()

        mutating func add(_ data: Data) -> [String] {
            buffer.append(data)
            var lines: [String] = []
            while let end = buffer.firstIndex(of: 0x0A) {
                lines.append(Self.text(buffer[buffer.startIndex..<end]))
                buffer.removeSubrange(buffer.startIndex...end)
            }
            return lines
        }

        /// The last line, if the reply didn't end with a line feed.
        mutating func finish() -> String? {
            defer { buffer.removeAll() }
            return buffer.isEmpty ? nil : Self.text(buffer[...])
        }

        private static func text(_ bytes: Data) -> String {
            var bytes = bytes
            if bytes.last == 0x0D { bytes.removeLast() }
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    /// The delegate's calls arrive one at a time on the session's own queue.
    private final class Reader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        var lines: AsyncThrowingStream<String, Error>!
        var continuation: AsyncThrowingStream<String, Error>.Continuation!
        var waiting: CheckedContinuation<Int, Error>?
        private var splitter = Splitter()

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            waiting?.resume(returning: (response as? HTTPURLResponse)?.statusCode ?? 0)
            waiting = nil
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            for line in splitter.add(data) { continuation.yield(line) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let waiting {                    // it failed before any reply came
                waiting.resume(throwing: error ?? URLError(.badServerResponse))
                self.waiting = nil
            }
            if let last = splitter.finish() { continuation.yield(last) }
            if let error { continuation.finish(throwing: error) } else { continuation.finish() }
        }
    }
}
