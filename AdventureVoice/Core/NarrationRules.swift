import Foundation

/// When the narration starts playing, set in Settings > Voices.
enum NarrationStart: String, CaseIterable, Identifiable {
    case wholeTurn, firstParagraph, rightAway
    var id: String { rawValue }
    static let key = "narrationStart"

    var label: String {
        switch self {
        case .wholeTurn: return "Whole turn ready (smoothest)"
        case .firstParagraph: return "First paragraph ready"
        case .rightAway: return "Right away"
        }
    }

    /// The saved choice. The whole turn is the default: a longer wait at the start, then no gaps.
    static var saved: NarrationStart {
        UserDefaults.standard.string(forKey: key).flatMap(NarrationStart.init(rawValue:)) ?? .wholeTurn
    }
}

/// Plain rules for turning the DM's text into clean lines for the voices, and for spotting a clip that came
/// out wrong (a voice model that ran on, went silent or distorted). No audio code, so it's under test.
enum NarrationRules {
    /// Lines shorter than this are joined to the same voice's next line when they can be: a word or two on
    /// its own is where neural voices most often mumble or make odd noises.
    static let tinyLine = 20

    /// Removes markup the voices would try to say: leftover tag braces, brackets, markdown symbols.
    static func clean(_ s: String) -> String {
        var out = ""
        for ch in s {
            switch ch {
            case "{", "}", "[", "]", "<", ">", "*", "#", "_", "|", "`", "~", "^": out.append(" ")
            default: out.append(ch)
            }
        }
        return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether two lines in a row from the same voice can be read as one: they share a mood, or one of them
    /// is too short to read well alone. Long joined passages are split, so the model never runs too long.
    static func canJoin(_ a: String, _ b: String, sameMood: Bool) -> Bool {
        guard a.count + b.count < 300 else { return false }
        return sameMood || a.count < tinyLine || b.count < tinyLine
    }

    struct ClipStats: Equatable {
        var seconds: Double
        var silentFraction: Double     // share of 20 ms frames that are close to silent
        var clippedFraction: Double    // share of samples at full scale (distortion)
        var finite: Bool               // no NaN or infinite samples
    }

    static func stats(samples: [Float], sampleRate: Int) -> ClipStats {
        let rate = max(sampleRate, 1)
        let frame = max(1, rate / 50)
        var frames = 0, silent = 0, clipped = 0, finite = true
        var i = 0
        while i < samples.count {
            let end = min(samples.count, i + frame)
            var sum: Float = 0
            for j in i..<end {
                let x = samples[j]
                if !x.isFinite { finite = false; continue }
                if abs(x) >= 0.999 { clipped += 1 }
                sum += x * x
            }
            frames += 1
            if (sum / Float(end - i)).squareRoot() < 0.01 { silent += 1 }
            i = end
        }
        return ClipStats(seconds: Double(samples.count) / Double(rate),
                         silentFraction: frames == 0 ? 1 : Double(silent) / Double(frames),
                         clippedFraction: samples.isEmpty ? 0 : Double(clipped) / Double(samples.count),
                         finite: finite)
    }

    /// Whether a clip is believable for its text: about 0.04 to 0.25 seconds a character (allowing for the
    /// voice's speed when the model applied it, and a little silence at each end), mostly not silent,
    /// and not distorted.
    static func clipLooksRight(_ s: ClipStats, characters: Int, speed: Double = 1) -> Bool {
        guard s.finite, characters > 0 else { return false }
        let pace = min(max(speed, 0.5), 2.0)
        let shortest = Double(characters) * 0.035 / pace
        let longest = Double(characters) * 0.25 / pace + 1.0
        guard s.seconds >= shortest, s.seconds <= longest else { return false }
        if s.seconds > 1 && s.silentFraction > 0.7 { return false }
        return s.clippedFraction <= 0.02
    }

    /// A ceiling on how much audio a Qwen3 model may generate for a line (it makes 12.5 codes a second),
    /// so a run-on generation stops instead of babbling: 0.25 seconds a character, plus a margin.
    static func maxCodecTokens(characters: Int) -> Int {
        max(75, Int((Double(characters) * 0.25 + 2) * 12.5))
    }
}
