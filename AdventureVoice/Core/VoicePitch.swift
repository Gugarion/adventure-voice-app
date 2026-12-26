import Foundation

/// How high a voice sounds, to notice a designed voice that came out as the wrong gender.
enum VoicePitch {
    /// The middle pitch in Hz over the parts with a voice in them, or nil when there's too little voice to tell.
    static func median(_ samples: [Float], sampleRate: Int) -> Double? {
        // Pitch needs no more than about 8000 samples a second.
        let step = max(1, sampleRate / 8000), rate = Double(sampleRate) / Double(step)
        let x = stride(from: 0, to: samples.count - step + 1, by: step).map { i in samples[i..<i + step].reduce(0, +) / Float(step) }
        let frame = Int(rate * 0.04), hop = Int(rate * 0.02)
        let shortest = Int(rate / 400), longest = Int(rate / 60)
        guard shortest > 1, x.count >= frame + longest else { return nil }
        let loudest = x.reduce(0) { max($0, abs($1)) }
        guard loudest > 0 else { return nil }
        var found: [Double] = []
        for start in stride(from: 0, through: x.count - frame - longest, by: hop) {
            let a = x[start..<start + frame]
            let energy = a.reduce(0) { $0 + $1 * $1 }
            guard (energy / Float(frame)).squareRoot() > loudest * 0.08 else { continue }       // a pause
            // How alike the sound is to itself a little later: a voice repeats, a breath or an "s" doesn't.
            var alike = [Float](repeating: 0, count: longest + 1)
            for lag in shortest...longest {
                var both: Float = 0, later: Float = 0
                for i in start..<start + frame { both += x[i] * x[i + lag]; later += x[i + lag] * x[i + lag] }
                alike[lag] = later > 0 ? both / (energy * later).squareRoot() : 0
            }
            let best = alike[shortest...longest].max() ?? 0
            guard best > 0.7 else { continue }
            // It repeats after two and three rounds as well, so the first good one counts.
            if let lag = (shortest + 1..<longest).first(where: { alike[$0] >= best * 0.9 && alike[$0] >= alike[$0 - 1] && alike[$0] >= alike[$0 + 1] }) {
                found.append(rate / Double(lag))
            }
        }
        guard found.count >= 10 else { return nil }
        return found.sorted()[found.count / 2]
    }

    /// Whether a designed clip can be kept: it reads `text` at a believable length, and isn't clearly the wrong gender.
    static func clipFits(_ samples: [Float], sampleRate: Int, text: String, facts: AdultLooks.Facts) -> Bool {
        NarrationRules.clipLooksRight(NarrationRules.stats(samples: samples, sampleRate: sampleRate), characters: text.count)
            && fits(median(samples, sampleRate: sampleRate), facts)
    }

    /// Only a clear miss counts: low women and high men are voices too. Children, unknown genders, and those of
    /// another size than people (a giant, a fairy) always pass.
    static func fits(_ pitch: Double?, _ facts: AdultLooks.Facts) -> Bool {
        guard let pitch, let sex = facts.sex, facts.stage != .child, !facts.hasSize, !facts.hasWings else { return true }
        return sex == .female ? pitch >= 130 : pitch <= 190
    }
}
