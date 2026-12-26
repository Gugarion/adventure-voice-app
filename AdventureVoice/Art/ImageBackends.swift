import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Everything needed to draw one scene consistently.
struct ImagePrompt {
    enum Kind { case scene, characterSheet, placeSheet }
    var scene: String                       // what is happening right now
    var style: String                       // the story's fixed art direction
    var looks: [(name: String, look: String)]   // fixed looks of the cast, place and objects in view
    var references: [CGImage]               // reference pictures the player picked for those entries
    var seed: Int
    var kind: Kind = .scene
    /// Who or what each reference picture shows, in the same order as `references`.
    var referenceLooks: [(name: String, look: String)] = []
    /// A scene's framing on the PC (SceneShotRules): the camera (nil for a lore picture, which isn't a moment),
    /// the people in `looks` left to the DM's own words in the scene, and which entry is the place.
    var shot: SceneShotRules.Shot? = nil
    var referenceKeys: [String] = []        // the visual guide key of each reference picture, for "from picture N"
    var background: [String] = []
    /// A scene's people without a picture, in a few words of their own (AdultLooks.bystander).
    var bystanders: [String] = []
    /// Who a character sheet is of, as far as their look doesn't say it (AdultLooks).
    var facts: AdultLooks.Facts? = nil
    var placeName: String? = nil
    /// Picture 1 is one of the place's views (a wide shot that names it): the view clause introduces it.
    var fromView = false
    /// A change's own sheet (Core/Dossier.swift): a whole new body from words, swapped traits edited from the
    /// anchor's sheet in picture 1, or a look an older story restated in full, drawn from the anchor's sheet.
    var layerSheet: LayerSheet? = nil
    enum LayerSheet { case form, swap([String]), restated }
    /// The kind's must-show line for a member's sheet (DossierRules.mustShowLine).
    var mustShow: String? = nil
    /// For a scene: each kind whose unnamed members may be in view, painted different from each other
    /// (DossierRules.crowdLine).
    var crowds: [String] = []
    /// A member's sheet, painted from words (KindRules.memberSheetPrompt): the kind's name.
    var kindName: String? = nil
    /// That kind's shared look, which follows the member's own look (KindRules.ownLook).
    var kindLook: String? = nil
    /// A fix to the sheet in picture 1 (SheetFixRules): the edit to make, everything else kept.
    var fixEdit: String? = nil
    /// A third focus person on the PC (SceneShotRules.third): `scene` is then the first two people's part, and
    /// this person is added onto that picture in a second pass, in the same job.
    var secondPass: SecondPass? = nil
    /// Finished words (without the no-writing line), used as they are: a plate, or a place sheet painted from its
    /// building style's plate (Core/PlateRules.swift).
    var words: String? = nil
    /// The picture's size on the PC when it isn't the kind's usual one (a plate: PlateRules.size).
    var size: (width: Int, height: Int)? = nil
    /// For a sheet of someone who isn't a known adult: nothing in its words speaks of their figure, whichever way
    /// the words came in (their look, a change to it, their kind, a fix the player typed).
    mutating func keepBodyPlain() {
        looks = looks.map { ($0.name, BodyFacts.plain($0.look)) }
        kindLook = kindLook.map(BodyFacts.plain)
        mustShow = mustShow.map(BodyFacts.plain)
        fixEdit = fixEdit.map(BodyFacts.plain)
        if case .swap(let changes)? = layerSheet {
            let kept = changes.compactMap(BodyFacts.plainChange)
            layerSheet = kept.isEmpty ? .restated : .swap(kept)
        }
    }

    struct SecondPass {
        var reference: CGImage      // their front view
        var name: String
        var look: String
        var key: String
        var then: String            // the scene's sentences about them, with their @ mark
        var whole: String           // the DM's whole scene line, for painters that take one pass
    }
    /// Called with ComfyUI's job id once the PC has taken the job, so the app can collect it later
    /// even if it stops waiting (closed, or in the background).
    var onQueued: ((String) -> Void)? = nil
    /// Goes in the PC's file name ("adventure_<tag>_00001_.png"), so the picture can be found on the PC
    /// even after ComfyUI has restarted and forgotten the job.
    var jobTag = String(UUID().uuidString.prefix(8)).lowercased()

