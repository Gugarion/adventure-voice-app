import Foundation

/// Where a universe made on this phone got its starting point: kept with it, for the universe's page.
struct StartingPoint: Codable, Hashable {
    var story: UUID
    /// The story's name when it was saved.
    var title: String
    var made: Date
    /// How much was left out for privacy, by reason.
    var players = 0
    var photos = 0
    var recordedVoices = 0

    init(story: StoryMeta, made: Date = Date(), leftOut: [UniverseLibrary.LeftOut]) {
        self.story = story.id
        title = story.title
        self.made = made
        func count(_ r: UniverseLibrary.LeftOut.Reason) -> Int { leftOut.filter { $0.reason == r }.count }
        players = count(.player)
        photos = count(.photo)
        recordedVoices = count(.recordedVoice)
    }
}

/// What the universe's page and the starting point's window say (Engine/StartingPoint.swift does the work).
enum StartingPointRules {
    static let none = "New stories here start from the universe's notes only."

    /// `title` is the story's name now, or nil when it's no longer in the universe.
    static func from(title: String?, day: String) -> String {
        title.map { "New stories start from \($0) as it was on \(day)." } ?? "New stories start from a starting point saved on \(day)."
    }

    /// "Left out: 2 players' characters, 1 look from a photo, 3 recorded voices."
    static func leftOut(_ p: StartingPoint) -> String? {
        let parts = [count(p.players, "player's character", "players' characters"),
                     count(p.photos, "look from a photo", "looks from photos"),
                     count(p.recordedVoices, "recorded voice", "recorded voices")].compactMap { $0 }
        return parts.isEmpty ? nil : "Left out: " + parts.joined(separator: ", ") + "."
    }

    static func hidden(_ n: Int) -> String? {
        n < 1 ? nil : n == 1 ? "1 hidden thing goes along, sealed for the DM." : "\(n) hidden things go along, sealed for the DM."
    }

    /// In the update window: what stays out because the story has something by that name.
    static func sameNames(_ n: Int) -> String? {
        n < 1 ? nil : n == 1 ? "1 thing this story already has under the same name stays as it is."
            : "\(n) things this story already has under the same name stay as they are."
    }

    private static func count(_ n: Int, _ one: String, _ many: String) -> String? {
        n < 1 ? nil : "\(n) \(n == 1 ? one : many)"
    }
}
