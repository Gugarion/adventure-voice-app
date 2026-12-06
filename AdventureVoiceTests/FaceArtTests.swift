// Draws every face with Apple's drawing library, so it runs on Apple platforms only.
#if canImport(ImageIO)
import CoreGraphics
import Foundation
import ImageIO
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Reaction faces are drawn by the app from a recipe. The art book must have a drawing for every part and
/// every reaction, and every shape in it must parse, so no face is ever drawn with a piece missing.
final class FaceArtTests: XCTestCase {
    // Made-up characters.
    static var samples: [(name: String, recipe: FaceRecipe)] {
        [("gnome", FaceRecipe.read(look: "A wiry old gnome, bald, with a long white beard and brass goggles on his forehead.")),
         ("fox", FaceRecipe.read(look: "A red fox with a cream muzzle and a blue plaid scarf.")),
         ("woman", FaceRecipe.read(look: "A tall woman with short spiky teal hair, freckles and a scar through her left eyebrow.")),
         ("orc", FaceRecipe.read(look: "A broad orc with green skin, tusks, a black topknot and a red hood.")),
         ("plain", FaceRecipe())]
    }

    func testThePathLanguage() {
        XCTAssertEqual(FacePath.parse("M0 0 H10 V10 Z"), [.move(0, 0), .line(10, 0), .line(10, 10), .close])
        XCTAssertEqual(FacePath.parse("M-1.5 2 Q3 4 5 6"), [.move(-1.5, 2), .quad(3, 4, 5, 6)])
        XCTAssertEqual(FacePath.parse("M1 2 C3 4 5 6 7 8"), [.move(1, 2), .cubic(3, 4, 5, 6, 7, 8)])
        XCTAssertNil(FacePath.parse("M0 0 l5 5"), "only the letters the art uses")
        XCTAssertNil(FacePath.parse("M1"), "a step with numbers missing")
        XCTAssertNil(FacePath.parse(""))
        XCTAssertEqual(FacePath.mirrored([.move(10, 5), .line(30, 5)]), [.move(90, 5), .line(70, 5)])
        XCTAssertEqual(FacePath.ellipse([50, 50, 10, 20])?.first, .move(60, 50))
        XCTAssertNil(FacePath.ellipse([1, 2, 3]))
    }

    func testTheBookHasEveryPartAndReaction() throws {
        let book = try XCTUnwrap(FaceArt.book, "the art book doesn't read")
        XCTAssertFalse(book.head.isEmpty)
        for (names, parts) in [(FaceParts.hair, book.hair), (FaceParts.ears, book.ears), (FaceParts.beard, book.beard),
                               (FaceParts.horns, book.horns), (FaceParts.item, book.item), (FaceParts.mark, book.mark)] {
            XCTAssertEqual(Set(names), Set(parts.keys))
        }
        XCTAssertEqual(Set(book.expressions.keys), Set(FaceExpression.allCases.map(\.rawValue)))
    }

    func testEveryShapeParses() throws {
        let book = try XCTUnwrap(FaceArt.book)
        var layers = book.head
        var parts = [book.muzzle]
        for group in [book.hair, book.ears, book.beard, book.horns, book.item, book.mark] { parts += Array(group.values) }
        for p in parts { layers += (p.back ?? []) + (p.mid ?? []) + (p.top ?? []) }
        for x in book.expressions.values { layers += (x.under ?? []) + x.face + (x.over ?? []) }
        XCTAssertGreaterThan(layers.count, 100)
        let roles = Set(FaceColor.palette(FaceRecipe()).keys)
        for l in layers {
            let segs = l.d.flatMap(FacePath.parse) ?? l.e.flatMap(FacePath.ellipse)
            XCTAssertNotNil(segs, "\(l)")
            XCTAssertTrue(l.fill != nil || l.stroke != nil, "nothing to draw: \(l)")
            for c in [l.fill, l.stroke].compactMap({ $0 }) {
                XCTAssertTrue(c.hasPrefix("#") ? FaceColor.rgb(c) != nil : roles.contains(c), "unknown colour \(c)")
            }
        }
    }