    /// Used when the story has no art style yet.
    static let defaultStyle = "Epic cinematic fantasy painting, richly detailed oil painting, dramatic volumetric light, painterly brushwork like a high-budget fantasy film's matte paintings"

    /// A shorter version for Apple's sheet, which takes several short concepts.
    var conceptTexts: [String] {
        [SceneShotRules.plain(scene)] + looks.prefix(3).map { "\($0.name): \($0.look)" } + (style.isEmpty ? [] : [style])
    }

    /// One prompt in a fixed order, so the same character is always described the same way.
    var fullText: String {
        var parts = [style, SceneShotRules.plain(secondPass?.whole ?? scene)]
        parts += looks.map { "\($0.name): \($0.look)" }
        parts += crowds
        return parts.filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

/// Swappable image generator. Add a new backend by conforming to this and listing it in `ImageBackendKind`.
protocol ImageBackend {
    var name: String { get }
    func generate(_ prompt: ImagePrompt) async throws -> CGImage
}

/// Picture and voice-model problems use the app's one error type.
typealias ImageError = DMError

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
        let prompt = String(PictureWords.ready(p.fullText).prefix(900))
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
                ? "The free web generator is busy. Try Paint again in a minute."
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
        let promptLiteral = String(decoding: try JSON.encoder.encode(JSON.string(PictureWords.ready(p.fullText))), as: UTF8.self)
        workflow = workflow.replacingOccurrences(of: "\"%PROMPT%\"", with: promptLiteral)
        workflow = workflow.replacingOccurrences(of: "\"%SEED%\"", with: String(p.seed))
        if workflow.contains("%REF_IMAGE%") {
            guard let ref = p.references.first else {
                throw ImageError(message: "This workflow needs a reference picture. Pick one in Looks first.")
            }
            let uploaded = try await upload(ref)
            workflow = workflow.replacingOccurrences(of: "%REF_IMAGE%", with: uploaded)
        }
        guard let graph = JSON.parse(workflow) else { throw ImageError(message: "The ComfyUI workflow isn't valid JSON.") }
        return try await ComfyClient(baseURL: baseURL).run(graph, onQueued: p.onQueued)
    }

    private func upload(_ image: CGImage) async throws -> String {
        try await ComfyClient(baseURL: baseURL).upload(image)
    }
}

// MARK: - Consistent characters on the PC (ComfyUI with Qwen Image Edit)

/// A built-in ComfyUI graph for Qwen-Image-Edit-2511 (GGUF) with the 4-step Lightning LoRA. It takes up to
/// three reference pictures, so a character drawn once on a reference sheet looks the same in every scene.
/// The model files are found by name on the PC, so nothing about the PC is stored in the app.
struct QwenEditBackend: ImageBackend {
    var baseURL: URL
    var name: String { "PC" }
    static let steps = 5

