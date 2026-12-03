import CoreGraphics
import Foundation

/// Eyes come out wrong when a face is small in a picture: FLUX.2 klein paints the whole scene in four steps, and
/// a face a few dozen pixels high doesn't get enough detail. After a scene or character sheet is painted on the iPhone, each
/// face found in it is cut out, painted again larger (the cut-out as the reference picture, so it stays the
/// same face), and blended back in with a soft edge. Plain geometry and wording here, so it's under test.
enum FaceTouchUp {
    /// The size each face is painted again at.
    static let patchSize = 512
    /// At most this many faces per picture, biggest first, so a crowd doesn't take minutes. A character sheet
    /// has three views of the one face, so it gets all three.
    static let maxFaces = 2
    static let maxSheetFaces = 3

    /// The squares to paint again, in pixels from the top-left corner, from faces found in a `width` x
    /// `height` picture (normalised, origin bottom-left, as Vision reports them). Faces too small to tell or
    /// big enough to already be fine are skipped, as is one that overlaps a square already chosen.
    static func regions(faces: [CGRect], width: Int, height: Int, limit: Int = maxFaces) -> [CGRect] {
        let w = CGFloat(width), h = CGFloat(height)
        var chosen: [CGRect] = []
        for f in faces.sorted(by: { $0.height > $1.height }) {
            let faceHeight = f.height * h
            // Under 14 px there's too little to work from; over a quarter of the picture it's detailed enough.
            guard faceHeight >= 14, faceHeight <= h * 0.25 else { continue }
            let side = min(min(w, h), max(f.width * w, faceHeight) * 2.2).rounded()
            let cx = f.midX * w, cy = (1 - f.midY) * h          // top-left origin
            let x = min(max(0, cx - side / 2), w - side), y = min(max(0, cy - side / 2), h - side)
            let square = CGRect(x: x.rounded(), y: y.rounded(), width: side, height: side)
            guard !chosen.contains(where: { $0.intersects(square) }) else { continue }
            chosen.append(square)
            if chosen.count == limit { break }
        }
        return chosen
    }

    /// The prompt for painting one face again.
    static func prompt(style: String) -> String {
        "\(style). The same picture as picture 1, with the same face, pose, expression, lighting and colours, redrawn in fine detail: clear, well-formed eyes that match each other and look the same way. No text."
    }
}
