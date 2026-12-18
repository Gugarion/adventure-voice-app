import Foundation

/// Pictures must carry no writing. The prompts already say so (PictureWords.noWriting), but painters still letter
/// signs and margins now and then. A sheet or plate the iPhone reads text in (Apple's text recognition, App/
/// TextCheck.swift) is painted again with a new seed, at most `repaints` times.
enum TextCheckRules {
    static let repaints = 2
    /// Text the recognizer is at least this sure of counts. Painted textures (chainmail, carvings) give weak,
    /// short guesses; real lettering reads clearly.
    static let confidence: Float = 0.6
    static let letters = 3

    /// Whether what the recognizer read is writing: a confident guess with at least `letters` letters or digits.
    static func hasWriting(_ found: [(text: String, confidence: Float)]) -> Bool {
        found.contains { r in
            r.confidence >= confidence && r.text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count >= letters
        }
    }

    enum Outcome: Equatable { case keep, repaint, drop }

    /// What to do with a picture that has writing in it, after `done` repaints. A plate is dropped after the last
    /// one (its entry stays words only); a sheet is kept, since a story needs its people's sheets and a false read
    /// would otherwise take one away for good.
    static func outcome(writing: Bool, done: Int, plate: Bool) -> Outcome {
        guard writing else { return .keep }
        if done < repaints { return .repaint }
        return plate ? .drop : .keep
    }
}
