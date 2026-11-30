import AVFoundation
import Foundation
import Speech

/// When each word of a line is said in audio from a neural voice (Kokoro, Qwen3, My voices), found by
/// listening to the audio with on-device speech recognition and lining up what it heard with the line's text.
/// Nothing leaves the phone. If too few words line up, there's no timing, and only the line is highlighted.
enum WordTimer {
    /// Settings: "Precise word highlighting for AI voices".
    static var enabled: Bool { UserDefaults.standard.object(forKey: "preciseWords") as? Bool ?? true }

    /// Word ranges in a string: letters and digits, with inner apostrophes ("don't", "Mira's").
    static func tokens(_ s: String) -> [NSRange] {
        guard let re = try? NSRegularExpression(pattern: "[\\p{L}\\p{N}]+(?:['’][\\p{L}\\p{N}]+)*") else { return [] }
        return re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).map(\.range)
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "’", with: "'").filter { $0.isLetter || $0.isNumber }
    }

    /// The start time (seconds into the audio) of every word of `text`, or nil when it can't be told accurately.
    static func align(_ audio: TTSHost.Audio, text: String) async -> [Double]? {
        guard enabled, SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition, !audio.samples.isEmpty,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(audio.sampleRate), channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(audio.samples.count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(audio.samples.count)
        audio.samples.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { buffer.floatChannelData![0].update(from: base, count: audio.samples.count) }
        }
        let ns = text as NSString
        let words = tokens(text).map { normalize(ns.substring(with: $0)) }
        guard !words.isEmpty else { return nil }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.taskHint = .dictation
        request.contextualStrings = Array(Set(words.filter { $0.count > 3 })).prefix(50).map { $0 }
        request.append(buffer)
        request.endAudio()

        let heard: [(word: String, time: Double)]? = await withCheckedContinuation { c in
            let once = Once(c)
            var task: SFSpeechRecognitionTask?
            task = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let segs = result.bestTranscription.segments.flatMap { seg -> [(word: String, time: Double)] in
                        // A segment is usually one word; split the odd one that isn't.
                        let parts = seg.substring.split(whereSeparator: \.isWhitespace).map { normalize(String($0)) }
                        return parts.enumerated().map { i, w in
                            (word: w, time: seg.timestamp + seg.duration * Double(i) / Double(max(parts.count, 1)))
                        }
                    }
                    once.resume(segs)
                    task = nil
                } else if error != nil {
                    once.resume(nil)
                    task = nil
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                once.resume(nil)
                task?.cancel()
            }
        }
        guard let heard, !heard.isEmpty else { return nil }

        // Line up the two word lists (longest common subsequence, allowing near misses like "mira's"/"miras").
        func same(_ a: String, _ b: String) -> Bool {
            a == b || (a.count > 3 && b.count > 3 && (a.hasPrefix(b) || b.hasPrefix(a)))
        }
        let n = words.count, m = heard.count
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                dp[i][j] = same(words[i], heard[j].word) ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
            }
        }
        var times = [Double?](repeating: nil, count: n)
        var i = 0, j = 0
        while i < n && j < m {
            if same(words[i], heard[j].word) && dp[i][j] == dp[i + 1][j + 1] + 1 { times[i] = heard[j].time; i += 1; j += 1 }
            else if dp[i + 1][j] >= dp[i][j + 1] { i += 1 } else { j += 1 }
        }
        let matched = times.compactMap { $0 }.count
        guard Double(matched) / Double(n) >= 0.8 else { return nil }

        // Words it didn't catch (a respelled name, say) get a time between their neighbours.
        var out = [Double](repeating: 0, count: n)
        for k in 0..<n {
            if let t = times[k] { out[k] = t; continue }
            let prev = (0..<k).last { times[$0] != nil }
            let next = ((k + 1)..<n).first { times[$0] != nil }
            switch (prev, next) {
            case let (p?, q?):
                out[k] = times[p]! + (times[q]! - times[p]!) * Double(k - p) / Double(q - p)
            case let (p?, nil): out[k] = times[p]! + 0.3 * Double(k - p)
            case let (nil, q?): out[k] = max(0, times[q]! - 0.3 * Double(q - k))
            default: out[k] = 0
            }
        }
        // Keep them in order.
        for k in 1..<max(n, 1) where out[k] < out[k - 1] { out[k] = out[k - 1] }
        return out
    }

    /// Resumes a continuation once, whichever of the recognizer or the time limit comes first.
    private final class Once: @unchecked Sendable {
        private var c: CheckedContinuation<[(word: String, time: Double)]?, Never>?
        private let lock = NSLock()
        init(_ c: CheckedContinuation<[(word: String, time: Double)]?, Never>) { self.c = c }
        func resume(_ v: [(word: String, time: Double)]?) {
            lock.lock(); let k = c; c = nil; lock.unlock()
            k?.resume(returning: v)
        }
    }
}
