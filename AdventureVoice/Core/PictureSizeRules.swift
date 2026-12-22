import Foundation

/// A picture's size in pixels.
struct PictureSize: Hashable, Sendable {
    var width: Int
    var height: Int
    var longest: Int { max(width, height) }
}

/// How big a picture is decoded and what keeping it costs (App/PictureLoader.swift does the decoding).
enum PictureSizeRules {
    /// The most that decoded pictures may take in the shared cache.
    static let cacheLimit = 32 * 1024 * 1024

    /// The size as it's shown: a file's orientation 5 to 8 means it's stored lying on its side.
    static func upright(_ stored: PictureSize, orientation: Int) -> PictureSize {
        (5...8).contains(orientation) ? PictureSize(width: stored.height, height: stored.width) : stored
    }

    /// The size to decode at for a box of `width` x `height` points: just enough to show the whole picture in it
    /// (fit) or to cover it (`fill`), and never more than the file has. Nil when there's nothing to show it in.
    static func decodeSize(file: PictureSize, width: Double, height: Double, scale: Double, fill: Bool) -> PictureSize? {
        guard file.width > 0, file.height > 0, width > 0, height > 0, scale > 0 else { return nil }
        let across = width * scale / Double(file.width)
        let down = height * scale / Double(file.height)
        let factor = min(1, fill ? max(across, down) : min(across, down))
        // Rounded up so it's never short of a pixel; the small step back keeps 672.0000001 from becoming 673.
        func pixels(_ full: Int) -> Int { min(full, max(1, Int((Double(full) * factor - 0.001).rounded(.up)))) }
        return PictureSize(width: pixels(file.width), height: pixels(file.height))
    }

    /// Bytes a decoded picture takes: four to a pixel.
    static func cost(_ size: PictureSize) -> Int { size.width * size.height * 4 }
}
