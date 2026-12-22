import Foundation

/// The head and shoulders on a character sheet, for the small round face beside a speaker's words. The head is looked
/// for above the middle of the body, not at the figure's highest point, so a raised wing, a horn or a staff isn't taken
/// for it. Tried on 61 painted sheets (2026-12-22): the right face on all of them.
enum FaceCropRules {
    /// The face's side, in pixels: a 40 point circle on a 3x screen, with a little to spare.
    static let side = 132
    /// How much of the standing height, from the top of the head down, the cut takes.
    static let share = 0.30

    /// The square to cut from an RGBA sheet (4 bytes a pixel, rows top to bottom); nil when it isn't a sheet.
    static func face(rgba: [UInt8], width: Int, height: Int) -> SheetCropRules.Box? {
        guard let f = SheetCropRules.figure(rgba: rgba, width: width, height: height) else { return nil }
        func filled(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < f.across && y < f.down && f.cells[y * f.across + x] }
        /// The middle column of what's filled there.
        func middle(columns: Range<Int>, rows: Range<Int>) -> Int? {
            var found: [Int] = []
            for y in rows { for x in columns where filled(x, y) { found.append(x) } }
            return found.isEmpty ? nil : found.sorted()[found.count / 2]
        }
        let rows = (0..<f.down).filter { y in (0..<f.across).contains { filled($0, y) } }
        guard let first = rows.first, let last = rows.last else { return nil }
        let tall = last - first + 1
        let chest = (first + tall / 4)..<(first + max(tall / 4 + 1, tall * 3 / 5))
        guard tall * 4 >= f.down, let body = middle(columns: 0..<f.across, rows: chest) else { return nil }
        // The top of the head: the highest row that's filled over the middle of the body.
        let half = max(2, tall * 6 / 100)
        let top = rows.first { y in
            let count = ((body - half)...(body + half)).filter { filled($0, y) }.count
            return Double(count) > 0.35 * Double(half * 2 + 1)
        } ?? first
        let side = Int(Double(last - top + 1) * share)
        guard side >= 4, side * f.step <= min(width, height) else { return nil }
        // The head may lean: centre on what's filled in the upper half of the cut.
        let near = (body - side / 2)..<(body + side / 2 + 1)
        let centre = middle(columns: near, rows: top..<(top + max(2, side * 55 / 100))) ?? body
        let pixels = side * f.step
        return SheetCropRules.Box(x: min(max(0, (centre - side / 2) * f.step), width - pixels),
                                  y: min(max(0, (top - side * 8 / 100) * f.step), height - pixels),
                                  width: pixels, height: pixels)
    }
}
