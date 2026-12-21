import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Test copies only (TestBuild): Settings > Developer > "Send pictures to my PC (for debugging)" (DebugMirrorRules): every picture the host
// phone paints goes to the PC helper with the words and inputs that made it. Fire and forget: the picture is
// already in the story before this starts, nothing waits for it, and a failed send is dropped.
enum DebugMirror {
    /// A switch left on in a test copy does nothing once the App Store copy replaces it.
    static var isOn: Bool { TestBuild.isOn && UserDefaults.standard.bool(forKey: DebugMirrorRules.key) }

    /// The final words the painter was given: the PC's built-in graph and the iPhone painter use the same
    /// wording; a custom ComfyUI workflow and the web generator get the plain prompt.
    static func sentText(_ p: ImagePrompt, backend: ImageBackend, by: String) -> String {
        if by == PollinationsBackend().name { return String(PictureWords.ready(p.fullText).prefix(900)) }
        if backend is ComfyUIBackend { return PictureWords.ready(p.fullText) }
        if backend is PhonePainter { return PhonePainter.sentPrompt(p.jobTag) ?? QwenEditBackend.prompt(for: p, engine: .phone) }
        guard let second = p.secondPass else { return QwenEditBackend.prompt(for: p) }
        return QwenEditBackend.prompt(for: p) + "\n\nSecond pass: " + QwenEditBackend.addPrompt(for: p, second)
    }

    /// Sends one story's backup (StoryBackup) to the PC. True when the PC took it.
    /// The backup holds the whole story, secrets included.
    static func sendStory(_ story: StoryMeta, near service: URL?) async -> Bool {
        guard let data = try? await Task.detached(priority: .utility, operation: { try StoryBackup.export(only: story) }).value
        else { return false }
        let query = [URLQueryItem(name: "id", value: story.id.uuidString), URLQueryItem(name: "title", value: story.title)]
        return await PCHelper.post(DebugMirrorRules.storyPath, query: query, json: data, near: service, timeout: 120)
    }

    /// A JPEG no bigger than `side` on its longer edge.
    static func jpeg(_ image: CGImage, side: Int) -> Data? {
        let scale = min(1, Double(side) / Double(max(image.width, image.height, 1)))
        let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let small = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, small, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// The reference pictures the painter actually got: none on the web, the first in a custom ComfyUI
    /// workflow (only with %REF_IMAGE%), up to three on the PC's built-in graph and on the iPhone.
    static func sentReferences(_ p: ImagePrompt, backend: ImageBackend, by: String) -> [CGImage] {
        if by == PollinationsBackend().name { return [] }
        if let custom = backend as? ComfyUIBackend {
            return custom.workflowTemplate.contains("%REF_IMAGE%") ? Array(p.references.prefix(1)) : []
        }
        if backend is PhonePainter { return Array(p.references.prefix(PhonePainter.paintsSmaller ? 2 : 3)) }
        return Array(p.references.prefix(3)) + [p.secondPass?.reference].compactMap { $0 }    // the third person last
    }
}

extension ImagePrompt {
    /// Every field of the request, for the debug mirror (the pictures go separately).
    var debugFields: [String: JSON] {
        var o: [String: JSON] = [
            "scene": .string(scene),
            "style": .string(style),
            "looks": DebugMirrorRules.pairs(looks),
            "referenceLooks": DebugMirrorRules.pairs(referenceLooks),
            "referenceKeys": .array(referenceKeys.map(JSON.string)),
            "referenceCount": .number(Double(references.count)),     // all asked for; "references" holds those sent
            "seed": .number(Double(seed)),
            "kind": .string(String(describing: kind)),
            "background": .array(background.map(JSON.string)),
            "crowds": .array(crowds.map(JSON.string)),
            "jobTag": .string(jobTag),
        ]
        o["shot"] = shot.map { .string($0.rawValue) } ?? .null
        o["placeName"] = placeName.map(JSON.string) ?? .null
        o["layerSheet"] = layerSheet.map { .string(String(describing: $0)) } ?? .null
        o["mustShow"] = mustShow.map(JSON.string) ?? .null
        o["kindName"] = kindName.map(JSON.string) ?? .null
        o["kindLook"] = kindLook.map(JSON.string) ?? .null
        o["fixEdit"] = fixEdit.map(JSON.string) ?? .null
        o["secondPass"] = secondPass.map { .object(["key": .string($0.key), "then": .string($0.then)]) } ?? .null
        return o
    }
}

extension GameSession {
    /// Sends a picture this phone just painted (or collected from the PC: `prompt` nil) to the PC, when the
    /// host turned the mirror on.
    func mirror(_ image: CGImage, job: PendingArt, prompt: ImagePrompt?, backend: ImageBackend, by: String) {
        guard DebugMirror.isOn else { return }
        let fields = prompt?.debugFields
        let text = prompt.map { DebugMirror.sentText($0, backend: backend, by: by) }
        let references = prompt.map { DebugMirror.sentReferences($0, backend: backend, by: by) } ?? []
        let storyID = story.id, title = story.title
        let service = phoneSettings.comfyBaseURL
        Task.detached(priority: .utility) {
            let body = DebugMirrorRules.payload(
                storyID: storyID, storyTitle: title, job: job, by: by, sentText: text, prompt: fields,
                picture: ImageFiles.png(image),
                references: references.compactMap { DebugMirror.jpeg($0, side: DebugMirrorRules.referenceSide) })
            guard let data = try? JSON.encoder.encode(body) else { return }
            await PCHelper.post(DebugMirrorRules.picturePath, json: data, near: service)
        }
    }
}
