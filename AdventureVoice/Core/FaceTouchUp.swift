#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Eyes come out wrong when a face is small in a picture: FLUX.2 klein paints the whole scene in four steps, and
/// a face a few dozen pixels high doesn't get enough detail. After a scene or character sheet is painted on the iPhone, each
/// face found in it is cut out, painted again larger (starting from the cut-out, which is also the reference
/// picture, so it stays the same face), and only the face is blended back in. Plain geometry and wording here, so it's under test.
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

    /// The prompt for painting one face again. No story style: with it the model painted scenery around the
    /// head, which showed as a round halo once blended back. `who` (on a character sheet) keeps the person's
    /// sex and age when the cut-out alone is ambiguous.
    static func prompt(who: String? = nil) -> String {
        let person = who.map { "the same person (\($0))" } ?? "the same person"
        return "Picture 1 redrawn in fine detail. Exactly \(person), with the same face, sex, age, hair, headwear, expression, lighting, colours, art style and background as picture 1; only sharper, with clear, well-formed eyes that match each other and look the same way. No new scenery, patterns or effects. \(PictureWords.noWriting)"
    }

    /// The face is painted again from the cut-out itself (not from noise), so only fine detail changes:
    /// a schedule of `steps`, started where the noise level first drops to `denoise` or below.
    static let steps = 8
    static let denoise: Float = 0.45

    /// The first step to run, for a schedule of noise levels (falling, ending in 0). Always leaves one step.
    static func startStep(sigmas: [Float], denoise: Float = denoise) -> Int {
        let last = max(sigmas.count - 2, 0)
        return min(sigmas.firstIndex { $0 <= denoise } ?? last, last)
    }

    /// The blend mask, from the middle of the square out to its edge: fully the new face to `solid`, then fading
    /// to the old picture by `gone`. A face is about 0.45 of the way out, so only the face itself changes and
    /// the background around the head stays as it was.
    static let solid = 0.3
    static let gone = 0.5
}
