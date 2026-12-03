import CoreGraphics
import Foundation
import HuggingFace
import MLX
import UIKit
import Vision

// Pictures painted on the iPhone itself with FLUX.2 klein 4B (Apache 2.0), run by MLX.
// The model downloads once (about 4.6 GB, from Settings > Pictures). Each picture borrows the memory the
// voices use: the voices unload, the picture paints in a few steps, and the voices load again the next time
// they speak. Story reading always comes first: if a voice needs to speak while a picture paints, the
// picture stops and starts again once the reading is done. Characters stay consistent because their
// reference sheets (drawn from their photos when they have one) go into every scene as reference pictures.

enum PhonePainterError: LocalizedError {
    case notDownloaded
    case damaged(String)
    case noMemory(free: Int, need: Int)
    /// A voice needed the memory, or the app left the screen. The picture is tried again later.
    case paused

    var errorDescription: String? {
        switch self {
        case .notDownloaded:
            return "The iPhone picture model isn't downloaded yet. Download it in Settings > Pictures (about 4.6 GB, use Wi-Fi)."
        case .damaged(let why):
            return "The iPhone picture model files look damaged (\(why)). Delete it in Settings > Pictures and download it again."
        case .noMemory(let free, let need):
            return "Not enough memory to paint on the iPhone right now (\(free) MB free, about \(need) MB needed). Close other apps and try Paint again."
        case .paused:
            return "The picture was paused so the story could be read."
        }
    }
}

/// Downloading, finding and deleting the picture model.
@MainActor
final class PictureModel: ObservableObject {
    static let shared = PictureModel()

    /// 4-bit FLUX.2 klein 4B in mflux's layout, Apache 2.0 like the original.
    nonisolated static let repo = "Runpod/FLUX.2-klein-4B-mflux-4bit"
    nonisolated static let downloadLabel = "about 4.6 GB"
    nonisolated private static let folderKey = "picture.dir.\(repo)"
    /// Every file the painter reads, by folder.
    nonisolated static let requiredFiles = [
        "tokenizer/tokenizer.json",
        "text_encoder/model.safetensors.index.json", "transformer/model.safetensors.index.json", "vae/model.safetensors.index.json",
    ]

    @Published private(set) var progress: Double?
    @Published private(set) var downloaded = PictureModel.folder != nil
    @Published var problem: String?
    private var task: Task<Void, Never>?

    /// The downloaded snapshot, if all its files are there.
    nonisolated static var folder: URL? {
        guard let path = UserDefaults.standard.string(forKey: folderKey) else { return nil }
        let dir = ModelStorage.resolve(path)
        let fm = FileManager.default
        for file in requiredFiles where !fm.fileExists(atPath: dir.appendingPathComponent(file).resolvingSymlinksInPath().path) {
            return nil
        }
        return dir
    }

    func refresh() { downloaded = Self.folder != nil }

    /// Starts the download (or finishes one that stopped). Pictures and the story carry on meanwhile.
    /// On mobile data it waits for Wi-Fi unless `overMobile` (the player said yes) or Settings allows it.
    func download(overMobile: Bool = false) {
        guard task == nil else { return }
        guard overMobile || DataSaver.mayDownloadBig else {
            problem = "Waiting for Wi-Fi: the picture model is \(Self.downloadLabel). Tap Download to use mobile data anyway."
            return
        }
        problem = nil
        progress = 0
        task = Task {
            defer { task = nil; progress = nil; refresh() }
            do {
                guard let id = Repo.ID(rawValue: Self.repo) else { return }
                let dir = try await HubClient(cache: .default).downloadSnapshot(
                    of: id, kind: .model, revision: "main", matching: ["*.safetensors", "*.json", "*.jinja"],
                    progressHandler: { p in PictureModel.shared.progress = p.fractionCompleted })
                UserDefaults.standard.set(ModelStorage.storedPath(dir), forKey: Self.folderKey)
                ModelStorage.remember(Self.repo, dir: dir)       // listed under Downloaded models, with Delete
                if Self.folder == nil { problem = "The download finished without every file. Tap Download again to finish it." }
            } catch is CancellationError {
            } catch {
                problem = "The download stopped: \(error.localizedDescription) Tap Download again to carry on."
            }
        }
    }

