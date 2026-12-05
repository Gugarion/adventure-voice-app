import Foundation

/// A colour ready to draw: red, green and blue, each 0 to 1.
struct FaceRGB: Hashable {
    var r: Double
    var g: Double
    var b: Double
}

/// One step of an outline, in a 100 by 100 square.
enum FaceSeg: Hashable {
    case move(Double, Double)
    case line(Double, Double)
    case quad(Double, Double, Double, Double)                       // control point, end
    case cubic(Double, Double, Double, Double, Double, Double)      // two control points, end
    case close
}

/// One filled or outlined shape of a face, colours worked out.
struct FaceShape: Hashable {
    var segs: [FaceSeg]
    var fill: FaceRGB?
    var stroke: FaceRGB?
    var width: Double
}

/// One shape as the art book writes it: an outline (`d`, in the small path language FacePath reads) or an
/// ellipse (`e`: centre x, centre y, radius x, radius y and an optional turn in degrees), with colours named
/// by role ("skin", "hair", "ink") or given as #RRGGBB. `mirror` draws it again on the other side of the face.
struct FaceLayer: Codable, Hashable {
    var d: String?
    var e: [Double]?
    var fill: String?
    var stroke: String?
    var w: Double?
    var mirror: Bool?
}

/// A part's shapes: behind the head, on the face under the expression, and on top of everything.
struct FacePart: Codable, Hashable {
    var back: [FaceLayer]?
    var mid: [FaceLayer]?
    var top: [FaceLayer]?
}

/// An expression: its eyes, brows and mouth (`face`), anything under them (a clown's white paint), anything
/// over the whole face (a hand, a party hat), and colours it changes (a skull is bone white).
struct FaceExpressionArt: Codable, Hashable {
    var tint: [String: String]?
    var under: [FaceLayer]?
    var face: [FaceLayer]
    var over: [FaceLayer]?
}

struct FaceArtBook: Codable, Hashable {
    var head: [FaceLayer]
    var hair: [String: FacePart]
    var ears: [String: FacePart]
    var beard: [String: FacePart]
    var muzzle: FacePart
    var horns: [String: FacePart]
    var item: [String: FacePart]
    var mark: [String: FacePart]
    var expressions: [String: FaceExpressionArt]
}

/// Reads the small path language the art book uses: M, L, H, V, Q, C and Z with absolute numbers, one letter
/// for every step. nil for anything else, so a slip in the art is caught by the tests and never half drawn.
enum FacePath {
    private static let counts: [Character: Int] = ["M": 2, "L": 2, "H": 1, "V": 1, "Q": 4, "C": 6, "Z": 0]

    static func parse(_ d: String) -> [FaceSeg]? {
        var tokens: [String] = []
        var number = ""
        func flush() { if !number.isEmpty { tokens.append(number); number = "" } }
        for ch in d {
            if ch.isLetter { flush(); tokens.append(String(ch)) }
            else if ch.isNumber || ch == "." { number.append(ch) }
            else if ch == "-" { flush(); number.append(ch) }
            else { flush() }
        }
        flush()

        var segs: [FaceSeg] = []
        var x = 0.0, y = 0.0
        var i = 0
        while i < tokens.count {
            guard let letter = tokens[i].first, tokens[i].count == 1, let n = counts[letter] else { return nil }
            i += 1
            guard i + n <= tokens.count else { return nil }
            var a: [Double] = []
            for t in tokens[i..<(i + n)] {
                guard let v = Double(t) else { return nil }
                a.append(v)
            }
            i += n
            switch letter {
            case "M": x = a[0]; y = a[1]; segs.append(.move(x, y))
            case "L": x = a[0]; y = a[1]; segs.append(.line(x, y))
            case "H": x = a[0]; segs.append(.line(x, y))
            case "V": y = a[0]; segs.append(.line(x, y))
            case "Q": x = a[2]; y = a[3]; segs.append(.quad(a[0], a[1], x, y))
            case "C": x = a[4]; y = a[5]; segs.append(.cubic(a[0], a[1], a[2], a[3], x, y))
            default: segs.append(.close)
            }
        }
        return segs.isEmpty ? nil : segs
    }

