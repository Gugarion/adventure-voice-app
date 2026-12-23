import Foundation

/// What the table rules' "in your words" boxes ask, and ideas to tap: each page asks its own question and shows
/// sentences someone might really say there, so nobody faces an empty box.
enum TableRuleHints {
    /// The question above a page's text box.
    static func question(_ page: TableRules.Page) -> String {
        switch page {
        case .rules: "Your house rules"
        case .story: "What do you want more or less of in the story?"
        case .challenge: "What should danger and failure be like?"
        case .content: "Is there anything to leave out or go easy on?"
        case .table: "How do you like to play together?"
        case .narration: "How should the DM tell it?"
        }
    }

    /// Whole sentences that can be added as they are.
    static func ideas(_ page: TableRules.Page) -> [String] {
        switch page {
        case .rules: []
        case .story: [
            "Give us mysteries we can solve from clues.",
            "Bring back people we've met, and let them remember what we did.",
            "Let side trips matter later.",
            "Leave quiet scenes for the characters to talk."]
        case .challenge: [
            "Warn us before a choice that could kill someone.",
            "When we fail, make things worse in an interesting way instead of stopping us.",
            "Let clever plans beat strong enemies.",
            "Injuries should last until someone treats them."]
        case .content: [
            "No harm to animals.",
            "Skip past romance with a fade to black.",
            "No spiders.",
            "Keep it fine for a ten-year-old to hear."]
        case .table: [
            "Give everyone a moment to shine in each chapter.",
            "Our characters can argue, but they don't attack each other.",
            "It's fine for us to split up and meet again later.",
            "Ask the quiet players what they do."]
        case .narration: [
            "Keep it short and get back to us quickly.",
            "Describe smells and sounds, not just what we see.",
            "Give each character their own way of talking.",
            "Never say what my character thinks or feels."]
        }
    }

    /// The box's words with an idea added as its own line.
    static func adding(_ idea: String, to words: String) -> String {
        let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? idea : t + "\n" + idea
    }
}
