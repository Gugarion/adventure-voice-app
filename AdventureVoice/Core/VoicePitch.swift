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
    /// `asked`: what the designer was told.
    static func clipFits(_ samples: [Float], sampleRate: Int, text: String, asked: String, facts: AdultLooks.Facts) -> Bool {
        NarrationRules.clipLooksRight(NarrationRules.stats(samples: samples, sampleRate: sampleRate), characters: text.count)
            && fits(median(samples, sampleRate: sampleRate), facts, asked: asked)
    }

    /// Only a clear miss counts. Of 36 designed clips (2026-12) women came out at 137 to 320 Hz, the lowest one asked
    /// for as low; men at 80 to 181, and the ones above 200 were misses. A man asked for as high or a woman asked for
    /// as deep may go further. Children and unknown genders always pass. The designer isn't told anyone's size, so a
    /// dwarf or a giant is checked like everyone else.
    static func fits(_ pitch: Double?, _ facts: AdultLooks.Facts, asked: String = "") -> Bool {
        guard let pitch, let sex = facts.sex, facts.stage != .child else { return true }
        func says(_ words: String) -> Bool {
            asked.range(of: "\\b(?:" + words + ")\\b", options: [.regularExpression, .caseInsensitive]) != nil
        }
        return sex == .female
            ? pitch >= (says("deep|low|gravelly|husky|rumbling|bass") ? 105 : 130)
            : pitch <= (says("high|high-pitched|piping|squeaky|shrill|reedy|falsetto") ? 280 : 190)
    }
}