    func generate(_ p: ImagePrompt) async throws -> CGImage {
        let comfy = ComfyClient(baseURL: baseURL)
        // Already on the PC (sent before the phone heard back, then tried again): wait for that one instead of
        // painting it twice. Seen 2026-12-06: every picture of a turn was queued twice behind a long queue.
        if let id = await comfy.findJob(prefix: "adventure_\(p.jobTag)") {
            p.onQueued?(id)
            return try await comfy.wait(for: id)
        }
        let models = try await comfy.qwenEditModels()
        var refNames: [String] = []
        for ref in p.references.prefix(3) { refNames.append(try await comfy.upload(ref)) }

        var graph: [String: JSON] = [:]
        var next = 1
        func node(_ type: String, _ inputs: [String: JSON]) -> String {
            let id = String(next); next += 1
            graph[id] = .object(["class_type": .string(type), "inputs": .object(inputs)])
            return id
        }
        func out(_ id: String, _ index: Int = 0) -> JSON { .array([.string(id), .number(Double(index))]) }

        let unet = node("UnetLoaderGGUF", ["unet_name": .string(models.unet)])
        let lora = node("LoraLoaderModelOnly", ["model": out(unet), "lora_name": .string(models.lora), "strength_model": .number(1.0)])
        let shift = node("ModelSamplingAuraFlow", ["model": out(lora), "shift": .number(3.1)])
        let norm = node("CFGNorm", ["model": out(shift), "strength": .number(1.0)])
        let clip = node("CLIPLoader", ["clip_name": .string(models.clip), "type": "qwen_image"])
        let vae = node("VAELoader", ["vae_name": .string(models.vae)])
        var images: [String: JSON] = [:]
        for (i, file) in refNames.enumerated() {
            let load = node("LoadImage", ["image": .string(file)])
            let scaled = node("ImageScaleToTotalPixels", ["image": out(load), "upscale_method": "lanczos",
                                                         "megapixels": .number(0.5), "resolution_steps": 8])
            images["image\(i + 1)"] = out(scaled)
        }
        func encode(_ text: String) -> String {
            var inputs: [String: JSON] = ["clip": out(clip), "vae": out(vae), "prompt": .string(text)]
            inputs.merge(images) { a, _ in a }
            return node("TextEncodeQwenImageEditPlus", inputs)
        }
        var size = (width: 1280, height: 832)
        if p.kind == .scene { size = (1344, 768) }
        if let s = p.size { size = s }
        if p.fixEdit != nil, let ref = p.references.first {     // a fix keeps the sheet's own shape
            size = SheetFixRules.size(width: ref.width, height: ref.height, pixels: 1280 * 832)
        }
        func paint(_ text: String) -> String {
            let pos = encode(text)
            let neg = encode("")
            let latent = node("EmptySD3LatentImage", ["width": .number(Double(size.width)), "height": .number(Double(size.height)),
                                                      "batch_size": 1])
            let sampler = node("KSampler", [
                "model": out(norm), "positive": out(pos), "negative": out(neg), "latent_image": out(latent),
                "seed": .number(Double(Int.random(in: 0..<2_000_000_000))), "steps": .number(Double(Self.steps)), "cfg": .number(1.0),
                "sampler_name": "euler", "scheduler": "simple", "denoise": .number(1.0),
            ])
            return node("VAEDecode", ["samples": out(sampler), "vae": out(vae)])
        }
        var decoded = paint(Self.prompt(for: p))
        if let second = p.secondPass, p.kind == .scene {
            // The first picture is picture 1 and the third person's front view picture 2, both at the references'
            // size. Only the finished picture is saved, so the job still has one picture under its tag.
            let third = try await comfy.upload(second.reference)
            let scene = node("ImageScaleToTotalPixels", ["image": out(decoded), "upscale_method": "lanczos",
                                                         "megapixels": .number(0.5), "resolution_steps": 8])
            let load = node("LoadImage", ["image": .string(third)])
            let person = node("ImageScaleToTotalPixels", ["image": out(load), "upscale_method": "lanczos",
                                                          "megapixels": .number(0.5), "resolution_steps": 8])
            images = ["image1": out(scene), "image2": out(person)]
            decoded = paint(Self.addPrompt(for: p, second))
        }
        _ = node("SaveImage", ["images": out(decoded), "filename_prefix": .string("adventure_\(p.jobTag)")])
        return try await comfy.run(.object(graph), onQueued: p.onQueued)
    }

    /// Which painter reads the words: the PC's Qwen Image Edit or the iPhone's FLUX.2 klein.
    enum Engine { case pc, phone }

