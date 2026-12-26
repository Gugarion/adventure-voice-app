import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Checks on a finished sheet or plate before it's used: writing in it (TextCheckRules), and for a character sheet
/// from the PC a background that isn't plain, and faults a vision model sees (SheetCheckRules). A picture with writing is painted again with a new seed. So is a
/// creature's with a painted background; a person's is edited, since the words that brought the scenery bring it back
/// every time. At most `repaints` tries more, each checked like the first.
enum PictureCheckRules {
    static let repaints = 2

    // MARK: The background

    /// What was found behind the figures of a character sheet, each a share from 0 to 1. Measured on 524 marked sheets
    /// (33 of them with scenery) and 103 painted for it.
    struct Backdrop: Equatable {
        /// The part of the top edge and the upper sides that isn't the background's usual colour: a painted scene, or
        /// a panel behind one half. Good sheets reach .19; scenery starts at .42, but for a few sheets.
        var edge = 0.0
        /// The part of a lower corner that is off that colour and full of detail as well: a shore or a street behind
        /// one figure that stops below the shoulders. A shadow is off without detail, a cloak has detail higher up.
        /// Good sheets reach .29; the two with a shore had .67 and .70.
        var corner = 0.0
        /// How much of a framed panel's upright and level side meet in one point, at least a third of the picture
        /// high. Good sheets reach .87 (a banner); the three with a framed picture had 1.
        var frame = 0.0

        static let limits = Backdrop(edge: 0.22, corner: 0.45, frame: 0.94)

        var isUneven: Bool {
            edge > Backdrop.limits.edge || corner > Backdrop.limits.corner || frame > Backdrop.limits.frame
        }
    }

    /// How far a spot may be off the usual colour, in any of red, green and blue.
    static let off = 36

    /// Reads the picture from RGBA bytes (4 per pixel, rows top to bottom).
    static func backdrop(_ p: [UInt8], width w: Int, height h: Int) -> Backdrop {
        var found = Backdrop()
        if let spots = Spots(p, width: w, height: h, across: 150, down: 100) {
            found.edge = spots.edge
            found.corner = max(spots.corner(right: false), spots.corner(right: true))
        }
        if let spots = Spots(p, width: w, height: h, across: 300, down: 200) { found.frame = spots.frame }
        return found
    }

    /// A picture read as a grid of spots, each the average of its pixels.
    private struct Spots {
        let across: Int, down: Int
        /// Red, green and blue of each spot, row by row.
        private var colours: [Int] = []
        /// How far each spot is off the background's usual colour, in the colour where it's furthest.
        private var odds: [Int] = []
        /// The share of the edge that is off.
        private(set) var edge = 0.0

        /// The edge is the top 25th, and a 50th on either side down to four fifths (the feet and their shadow may
        /// reach the edge below that). Its middle colour is the usual one.
        init?(_ p: [UInt8], width w: Int, height h: Int, across: Int, down: Int) {
            guard w >= across, h >= down, p.count >= w * h * 4 else { return nil }
            self.across = across
            self.down = down
            colours.reserveCapacity(across * down * 3)
            for y in 0..<down {
                let rows = (y * h / down)..<((y + 1) * h / down)
                for x in 0..<across {
                    let columns = (x * w / across)..<((x + 1) * w / across)
                    var red = 0, green = 0, blue = 0
                    for row in rows {
                        for column in columns {
                            let i = (row * w + column) * 4
                            red += Int(p[i])
                            green += Int(p[i + 1])
                            blue += Int(p[i + 2])
                        }
                    }
                    let count = rows.count * columns.count
                    colours.append(red / count)
                    colours.append(green / count)
                    colours.append(blue / count)
                }
            }
            let top = down / 25, side = across / 50
            var rim: [Int] = []
            for y in 0..<(down * 4 / 5) {
                for x in 0..<across where y < top || x < side || x >= across - side { rim.append(y * across + x) }
            }
            let usual = (0..<3).map { c in rim.map { colours[$0 * 3 + c] }.sorted()[rim.count / 2] }
            odds = (0..<(across * down)).map { i in
                max(abs(colours[i * 3] - usual[0]), abs(colours[i * 3 + 1] - usual[1]), abs(colours[i * 3 + 2] - usual[2]))
            }
            edge = Double(rim.filter { odds[$0] > PictureCheckRules.off }.count) / Double(rim.count)
        }

        /// Whether two spots differ by more than a soft shade does from one spot to the next.
        private func differ(_ a: Int, _ b: Int) -> Bool {
            (0..<3).contains { abs(colours[a * 3 + $0] - colours[b * 3 + $0]) > 8 }
        }

        /// The lesser of two shares: how much of the corner is off, and how much detail the lower half of that side
        /// has. The detail is taken from the second busiest of five blocks, so one boot or hem doesn't count.
        func corner(right: Bool) -> Double {
            func at(_ x: Int, _ y: Int) -> Int { y * across + (right ? across - 1 - x : x) }
            var gone = 0
            for y in 88..<100 {
                for x in 0..<12 where odds[at(x, y)] > PictureCheckRules.off { gone += 1 }
            }
            let detail = stride(from: 50, to: 100, by: 10).map { top -> Double in
                var beside = 0, below = 0
                for y in top..<(top + 10) {
                    for x in 0..<9 {
                        if x < 8, differ(at(x, y), at(x + 1, y)) { beside += 1 }
                        if y < top + 9, differ(at(x, y), at(x, y + 1)) { below += 1 }
                    }
                }
                return (Double(beside) / 80 + Double(below) / 81) / 2
            }
            return min(Double(gone) / 144, detail.sorted()[3])
        }

