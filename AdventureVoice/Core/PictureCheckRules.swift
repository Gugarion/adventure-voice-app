import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Checks on a finished sheet or plate before it's used: writing in it (TextCheckRules), and for a character sheet
/// from the PC a background that isn't plain. A picture that fails is painted again with a new seed, at most
/// `repaints` times.
enum PictureCheckRules {
    static let repaints = 2

    // MARK: The background

    /// A character sheet's top edge and upper sides are plain background. More than this share of them off the usual
    /// colour means a painted scene, a floor or a panel behind the figure. (Measured on 524 marked sheets: good ones
    /// stay under .20, bad ones start at .42.)
    static let unevenLimit = 0.25
    /// How far a spot may be off, in any of red, green and blue.
    static let off = 36

    static func isUneven(_ share: Double) -> Bool { share > unevenLimit }

    /// The share of the edge that isn't the background's usual colour, on RGBA bytes (4 per pixel, rows top to
    /// bottom). The picture is read as 150 by 100 spots, each the average of its pixels: the top four rows, and
    /// three columns on either side down to four fifths (the feet and their shadow may reach the edge below that).
    static func unevenness(_ p: [UInt8], width w: Int, height h: Int) -> Double {
        let across = 150, down = 100
        guard w >= across, h >= down, p.count >= w * h * 4 else { return 0 }
        func spot(_ x: Int, _ y: Int) -> [Int] {
            let left = x * w / across, right = (x + 1) * w / across
            let top = y * h / down, bottom = (y + 1) * h / down
            var sum = [0, 0, 0]
            for row in top..<bottom {
                for column in left..<right {
                    let i = (row * w + column) * 4
                    for c in 0..<3 { sum[c] += Int(p[i + c]) }
                }
            }
            let count = (right - left) * (bottom - top)
            return sum.map { $0 / count }
        }
        var spots: [[Int]] = []
        for y in 0..<4 {
            for x in 0..<across { spots.append(spot(x, y)) }
        }
        for y in 4..<80 {
            for x in [0, 1, 2, across - 3, across - 2, across - 1] { spots.append(spot(x, y)) }
        }
        let usual = (0..<3).map { c in spots.map { $0[c] }.sorted()[spots.count / 2] }
        let odd = spots.filter { s in (0..<3).contains { abs(s[$0] - usual[$0]) > off } }
        return Double(odd.count) / Double(spots.count)
    }

    #if canImport(CoreGraphics)
    static func hasUnevenBackground(_ image: CGImage) -> Bool {
        let w = image.width, h = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = ctx.data else { return false }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let count = w * h * 4
        let pixels = Array(UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: count), count: count))
        return isUneven(unevenness(pixels, width: w, height: h))
    }
    #endif

    // MARK: What to do about it

    enum Outcome: Equatable {
        case keep, repaint
        /// The plate isn't kept: its entry stays words only.
        case drop
        /// The sheet isn't kept or painted again by itself, and the player is told it didn't come out right.
        case giveUp
    }

    /// What to do with a picture after `done` repaints. With writing in the last one a plate is dropped, and a sheet
    /// is kept: a story needs its people's sheets, and a false read would otherwise take one away for good. An uneven
    /// background is measured, not guessed, and every scene painted from the sheet would copy it.
    static func outcome(writing: Bool, uneven: Bool, done: Int, plate: Bool) -> Outcome {
        guard writing || uneven else { return .keep }
        if done < repaints { return .repaint }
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