    func testEveryFaceHasItsOwnDrawing() {
        for sample in Self.samples {
            var seen = Set<[FaceShape]>()
            for e in FaceExpression.allCases {
                let shapes = FaceArt.shapes(sample.recipe, e)
                XCTAssertGreaterThan(shapes.count, 3, "\(sample.name) \(e.rawValue)")
                XCTAssertTrue(seen.insert(shapes).inserted, "\(sample.name): \(e.rawValue) looks like another reaction")
            }
        }
        var horned = FaceRecipe()
        horned.horns = "curved"
        XCTAssertNotEqual(FaceArt.shapes(horned, .smiling), FaceArt.shapes(FaceRecipe(), .smiling))
        XCTAssertEqual(FaceArt.shapes(FaceRecipe(), .skull).first { $0.fill != nil }?.fill, FaceRGB(r: 242.0 / 255, g: 239.0 / 255, b: 230.0 / 255),
                       "a skull is bone white whatever the skin")
    }

    /// Every sample character's faces drawn with the same shapes the app uses, on the app's light and dark
    /// backgrounds, large and at emoji size, written to FACE_SHOTS_DIR (or a temporary folder) for a person to
    /// look at.
    func testContactSheet() throws {
        let big = 96, small = 26, gap = 8
        let faces = FaceExpression.allCases
        let rowHeight = big + small + 3 * gap
        let width = faces.count * (big + gap) + gap
        let height = Self.samples.count * rowHeight * 2
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        for (half, background) in [(0, 0.96), (1, 0.09)] {
            ctx.setFillColor(red: background, green: background, blue: background + 0.01, alpha: 1)
            ctx.fill(CGRect(x: 0, y: half * height / 2, width: width, height: height / 2))
            for (row, sample) in Self.samples.enumerated() {
                let top = half * height / 2 + row * rowHeight + gap
                for (i, e) in faces.enumerated() {
                    let shapes = FaceArt.shapes(sample.recipe, e)
                    let x = gap + i * (big + gap)
                    Self.draw(shapes, in: ctx, x: x, y: top, side: big)
                    Self.draw(shapes, in: ctx, x: x + (big - small) / 2, y: top + big + gap, side: small)
                }
            }
        }
        let image = try XCTUnwrap(ctx.makeImage())
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FACE_SHOTS_DIR"] ?? NSTemporaryDirectory() + "face-shots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(dir.appendingPathComponent("drawn-faces.png") as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    static func draw(_ shapes: [FaceShape], in ctx: CGContext, x: Int, y: Int, side: Int) {
        let k = Double(side) / 100
        func point(_ px: Double, _ py: Double) -> CGPoint { CGPoint(x: Double(x) + px * k, y: Double(y) + py * k) }
        for s in shapes {
            let path = CGMutablePath()
            for seg in s.segs {
                switch seg {
                case .move(let px, let py): path.move(to: point(px, py))
                case .line(let px, let py): path.addLine(to: point(px, py))
                case .quad(let cx, let cy, let px, let py): path.addQuadCurve(to: point(px, py), control: point(cx, cy))
                case .cubic(let ax, let ay, let bx, let by, let px, let py):
                    path.addCurve(to: point(px, py), control1: point(ax, ay), control2: point(bx, by))
                case .close: path.closeSubpath()
                }
            }
            if let f = s.fill {
                ctx.addPath(path)
                ctx.setFillColor(red: f.r, green: f.g, blue: f.b, alpha: 1)
                ctx.fillPath()
            }
            if let c = s.stroke, s.width > 0 {
                ctx.addPath(path)
                ctx.setStrokeColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
                ctx.setLineWidth(s.width * k)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.strokePath()
            }
        }
    }
}

/// A recipe: read from a written look, sent by the DM, or saved by an older build.
final class FaceRecipeTests: XCTestCase {
    func testReadFromAWrittenLook() {
        let gnome = FaceRecipe.read(look: "A wiry old gnome, bald, with a long white beard and brass goggles on his forehead.")
        XCTAssertEqual(gnome.ears, "long")
        XCTAssertEqual(gnome.hair, "bald")
        XCTAssertEqual(gnome.beard, "beard")
        XCTAssertEqual(gnome.beardColor, "#F1EEE8")
        XCTAssertEqual(gnome.item, "goggles")
        XCTAssertFalse(gnome.muzzle, "a beard is not a bear")

        let fox = FaceRecipe.read(look: "A red fox with a cream muzzle and a blue plaid scarf.")
        XCTAssertEqual(fox.ears, "animal")
        XCTAssertTrue(fox.muzzle)
        XCTAssertEqual(fox.skin, "#F28C28")

        let woman = FaceRecipe.read(look: "A tall woman with short spiky teal hair, freckles and a scar through her left eyebrow.")
        XCTAssertEqual(woman.hair, "spiky")
        XCTAssertEqual(woman.hairColor, "#1FA39A")
        XCTAssertEqual(woman.mark, "scar")
        XCTAssertEqual(woman.ears, "round")

        let orc = FaceRecipe.read(look: "A broad orc with green skin, tusks, a black topknot and a red hood.")
        XCTAssertEqual(orc.skin, "#7FAE5A")
        XCTAssertEqual(orc.mark, "tusks")
        XCTAssertEqual(orc.hair, "topknot")
        XCTAssertEqual(orc.hairColor, "#1B1B1B")
        XCTAssertEqual(orc.item, "hood")
        XCTAssertEqual(orc.itemColor, "#B5391E")

        XCTAssertEqual(FaceRecipe.read(look: ""), FaceRecipe())
    }

    func testFromTheDM() {
        let sent: JSON = ["skin": "#aabbcc", "hair": "Braid", "hair_color": "#111111", "ears": "wings", "muzzle": true, "item": "crown"]
        let r = FaceRecipe(json: sent)
        XCTAssertEqual(r?.skin, "#AABBCC")
        XCTAssertEqual(r?.hair, "braid")
        XCTAssertEqual(r?.ears, "round", "a part this build can't draw goes back to the usual one")
        XCTAssertEqual(r?.muzzle, true)
        XCTAssertEqual(r?.item, "crown")
        XCTAssertNil(FaceRecipe(json: nil))
        XCTAssertNil(FaceRecipe(json: JSON.object([:])))
        XCTAssertNil(FaceRecipe(json: JSON.string("braid")))
    }

    func testSavedRecipesKeepReading() throws {
        XCTAssertEqual(try JSONDecoder().decode(FaceRecipe.self, from: Data("{}".utf8)), FaceRecipe())
        var r = FaceRecipe()
        r.hair = "curly"
        r.beardColor = "#FFFFFF"
        let back = try JSONDecoder().decode(FaceRecipe.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back, r)
        var odd = r
        odd.skin = "blue"
        odd.horns = "antlers"
        XCTAssertEqual(odd.normalized().skin, FaceRecipe().skin)
        XCTAssertEqual(odd.normalized().horns, "none")
    }

    func testColours() {
        XCTAssertEqual(FaceColor.clean("#ff8800"), "#FF8800")
        XCTAssertNil(FaceColor.clean("red"))
        XCTAssertNil(FaceColor.clean("#12345"))
        XCTAssertEqual(FaceColor.darker("#808080", by: 0.5), "#404040")
        XCTAssertEqual(FaceColor.mixed("#000000", with: "#FFFFFF", 1), "#FFFFFF")
        XCTAssertEqual(FaceColor.palette(FaceRecipe())["ink"], "#3A2015")
        var dark = FaceRecipe()
        dark.skin = "#5E3B28"
        XCTAssertEqual(FaceColor.palette(dark)["ink"], "#140A06", "eyes and mouth stay readable on dark skin")
        XCTAssertEqual(FaceColor.palette(dark)["beard"], dark.hairColor, "a beard is the hair's colour unless set")
    }
}
#endif