        /// Looks at every spot as a panel's corner, with the panel on each of the four sides of it: the picture must
        /// be off just inside both borders and plain just outside them, for three tenths of its height and three
        /// twentieths of its width.
        var frame: Double {
            let tall = down * 3 / 10, wide = across * 3 / 20
            var best = 0.0
            for turn in 0..<4 {
                // Turned so that the panel lies below the corner and to its left.
                func odd(_ x: Int, _ y: Int) -> Int {
                    odds[(turn & 1 == 0 ? y : down - 1 - y) * across + (turn & 2 == 0 ? x : across - 1 - x)]
                }
                func border(inside: Int, outside: Int) -> Int { inside > PictureCheckRules.off && outside <= 20 ? 1 : 0 }
                // How many border spots there are above each spot in its column, and before it in its row.
                var upright = [Int](repeating: 0, count: across * (down + 1))
                var level = [Int](repeating: 0, count: (across + 1) * down)
                for y in 0..<down {
                    for x in 0..<across {
                        let a = x > 0 && x < across - 1 ? border(inside: odd(x - 1, y), outside: odd(x + 1, y)) : 0
                        let b = y > 0 && y < down - 1 ? border(inside: odd(x, y + 1), outside: odd(x, y - 1)) : 0
                        upright[(y + 1) * across + x] = upright[y * across + x] + a
                        level[y * (across + 1) + x + 1] = level[y * (across + 1) + x] + b
                    }
                }
                for y in 0..<(down - tall) {
                    for x in wide..<across {
                        let a = upright[(y + 1 + tall) * across + x] - upright[(y + 1) * across + x]
                        let b = level[y * (across + 1) + x] - level[y * (across + 1) + x - wide]
                        best = max(best, min(Double(a) / Double(tall), Double(b) / Double(wide)))
                    }
                }
            }
            return best
        }
    }

    #if canImport(CoreGraphics)
    static func hasUnevenBackground(_ image: CGImage) -> Bool {
        let w = image.width, h = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = ctx.data else { return false }
        let count = w * h * 4
        // `data` belongs to the context, which has to outlive the reading of it.
        let pixels = withExtendedLifetime(ctx) { () -> [UInt8] in
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return Array(UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: count), count: count))
        }
        return backdrop(pixels, width: w, height: h).isUneven
    }
    #endif

    // MARK: What to do about it

    /// What the PC is asked to do with a person's sheet whose background isn't plain, with that sheet as its picture.
    /// Painted anew from the same words, 0 of 11 came out plain; edited with this, 19 of 19. One of those gained a paper
    /// in an empty hand, and one had its armour closed over a bare back.
    /// People only: a dragon and a stag stayed whole (6 of 6), but a wolf's side view didn't (0 of 6). It sat down, or
    /// lost its hind legs or its tails.
    static let mendPrompt = "Edit picture 1, a sheet showing the same figure in three views (front, side profile and back): replace everything around and behind the three figures. \(PlateRules.grey) Everything on the figures stays exactly as it is: the same poses, faces, hair, bodies, clothing, footwear, colours, what they hold and wear, lighting and painting style. Nothing is added to the figures: a hand that is empty in picture 1 stays empty."

    enum Outcome: Equatable {
        case keep
        /// One more try, with a new seed.
        case repaint
        /// One more try, made from the first sheet that failed (`mendPrompt`).
        case edit
        /// The plate isn't kept: its entry stays words only.
        case drop
        /// The sheet isn't kept or painted again by itself, and the player is told it didn't come out right.
        case giveUp
    }

    /// What to do with a picture after `done` repaints. With writing in the last one a plate is dropped, and a sheet
    /// is kept: a story needs its people's sheets, and a false read would otherwise take one away for good. An uneven
    /// background is measured, not guessed, and every scene painted from the sheet would copy it. `person`: only a
    /// person's sheet is edited, since an edit can change an animal's body. `mended`: its background was edited. Once
    /// that is plain it stays, writing or not: painting it anew would bring the scenery back. `faulty`: something is
    /// wrong with the figure itself. No edit mends that, so it's painted anew; the last try is kept, since the look
    /// for faults is sometimes wrong too.
    static func outcome(writing: Bool, uneven: Bool, faulty: Bool = false, done: Int, plate: Bool, person: Bool, mended: Bool = false) -> Outcome {
        if faulty, done < repaints { return .repaint }
        guard writing || uneven else { return .keep }
        if mended, !uneven { return .keep }
        if done < repaints { return uneven && person ? .edit : .repaint }
        if uneven { return .giveUp }
        return plate ? .drop : .keep
    }

    /// "2nd try" for a picture painted again once; nil on the first try.
    static func tryName(repaints: Int?) -> String? {
        guard let repaints, repaints > 0 else { return nil }
        return repaints == 1 ? "2nd try" : "3rd try"
    }
}

/// A sheet that failed the check every time. It isn't painted again by itself, or every start of the app would spend
/// the PC's time on it. The record stops counting as soon as the look, the art style or the entry's picture changes.
struct FailedSheet: Codable, Hashable {
    static let fileName = "failed-sheets.json"

    /// The entry, and the change's id for a change's own sheet.
    var key: String
    var layer: String?
    /// PlateRules.lookHash of the words it was painted from.
    var words: String
    /// The sheet the entry had then, still in use.
    var picture: String?

    init(key: String, layer: String? = nil, look: String, style: String, picture: String?) {
        self.key = key
        self.layer = layer
        words = Self.mark(look: look, style: style)
        self.picture = picture
    }

    static func mark(look: String, style: String) -> String { PlateRules.lookHash(look + "\n" + style) }

    func holds(look: String, style: String, picture now: String?) -> Bool {
        words == Self.mark(look: look, style: style) && picture == now
    }
}
