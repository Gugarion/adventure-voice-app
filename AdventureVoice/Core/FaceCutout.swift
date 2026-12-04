import CoreGraphics
import CoreImage
import Foundation
import Vision

/// Turns a painted reaction face into a round emoji: the background cut away (transparent), the face found and
/// placed at the same size and spot in every one, then cut to a circle of exactly `side` pixels. So all of a
/// set, and all sets, line up like real emoji. Apple's Vision does the face finding and the cut-out, on the phone
/// (and on a Mac, so it's under test there).
enum FaceCutout {
    /// The finished face: a square picture, transparent outside the circle.
    static let side = ReactionFaceRules.side
    /// The face (Vision's box: brows to chin, cheek to cheek) fills this share of the circle's width...
    static let faceShare = 0.5
    /// ...with its centre this far down from the top, leaving room for hair above and a chin and neck below.
    static let faceCentreY = 0.53

    /// The square to cut, in the painted picture's pixels (top-left origin), from where its face is. It can
    /// reach past the picture's edges (that part stays transparent), so the face's size and place never change.
    static func crop(face: CGRect) -> CGRect {
        let size = ((face.width + face.height) / 2) / faceShare
        return CGRect(x: face.midX - size / 2, y: face.midY - size * faceCentreY, width: size, height: size)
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
        let face = largestFace(in: image)
        let square = face.map { Self.crop(face: pixelBox($0, width: image.width, height: image.height)) }
            ?? fallbackCrop(width: image.width, height: image.height)
        return compose(image, mask: foregroundMask(image), crop: square)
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
