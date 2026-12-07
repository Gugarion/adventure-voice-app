#if canImport(CoreGraphics)
import CoreGraphics
import Foundation

/// Character sheets ask for a plain grey background, but each comes back a different grey (about 108 on the
/// iPhone, 140 to 185 on the PC), so sheets side by side, and the references cut from them, don't match. After a
/// sheet is painted, the plain background is set to one exact grey. Only the background reached from the
/// picture's edge changes: the figure is untouched, soft shadows keep their depth against the new grey, and the
/// soft edge around hair and clothes swaps its share of the old grey for the new one, so there's no light or dark
/// ring. A picture whose edge isn't a plain neutral colour (a place, a scene) is left as it is.
/// The models can't paint transparency, and the edit model works better from a solid background than from a
/// cut-out, so sheets stay solid; only the reaction faces are cut out.
enum SheetBackground {
    /// The one background grey, sRGB 128, 128, 128.
    static let grey: UInt8 = 128
    /// Background: within this much of the edge's colour (per channel, 0 to 255) and joined to the edge.
    static let near = 10
    /// Shadows and shading in the background, up to this far from its colour, move partly with it.
    static let far = 30
    static let edgeWidth = 4

    /// The sheet with its background set to `grey`, or the same picture when its edge isn't a plain background.
    static func snapped(_ image: CGImage) -> CGImage {
        let w = image.width, h = image.height
        guard w > 2 * edgeWidth + 8, h > 2 * edgeWidth + 8, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = ctx.data else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let count = w * h * 4
        var pixels = Array(UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: count), count: count))
        guard snap(&pixels, width: w, height: h) else { return image }
        pixels.withUnsafeBufferPointer { _ = memcpy(data, $0.baseAddress!, count) }
        return ctx.makeImage() ?? image
    }

    /// Does the work on RGBA bytes (4 per pixel, rows top to bottom). False, and nothing changed, when the
    /// picture's edge isn't a plain neutral background.
    static func snap(_ p: inout [UInt8], width w: Int, height h: Int) -> Bool {
        let n = w * h
        guard n > 0, p.count >= n * 4 else { return false }
        var edge: [Int] = []
        for y in 0..<h {
            for x in 0..<w where x < edgeWidth || y < edgeWidth || x >= w - edgeWidth || y >= h - edgeWidth { edge.append(y * w + x) }
        }
        func median(_ c: Int) -> Int {
            let v = edge.map { Int(p[$0 * 4 + c]) }.sorted()
            return v[v.count / 2]
        }
        let bg = [median(0), median(1), median(2)]
        guard bg.max()! - bg.min()! <= 24 else { return false }        // a coloured edge: not a grey background
        var d = [Int](repeating: 0, count: n)
        for i in 0..<n {
            d[i] = max(abs(Int(p[i * 4]) - bg[0]), abs(Int(p[i * 4 + 1]) - bg[1]), abs(Int(p[i * 4 + 2]) - bg[2]))
        }
        guard edge.filter({ d[$0] <= near }).count * 100 >= edge.count * 85 else { return false }

        // Grows `region` from `seeds` through 4-connected pixels within `limit` of the background colour. No
        // arrays per pixel: a sheet is about a million pixels and this runs on the phone as each one is kept.
        func flood(_ seeds: [Int], within limit: Int, _ region: inout [Bool]) {
            var stack = seeds.filter { d[$0] <= limit }
            stack.reserveCapacity(n / 2)
            for s in stack { region[s] = true }
            while let i = stack.popLast() {
                let x = i % w
                if x > 0, !region[i - 1], d[i - 1] <= limit { region[i - 1] = true; stack.append(i - 1) }
                if x < w - 1, !region[i + 1], d[i + 1] <= limit { region[i + 1] = true; stack.append(i + 1) }
                if i >= w, !region[i - w], d[i - w] <= limit { region[i - w] = true; stack.append(i - w) }
                if i + w < n, !region[i + w], d[i + w] <= limit { region[i + w] = true; stack.append(i + w) }
            }
        }
        var core = [Bool](repeating: false, count: n)
        flood(edge, within: near, &core)
        let coreList = (0..<n).filter { core[$0] }
        var reach = core
        flood(coreList, within: far, &reach)

        let shift = bg.map { Int(grey) - $0 }
        var out = p.map { Int($0) }
        // Shading in the background moves with it, less the further it is from the background's colour.
        for i in 0..<n where reach[i] && !core[i] {
            let weight = min(1, max(0, Double(far - d[i]) / Double(far - near)))
            for c in 0..<3 { out[i * 4 + c] += Int((Double(shift[c]) * weight).rounded()) }
        }
        // Steps out from the background, up to 5 (255 = further).
        var steps = [UInt8](repeating: 255, count: n)
        var layer = coreList
        for i in layer { steps[i] = 0 }
        for k in UInt8(1)...5 {
            var next: [Int] = []
            for i in layer {
                let x = i % w
                if x > 0, steps[i - 1] == 255 { steps[i - 1] = k; next.append(i - 1) }
                if x < w - 1, steps[i + 1] == 255 { steps[i + 1] = k; next.append(i + 1) }
                if i >= w, steps[i - w] == 255 { steps[i - w] = k; next.append(i - w) }
                if i + w < n, steps[i + w] == 255 { steps[i + w] = k; next.append(i + w) }
            }
            layer = next
        }
        // The soft edge, 1 or 2 pixels out: a mix of the figure (the colour just inside it) and the old grey.
        // Its share of old grey becomes new grey.
        for i in 0..<n where steps[i] == 1 || steps[i] == 2 {
            let x = i % w, y = i / w
            var sum = [0, 0, 0], inside = 0
            for yy in max(0, y - 3)...min(h - 1, y + 3) {
                for xx in max(0, x - 3)...min(w - 1, x + 3) where steps[yy * w + xx] >= 4 {
                    for c in 0..<3 { sum[c] += Int(p[(yy * w + xx) * 4 + c]) }
                    inside += 1
                }
            }
            guard inside > 0 else { continue }
            let v: [Double] = (0..<3).map { (c: Int) -> Double in Double(sum[c]) / Double(inside) - Double(bg[c]) }
            let length: Double = v[0] * v[0] + v[1] * v[1] + v[2] * v[2]
            guard length >= 100 else { continue }
            var dot = 0.0
            for c in 0..<3 {
                let fromBackground: Double = Double(p[i * 4 + c]) - Double(bg[c])
                dot += fromBackground * v[c]
            }
            let figure: Double = min(1, max(0, dot / length))
            for c in 0..<3 {
                let moved: Double = (Double(shift[c]) * (1 - figure)).rounded()
                out[i * 4 + c] = Int(p[i * 4 + c]) + Int(moved)
            }
        }
        for i in coreList { for c in 0..<3 { out[i * 4 + c] = Int(grey) } }
        for k in 0..<(n * 4) where k % 4 != 3 { p[k] = UInt8(min(255, max(0, out[k]))) }
        return true
    }
}
#endif