    func cancelDownload() { task?.cancel() }

    /// Deletes the model from the phone.
    func delete() {
        if let dir = Self.folder {
            ModelStorage.forget(Self.repo, dir: dir)
        }
        UserDefaults.standard.removeObject(forKey: Self.folderKey)
        refresh()
    }
}

/// The automatic picture engine that runs on the iPhone.
struct PhonePainter: ImageBackend {
    var name: String { "iPhone" }

    /// Distilled for four steps. Character sheets take a few more: every later picture copies its faces from
    /// the sheet, and a sheet is painted once. Sizes are multiples of 16; reference pictures are kept small so three fit.
    static let steps = 4
    static let sheetSteps = 6
    static let sceneSize = (width: 1024, height: 576)
    static let placeSheetSize = (width: 1024, height: 688)   // wide: an establishing view and a detail view
    static let referencePixels = 512 * 512
    /// Weights read at once (the larger of text encoder and transformer) plus room for the picture.
    static let memoryNeededMB = 3200

    /// Smaller pictures, with fewer and smaller reference pictures and no face touch-up. Never chosen by the
    /// app: only the player turns it on, in Settings > Pictures, after a warning that pictures get worse.
    static let smallerKey = "picture.smaller"
    static var paintsSmaller: Bool { UserDefaults.standard.bool(forKey: smallerKey) }
    /// Set while a picture paints. Still set at the next picture means the app was closed mid-picture; after
    /// two in a row, Settings > Pictures says so and offers smaller pictures. Quality never drops by itself.
    private static let paintingKey = "picture.painting"
    static let interruptedKey = "picture.interrupted"
    static var keepsGettingInterrupted: Bool { UserDefaults.standard.integer(forKey: interruptedKey) >= 2 }

    typealias Pixels = (pixels: [Float], width: Int, height: Int)

    func generate(_ p: ImagePrompt) async throws -> CGImage {
        guard let folder = PictureModel.folder else { throw PhonePainterError.notDownloaded }
        let d = UserDefaults.standard
        d.removeObject(forKey: "picture.small")      // the old automatic low-memory mode, gone
        if d.bool(forKey: Self.paintingKey) { d.set(d.integer(forKey: Self.interruptedKey) + 1, forKey: Self.interruptedKey) }
        let small = Self.paintsSmaller
        let refs = p.references.prefix(small ? 2 : 3)
            .compactMap { Self.pixels($0, maxPixels: small ? 384 * 384 : Self.referencePixels) }
        let seed = UInt64(truncatingIfNeeded: p.seed == 0 ? Int.random(in: 1..<2_000_000_000) : p.seed)

        await TTSHost.shared.lendMemory()
        defer { Task { await TTSHost.shared.takeMemoryBack() } }
        if TTSHost.voiceIsWaiting || TTSHost.isPaused { throw PhonePainterError.paused }
        let free = TTSHost.availableMemoryMB()
        guard free >= Self.memoryNeededMB else { throw PhonePainterError.noMemory(free: free, need: Self.memoryNeededMB) }

        d.set(true, forKey: Self.paintingKey)
        defer { d.removeObject(forKey: Self.paintingKey) }
        let touchUp = !small && Self.touchesUpFaces && p.kind != .face     // a face fills the whole picture already
        let style = p.style.isEmpty ? ImagePrompt.defaultStyle : p.style
        let job: Task<CGImage, Error>
        if p.kind == .characterSheet {
            let plan = Self.sheetPlan(p, style: style, small: small)
            job = Task.detached(priority: .userInitiated) {
                defer { Memory.clearCache() }
                return try Self.paintSheet(plan, references: refs, folder: folder, seed: seed, touchUp: touchUp)
            }
        } else {
            let prompt = QwenEditBackend.prompt(for: p)     // the same wording as the PC: "the Captain from picture 1"
            let size = Self.size(for: p.kind, small: small)
            let steps = p.kind == .placeSheet && !small ? Self.sheetSteps : Self.steps
            let faceLimit = p.kind == .scene ? FaceTouchUp.maxFaces : FaceTouchUp.maxSheetFaces
            job = Task.detached(priority: .userInitiated) {
                defer { Memory.clearCache() }
                let image = try Self.paint(prompt: prompt, folder: folder, width: size.width, height: size.height, references: refs, seed: seed, steps: steps)
                return touchUp ? try Self.touchUpFaces(image, style: style, folder: folder, seed: seed, limit: faceLimit) : image
            }
        }
        let image = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
        d.removeObject(forKey: Self.interruptedKey)
        return image
    }

