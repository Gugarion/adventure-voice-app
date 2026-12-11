import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Settings > Developer > "Send pictures to my PC (for debugging)" (DebugMirrorRules): every picture the host
// phone paints goes to the PC helper with the words and inputs that made it. Fire and forget: the picture is
// already in the story before this starts, nothing waits for it, and a failed send is dropped.
enum DebugMirror {
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: DebugMirrorRules.key) }
        set { UserDefaults.standard.set(newValue, forKey: DebugMirrorRules.key) }
    }

    /// The final words the painter was given: the PC's built-in graph and the iPhone painter use the same
    /// wording; a custom ComfyUI workflow and the web generator get the plain prompt.
    static func sentText(_ p: ImagePrompt, backend: ImageBackend, by: String) -> String {
        if by == PollinationsBackend().name { return String(PictureWords.ready(p.fullText).prefix(900)) }
        if backend is ComfyUIBackend { return PictureWords.ready(p.fullText) }
        return QwenEditBackend.prompt(for: p)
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
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageDestinationImageMaxPixelSize: side, kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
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
            "referenceCount": .number(Double(references.count)),
            "seed": .number(Double(seed)),
            "kind": .string(String(describing: kind)),
            "background": .array(background.map(JSON.string)),
            "memberVaries": .array(memberVaries.map(JSON.string)),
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
        let references = prompt?.references ?? []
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