    /// Pictures are referred to in order ("the one from picture 1"), which is how the edit model links them.
    /// Every prompt goes through PictureWords, so no writing ends up in the picture.
    ///
    /// On the PC a character sheet painted from words or a photo puts the style last, after everything else:
    /// plainer clothes, never worse, and it fixed stray animal ears on humans. On the phone the same order
    /// painted figures in underwear or sheer tops, so klein keeps the style first (picture-foundation step 3a,
    /// both models, 2026-12-13). `fits` (phone scenes) is the painter's length check: the prompt gives up
    /// crowd lines, then setting words, then the long moment until it fits (SceneShotRules.Trim).
    static func prompt(for p: ImagePrompt, engine: Engine = .pc, fits: ((String) -> Bool)? = nil) -> String {
        if let words = p.words { return PictureWords.ready(words) }
        let styleLast = engine == .pc && p.kind == .characterSheet && sheetFromWords(p)
        func ready(_ trim: SceneShotRules.Trim) -> String {
            let text = rawPrompt(for: p, leadingStyle: !styleLast, trim: trim)
            return styleLast ? PictureWords.ready(text, styleLast: paintingStyle(p)) : PictureWords.ready(text)
        }
        guard let fits, p.kind == .scene else { return ready(.full) }
        return SceneShotRules.fitted(fits) { ready($0) }
    }

    /// The second pass of a PC scene with a third focus person (SceneShotRules.addPrompt).
    static func addPrompt(for p: ImagePrompt, _ second: ImagePrompt.SecondPass) -> String {
        PictureWords.ready(SceneShotRules.addPrompt(style: paintingStyle(p), then: second.then, thirdKey: second.key, look: second.look))
    }

    /// The style as this kind of picture gets it (ArtStyleRules).
    private static func paintingStyle(_ p: ImagePrompt) -> String {
        let written = p.style.isEmpty ? ImagePrompt.defaultStyle : p.style
        return p.kind == .characterSheet ? ArtStyleRules.forSheets(written) : ArtStyleRules.forPainting(written)
    }

    /// A character sheet painted new, from a photo or from words (not a fix or a change's own sheet, which keep
    /// their tested wording).
    private static func sheetFromWords(_ p: ImagePrompt) -> Bool {
        if p.fixEdit != nil, !p.references.isEmpty { return false }
        return p.layerSheet == nil
    }

    private static func rawPrompt(for p: ImagePrompt, leadingStyle: Bool, trim: SceneShotRules.Trim) -> String {
        let style = paintingStyle(p)
        // A fix: the sheet is already in the story's style, so only the edit is described.
        if let edit = p.fixEdit, !p.references.isEmpty, p.kind != .scene {
            return SheetFixRules.prompt(edit: edit, character: p.kind == .characterSheet)
        }
        // An adult's sheet says so (AdultLooks), or a slight nineteen-year-old comes out a child.
        func grown(_ look: String) -> String { p.kind == .characterSheet ? AdultLooks.sheetLook(look, facts: p.facts) : look }
        // A change's own sheet.
        if let layer = p.layerSheet, let l = p.looks.first {
            switch layer {
            case .form: return LayerSheetRules.formPrompt(grown(l.look), style: style)
            case .swap(let changes) where !p.references.isEmpty:
                return LayerSheetRules.swapPrompt(changes, character: p.kind == .characterSheet)
            case .restated where !p.references.isEmpty:
                return LookRules.changedSheetPrompt(look: grown(l.look), style: style, character: p.kind == .characterSheet, facts: p.facts)
            default: break       // no anchor sheet to start from: painted from the words below
            }
        }
        switch p.kind {
        case .characterSheet:
            // Drawn from the player's photo (the person in picture 1), or a member of a kind from words.
            // Without `leadingStyle` the style is left out here and `prompt(for:)` puts it last.
            let lead = leadingStyle ? style : ""
            if !p.references.isEmpty, let l = p.looks.first {
                return CharacterPhotoRules.sheetPrompt(name: l.name, look: grown(l.look), style: lead, facts: p.facts)
            }
            if let kind = p.kindName, let l = p.looks.first {
                let own = KindRules.ownLook(l.look, kindName: kind, kindLook: p.kindLook)
                return KindRules.memberSheetPrompt(look: AdultLooks.sheetLook(own, facts: p.facts ?? AdultLooks.facts(look: l.look)), kindName: kind, kindLook: p.kindLook, style: lead, mustShow: p.mustShow, facts: p.facts)
            }
            let who = p.looks.first.map { $0.look.isEmpty ? "a character" : grown($0.look) } ?? p.scene   // names get painted as labels
            return CharacterPhotoRules.styled(lead, "Full-figure reference painting of \(who). \(CharacterPhotoRules.sheetLayout(look: who, facts: p.facts))")
        case .placeSheet:
            let what = p.looks.first.map { $0.look.isEmpty ? $0.name : $0.look } ?? p.scene      // a place's name becomes a sign
            return "\(style). Reference painting of \(what). \(LookRules.placeSheetLayout)"
        case .scene:
            let pictured = Array(p.referenceLooks.prefix(p.references.count).prefix(3))
            let unpictured = p.looks.filter { l in !pictured.contains { $0.name == l.name } && !p.background.contains(l.name)
                && l.name != p.secondPass?.name }      // added in the second pass
            return SceneShotRules.prompt(style: style, shot: p.shot, scene: p.scene, pictured: pictured,
                                         pictureKeys: Array(p.referenceKeys.prefix(pictured.count)),
                                         unpictured: unpictured, placeName: p.placeName, crowds: p.crowds, bystanders: p.bystanders, fromView: p.fromView, trim: trim)
        }
    }
}

