import Foundation
import CoreGraphics
#if canImport(Vision)
import Vision
#endif

/// Reads a finished sheet or plate for writing with Apple's on-device text recognition (TextCheckRules decides
/// what counts). Never blocks a picture: if the check can't run, the picture counts as clean.
enum TextCheck {
    static func hasWriting(_ image: CGImage) async -> Bool {
        #if canImport(Vision)
        return await Task.detached(priority: .utility) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            guard (try? handler.perform([request])) != nil else { return false }
            let found = (request.results ?? []).compactMap { $0.topCandidates(1).first }.map { (text: $0.string, confidence: $0.confidence) }
            return TextCheckRules.hasWriting(found)
        }.value
        #else
        return false
        #endif
    }
}
