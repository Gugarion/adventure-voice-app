import CoreGraphics
import CoreImage
import Foundation
import Vision

/// Turns a painted reaction face into a round emoji: the background cut away (transparent), the face found and
/// the whole head (ears, hair, headwear) framed with room around it, then cut to a circle of exactly `side` pixels. So all of a
/// set, and all sets, line up like real emoji. Apple's Vision does the face finding and the cut-out, on the phone
/// (and on a Mac, so it's under test there).
enum FaceCutout {
    /// The finished face: a square picture, transparent outside the circle.
    static let side = ReactionFaceRules.side
    /// The face (Vision's box: brows to chin, cheek to cheek) fills at most this share of the circle's width...
    static let faceShare = 0.42
    /// ...and the whole head (hair, ears, hat, goggles, from the cut-out) fits inside it with room to spare:
    /// at most this share of the width, and of the height...
    static let headWidthShare = 0.84
    static let headHeightShare = 0.78
    /// ...with the head's centre this far down from the top, leaving the chin and a little neck below.
    static let headCentreY = 0.45

    /// The square to cut, in the painted picture's pixels (top-left origin), from where the face and the whole
    /// head are. It's as small as both allow, so faces are as big as they can be while nothing is chopped. It
    /// can reach past the picture's edges (that part stays transparent).
    static func crop(face: CGRect, head: CGRect) -> CGRect {
        let head = head.union(face)
        let size = max((face.width + face.height) / 2 / faceShare, head.width / headWidthShare, head.height / headHeightShare)
        return CGRect(x: head.midX - size / 2, y: head.midY - size * headCentreY, width: size, height: size)
    }

    /// The head when there's no cut-out to measure it from: the face box with room for hair or a hat above and
    /// ears at the sides.
    static func guessedHead(face: CGRect) -> CGRect {
        CGRect(x: face.minX - face.width * 0.2, y: face.minY - face.height * 0.5,
               width: face.width * 1.4, height: face.height * 1.5)
    }

    /// The whole head from the cut-out (greyscale, top row first, white kept): from the top of whatever is kept
    /// above the face down to the chin, as wide as it is in that band (ears, hair, a brim). Looks only near the
    /// face, so a raised hand or the shoulders don't count.
    static func headBox(face: CGRect, mask: [UInt8], width: Int, height: Int) -> CGRect {
        guard mask.count >= width * height, width > 0, height > 0 else { return guessedHead(face: face) }
        func kept(_ x: Int, _ y: Int) -> Bool { mask[y * width + x] > 127 }
        let clampX = { (v: Double) in min(max(Int(v), 0), width - 1) }
        let clampY = { (v: Double) in min(max(Int(v), 0), height - 1) }
        // The top: the first kept row above the face, over it or up to half a face-width either side (pointed
        // ears and hat brims stick up there).
        let midL = clampX(face.minX - face.width * 0.5), midR = clampX(face.maxX + face.width * 0.5)
        let chin = clampY(face.maxY)
        var top = clampY(face.minY)
        for y in 0..<clampY(face.midY) where (midL...midR).contains(where: { kept($0, y) }) { top = y; break }
        // The sides: the widest kept span between the top and the eyes, within a face-width either side.
        let wideL = clampX(face.minX - face.width), wideR = clampX(face.maxX + face.width)
        var left = clampX(face.minX), right = clampX(face.maxX)
        if top <= clampY(face.midY) {
            for y in top...clampY(face.midY) {
                if let l = (wideL...wideR).first(where: { kept($0, y) }), let r = (wideL...wideR).last(where: { kept($0, y) }) {
                    left = min(left, l); right = max(right, r)
                }
            }
        }
        return CGRect(x: Double(left), y: Double(top), width: Double(right - left + 1), height: Double(chin - top + 1))
            .union(face)
    }

    /// When no face is found: a square from the top middle of the picture, where a head-and-shoulders portrait
    /// has it.
    static func fallbackCrop(width: Int, height: Int) -> CGRect {
        let size = Double(min(width, height)) * 0.9
        return CGRect(x: (Double(width) - size) / 2, y: Double(height) * 0.04, width: size, height: size)
    }

    /// The face's box in pixels (top-left origin), from Vision's normalised box (bottom-left origin).
    static func pixelBox(_ normalised: CGRect, width: Int, height: Int) -> CGRect {
        let w = Double(width), h = Double(height)
        return CGRect(x: normalised.minX * w, y: (1 - normalised.maxY) * h, width: normalised.width * w, height: normalised.height * h)
    }

    /// The round, transparent face. Without a cut-out (Vision couldn't separate it) it's still round and the
    /// same size, with the painted background inside the circle.
    static func make(_ image: CGImage) -> CGImage? {
        let mask = foregroundMask(image)
        guard let found = largestFace(in: image) else {
            return compose(image, mask: mask, crop: fallbackCrop(width: image.width, height: image.height))
        }
        let face = pixelBox(found, width: image.width, height: image.height)
        let head = mask.flatMap(greyBytes).map { headBox(face: face, mask: $0, width: image.width, height: image.height) }
            ?? guessedHead(face: face)
        return compose(image, mask: mask, crop: crop(face: face, head: head))
    }

    /// The biggest face in the picture, normalised.
    static func largestFace(in image: CGImage) -> CGRect? {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }?
            .boundingBox
    }

    /// The painted figure (head and shoulders) as a greyscale mask the size of the picture: white is kept.
    static func foregroundMask(_ image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first,
              let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        return CIContext().createCGImage(ci, from: ci.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
    }

    /// A greyscale picture's bytes, top row first.
    static func greyBytes(_ image: CGImage) -> [UInt8]? {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h)
        let ok = bytes.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? bytes : nil
    }

    /// Draws the cut square into the circle, through the mask.
    static func compose(_ image: CGImage, mask: CGImage?, crop: CGRect) -> CGImage? {
        let s = Double(side)
        guard crop.width > 0, let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        let scale = s / crop.width
        let w = Double(image.width) * scale, h = Double(image.height) * scale
        // Where the whole picture lands (CoreGraphics counts from the bottom).
        let rect = CGRect(x: -crop.minX * scale, y: s - (-crop.minY * scale + h), width: w, height: h)
        ctx.addEllipse(in: CGRect(x: 0, y: 0, width: s, height: s))
        ctx.clip()
        if let mask { ctx.clip(to: rect, mask: mask) }
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }
}
