import Foundation

/// How the iPhone paints a character sheet: one tall portrait per view, the front first, then the other views
/// painted from the front so the face stays the same, then the three stitched side by side. Three full bodies
/// across one short wide picture came out squat (big heads and boots, short legs) and with a different face in
/// each view. No image code, so it's under test.
enum SheetViewRules {
    enum View: Int, CaseIterable {
        case front, threeQuarter, profile

        var words: String {
            switch self {
            case .front: return "front view, facing the viewer"
            case .threeQuarter: return "three-quarter view, turned halfway to the left"
            case .profile: return "side profile view, facing left"
            }
        }
    }

    /// One standing figure, tall enough for the whole body at natural proportions. The same number of pixels
    /// as a scene, so it needs no more memory than any other picture.
    static let panel = (width: 576, height: 1024)
    /// Only when the player chose smaller pictures in Settings > Pictures, after a warning.
    static let smallerPanel = (width: 432, height: 768)

    /// The stitched sheet: the panels side by side, with no gap.
    static func sheetSize(panel: (width: Int, height: Int)) -> (width: Int, height: Int) {
        (panel.width * View.allCases.count, panel.height)
    }

    /// Where a view goes on the stitched sheet, from the left.
    static func offset(of view: View, panel: (width: Int, height: Int)) -> Int { view.rawValue * panel.width }

    /// Soft and even, so the three views match and later scenes copy the colours, not the lighting.
    static let lighting = "Soft, even studio lighting from the front, no coloured rim light, no dramatic shadows."

    /// What every view says about the figure and the backdrop.
    static let figure = "One full-body figure, standing, the whole body in frame from the top of the head to the feet with space above and below, natural adult body proportions (about seven and a half heads tall, long legs, hands and feet in proportion), the face clearly drawn with well-formed eyes. One plain, flat neutral grey background, with no scenery, weather or effects. No text."

    /// The front view. `reference` says what picture 1 is, when there is one: the player's photo, or the sheet
    /// from before the character changed.
    enum Reference { case none, photo, earlierSheet }

    static func frontPrompt(name: String, look: String, style: String, reference: Reference) -> String {
        let who = look.isEmpty ? name : "\(name), \(look)"
        let opening: String
        switch reference {
        case .none:
            opening = "Character sheet, \(View.front.words): \(who)."
        case .photo:
            opening = "Character sheet, \(View.front.words): turn the person in picture 1 into \(who). Keep their face shape, hair, skin tone and build, so they're clearly recognisable."
        case .earlierSheet:
            opening = "Character sheet, \(View.front.words): the same person as in picture 1, \(name), now: \(look). Keep their face and identity; change only what the description says."
        }
        return "\(style). \(opening) \(figure) \(lighting)"
    }

    /// A later view, painted from the front view (picture 1).
    static func viewPrompt(_ view: View, name: String, look: String, style: String) -> String {
        let who = look.isEmpty ? name : "\(name), \(look)"
        return "\(style). Character sheet, \(view.words): the same person as in picture 1, \(who). Identical face, hair, skin tone, build, clothing and colours as picture 1; only the angle changes. \(figure) \(lighting)"
    }
}
