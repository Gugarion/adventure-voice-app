import Foundation

/// What "Ask the DM" opens with: nothing, a passage the player long-pressed, or a question already typed.
struct AskRequest: Identifiable {
    let id = UUID()
    var about: String? = nil
    var question = ""

    static let passageLength = 600
    /// What the passage and its lead-in may add to a question.
    static let passageRoom = passageLength + 60

    /// The question as it goes to the DM, with the passage it's about.
    static func full(_ question: String, about: String?) -> String {
        guard let about, !about.isEmpty else { return question }
        return "About this part of the story: \"\(about.prefix(passageLength))\"\n\n\(question)"
    }
}
