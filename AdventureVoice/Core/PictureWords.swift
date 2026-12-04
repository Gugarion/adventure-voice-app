import Foundation

/// Keeps writing out of the pictures. The picture models (Qwen Image Edit on the PC, FLUX.2 klein on the iPhone)
/// read prompts with a language model and draw any words they're handed: a quoted phrase is painted as lettering,
/// a name next to a figure becomes a label, and "character sheet" or "art book" brings captions and headings.
/// The negative prompt can't help, since both run at CFG 1, where it's ignored. So every prompt is cleaned here
/// and ends with one plain line saying the picture has no writing.
enum PictureWords {
    /// Last in every prompt.
    static let noWriting = "A purely visual image with no writing anywhere: no letters, words, names, numbers, labels, captions, titles, speech bubbles, signatures, logos or watermarks. Any signs, pages, maps or screens are blank or show only pictures."

    /// Words that put the quoted phrase after them onto a surface ("a sign reading \"The Anchor\"").
    private static let cue = #"(?:,?\s*(?:that\s+|which\s+)?\b(?:reads?|reading|says?|saying|labell?ed|marked|inscribed|engraved|stamped|printed|painted|titled|entitled|spelling(?:\s+out)?|emblazoned|written)(?:\s+(?:with|in|on))?(?:\s+the\s+words?)?\s*:?\s*)"#
    private static let quoted = #"(?:"[^"]*"|“[^”]*”|„[^“”]*[“”]|«[^»]*»|'[^']{2,}'(?![a-z])|‘[^’]{2,}’)"#

    /// A scene, look or style made safe to hand to the picture model: quoted words on surfaces dropped,
    /// remaining quote marks removed, and spaces tidied.
    static func clean(_ text: String) -> String {
        var t = text
        // "a banner reading \"Freedom\"" -> "a banner"
        t = t.replacingOccurrences(of: cue + quoted, with: "", options: [.regularExpression, .caseInsensitive])
        // Any other quoted words keep their meaning but lose the marks that say "paint these letters". Single
        // quotes stay: they're mostly apostrophes ("the guards' post").
        for mark in ["\"", "“", "”", "„", "«", "»"] { t = t.replacingOccurrences(of: mark, with: "") }
        t = t.replacingOccurrences(of: #"\s+([,.;:!?])"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// A finished prompt: cleaned, and ending with `noWriting`.
    static func ready(_ prompt: String) -> String {
        var t = clean(prompt)
        if !t.isEmpty, !t.hasSuffix(".") { t += "." }
        return t.isEmpty ? noWriting : t + " " + noWriting
    }
}
