import Foundation

/// "Keep this kingdom": the world the kingdom tutorial built becomes a real story of the player's, played with
/// their own DM. Only the world is kept, never the tutorial's turns: the world record, the art style, every look,
/// people and design, and the year. Changes on someone's timeline (Rowan's wound, scar and spell) happened in the
/// tutorial's story, at its moments, so they stay behind with it. The new story starts in session zero, so the DM
/// first asks what story to tell in the kingdom, with all of it already saved.
extension StoryStore {
    static let keptKingdomNote = """
    The world of this story is already built (in the app's kingdom tutorial): the Kingdom of Brennmark, its king, \
    its lords' houses, Ashford Castle, the Mossborn and Rowan are in the world record and the visual guide, with \
    their designs and looks. Build on them and keep them as saved; ask the player what story they want to play here.
    """

    /// Copies the tutorial story's world into a new story of this store; returns it.
    @discardableResult
    func keepKingdom(from story: StoryMeta, of tutorial: StoryStore) -> StoryMeta {
        let kept = createStory(title: KingdomTutorial.title, bible: "", openingNote: Self.keptKingdomNote)
        saveVisualGuide(Self.keptGuide(tutorial.visualGuide(for: story)), for: kept)
        saveWorld(tutorial.world(for: story), for: kept)
        return kept
    }

    /// The guide without the tutorial's timeline changes, with its year as the new story's first.
    static func keptGuide(_ g: VisualGuide) -> VisualGuide {
        var out = g
        for i in out.entries.indices { out.entries[i].layers = nil }
        let year = g.clock?.year(in: Int.max)
        out.clock = year.map { var c = StoryClock(); c.set($0, from: 1); return c }
        return out
    }
}