    private static func size(for kind: ImagePrompt.Kind, small: Bool) -> (width: Int, height: Int) {
        switch kind {
        case .face: return (ReactionFaceRules.paintSide, ReactionFaceRules.paintSide)
        case .scene: return small ? (768, 432) : sceneSize
        default: return small ? (768, 512) : placeSheetSize
        }
    }

    // MARK: Character sheets

    /// The prompts for a character sheet, one per view, front first.
    struct SheetPlan: Sendable {
        var prompts: [String]
        var panel: (width: Int, height: Int)
        var steps: Int
        var style: String
    }

    private static func sheetPlan(_ p: ImagePrompt, style: String, small: Bool) -> SheetPlan {
        let name = p.looks.first?.name ?? "the character"
        let look = p.looks.first?.look ?? p.scene
        let reference: SheetViewRules.Reference = p.references.isEmpty ? .none : (p.fromEarlierSheet ? .earlierSheet : .photo)
        var prompts = [SheetViewRules.frontPrompt(name: name, look: look, style: style, reference: reference)]
        for view in SheetViewRules.View.allCases.dropFirst() {
            prompts.append(SheetViewRules.viewPrompt(view, name: name, look: look, style: style))
        }
        return SheetPlan(prompts: prompts, panel: small ? SheetViewRules.smallerPanel : SheetViewRules.panel,
                         steps: small ? steps : sheetSteps, style: style)
    }

    /// Paints the front from the photo or earlier sheet (if any), then each other view from the front, so the
    /// face is the same in all three, and puts them side by side.
    private static func paintSheet(_ plan: SheetPlan, references: [Pixels], folder: URL, seed: UInt64, touchUp: Bool) throws -> CGImage {
        var panels: [CGImage] = []
        var frontRef: Pixels?
        for (i, prompt) in plan.prompts.enumerated() {
            let refs = i == 0 ? Array(references.prefix(1)) : (frontRef.map { [$0] } ?? [])
            var panel = try paint(prompt: prompt, folder: folder, width: plan.panel.width, height: plan.panel.height,
                                  references: refs, seed: seed &+ UInt64(i), steps: plan.steps)
            if touchUp { panel = try touchUpFaces(panel, style: plan.style, folder: folder, seed: seed &+ UInt64(i), limit: 1) }
            if i == 0 { frontRef = pixels(panel, maxPixels: referencePixels) }
            panels.append(panel)
            Memory.clearCache()
        }
        guard let sheet = stitch(panels, panel: plan.panel) else { throw PhonePainterError.damaged("the sheet couldn't be put together") }
        return sheet
    }

    /// The views side by side, left to right.
    private static func stitch(_ panels: [CGImage], panel: (width: Int, height: Int)) -> CGImage? {
        let size = SheetViewRules.sheetSize(panel: panel)
        guard let ctx = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        for (i, image) in panels.enumerated() {
            guard let view = SheetViewRules.View(rawValue: i) else { break }
            let x = SheetViewRules.offset(of: view, panel: panel)
            ctx.draw(image, in: CGRect(x: x, y: 0, width: panel.width, height: panel.height))
        }
        return ctx.makeImage()
    }

    // MARK: Faces

    /// Whether faces in pictures and sheets are painted again larger afterwards (Settings > Pictures; on unless turned off).
    static let touchUpKey = "picture.faceTouchUp"
    static var touchesUpFaces: Bool { UserDefaults.standard.object(forKey: touchUpKey) as? Bool ?? true }

