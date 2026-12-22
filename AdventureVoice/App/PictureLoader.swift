import ImageIO
import os
import UIKit

/// A picture file as it is on disk right now. Files can be painted again under the same name, so the date and
/// size are part of what it is.
struct PictureFile: Hashable, Sendable {
    let url: URL
    let modified: Date
    let bytes: Int
    let size: PictureSize

    var stamp: String { "\(url.path)|\(modified.timeIntervalSinceReferenceDate)|\(bytes)" }
}

/// One picture file at one decode size.
struct PictureRequest: Hashable, Sendable {
    let file: PictureFile
    let decode: PictureSize

    var key: String { "\(file.stamp)|\(decode.longest)" }
}

/// Decodes pictures off the main thread, at the size they're shown, and keeps the recent ones.
final class PictureLoader: @unchecked Sendable {      // its caches and the queue are thread safe
    static let shared = PictureLoader()

    private let pictures = NSCache<NSString, UIImage>()
    private let shapes = NSCache<NSString, NSValue>()
    private let faces = NSCache<NSString, UIImage>()
    private let faceless = NSCache<NSString, NSNumber>()       // pictures no face was found in
    private let queue = OperationQueue()

    private init() {
        pictures.totalCostLimit = PictureSizeRules.cacheLimit
        faces.countLimit = 60                                  // about 70 KB each
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil, queue: nil) { [pictures, faces] _ in
            pictures.removeAllObjects()
            faces.removeAllObjects()
        }
    }

    /// The file and its shape, read from its header without decoding, so a view can take its place at once.
    /// Nil when it's missing or isn't a picture.
    func file(at url: URL) -> PictureFile? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attributes[.modificationDate] as? Date,
              let bytes = attributes[.size] as? Int else { return nil }
        let key = "\(url.path)|\(modified.timeIntervalSinceReferenceDate)|\(bytes)" as NSString
        if let known = shapes.object(forKey: key)?.cgSizeValue {
            return PictureFile(url: url, modified: modified, bytes: bytes,
                               size: PictureSize(width: Int(known.width), height: Int(known.height)))
        }
        guard let source = Self.source(url),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        let size = PictureSizeRules.upright(PictureSize(width: width, height: height),
                                            orientation: properties[kCGImagePropertyOrientation] as? Int ?? 1)
        shapes.setObject(NSValue(cgSize: CGSize(width: size.width, height: size.height)), forKey: key)
        return PictureFile(url: url, modified: modified, bytes: bytes, size: size)
    }

    /// The picture if it's already decoded, to show without waiting.
    func cached(_ request: PictureRequest) -> UIImage? { pictures.object(forKey: request.key as NSString) }

    /// Decodes in turn. Nil when the file can't be read, or when the asking task was cancelled.
    func load(_ request: PictureRequest) async -> UIImage? {
        if let hit = cached(request) { return hit }
        return await inTurn { [self] in decode(request) }
    }

    /// The face on a character sheet if it's already cut out.
    func cachedFace(on sheet: URL) -> UIImage? {
        file(at: sheet).flatMap { faces.object(forKey: $0.stamp as NSString) }
    }

    /// The face on a character sheet (FaceCropRules). Kept in memory only. Nil when there's none to be found, or
    /// when the asking task was cancelled.
    func face(on sheet: URL) async -> UIImage? {
        guard let file = file(at: sheet), faceless.object(forKey: file.stamp as NSString) == nil else { return nil }
        if let hit = faces.object(forKey: file.stamp as NSString) { return hit }
        if let cut = await inTurn({ [self] in cutFace(file) }) { return cut }
        guard !Task.isCancelled, faceless.object(forKey: file.stamp as NSString) == nil else { return nil }
        try? await Task.sleep(for: .seconds(0.5))              // one more try: memory may have been short for a moment
        guard !Task.isCancelled else { return nil }
        return await inTurn { [self] in cutFace(file) }
    }

    private func inTurn(_ work: @escaping () -> UIImage?) async -> UIImage? {
        let gone = OSAllocatedUnfairLock(initialState: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (done: CheckedContinuation<UIImage?, Never>) in
                queue.addOperation {
                    // Its view left while it waited in line.
                    guard !gone.withLock({ $0 }) else { return done.resume(returning: nil) }
                    done.resume(returning: autoreleasepool(invoking: work))
                }
            }
        } onCancel: {
            gone.withLock { $0 = true }
        }
    }

    private func decode(_ request: PictureRequest) -> UIImage? {
        if let hit = cached(request) { return hit }          // another view asked first
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,        // turned the way the file says
            kCGImageSourceShouldCacheImmediately: true,              // decode here, not when first drawn
            kCGImageSourceThumbnailMaxPixelSize: request.decode.longest,
        ]
        guard let source = Self.source(request.file.url),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let picture = UIImage(cgImage: image)
        pictures.setObject(picture, forKey: request.key as NSString,
                           cost: PictureSizeRules.cost(PictureSize(width: image.width, height: image.height)))
        return picture
    }

    private func cutFace(_ file: PictureFile) -> UIImage? {
        let key = file.stamp as NSString
        if let hit = faces.object(forKey: key) { return hit }          // another line by the same speaker asked first
        guard faceless.object(forKey: key) == nil else { return nil }
        // Unreadable for now (memory may be short) isn't the same as having no face: only the second is remembered.
        // Never decoded larger than a sheet is: one from a shared universe can have any size.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1536,
        ]
        guard let source = Self.source(file.url),
              let sheet = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let pixels = ImageFiles.rgba(sheet) else { return nil }
        guard let box = FaceCropRules.face(rgba: pixels, width: sheet.width, height: sheet.height),
              let cut = sheet.cropping(to: CGRect(x: box.x, y: box.y, width: box.width, height: box.height)) else {
            faceless.setObject(true, forKey: key)
            return nil
        }
        let side = FaceCropRules.side
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cut, in: CGRect(x: 0, y: 0, width: side, height: side))      // a copy, so the whole sheet isn't kept
        guard let small = ctx.makeImage() else { return nil }
        let face = UIImage(cgImage: small)
        faces.setObject(face, forKey: key)
        return face
    }

    private static func source(_ url: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }
}
