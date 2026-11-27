import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Everything needed to draw one scene consistently.
struct ImagePrompt {
    var scene: String                       // what is happening right now
    var style: String                       // the story's fixed art direction
    var looks: [(name: String, look: String)]   // fixed looks of the cast, place and objects in view
    var references: [CGImage]               // reference pictures the player picked for those entries
    var seed: Int

    /// A shorter version for Apple's sheet, which takes several short concepts.
    var conceptTexts: [String] {
        [scene] + looks.prefix(3).map { "\($0.name): \($0.look)" } + (style.isEmpty ? [] : [style])
    }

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
    case apple = "Apple Image Playground (one tap per picture)"
    case web = "Free web generator (automatic)"
    case comfyUI = "My PC (ComfyUI, automatic)"
    case off = "Off"
    var id: String { rawValue }
    /// Apple only allows its generator through its own on-screen sheet, so it can't run unattended.
    var isAutomatic: Bool { self == .web || self == .comfyUI }
}

struct ImageError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

// MARK: - Apple Image Playground
//
// Apple discontinued the programmatic ImageCreator API: it stops working on iOS 27 and won't compile
// with the iOS 27 SDK (developer.apple.com/news/?id=dz9wvq0r, June 2026). Apple's generator is now only
// reachable through the system Image Playground sheet, which PlayView presents, prefilled with the scene,
// the fixed looks and a reference picture. That means one tap per picture instead of automatic drawing.

// MARK: - Free web generator (Pollinations)

/// Free, no account or key. The scene prompt (no names, no story text beyond the scene line) is sent to
/// pollinations.ai, a third-party service. Consistency comes from the fixed style, fixed looks and a
/// fixed seed per story; it can't use reference pictures.
struct PollinationsBackend: ImageBackend {
    var name: String { "Web" }

    func generate(_ p: ImagePrompt) async throws -> CGImage {
        let prompt = String(p.fullText.prefix(900))
        // Plain ASCII letters and digits only; everything else is percent-encoded.
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~")
        guard let encoded = prompt.addingPercentEncoding(withAllowedCharacters: safe),
              var c = URLComponents(string: "https://image.pollinations.ai/prompt/" + encoded) else {
            throw ImageError(message: "Couldn't prepare the picture prompt.")
        }
        c.queryItems = [
            URLQueryItem(name: "width", value: "1024"),
            URLQueryItem(name: "height", value: "768"),
            URLQueryItem(name: "seed", value: String(p.seed)),
            URLQueryItem(name: "nologo", value: "true"),
            URLQueryItem(name: "private", value: "true"),
        ]
        guard let url = c.url else { throw ImageError(message: "Couldn't build the picture request.") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 120
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let image = ImageFiles.cgImage(from: data) else {
            throw ImageError(message: status == 429
                ? "The free web generator is busy. Try Re-illustrate in a minute."
                : "The free web generator didn't return a picture (status \(status)).")
        }
        return image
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
