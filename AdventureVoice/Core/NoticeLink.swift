import Foundation

/// What a status notice opens when it's tapped: the picture it says was made, the look or world entry it names,
/// or the screen it points to. A notice without one is plain text.
enum NoticeLink: Hashable {
    case scene(chapter: Int, turn: Int)     // a scene picture: its turn in the story, or the picture itself from an earlier chapter
    case look(String)                       // a look's page by its key: its reference sheet, a new sheet to compare, its changes
    case looks                              // the Looks list
    case world(String)                      // a world entry's card, by its id
    case painting                           // what's painting now
    case storySoFar
    case settings
}

/// A notice and what it opens. A later plain notice doesn't take the link: it's kept with the words it came with.
struct LinkedNotice: Equatable {
    let text: String
    let link: NoticeLink

    func opens(shown: String?) -> NoticeLink? { shown == text ? link : nil }
}

/// The words and the link for a finished picture, so a notice about it opens it.
enum PictureNotice {
    /// What a picture opens, from what it was painted for: a world entry's card, a look's page, or the scene.
    static func link(world: String?, key: String?, chapter: Int?, turn: Int?) -> NoticeLink? {
        if let world { return .world(world) }
        if let key { return .look(key) }
        if let chapter, let turn { return .scene(chapter: chapter, turn: turn) }
        return nil
    }

    /// A picture the PC finished long after the app stopped waiting for it, said by what it is.
    static func lateFromPC(_ link: NoticeLink?, name: String?) -> String {
        let name = name.flatMap { $0.isEmpty ? nil : $0 }
        switch link {
        case .look: return name.map { "\($0)'s reference sheet from your PC is ready." } ?? "A reference sheet from your PC is ready."
        case .world: return name.map { "The picture of \($0) from your PC is ready." } ?? "A picture from your PC is ready."
        default: return "A picture your PC finished is in the story now."
        }
    }

    /// How long a notice stays up: one that opens something stays long enough to tap.
    static func seconds(linked: Bool, voiceOver: Bool) -> Double {
        voiceOver || linked ? 20 : 8
    }
}