    /// An ellipse as four curves, turned about its centre.
    static func ellipse(_ e: [Double]) -> [FaceSeg]? {
        guard e.count >= 4 else { return nil }
        let cx = e[0], cy = e[1], rx = e[2], ry = e[3]
        let turn = (e.count > 4 ? e[4] : 0) * Double.pi / 180
        let k = 0.5522847498
        func p(_ dx: Double, _ dy: Double) -> (Double, Double) {
            (cx + dx * cos(turn) - dy * sin(turn), cy + dx * sin(turn) + dy * cos(turn))
        }
        func curve(_ c1: (Double, Double), _ c2: (Double, Double), _ end: (Double, Double)) -> FaceSeg {
            .cubic(c1.0, c1.1, c2.0, c2.1, end.0, end.1)
        }
        let start = p(rx, 0)
        return [
            .move(start.0, start.1),
            curve(p(rx, ry * k), p(rx * k, ry), p(0, ry)),
            curve(p(-rx * k, ry), p(-rx, ry * k), p(-rx, 0)),
            curve(p(-rx, -ry * k), p(-rx * k, -ry), p(0, -ry)),
            curve(p(rx * k, -ry), p(rx, -ry * k), p(rx, 0)),
            .close,
        ]
    }

    /// The same outline on the other side of the face.
    static func mirrored(_ segs: [FaceSeg]) -> [FaceSeg] {
        segs.map { s in
            switch s {
            case .move(let x, let y): return .move(100 - x, y)
            case .line(let x, let y): return .line(100 - x, y)
            case .quad(let cx, let cy, let x, let y): return .quad(100 - cx, cy, 100 - x, y)
            case .cubic(let ax, let ay, let bx, let by, let x, let y): return .cubic(100 - ax, ay, 100 - bx, by, 100 - x, y)
            case .close: return .close
            }
        }
    }
}

/// Turns a recipe and a reaction into the shapes to draw, back to front. No drawing code here, so it's
/// under test; Views/ReactionFaceViews.swift puts the shapes on screen.
enum FaceArt {
    static let book: FaceArtBook? = try? JSONDecoder().decode(FaceArtBook.self, from: Data(FaceArtData.json.utf8))

    /// A recipe's layers for one reaction, in drawing order, with the expression's colour changes.
    static func layers(_ recipe: FaceRecipe, _ e: FaceExpression) -> (layers: [FaceLayer], tint: [String: String]) {
        guard let book, let x = book.expressions[e.rawValue] else { return ([], [:]) }
        let r = recipe.normalized()
        let hair = book.hair[r.hair], ears = book.ears[r.ears], beard = book.beard[r.beard]
        let horns = book.horns[r.horns], item = book.item[r.item], mark = book.mark[r.mark]
        let muzzle: FacePart? = r.muzzle ? book.muzzle : nil
        var out: [FaceLayer] = []
        for part in [item, horns, hair, ears] { out += part?.back ?? [] }
        out += book.head
        out += x.under ?? []
        for part in [muzzle, beard, hair] { out += part?.mid ?? [] }
        out += x.face
        for part in [mark, hair, item, horns] { out += part?.top ?? [] }
        out += x.over ?? []
        return (out, x.tint ?? [:])
    }

    static func shapes(_ recipe: FaceRecipe, _ e: FaceExpression) -> [FaceShape] {
        let made = layers(recipe, e)
        var palette = FaceColor.palette(recipe.normalized())
        for (k, v) in made.tint { palette[k] = v }
        func colour(_ name: String?) -> FaceRGB? {
            guard let name, let c = FaceColor.rgb(name.hasPrefix("#") ? name : palette[name] ?? "") else { return nil }
            return FaceRGB(r: c.r, g: c.g, b: c.b)
        }
        var out: [FaceShape] = []
        for l in made.layers {
            guard let segs = l.d.flatMap(FacePath.parse) ?? l.e.flatMap(FacePath.ellipse) else { continue }
            let shape = FaceShape(segs: segs, fill: colour(l.fill), stroke: colour(l.stroke), width: l.w ?? 0)
            out.append(shape)
            if l.mirror == true { out.append(FaceShape(segs: FacePath.mirrored(segs), fill: shape.fill, stroke: shape.stroke, width: shape.width)) }
        }
        return out
    }
}
