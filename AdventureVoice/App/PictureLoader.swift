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
final class PictureLoader: @unchecked Sendable {      // both caches and the queue are thread safe
    static let shared = PictureLoader()

    private let pictures = NSCache<NSString, UIImage>()
    private let shapes = NSCache<NSString, NSValue>()
    private let queue = OperationQueue()

    private init() {
        pictures.totalCostLimit = PictureSizeRules.cacheLimit
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil, queue: nil) { [pictures] _ in pictures.removeAllObjects() }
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
        let gone = OSAllocatedUnfairLock(initialState: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (done: CheckedContinuation<UIImage?, Never>) in
                queue.addOperation { [self] in
                    // Its view left while it waited in line.
                    guard !gone.withLock({ $0 }) else { return done.resume(returning: nil) }
                    done.resume(returning: autoreleasepool { decode(request) })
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

    private static func source(_ url: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }
}