/// The ComfyUI HTTP API: upload pictures, queue a graph, wait for it, fetch the result.
struct ComfyClient {
    var baseURL: URL

    struct QwenModels { var unet, lora, clip, vae: String }

    /// What the PC says about itself, for Settings > Pictures on my PC > Your PC > Test connection.
    func systemStats() async throws -> String {
        var req = URLRequest(url: baseURL.appendingPathComponent("system_stats"))
        req.timeoutInterval = 10
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let stats = JSON.parse(data) else {
            throw ImageError(message: "The PC answered, but not like ComfyUI does.")
        }
        let version = stats["system"]?["comfyui_version"]?.stringValue.map { "ComfyUI \($0)" } ?? "ComfyUI"
        let gpu = stats["devices"]?.arrayValue?.first?["name"]?.stringValue
        return [version, gpu].compactMap { $0 }.joined(separator: " on ")
    }

    /// Finds the Qwen Image Edit model files on the PC by name.
    func qwenEditModels() async throws -> QwenModels {
        try await waitUntilReady()
        func pick(_ node: String, _ field: String, _ hint: String, _ label: String) async throws -> String {
            let names = try await choices(node, field)
            guard let found = names.first(where: { $0.lowercased().contains(hint.lowercased()) }) else {
                throw ImageError(message: "The PC is missing the \(label) (looked for a \(node) file with \"\(hint)\" in its name).")
            }
            return found
        }
        let unet = try await pick("UnetLoaderGGUF", "unet_name", "edit-2511", "Qwen Image Edit 2511 model")
        let lora = try await pick("LoraLoaderModelOnly", "lora_name", "Lightning-4steps", "Lightning 4-step LoRA")
        let clip = try await pick("CLIPLoader", "clip_name", "qwen_2.5_vl", "Qwen 2.5 VL text encoder")
        let vae = try await pick("VAELoader", "vae_name", "qwen_image_vae", "Qwen Image VAE")
        return QwenModels(unet: unet, lora: lora, clip: clip, vae: vae)
    }

