import Foundation

/// The front view of a character sheet, cut out for PC scenes. A whole three-view sheet as a scene reference made
/// the PC's edit model paint the same being two or three times (14 of 20 clean); the front view alone ended it
/// (20 of 20). The phone's model keeps whole sheets: its crops were never better (picture-foundation step 3d,
/// 2026-12-14). Every sheet the app paints puts the front view on the left, on a plain flat grey.
///
/// The cut follows the figure, not a fixed third (a fixed third clipped a wingtip): the parts that stand out from
/// the grey are grouped, the largest group in the left third is the front view, any other group centred in the
/// left third (a staff, a wingtip) joins it, and a margin goes round it. Works on raw pixels so it is tested
/// everywhere; the app turns a picture into pixels and back (ImageFiles.frontView). FaceCropRules cuts the head from
/// the same figure.
enum SheetCropRules {
    struct Box: Equatable { var x, y, width, height: Int }

    /// How far a pixel's colour may stray from the grey before it counts as figure (0-255, any channel).
    static let threshold = 22
    /// Space left round the figure, in pixels of the full picture.
    static let margin = 24

    /// The front view on a coarse grid.
    struct Figure {
        var step: Int                   // pixels to a cell
        var across, down: Int           // cells in the grid
        var cells: [Bool]               // the figure itself, row by row, without pieces that stand apart
        var box: Box                    // everything that belongs to it, in cells
    }

