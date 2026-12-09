#if canImport(CoreGraphics)
import CoreGraphics
import Foundation

/// Character sheets ask for a plain grey background, but each comes back a different grey (about 108 on the
/// iPhone, 140 to 185 on the PC), so sheets side by side, and the references cut from them, don't match. After a
/// sheet is painted, the plain background is set to one exact grey. The models can't paint transparency, and the
/// edit model works better from a solid background than from a cut-out, so sheets stay solid; only the reaction
/// faces are cut out.
///
/// The background is found by growing it from the picture's edge, one pixel at a time, to pixels that are grey,
/// close to the pixel they join from and close to the background already found around them (the cells next to
/// them). So it follows the background's own gentle shading (a glow behind a figure, darker at the bottom) and
/// stops at the figure's outline, even for a grey dress on grey. Comparing every pixel with one average grey
/// stopped at the edge of a glow and left a ragged lighter cloud around the front figure (build 49), and skipped
/// sheets whose background darkens toward the bottom. Floor shadows keep their depth and move with the new grey;
/// the soft edge around hair and clothes swaps its share of the old grey for the new one, so there's no ring. A
/// picture whose edge isn't a plain grey (a place, a scene) is left as it is. Background closed in by the figure
/// (between an arm and the body, between the legs) is found as flat patches of the same grey and set too.
enum SheetBackground {
    /// The one background grey, sRGB 128, 128, 128.
    static let grey: UInt8 = 128
    /// Joining the background: within this much (per channel, 0 to 255) of the pixel it joins from and of the
    /// background around it.
    static let near = 8
    /// Shading in the background (floor shadows), up to this far from the background around it, moves with it.
    static let far = 40
    /// A grey: its channels differ by at most this much.
    static let neutral = 24
    static let edgeWidth = 4
    /// The background around a pixel is the average of what's been found in its cell and the 8 cells around it.
    static let cell = 12
    /// More background than this means it ran into the figure: the picture is left as it is.
    static let most = 0.92
    /// A closed gap (between an arm and the body) of at least this many pixels, no less flat than this (the
    /// largest per-channel standard deviation), is background too.
    static let minGap = 40
    static let flatGap = 4.5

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
    /// picture's edge isn't a plain grey background.
    static func snap(_ p: inout [UInt8], width w: Int, height h: Int) -> Bool {
        let n = w * h
        guard w > 2 * edgeWidth, h > 2 * edgeWidth, p.count >= n * 4 else { return false }
        let src = p
        func v(_ i: Int, _ c: Int) -> Int { Int(src[i * 4 + c]) }
        func diff(_ i: Int, _ j: Int) -> Int {
            let r = abs(v(i, 0) - v(j, 0)), g = abs(v(i, 1) - v(j, 1)), b = abs(v(i, 2) - v(j, 2))
            return max(r, max(g, b))
        }
        var isGrey = [Bool](repeating: false, count: n)
        for i in 0..<n {
            let r = v(i, 0), g = v(i, 1), b = v(i, 2)
            isGrey[i] = max(r, max(g, b)) - min(r, min(g, b)) <= neutral
        }

        // Seeds: the picture's edge, where it's grey and smooth.
        var edgeCount = 0
        var seeds: [Int] = []
        for y in 0..<h {
            for x in 0..<w where x < edgeWidth || y < edgeWidth || x >= w - edgeWidth || y >= h - edgeWidth {
                let i = y * w + x
                edgeCount += 1
                let right = x + 1 < w ? diff(i, i + 1) : 0
                let down = y + 1 < h ? diff(i, i + w) : 0
                if isGrey[i], max(right, down) <= near { seeds.append(i) }
            }
        }
        guard seeds.count * 100 >= edgeCount * 85 else { return false }

        // Grow the background.
        let gw = (w + cell - 1) / cell, gh = (h + cell - 1) / cell
        var sums = [Int](repeating: 0, count: gw * gh * 3)
        var counts = [Int](repeating: 0, count: gw * gh)
        var isBackground = [Bool](repeating: false, count: n)
        var found: [Int] = []
        found.reserveCapacity(n)
        func cellOf(_ i: Int) -> Int { ((i / w) / cell) * gw + (i % w) / cell }
        func add(_ i: Int) {
            isBackground[i] = true
            let k = cellOf(i)
            sums[k * 3] += v(i, 0)
            sums[k * 3 + 1] += v(i, 1)
            sums[k * 3 + 2] += v(i, 2)
            counts[k] += 1
            found.append(i)
        }
        func nearAround(_ j: Int) -> Bool {
            let cy = (j / w) / cell, cx = (j % w) / cell
            var s0 = 0, s1 = 0, s2 = 0, total = 0
            for yy in max(0, cy - 1)...min(gh - 1, cy + 1) {
                for xx in max(0, cx - 1)...min(gw - 1, cx + 1) {
                    let k = yy * gw + xx
                    s0 += sums[k * 3]
                    s1 += sums[k * 3 + 1]
                    s2 += sums[k * 3 + 2]
                    total += counts[k]
                }
            }
            guard total > 0 else { return false }
            let d0 = abs(v(j, 0) * total - s0), d1 = abs(v(j, 1) * total - s1), d2 = abs(v(j, 2) * total - s2)
            return max(d0, max(d1, d2)) <= near * total
        }
        func tryJoin(_ j: Int, from i: Int) {
            if !isBackground[j], isGrey[j], diff(i, j) <= near, nearAround(j) { add(j) }
        }
        for s in seeds where !isBackground[s] { add(s) }
        var head = 0
        while head < found.count {
            let i = found[head]
            head += 1
            let x = i % w
            if x > 0 { tryJoin(i - 1, from: i) }
            if x < w - 1 { tryJoin(i + 1, from: i) }
            if i >= w { tryJoin(i - w, from: i) }
            if i + w < n { tryJoin(i + w, from: i) }
        }
        guard Double(found.count) <= Double(n) * most else { return false }

        // The old background colour everywhere: each cell's average, cells without background filled from
        // their neighbours, and blended between cell centres.
        var colour = [Double](repeating: 0, count: gw * gh * 3)
        var known = [Bool](repeating: false, count: gw * gh)
        for k in 0..<(gw * gh) where counts[k] > 0 {
            known[k] = true
            for c in 0..<3 { colour[k * 3 + c] = Double(sums[k * 3 + c]) / Double(counts[k]) }
        }
        while known.contains(false) {
            var nextKnown = known
            var nextColour = colour
            var filled = 0
            for k in 0..<(gw * gh) where !known[k] {
                let cy = k / gw, cx = k % gw
                var acc = [0.0, 0.0, 0.0]
                var m = 0
                for yy in max(0, cy - 1)...min(gh - 1, cy + 1) {
                    for xx in max(0, cx - 1)...min(gw - 1, cx + 1) where known[yy * gw + xx] {
                        let q = yy * gw + xx
                        for c in 0..<3 { acc[c] += colour[q * 3 + c] }
                        m += 1
                    }
                }
                guard m > 0 else { continue }
                for c in 0..<3 { nextColour[k * 3 + c] = acc[c] / Double(m) }
                nextKnown[k] = true
                filled += 1
            }
            guard filled > 0 else { break }
            known = nextKnown
            colour = nextColour
        }
        func local(_ i: Int, _ c: Int) -> Double {
            let fy = (Double(i / w) + 0.5) / Double(cell) - 0.5
            let fx = (Double(i % w) + 0.5) / Double(cell) - 0.5
            let y0 = min(max(Int(fy.rounded(.down)), 0), gh - 1), x0 = min(max(Int(fx.rounded(.down)), 0), gw - 1)
            let y1 = min(y0 + 1, gh - 1), x1 = min(x0 + 1, gw - 1)
            let ty = min(max(fy - Double(y0), 0), 1), tx = min(max(fx - Double(x0), 0), 1)
            let a = colour[(y0 * gw + x0) * 3 + c], b = colour[(y0 * gw + x1) * 3 + c]
            let d = colour[(y1 * gw + x0) * 3 + c], e = colour[(y1 * gw + x1) * 3 + c]
            let top = a + (b - a) * tx
            let bottom = d + (e - d) * tx
            return top + (bottom - top) * ty
        }
        func distanceFromLocal(_ j: Int) -> Double {
            var largest = 0.0
            for c in 0..<3 { largest = max(largest, abs(Double(v(j, c)) - local(j, c))) }
            return largest
        }

        // Background seen through gaps (between an arm and the body, between the legs) isn't joined to the edge,
        // so growing from the edge never reaches it and it kept the painter's grey beside the new one. A closed
        // patch is background too when every pixel of it is grey, close to the background colour around it, and
        // the patch is as flat as a painted backdrop: grey cloth has folds and texture, so it stays as it is.
        var enclosedSeen = [Bool](repeating: false, count: n)
        func gapCandidate(_ j: Int) -> Bool { !isBackground[j] && isGrey[j] && distanceFromLocal(j) <= Double(near) }
        for start in 0..<n where !enclosedSeen[start] && gapCandidate(start) {
            var patch = [start]
            enclosedSeen[start] = true
            var at = 0
            while at < patch.count {
                let i = patch[at]
                at += 1
                let x = i % w
                for j in [x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, i >= w ? i - w : -1, i + w < n ? i + w : -1]
                    where j >= 0 && !enclosedSeen[j] && gapCandidate(j) && diff(i, j) <= near {
                    enclosedSeen[j] = true
                    patch.append(j)
                }
            }
            guard patch.count >= minGap else { continue }
            var mean = [0.0, 0.0, 0.0], square = [0.0, 0.0, 0.0]
            for i in patch { for c in 0..<3 { let x = Double(v(i, c)); mean[c] += x; square[c] += x * x } }
            let m = Double(patch.count)
            let spread = (0..<3).map { c in (max(0, square[c] / m - (mean[c] / m) * (mean[c] / m))).squareRoot() }.max() ?? 0
            guard spread <= flatGap else { continue }
            for i in patch { isBackground[i] = true; found.append(i) }
        }
        guard Double(found.count) <= Double(n) * most else { return false }

        var out = [Double](repeating: 0, count: n * 3)
        for i in 0..<n { for c in 0..<3 { out[i * 3 + c] = Double(v(i, c)) } }

        // Shading joined to the background (floor shadows): keeps its depth, moves with the background.
        var isShade = [Bool](repeating: false, count: n)
        var stack = found
        // Only through gentle steps, so a grey dress next to a shadow stays as it is.
        func tryShade(_ j: Int, from i: Int) {
            if !isBackground[j], !isShade[j], isGrey[j], diff(i, j) <= near, distanceFromLocal(j) <= Double(far) {
                isShade[j] = true
                stack.append(j)
            }
        }
        while let i = stack.popLast() {
            let x = i % w
            if x > 0 { tryShade(i - 1, from: i) }
            if x < w - 1 { tryShade(i + 1, from: i) }
            if i >= w { tryShade(i - w, from: i) }
            if i + w < n { tryShade(i + w, from: i) }
        }
        for i in 0..<n where isShade[i] {
            for c in 0..<3 { out[i * 3 + c] += Double(grey) - local(i, c) }
        }

        // Steps out from the background, up to 5 (255 = further).
        var steps = [UInt8](repeating: 255, count: n)
        var layer = found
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
        // The soft edge, 1 or 2 pixels out: a mix of the figure (the colour just inside it) and the old
        // background. Its share of the old background becomes the new grey.
        for i in 0..<n where (steps[i] == 1 || steps[i] == 2) && !isShade[i] {
            let x = i % w, y = i / w
            var sum = [0.0, 0.0, 0.0]
            var inside = 0
            for yy in max(0, y - 3)...min(h - 1, y + 3) {
                for xx in max(0, x - 3)...min(w - 1, x + 3) where steps[yy * w + xx] >= 4 {
                    let q = yy * w + xx
                    for c in 0..<3 { sum[c] += Double(v(q, c)) }
                    inside += 1
                }
            }
            guard inside > 0 else { continue }
            let back = [local(i, 0), local(i, 1), local(i, 2)]
            var toFigure = [0.0, 0.0, 0.0]
            var length = 0.0
            var along = 0.0
            for c in 0..<3 {
                toFigure[c] = sum[c] / Double(inside) - back[c]
                length += toFigure[c] * toFigure[c]
                along += (Double(v(i, c)) - back[c]) * toFigure[c]
            }
            guard length >= 100 else { continue }
            let figure = min(1, max(0, along / length))
            for c in 0..<3 { out[i * 3 + c] = Double(v(i, c)) + (Double(grey) - back[c]) * (1 - figure) }
        }
        for i in found { for c in 0..<3 { out[i * 3 + c] = Double(grey) } }
        for i in 0..<n {
            for c in 0..<3 { p[i * 4 + c] = UInt8(min(255, max(0, out[i * 3 + c].rounded()))) }
        }
        return true
    }
}
#endif
