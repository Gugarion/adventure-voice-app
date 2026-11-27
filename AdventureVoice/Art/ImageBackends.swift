import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#if canImport(ImagePlayground)
import ImagePlayground
#endif

/// Everything needed to draw one scene consistently.
struct ImagePrompt {
    var scene: String                       // what is happening right now
    var style: String                       // the story's fixed art direction
    var looks: [(name: String, look: String)]   // fixed looks of the cast, place and objects in view
    var references: [CGImage]               // reference pictures the player picked for those entries
    var seed: Int

    /// One prompt in a fixed order, so the same character is always described the same way.
    var fullText: String {
        var parts = [style, scene]
        parts += looks.map { "\($0.name): \($0.look)" }
        return parts.filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

/// Swappable image generator. Add a new backend by conforming to this and listing it in `ImageBackendKind`.
protocol ImageBackend {
    var name: String { get }
    func generate(_ prompt: ImagePrompt) async throws -> CGImage
}

enum ImageBackendKind: String, CaseIterable, Identifiable {
    case apple = "Apple Image Playground (on iPhone)"
    case comfyUI = "My PC (ComfyUI)"
    case off = "Off"
    var id: String { rawValue }
}

struct ImageError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

// MARK: - Apple Image Playground (on-device, needs Apple Intelligence)

/// GUESS: written against the iOS 18.4+ ImageCreator API without a Mac to compile on.
/// Honest limits: Apple offers only a few fixed styles (animation, illustration, sketch), it won't draw
/// photorealistic people, and it keeps characters only roughly the same between pictures. The fixed
/// style, fixed text looks and a reference picture help, but don't guarantee a match.
struct ApplePlaygroundBackend: ImageBackend {
    var styleName: String          // "illustration", "animation" or "sketch"
    var name: String { "Apple" }

    func generate(_ p: ImagePrompt) async throws -> CGImage {
        #if canImport(ImagePlayground)
        guard #available(iOS 18.4, *) else { throw ImageError(message: "Apple image generation needs iOS 18.4 or later.") }
        let creator: ImageCreator
        do { creator = try await ImageCreator() }
        catch { throw ImageError(message: "Apple Image Playground isn't available. Check that Apple Intelligence is on in Settings. (\(error.localizedDescription))") }

        let wanted: ImagePlaygroundStyle = styleName == "animation" ? .animation
            : styleName == "sketch" ? .sketch : .illustration
        let style = creator.availableStyles.contains(wanted) ? wanted : creator.availableStyles.first
        guard let style else { throw ImageError(message: "No Image Playground styles are available on this phone.") }

        var concepts: [ImagePlaygroundConcept] = [.text(p.scene)]
        concepts += p.looks.prefix(3).map { ImagePlaygroundConcept.text("\($0.name): \($0.look)") }
        if let ref = p.references.first { concepts.append(.image(ref)) }

        for try await image in creator.images(for: concepts, style: style, limit: 1) {
            return image.cgImage
        }
        throw ImageError(message: "Image Playground returned no picture.")
        #else
        throw ImageError(message: "This build doesn't include Image Playground.")
        #endif
    }
}

// MARK: - ComfyUI on the player's PC (same Wi-Fi, or over Tailscale when away from home)

/// Sends the prompt to a ComfyUI server. In ComfyUI, build a workflow (with a LoRA or IP-Adapter for
/// consistency if you like), use "Export (API)" and paste it into Settings. Put these placeholders in
/// its text fields: "%PROMPT%" for the positive prompt, "%SEED%" for the seed, and optionally
/// "%REF_IMAGE%" in a LoadImage node to receive the reference picture.
struct ComfyUIBackend: ImageBackend {
    var baseURL: URL
    var workflowTemplate: String
    var name: String { "PC" }

    func generate(_ p: ImagePrompt) async throws -> CGImage {
        var workflow = workflowTemplate
        guard workflow.contains("%PROMPT%") else { throw ImageError(message: "The ComfyUI workflow needs a \"%PROMPT%\" placeholder.") }
        let promptLiteral = String(decoding: try JSON.encoder.encode(JSON.string(p.fullText)), as: UTF8.self)
        workflow = workflow.replacingOccurrences(of: "\"%PROMPT%\"", with: promptLiteral)
        workflow = workflow.replacingOccurrences(of: "\"%SEED%\"", with: String(p.seed))
        if workflow.contains("%REF_IMAGE%") {
            guard let ref = p.references.first else {
                throw ImageError(message: "This workflow needs a reference picture. Pick one in the Visual guide first.")
            }
            let uploaded = try await upload(ref)
            workflow = workflow.replacingOccurrences(of: "%REF_IMAGE%", with: uploaded)
        }
        guard let graph = JSON.parse(workflow) else { throw ImageError(message: "The ComfyUI workflow isn't valid JSON.") }

        // Queue it.
        var req = URLRequest(url: baseURL.appendingPathComponent("prompt"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSON.encoder.encode(JSON.object(["prompt": graph, "client_id": .string(UUID().uuidString)]))
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let id = JSON.parse(data)?["prompt_id"]?.stringValue else {
            throw ImageError(message: "ComfyUI didn't accept the job: \(String(decoding: data, as: UTF8.self).prefix(200))")
        }

        // Wait for it (up to about 3 minutes).
        for _ in 0..<180 {
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let (h, _) = try await URLSession.shared.data(from: baseURL.appendingPathComponent("history/\(id)"))
            guard let outputs = JSON.parse(h)?[id]?["outputs"]?.objectValue else { continue }
            for node in outputs.values {
                guard let img = node["images"]?.arrayValue?.first,
                      let filename = img["filename"]?.stringValue else { continue }
                var c = URLComponents(url: baseURL.appendingPathComponent("view"), resolvingAgainstBaseURL: false)!
                c.queryItems = [
                    URLQueryItem(name: "filename", value: filename),
                    URLQueryItem(name: "subfolder", value: img["subfolder"]?.stringValue ?? ""),
                    URLQueryItem(name: "type", value: img["type"]?.stringValue ?? "output"),
                ]
                let (bytes, _) = try await URLSession.shared.data(from: c.url!)
                if let cg = ImageFiles.cgImage(from: bytes) { return cg }
            }
        }
        throw ImageError(message: "ComfyUI took too long to finish the picture.")
    }

    private func upload(_ image: CGImage) async throws -> String {
        let boundary = "AV-\(UUID().uuidString)"
        let name = "adventure-ref-\(UUID().uuidString.prefix(8)).png"
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"\(name)\"\r\nContent-Type: image/png\r\n\r\n".utf8))
        body.append(ImageFiles.png(image) ?? Data())
        body.append(Data("\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"overwrite\"\r\n\r\ntrue\r\n--\(boundary)--\r\n".utf8))
        var req = URLRequest(url: baseURL.appendingPathComponent("upload/image"))
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "content-type")
        req.httpBody = body
        let (data, _) = try await URLSession.shared.data(for: req)
        return JSON.parse(data)?["name"]?.stringValue ?? name
    }
}

// MARK: - PNG helpers

enum ImageFiles {
    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func cgImage(from data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func cgImage(at url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return cgImage(from: data)
    }
}
