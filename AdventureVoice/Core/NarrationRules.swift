import Foundation

/// When the narration starts playing, set in Settings > Reading aloud.
enum NarrationStart: String, CaseIterable, Identifiable {
    case smart, wholeTurn, firstParagraph, rightAway
    var id: String { rawValue }
    static let key = "narrationStart"

    var label: String {
        switch self {
        case .smart: return "Smart (never stalls)"
        case .wholeTurn: return "Whole turn ready"
        case .firstParagraph: return "First paragraph ready"
        case .rightAway: return "Right away"
        }
    }

    /// The saved choice. Smart is the default: it starts as soon as the voices can keep ahead of the reading.
    static var saved: NarrationStart {
        UserDefaults.standard.string(forKey: key).flatMap(NarrationStart.init(rawValue:)) ?? .smart
    }
}

/// How fast one kind of voice is on this phone: seconds to make a second of audio, and seconds of audio
/// per character of text. Learned from every line and kept on this phone only.
struct VoicePace: Codable, Equatable {
    var realTime: Double          // synthesis seconds per audio second (0: made as it plays, like Apple voices)
    var perCharacter: Double      // audio seconds per character

    static let key = "narration.pace"

    /// First guesses until this phone has measured each kind.
    static func seed(_ kind: String) -> VoicePace {
        switch kind {
        case "apple": return VoicePace(realTime: 0, perCharacter: 0.065)
        case "kokoro": return VoicePace(realTime: 0.3, perCharacter: 0.065)
        default: return VoicePace(realTime: 1.5, perCharacter: 0.07)        // Qwen3, cloned and steady voices
        }
    }

    /// Folds in one measured line (a rolling average that follows the phone's current speed).
    func updated(synthSeconds: Double, audioSeconds: Double, characters: Int) -> VoicePace {
        guard audioSeconds > 0.2, characters > 0 else { return self }
        let rate = min(max(synthSeconds / audioSeconds, 0), 8)
        let perChar = min(max(audioSeconds / Double(characters), 0.03), 0.25)
        return VoicePace(realTime: realTime * 0.7 + rate * 0.3, perCharacter: perCharacter * 0.7 + perChar * 0.3)
    }

    /// After the reading caught up with the voice: expect it to be slower from now on.
    func slower() -> VoicePace { VoicePace(realTime: max(realTime * 1.2, realTime + 0.1), perCharacter: perCharacter) }
}

/// When to start playing so the reading never catches up with the voices still being made.
enum NarrationPacing {
    struct Line: Equatable {
        var duration: Double      // seconds it plays (measured, or predicted from its length)
        var synth: Double         // seconds still needed to make it (0 when it's ready or read live)
    }

    /// Seconds from now until playback can start. Lines are made one after another, in order; line i must be
    /// ready (with a safety margin) by the time the lines before it have played. 0: start now.
    static func startDelay(_ lines: [Line], margin: Double = 1.15) -> Double {
        var finish = 0.0, played = 0.0, start = 0.0
        for line in lines {
            finish += line.synth
            start = max(start, finish * margin - played)
            played += line.duration
        }
        return max(0, start)
    }

    /// While the DM is still writing, the rest of the turn is guessed as about one more paragraph.
    static let paragraphGuess = 250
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
    /// `lenient` is for option lines, which must be heard: a quick or quiet read still plays; only a clip that
    /// ran on, is nearly all silence or is distorted is made again or skipped.
    static func clipLooksRight(_ s: ClipStats, characters: Int, speed: Double = 1, lenient: Bool = false) -> Bool {
        guard s.finite, characters > 0 else { return false }
        let pace = min(max(speed, 0.5), 2.0)
        let shortest = Double(characters) * (lenient ? 0.015 : 0.035) / pace
        let longest = Double(characters) * 0.25 / pace + 1.0
        guard s.seconds >= shortest, s.seconds <= longest else { return false }
        if s.seconds > 1 && s.silentFraction > (lenient ? 0.9 : 0.7) { return false }
        return s.clippedFraction <= 0.02
    }

    /// A ceiling on how much audio a Qwen3 model may generate for a line (it makes 12.5 codes a second),
    /// so a run-on generation stops instead of babbling: 0.25 seconds a character, plus a margin.
    static func maxCodecTokens(characters: Int) -> Int {
        max(75, Int((Double(characters) * 0.25 + 2) * 12.5))
    }
}