    /// Waits up to a minute for ComfyUI to answer, since it may just be starting (the PC helper starts it
    /// on request). Throws a connection error if it never does, which the app treats as "PC not ready".
    func waitUntilReady(seconds: Int = 60) async throws {
        var req = URLRequest(url: baseURL.appendingPathComponent("system_stats"))
        req.timeoutInterval = 8
        let deadline = Date().addingTimeInterval(Double(seconds))
        while true {
            if let reply = try? await URLSession.shared.data(for: req),
               (reply.1 as? HTTPURLResponse)?.statusCode == 200, JSON.parse(reply.0)?["system"] != nil { return }
            if Date() >= deadline { throw URLError(.cannotConnectToHost) }
            try await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    private func choices(_ node: String, _ field: String) async throws -> [String] {
        var req = URLRequest(url: baseURL.appendingPathComponent("object_info/\(node)"))
        req.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: req)
        // Anything but a proper answer means ComfyUI isn't up yet (for example a proxy error while it starts).
        guard (response as? HTTPURLResponse)?.statusCode == 200, let all = JSON.parse(data), all.objectValue != nil else {
            throw URLError(.cannotConnectToHost)
        }
        guard let info = all[node] else {
            throw ImageError(message: "The PC's ComfyUI doesn't have the \(node) node. Is the ComfyUI-GGUF custom node installed?")
        }
        let spec = info["input"]?["required"]?[field]?.arrayValue?.first
        // Older ComfyUI lists the choices directly; newer versions wrap them as ["COMBO", {"options": [...]}].
        let list = spec?.arrayValue ?? info["input"]?["required"]?[field]?.arrayValue?.dropFirst().first?["options"]?.arrayValue ?? []
        return list.compactMap(\.stringValue)
    }

    func upload(_ image: CGImage) async throws -> String {
        let boundary = "AV-\(UUID().uuidString)"
        let name = "adventure-ref-\(UUID().uuidString.prefix(8)).png"
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"\(name)\"\r\nContent-Type: image/png\r\n\r\n".utf8))
        body.append(ImageFiles.png(image) ?? Data())
        body.append(Data("\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"overwrite\"\r\n\r\ntrue\r\n--\(boundary)--\r\n".utf8))
        var req = URLRequest(url: baseURL.appendingPathComponent("upload/image"))
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "content-type")
        req.httpBody = body
        let (data, _) = try await URLSession.shared.data(for: req)
        return JSON.parse(data)?["name"]?.stringValue ?? name
    }

    /// Queues a graph and waits for its picture. It keeps waiting while the PC still has the job queued or
    /// running (up to 30 minutes), and stops only if the PC no longer knows about it.
    func run(_ graph: JSON, onQueued: ((String) -> Void)? = nil) async throws -> CGImage {
        try await waitUntilReady()
        var req = URLRequest(url: baseURL.appendingPathComponent("prompt"))
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSON.encoder.encode(JSON.object(["prompt": graph, "client_id": .string(UUID().uuidString)]))
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let id = JSON.parse(data)?["prompt_id"]?.stringValue else {
            throw ImageError(message: "ComfyUI didn't accept the job: \(String(decoding: data, as: UTF8.self).prefix(300))")
        }
        onQueued?(id)
        return try await wait(for: id)
    }

    enum JobState { case done(CGImage), waiting, gone }

    /// A job the PC already has for a picture (queued, running or recently finished), by its file name prefix.
    /// Nil when there's none, or the PC can't be asked.
    func findJob(prefix: String) async -> String? {
        func savesAs(_ graph: JSON?) -> String? {
            graph?.objectValue?.values.first { $0["class_type"]?.stringValue == "SaveImage" }?["inputs"]?["filename_prefix"]?.stringValue
        }
        var queueReq = URLRequest(url: baseURL.appendingPathComponent("queue"))
        queueReq.timeoutInterval = 10
        if let reply = try? await URLSession.shared.data(for: queueReq), let queue = JSON.parse(reply.0) {
            // Each entry is [number, prompt_id, graph, ...].
            let entries = (queue["queue_running"]?.arrayValue ?? []) + (queue["queue_pending"]?.arrayValue ?? [])
            if let e = entries.first(where: { savesAs($0.arrayValue?.dropFirst(2).first) == prefix }) {
                return e.arrayValue?.dropFirst().first?.stringValue
            }
        }
        guard var c = URLComponents(url: baseURL.appendingPathComponent("history"), resolvingAgainstBaseURL: false) else { return nil }
        c.queryItems = [URLQueryItem(name: "max_items", value: "64")]
        guard let url = c.url else { return nil }
        var historyReq = URLRequest(url: url)
        historyReq.timeoutInterval = 10
        guard let reply = try? await URLSession.shared.data(for: historyReq), let jobs = JSON.parse(reply.0)?.objectValue else { return nil }
        return jobs.first { savesAs($0.value["prompt"]?.arrayValue?.dropFirst(2).first) == prefix }?.key
    }

    /// Where a job stands: finished (with its picture), still queued or running, or unknown to the PC
    /// (ComfyUI forgets finished jobs when it restarts).
    func check(_ id: String) async throws -> JobState {
        var req = URLRequest(url: baseURL.appendingPathComponent("history/\(id)"))
        req.timeoutInterval = 20
        let (h, _) = try await URLSession.shared.data(for: req)
        if let job = JSON.parse(h)?[id] {
            if job["status"]?["status_str"]?.stringValue == "error" {
                throw ImageError(message: "ComfyUI stopped with an error on the PC. Its console shows the details.")
            }
            if let image = try await firstImage(job) { return .done(image) }
            return .waiting
        }
        return try await isQueued(id) ? .waiting : .gone
    }

    func wait(for id: String) async throws -> CGImage {
        let started = Date()
        var unknown = 0, dropped = 0
        while Date().timeIntervalSince(started) < 1800 {
            try await Task.sleep(nanoseconds: 2_000_000_000)
            let state: JobState
            do {
                state = try await check(id)
                dropped = 0
            } catch let e as URLError where dropped < 15 && e.code != .cancelled {
                // A blip on the Wi-Fi or Tailscale isn't the end of the picture: keep asking for a while.
                dropped += 1
                continue
            }
            switch state {
            case .done(let image): return image
            case .waiting: unknown = 0
            case .gone:
                // Right after queueing, the job can be missing from both lists for a moment.
                unknown += 1
                if unknown >= 5 { throw ImageError(message: "The PC lost track of that picture (ComfyUI may have restarted).") }
            }
        }
        throw ImageError(message: "The PC took too long to finish the picture.")
    }

    /// Takes a job off the PC's queue, or stops it if it's being painted right now.
    func cancel(_ id: String) async {
        var del = URLRequest(url: baseURL.appendingPathComponent("queue"))
        del.httpMethod = "POST"
        del.timeoutInterval = 10
        del.setValue("application/json", forHTTPHeaderField: "content-type")
        del.httpBody = try? JSON.encoder.encode(JSON.object(["delete": .array([.string(id)])]))
        _ = try? await URLSession.shared.data(for: del)
        if (try? await isRunning(id)) == true {
            var stop = URLRequest(url: baseURL.appendingPathComponent("interrupt"))
            stop.httpMethod = "POST"
            stop.timeoutInterval = 10
            _ = try? await URLSession.shared.data(for: stop)
        }
    }

    private func isRunning(_ id: String) async throws -> Bool {
        let (q, _) = try await URLSession.shared.data(from: baseURL.appendingPathComponent("queue"))
        return (JSON.parse(q)?["queue_running"]?.arrayValue ?? []).contains { $0.arrayValue?.dropFirst().first?.stringValue == id }
    }

    private func isQueued(_ id: String) async throws -> Bool {
        var req = URLRequest(url: baseURL.appendingPathComponent("queue"))
        req.timeoutInterval = 20
        let (q, _) = try await URLSession.shared.data(for: req)
        guard let queue = JSON.parse(q) else { return false }
        // Each entry is [number, prompt_id, graph, ...].
        let entries = (queue["queue_running"]?.arrayValue ?? []) + (queue["queue_pending"]?.arrayValue ?? [])
        return entries.contains { $0.arrayValue?.dropFirst().first?.stringValue == id }
    }

    private func firstImage(_ job: JSON) async throws -> CGImage? {
        guard let outputs = job["outputs"]?.objectValue else { return nil }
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
        return nil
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

    static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func cgImage(from data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// A copy no bigger than `side` on its longer edge, decoded straight from the file's bytes.
    static func thumbnail(from data: Data, side: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: side,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary)
    }

    static func cgImage(at url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return cgImage(from: data)
    }

    /// A character sheet's front view (SheetCropRules), or the whole sheet when it can't be found.
    static func frontView(_ sheet: CGImage) -> CGImage {
        guard let pixels = rgba(sheet),
              let box = SheetCropRules.frontView(rgba: pixels, width: sheet.width, height: sheet.height),
              let front = sheet.cropping(to: CGRect(x: box.x, y: box.y, width: box.width, height: box.height)) else { return sheet }
        return front
    }

    /// The picture's pixels: 4 bytes each, rows top to bottom.
    static func rgba(_ image: CGImage) -> [UInt8]? {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drawn ? pixels : nil
    }
}