    /// Finds the faces in a finished picture and paints each small one again at 512 x 512 from its own cut-out,
    /// then blends it back with a soft edge (see FaceTouchUp). If the touch-up can't finish (a voice needs the
    /// memory, or something goes wrong), the picture is kept as it was painted.
    private static func touchUpFaces(_ image: CGImage, style: String, folder: URL, seed: UInt64, limit: Int) throws -> CGImage {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let faces = (request.results ?? []).map(\.boundingBox)
        var result = image
        for (i, square) in FaceTouchUp.regions(faces: faces, width: image.width, height: image.height, limit: limit).enumerated() {
            if Task.isCancelled { throw CancellationError() }
            guard let crop = image.cropping(to: square),
                  let big = resized(crop, side: FaceTouchUp.patchSize),
                  let reference = pixels(big, maxPixels: FaceTouchUp.patchSize * FaceTouchUp.patchSize) else { continue }
            do {
                let patch = try paint(prompt: FaceTouchUp.prompt(style: style), folder: folder,
                                      width: FaceTouchUp.patchSize, height: FaceTouchUp.patchSize,
                                      references: [reference], seed: seed &+ UInt64(i + 1))
                result = blend(patch, into: result, at: square) ?? result
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                return result               // paused for a voice, or failed: keep what's done
            }
            Memory.clearCache()
        }
        return result
    }

    /// A picture scaled to a square of `side` pixels.
    private static func resized(_ image: CGImage, side: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return ctx.makeImage()
    }