    /// Where the front view is in an RGBA picture (4 bytes a pixel, rows top to bottom), or nil when the picture
    /// doesn't look like a sheet on a flat grey (then the whole picture is sent, as before).
    static func frontView(rgba: [UInt8], width: Int, height: Int) -> Box? {
        guard let f = figure(rgba: rgba, width: width, height: height) else { return nil }
        let x0 = max(0, f.box.x * f.step - margin), y0 = max(0, f.box.y * f.step - margin)
        let x1 = min(width, (f.box.x + f.box.width) * f.step + margin), y1 = min(height, (f.box.y + f.box.height) * f.step + margin)
        return Box(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// People side by side in one picture, 40 pixels apart, all standing on its bottom edge. A taller picture than a
    /// sheet's figure (a photo) is made smaller first, so nobody towers over the rest.
    static func sideBySide(_ sizes: [(width: Int, height: Int)]) -> (width: Int, height: Int, boxes: [Box]) {
        let gap = 40, tallest = 832
        var x = 0, boxes: [Box] = []
        for s in sizes {
            let scale = min(1, Double(tallest) / Double(max(s.height, 1)))
            let w = max(1, Int((Double(s.width) * scale).rounded())), h = max(1, Int((Double(s.height) * scale).rounded()))
            boxes.append(Box(x: x, y: 0, width: w, height: h))
            x += w + gap
        }
        let height = boxes.map(\.height).max() ?? 1
        boxes = boxes.map { Box(x: $0.x, y: height - $0.height, width: $0.width, height: $0.height) }
        return (max(1, x - gap), height, boxes)
    }

    /// Finds the front view; nil as for `frontView`.
    static func figure(rgba: [UInt8], width: Int, height: Int) -> Figure? {
        guard width >= 30, height >= 30, rgba.count >= width * height * 4 else { return nil }
        // A coarse grid (about 320 cells across) keeps it quick; each cell reads the pixel at its corner.
        let step = max(1, width / 320)
        let gw = (width + step - 1) / step, gh = (height + step - 1) / step
        func pixel(_ gx: Int, _ gy: Int) -> (Int, Int, Int) {
            let i = ((gy * step) * width + gx * step) * 4
            return (Int(rgba[i]), Int(rgba[i + 1]), Int(rgba[i + 2]))
        }
        // The grey: the middle value of each channel over the four corners.
        let corner = max(2, min(gw, gh) / 40)
        var rs: [Int] = [], gs: [Int] = [], bs: [Int] = []
        for (cx, cy) in [(0, 0), (gw - corner, 0), (0, gh - corner), (gw - corner, gh - corner)] {
            for y in cy..<cy + corner { for x in cx..<cx + corner {
                let p = pixel(x, y); rs.append(p.0); gs.append(p.1); bs.append(p.2)
            } }
        }
        func median(_ v: [Int]) -> Int { v.sorted()[v.count / 2] }
        let grey = (median(rs), median(gs), median(bs))
        // Corners that disagree with each other: not a flat grey sheet.
        let spread = [rs, gs, bs].map { ($0.max() ?? 0) - ($0.min() ?? 0) }.max() ?? 0
        guard spread <= threshold * 2 else { return nil }

        var figure = [Bool](repeating: false, count: gw * gh)
        for gy in 0..<gh { for gx in 0..<gw {
            let p = pixel(gx, gy)
            figure[gy * gw + gx] = max(abs(p.0 - grey.0), abs(p.1 - grey.1), abs(p.2 - grey.2)) > threshold
        } }
        // Close small gaps (a thin strap, anti-aliased edges) so one figure is one group.
        var grown = figure
        for gy in 0..<gh { for gx in 0..<gw where figure[gy * gw + gx] {
            for dy in -1...1 { for dx in -1...1 {
                let x = gx + dx, y = gy + dy
                if x >= 0, y >= 0, x < gw, y < gh { grown[y * gw + x] = true }
            } }
        } }

        // Groups of touching cells, with their box, size and centre.
        let third = gw / 3
        struct Group { var id: Int; var minX, minY, maxX, maxY, count: Int; var sumX: Int; var inLeft: Int }
        var label = [Int](repeating: -1, count: gw * gh)
        var groups: [Group] = []
        for start in 0..<(gw * gh) where grown[start] && label[start] < 0 {
            var g = Group(id: groups.count, minX: gw, minY: gh, maxX: 0, maxY: 0, count: 0, sumX: 0, inLeft: 0)
            var stack = [start]
            label[start] = groups.count
            while let i = stack.popLast() {
                let x = i % gw, y = i / gw
                g.minX = min(g.minX, x); g.maxX = max(g.maxX, x); g.minY = min(g.minY, y); g.maxY = max(g.maxY, y)
                g.count += 1; g.sumX += x
                if x < third { g.inLeft += 1 }
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where nx >= 0 && ny >= 0 && nx < gw && ny < gh && grown[ny * gw + nx] && label[ny * gw + nx] < 0 {
                    label[ny * gw + nx] = groups.count
                    stack.append(ny * gw + nx)
                }
            }
            groups.append(g)
        }
        let small = max(4, gw * gh / 2000)       // specks and stray marks don't count
        // The front view is the group with the most of itself in the left third (views joined by a wing or a
        // tail are one group whose centre lies further right); separate pieces centred there belong to it.
        let sized = groups.filter { $0.count >= small }
        guard let main = sized.max(by: { $0.inLeft < $1.inLeft }), main.inLeft >= small else { return nil }
        let left = sized.filter { $0.sumX / $0.count < third }
        var box: (minX: Int, minY: Int, maxX: Int, maxY: Int)
        var cells = [Bool](repeating: false, count: gw * gh)
        if main.maxX - main.minX > gw / 2 {
            // The views touch (spread wings, a long tail): keep only the figure inside the left third.
            box = (gw, gh, 0, 0)
            for gy in 0..<gh { for gx in 0..<third where figure[gy * gw + gx] {
                box = (min(box.minX, gx), min(box.minY, gy), max(box.maxX, gx), max(box.maxY, gy))
                cells[gy * gw + gx] = true
            } }
            guard box.maxX >= box.minX else { return nil }
        } else {
            box = (main.minX, main.minY, main.maxX, main.maxY)
            for g in left {
                box = (min(box.minX, g.minX), min(box.minY, g.minY), max(box.maxX, g.maxX), max(box.maxY, g.maxY))
            }
            for i in cells.indices { cells[i] = figure[i] && label[i] == main.id }
        }
        // Too small to be a whole figure: something else is on the grey.
        guard (box.maxY - box.minY + 1) * 4 >= gh else { return nil }
        return Figure(step: step, across: gw, down: gh, cells: cells,
                      box: Box(x: box.minX, y: box.minY, width: box.maxX - box.minX + 1, height: box.maxY - box.minY + 1))
    }
}