    /// Puts a repainted face back over `square` (pixels from the top-left), fading out towards its edge.
    private static func blend(_ patch: CGImage, into image: CGImage, at square: CGRect) -> CGImage? {
        let w = image.width, h = image.height
        let side = Int(square.width)
        guard side > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let maskCtx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let gradient = CGGradient(colorSpace: CGColorSpaceCreateDeviceGray(),
                                        colorComponents: [1, 1, 1, 1, 0, 1], locations: [0, 0.55, 1], count: 3)
        else { return nil }
        // White in the middle (the new face), fading to black (the old picture) at the square's edge.
        maskCtx.setFillColor(gray: 0, alpha: 1)
        maskCtx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let centre = CGPoint(x: Double(side) / 2, y: Double(side) / 2)
        maskCtx.drawRadialGradient(gradient, startCenter: centre, startRadius: 0, endCenter: centre,
                                   endRadius: Double(side) / 2, options: [])
        guard let mask = maskCtx.makeImage() else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // The context's origin is bottom-left; the square's is top-left.
        let target = CGRect(x: square.minX, y: CGFloat(h) - square.maxY, width: square.width, height: square.height)
        ctx.saveGState()
        ctx.clip(to: target, mask: mask)
        ctx.interpolationQuality = .high
        ctx.draw(patch, in: target)
        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// Stops between steps when a voice is waiting, the app left the screen, or the picture was cancelled.
    private static func checkpoint() throws {
        if Task.isCancelled { throw CancellationError() }
        if TTSHost.voiceIsWaiting || TTSHost.isPaused { throw PhonePainterError.paused }
    }

    /// The whole picture, one model part in memory at a time.
    private static func paint(prompt: String, folder: URL, width: Int, height: Int,
                              references: [(pixels: [Float], width: Int, height: Int)], seed: UInt64,
                              steps: Int = PhonePainter.steps) throws -> CGImage {
        let previous = Memory.cacheLimit
        Memory.cacheLimit = 64 * 1_048_576
        defer { Memory.cacheLimit = previous }

        // 1. The prompt, then the text encoder is let go.
        let embeds = try withError { () throws -> MLXArray in
            let tokens = try KleinTokenizer(folder: folder.appendingPathComponent("tokenizer")).tokenize(prompt)
            let encoder = try KleinTextEncoder.load(folder.appendingPathComponent("text_encoder"))
            let e = encoder.encode(ids: tokens.ids, mask: tokens.mask)
            eval(e)
            return e
        }
        Memory.clearCache()
        try checkpoint()

        // 2. Reference pictures, each at its own place in time (10, 20, 30).
        let vae = try withError { () throws -> KleinVAE in try KleinVAE.load(folder.appendingPathComponent("vae")) }
        var refTokens: [MLXArray] = [], refIDs: [MLXArray] = []
        for (i, r) in references.enumerated() {
            let image = MLXArray(r.pixels).reshaped(1, r.height, r.width, 3).transposed(0, 3, 1, 2)
            let tokens = try withError { () -> MLXArray in
                let t = vae.encodeReference(image * 2 - 1)
                eval(t)
                return t
            }
            refTokens.append(tokens)
            refIDs.append(KleinLatents.positions(height: r.height / 16, width: r.width / 16, t: 10 + 10 * i))
            Memory.clearCache()
            try checkpoint()
        }

        // 3. Denoise from seeded noise, looking at the references.
        let (gh, gw) = (height / 16, width / 16)
        let noise = MLXRandom.normal([1, 128, gh, gw], key: MLXRandom.key(seed)).asType(.bfloat16)
        var latents = KleinLatents.pack(noise)
        let outputCount = gh * gw
        let ids = concatenated([KleinLatents.positions(height: gh, width: gw, t: 0)] + refIDs, axis: 0)
        let textIDs = KleinLatents.textPositions(embeds.dim(1))
        let refs = refTokens.isEmpty ? nil : concatenated(refTokens, axis: 1).asType(.bfloat16)
        let schedule = KleinSchedule(steps: steps, imageTokens: outputCount)
        do {
            let transformer = try withError { () throws -> KleinTransformer in try KleinTransformer.load(folder.appendingPathComponent("transformer")) }
            try checkpoint()
            for step in 0..<steps {
                latents = try withError { () -> MLXArray in
                    let input = refs.map { concatenated([latents, $0], axis: 1) } ?? latents
                    let predicted = transformer.predict(latents: input, ids: ids, prompt: embeds, textIDs: textIDs,
                                                        timestep: schedule.timesteps[step])[0..., 0 ..< outputCount]
                    let dt = schedule.sigmas[step + 1] - schedule.sigmas[step]
                    let next = latents + MLXArray(dt).asType(latents.dtype) * predicted.asType(latents.dtype)
                    eval(next)
                    return next
                }
                try checkpoint()
            }
        }
        Memory.clearCache()

        // 4. Back to pixels.
        let rgb = try withError { () -> MLXArray in
            let decoded = vae.decode(KleinLatents.unpack(latents, height: gh, width: gw))
            let pixels = ((clip(decoded.asType(.float32), min: Float(-1), max: Float(1)) + 1) * 127.5).round().asType(.uint8)
                .transposed(0, 2, 3, 1).reshaped(height, width, 3)
            eval(pixels)
            return pixels
        }
        guard let image = cgImage(rgb.asArray(UInt8.self), width: width, height: height) else {
            throw PhonePainterError.damaged("the picture couldn't be made from the model's output")
        }
        return image
    }

    // MARK: Pixels

    /// A reference picture as RGB floats in 0...1, scaled to at most `maxPixels` with sides that are multiples of 16.
    static func pixels(_ image: CGImage, maxPixels: Int) -> (pixels: [Float], width: Int, height: Int)? {
        let area = Double(image.width * image.height)
        let scale = min(1, (Double(maxPixels) / max(area, 1)).squareRoot())
        let w = max(16, Int(Double(image.width) * scale) / 16 * 16)
        let h = max(16, Int(Double(image.height) * scale) / 16 * 16)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var out = [Float](repeating: 0, count: w * h * 3)
        for i in 0..<(w * h) {
            out[i * 3] = Float(bytes[i * 4]) / 255
            out[i * 3 + 1] = Float(bytes[i * 4 + 1]) / 255
            out[i * 3 + 2] = Float(bytes[i * 4 + 2]) / 255
        }
        return (out, w, h)
    }

    static func cgImage(_ rgb: [UInt8], width: Int, height: Int) -> CGImage? {
        guard rgb.count == width * height * 3, let provider = CGDataProvider(data: Data(rgb) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: width * 3,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
