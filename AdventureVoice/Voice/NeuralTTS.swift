import AVFoundation
import UIKit
import Foundation
import os
import MLX
import MLXAudioCore
import MLXAudioTTS
import HuggingFace

/// Download progress of each neural voice model, for progress bars (0...1, nil when not downloading).
@MainActor
final class VoiceDownloads: ObservableObject {
    static let shared = VoiceDownloads()
    @Published var progress: [TTSEngine: Double] = [:]
}

/// Loads and runs the on-device neural voices (Kokoro and Qwen3-TTS via mlx-audio-swift).
/// Models download from Hugging Face inside the app the first time they're used; nothing is bundled.
///
/// Even with the increased memory limit, the bigger models come close to what iOS allows, so this host is defensive:
/// - it checks the memory iOS says the app can still use before loading a model,
/// - it never starts loading while the app is off screen (iOS closes apps that use the GPU in the background),
/// - it leaves a marker only while a model is actually loading on screen, so if iOS closes the app then, the
///   next launch counts it, and two in a row turn that engine off instead of crashing again,
/// - any failure returns nil and the caller skips that line silently (its text stays on screen); a line is
///   never read in another voice.
actor TTSHost {
    static let shared = TTSHost()

    struct Audio: Sendable { var samples: [Float]; var sampleRate: Int }

    enum State: Equatable { case notLoaded, loading, ready, failed(String) }

    /// Roughly how much free memory each engine needs to load and run safely.
    static let memoryNeededMB: [TTSEngine: Int] = [.kokoro: 700, .qwen3: 2600, .custom: 2600, .design: 2800]   // first guess; replaced by the real file sizes once downloaded

    private var models: [String: SpeechGenerationModel] = [:]     // by model repo
    private(set) var states: [TTSEngine: State] = [:]
    private var loadTasks: [String: Task<ModelBox, Error>] = [:]

    /// Lets a loaded model cross into the load task's result. Only this actor ever uses the model.
    final class ModelBox: @unchecked Sendable {
        let model: SpeechGenerationModel
        init(_ m: SpeechGenerationModel) { model = m }
    }

    private static let loadingMarker = "tts.loadingEngine"

    // MARK: Pausing

    /// iOS doesn't let apps use the GPU once they leave the screen, and work already running can get the app
    /// killed, so generation stops between chunks while the app isn't active and no model starts loading
    /// (the line is skipped).
    private static let inactive = OSAllocatedUnfairLock(initialState: false)
    nonisolated static var isPaused: Bool { inactive.withLock { $0 } }

    /// Generation stops between chunks when its line was cancelled (the narrator stopped) or the app left the screen.
    nonisolated static func shouldStop() -> Bool { Task.isCancelled || isPaused }

    /// Call once at launch.
    @MainActor private static var watching = false
    @MainActor static func watchAppState() {
        guard !watching else { return }
        watching = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            inactive.withLock { $0 = true }
            // A load still running as the app leaves the screen may be closed by iOS for that alone,
            // which says nothing about whether the model fits, so it isn't counted against the engine.
            UserDefaults.standard.removeObject(forKey: loadingMarker)
        }
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            inactive.withLock { $0 = false }
        }
    }
    private static func crashedKey(_ e: TTSEngine) -> String { "tts.crashed.\(e.rawValue)" }

    // MARK: Crash marker (checked once at launch)

    private static func strikesKey(_ e: TTSEngine) -> String { "tts.strikes.\(e.rawValue)" }
    private static let buildKey = "tts.lastBuild"

    /// Call at app launch. If the app died while loading or first using a model last time, count a strike
    /// against that engine; two in a row switch it off. A new build of the app clears old strikes, since an
    /// earlier crash may have had another cause that the update fixed.
    // MARK: Step tracker (shows where a crash happened)

    private static let stepKey = "tts.step"
    static let lastCrashStepKey = "tts.lastCrashStep"

    /// Records what the voice engine is doing right now, with free memory, so a crash can be traced.
    /// `onGPU`: the model is working on screen (speaking), so iOS closing the app now counts against the engine
    /// like a crash while loading does.
    nonisolated static func step(_ e: TTSEngine, _ what: String, onGPU: Bool = false) {
        let name = e.displayName
        UserDefaults.standard.set("\(name): \(what) (\(availableMemoryMB()) MB free)", forKey: stepKey)
        if onGPU { UserDefaults.standard.set(e.rawValue, forKey: loadingMarker) }
    }

    nonisolated static func stepDone() {
        UserDefaults.standard.removeObject(forKey: stepKey)
        UserDefaults.standard.removeObject(forKey: loadingMarker)
    }

    /// The step the app was on when it last closed unexpectedly, if any.
    nonisolated static var lastCrashStep: String? { UserDefaults.standard.string(forKey: lastCrashStepKey) }

    nonisolated static func checkLastLaunch() -> String? {
        let d = UserDefaults.standard
        if let s = d.string(forKey: stepKey) {
            d.set(s, forKey: lastCrashStepKey)
            d.removeObject(forKey: stepKey)
        }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        if d.string(forKey: buildKey) != build {
            d.set(build, forKey: buildKey)
            for e in TTSEngine.allCases { d.removeObject(forKey: crashedKey(e)); d.removeObject(forKey: strikesKey(e)) }
        }
        guard let raw = d.string(forKey: loadingMarker), let engine = TTSEngine(rawValue: raw) else { return nil }
        d.removeObject(forKey: loadingMarker)
        let name = engine.displayName
        let strikes = d.integer(forKey: strikesKey(engine)) + 1
        d.set(strikes, forKey: strikesKey(engine))
        if strikes < 2 {
            return "The app closed while loading the \(name) voice. It will try once more; if it happens again, \(name) is switched off and its lines are skipped (the text still shows)."
        }
        d.set(true, forKey: crashedKey(engine))
        return "The app closed twice while loading the \(name) voice, most likely because it needed more memory than iOS allowed. That engine is switched off and its lines are skipped (the text still shows). You can turn it back on from its warning in the voice settings."
    }

    /// A model that loaded fits, so its strikes are cleared.
    nonisolated static func clearStrikes(_ e: TTSEngine) {
        UserDefaults.standard.removeObject(forKey: strikesKey(e))
    }

    nonisolated static func isDisabled(_ e: TTSEngine) -> Bool {
        UserDefaults.standard.bool(forKey: crashedKey(e))
    }

    nonisolated static func reenable(_ e: TTSEngine) {
        UserDefaults.standard.removeObject(forKey: crashedKey(e))
        UserDefaults.standard.removeObject(forKey: strikesKey(e))
    }

    /// Qwen3 samples each line afresh, and its default temperature (0.9) lets the voice drift from one
    /// sentence to the next. Lines without a mood (the narrator, and calm dialogue) use a cooler setting so
    /// the voice stays put; lines with a mood keep a little more freedom for expression.
    /// `characters` caps how long the line's audio may run, so a generation that loses its way stops.
    nonisolated static func steadiness(for model: SpeechGenerationModel, engine: TTSEngine, hasMood: Bool,
                                       characters: Int? = nil) -> GenerateParameters? {
        guard engine == .qwen3 || engine == .custom else { return nil }
        var p = model.defaultGenerationParameters
        p.temperature = hasMood ? 0.75 : 0.6
        p.topK = 50
        if let characters {
            let cap = NarrationRules.maxCodecTokens(characters: characters)
            p.maxTokens = min(p.maxTokens ?? cap, cap)
        }
        return p
    }

    /// Whether this model has loaded on this phone before, so it's in the download cache.
    /// The flag alone isn't trusted: iOS can clear caches, and a model can be deleted, so its files must be there too.
    nonisolated static func wasDownloaded(_ repo: String) -> Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: "tts.downloaded.\(repo)") else { return false }
        guard let path = d.string(forKey: "tts.dir.\(repo)") else { return false }
        if ModelStorage.hasWeights(ModelStorage.resolve(path)) { return true }
        d.removeObject(forKey: "tts.downloaded.\(repo)")
        d.removeObject(forKey: "tts.dir.\(repo)")
        return false
    }

    nonisolated static func availableMemoryMB() -> Int {
        Int(os_proc_available_memory() / 1_048_576)
    }

    // MARK: Loading

    func state(_ e: TTSEngine) -> State { states[e] ?? .notLoaded }

    func isReady(_ e: TTSEngine, repo: String) -> Bool { models[repo] != nil }

    /// Loads (downloading first if needed). Throws with a readable reason instead of risking a crash.
    /// Only call while holding the model gate.
    @discardableResult
    /// `evict` lets a voice preview free other models to make room. The story never evicts, so
    /// Kokoro narration and Qwen3 dialogue stay loaded side by side when both fit; when they don't,
    /// the lines of the one that doesn't fit are skipped instead of the two swapping every line.
    private func load(_ e: TTSEngine, repo: String, evict: Bool = false) async throws -> SpeechGenerationModel {
        if let m = models[repo] { return m }
        if let task = loadTasks[repo] { return try await task.value.model }
        guard !Self.isDisabled(e) else {
            throw ImageError(message: "This voice engine was switched off after the app ran out of memory.")
        }
        guard !Self.isPaused else { throw ImageError(message: "Voices load only while the app is on screen.") }
        if !cacheLimitSet {
            Memory.cacheLimit = 64 * 1_048_576      // keep MLX's buffer cache small on a phone
            cacheLimitSet = true
        }
        let need = Self.memoryNeededMB[e] ?? 1000
        var free = Self.availableMemoryMB()
        if free < need && !models.isEmpty && evict {
            // Previewing another engine: drop the loaded model first, so two never overfill memory.
            unloadAll()
            free = Self.availableMemoryMB()
        }
        guard free >= need else {
            states[e] = .failed("Not enough memory: iOS allows the app about \(free) MB more, and this voice needs about \(need) MB.")
            throw ImageError(message: "Not enough memory for this voice (\(free) MB free, about \(need) MB needed).")
        }
        states[e] = .loading
        let canEvict = evict
        let task = Task<ModelBox, Error> {
            Self.step(e, "downloading")
            let dir = try await Self.download(e, repo: repo)
            Self.step(e, "checking the downloaded files")
            // Check the files and the real memory need before loading, so a bad download or a model
            // that won't fit gives a readable message instead of closing the app.
            let realNeed = try Self.validate(e, dir: dir)
            if Self.availableMemoryMB() < realNeed && canEvict { await self.dropOthers(keeping: repo) }
            let freeNow = Self.availableMemoryMB()
            guard freeNow >= realNeed else {
                throw ImageError(message: "Not enough memory for this voice: it needs about \(realNeed) MB and iOS allows the app about \(freeNow) MB more right now."
                    + (canEvict ? "" : " Use one engine for both narrator and characters."))
            }
            // The download may have taken a while: still on screen? Loading off screen gets the app closed.
            guard !Self.isPaused else { throw ImageError(message: "Voices load only while the app is on screen.") }
            // Only the load itself counts as a possible out-of-memory crash, not the download.
            Self.step(e, "loading the model into memory", onGPU: true)
            let m: SpeechGenerationModel
            do {
                // MLX's default error handler closes the app on any error (a damaged download, or Metal running
                // out of memory). withError turns those into thrown errors so the app can recover.
                m = try await withError { try await TTS.loadModel(modelRepo: repo) }
            } catch {
                Self.stepDone()
                throw Self.loadFailed(e, repo: repo, dir: dir, error: error)
            }
            // Loaded: it fits. Nothing after this counts as a crash while loading (an app iOS later closes in
            // the background, or one swiped away, isn't a sign the model doesn't fit).
            Self.clearStrikes(e)
            Self.stepDone()
            return ModelBox(m)
        }
        loadTasks[repo] = task
        defer { loadTasks[repo] = nil }
        do {
            let model = try await task.value.model
            models[repo] = model
            UserDefaults.standard.set(true, forKey: "tts.downloaded.\(repo)")
            states[e] = .ready
            return model
        } catch {
            UserDefaults.standard.removeObject(forKey: Self.loadingMarker)
            states[e] = .failed(error.localizedDescription)
            throw error
        }
    }

    /// Fetches the model files into the same cache the loader reads, reporting progress for the UI.
    /// Any files the loader needs beyond these it fetches itself (quickly, without progress).
    private static func download(_ e: TTSEngine, repo: String) async throws -> URL {
        guard let id = Repo.ID(rawValue: repo) else {
            throw ImageError(message: "\"\(repo)\" isn't a valid Hugging Face model name.")
        }
        await MainActor.run { VoiceDownloads.shared.progress[e] = 0 }
        defer { Task { @MainActor in VoiceDownloads.shared.progress[e] = nil } }
        let dir = try await ModelUtils.resolveOrDownloadModel(
            client: HubClient(cache: .default), cache: .default, repoID: id, requiredExtension: "safetensors",
            progressHandler: { p in VoiceDownloads.shared.progress[e] = p.fractionCompleted }
        )
        ModelStorage.remember(repo, dir: dir)
        return dir
    }

    /// Downloads a model without loading it, so it's there when it's needed.
    static func fetch(_ e: TTSEngine, repo: String) async throws {
        guard !wasDownloaded(repo) else { return }
        let dir = try await download(e, repo: repo)
        _ = try validate(e, dir: dir)
        UserDefaults.standard.set(true, forKey: "tts.downloaded.\(repo)")
    }

    private func dropOthers(keeping repo: String) {
        guard models.keys.contains(where: { $0 != repo }) else { return }
        unloadAll()
    }

    /// A model that failed to load. Out of memory: the files are fine, so they stay. Anything else is most likely
    /// a damaged download, so it's deleted; the narrator's retry downloads it fresh and waits for it.
    nonisolated static func loadFailed(_ e: TTSEngine, repo: String, dir: URL, error: Error) -> ImageError {
        let text = "\(error)".lowercased()
        if text.contains("memory") || text.contains("alloc") {
            return ImageError(message: "Not enough memory to load the \(e.displayName) voice right now. Its lines are skipped until it fits.")
        }
        ModelStorage.forget(repo, dir: dir)
        return ImageError(message: "The \(e.displayName) voice files were damaged, so they were cleared and are downloading again.")
    }

    /// Checks a downloaded model folder has everything the loader needs (mlx-audio-swift 0.2.1 crashes
    /// rather than throwing on some missing pieces) and returns how much memory it needs, in MB.
    /// A folder with missing or empty pieces is deleted so the next try downloads it again.
    nonisolated static func validate(_ e: TTSEngine, dir: URL) throws -> Int {
        let fm = FileManager.default
        func size(_ url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        func weights(in folder: URL) -> Int {
            let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return files.filter { $0.pathExtension == "safetensors" }.map(size).reduce(0, +)
        }
        func broken(_ why: String) -> ImageError {
            try? fm.removeItem(at: dir)
            return ImageError(message: "The voice download was incomplete (\(why)). It has been cleared; try again on Wi-Fi.")
        }
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("config.json")),
              let config = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw broken("config.json is missing or damaged")
        }
        var bytes = weights(in: dir)
        guard bytes > 0 else { throw broken("no model weights") }

        let qwenTypes: [TTSEngine: (type: String, name: String)] = [
            .qwen3: ("custom_voice", "CustomVoice"), .custom: ("base", "Base"), .design: ("voice_design", "VoiceDesign"),
        ]
        if let want = qwenTypes[e] {
            if let type = config["tts_model_type"] as? String, type != want.type {
                throw ImageError(message: "This Qwen3-TTS model is a \"\(type)\" model. \(e.displayName) needs a \(want.name) model (its name has \(want.name) in it).")
            }
            guard config["talker_config"] != nil else { throw broken("config.json has no talker settings") }
            let hasFastTokenizer = fm.fileExists(atPath: dir.appendingPathComponent("tokenizer.json").path)
            let hasSlowTokenizer = size(dir.appendingPathComponent("vocab.json")) > 0
                && size(dir.appendingPathComponent("merges.txt")) > 0
            guard hasFastTokenizer || hasSlowTokenizer else { throw broken("the text tokenizer files are missing") }
            let speech = dir.appendingPathComponent("speech_tokenizer", isDirectory: true)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: speech.path, isDirectory: &isDir), isDir.boolValue,
                  fm.fileExists(atPath: speech.appendingPathComponent("config.json").path) else {
                throw broken("the speech_tokenizer folder is missing")
            }
            let speechBytes = weights(in: speech)
            guard speechBytes > 0 else { throw broken("the speech_tokenizer weights are missing") }
            bytes += speechBytes
        }
        // Weights, plus room for the text tokenizer, generation and audio decoding.
        let weightsMB = bytes / 1_048_576
        return weightsMB + (qwenTypes[e] != nil ? 600 : 300)
    }

    /// Loads a model without handing it out (for callers outside this actor).
    func prepare(_ e: TTSEngine, repo: String, evict: Bool = false) async throws {
        // A voice already loaded isn't counted again in the anonymous stats; one that loads (or fails to) is.
        let started = Date(), loaded = models[repo] != nil
        do {
            // Download first, outside the gate, so lines from models already loaded keep playing meanwhile.
            if models[repo] == nil, !Self.wasDownloaded(repo), !Self.isDisabled(e) {
                _ = try await Self.download(e, repo: repo)
            }
            await acquireModel()
            defer { releaseModel() }
            loadingNow = true
            defer { loadingNow = false }
            _ = try await load(e, repo: repo, evict: evict)
            if !loaded { PhoneStats.telemetry.record(.voice(engine: e, readySeconds: Date().timeIntervalSince(started), outcome: .ok)) }
        } catch {
            PhoneStats.telemetry.record(.voice(engine: e, readySeconds: Date().timeIntervalSince(started), outcome: StatsOutcome.of(error)))
            throw error
        }
    }

    struct TestResult: Sendable {
        var freeBeforeMB: Int
        var freeAfterMB: Int
        var loadSeconds: Double
        var speakSeconds: Double
        var audio: Audio?
        var error: String?
    }

    /// Loads an engine and voices one line, measuring memory and time, for Settings > Developer > Test voice engines.
    func test(_ profile: VoiceProfile, repo: String, line: String) async -> TestResult {
        let before = Self.availableMemoryMB()
        let t0 = Date()
        do {
            try await prepare(profile.engine, repo: repo, evict: true)   // a test measures the engine on its own
        } catch {
            return TestResult(freeBeforeMB: before, freeAfterMB: Self.availableMemoryMB(), loadSeconds: Date().timeIntervalSince(t0),
                              speakSeconds: 0, audio: nil, error: error.localizedDescription)
        }
        let t1 = Date()
        let audio = await synthesize(line, profile: profile, mood: nil, repo: repo)
        return TestResult(freeBeforeMB: before, freeAfterMB: Self.availableMemoryMB(),
                          loadSeconds: t1.timeIntervalSince(t0), speakSeconds: Date().timeIntervalSince(t1),
                          audio: audio, error: audio == nil ? "The model loaded but produced no audio." : nil)
    }

    func unloadAll() {
        models.removeAll()
        Memory.clearCache()
        for e in TTSEngine.allCases where states[e] == .ready { states[e] = .notLoaded }
    }

    // MARK: One generation at a time

    private var modelBusy = false
    private var modelWaiters: [CheckedContinuation<Void, Never>] = []
    private var loadingNow = false
    private var cacheLimitSet = false
    private var references: [String: MaterializedArray] = [:]

    private func acquireModel() async {
        if !modelBusy { modelBusy = true; return }
        await withCheckedContinuation { waiter in
            modelWaiters.append(waiter)
            let count = modelWaiters.count
            Self.waiting.withLock { $0 = count }
        }
    }

    /// For work nobody waits for: takes the gate only when it's free, so it never makes a picture or a line stop.
    private func tryAcquireModel() -> Bool {
        guard !modelBusy else { return false }
        modelBusy = true
        return true
    }

    /// Work nobody waits for also stops as soon as anything else wants the gate.
    private var mustGiveWay: Bool { Self.shouldStop() || !modelWaiters.isEmpty }

    /// When the designer last didn't load, so the voices aren't unloaded for nothing after every turn.
    private var designerFailed: (at: Date, why: String)?

    private func releaseModel() {
        if modelWaiters.isEmpty { modelBusy = false } else { modelWaiters.removeFirst().resume() }
        let count = modelWaiters.count
        Self.waiting.withLock { $0 = count }
    }

    // MARK: Lending memory to the picture model
    //
    // The on-phone picture model needs the memory the voices use. It takes the same gate, so no line is
    // being voiced, unloads the voices, and paints. A voice that needs the gate meanwhile shows up in
    // `voiceIsWaiting`, and the painter stops at its next step and gives the memory back, so the story's
    // reading always comes first. The voices load again by themselves the next time they speak.

    private static let waiting = OSAllocatedUnfairLock(initialState: 0)
    private static let lent = OSAllocatedUnfairLock(initialState: false)

    /// Whether the picture model holds the voices' memory and something is waiting to speak.
    nonisolated static var voiceIsWaiting: Bool { lent.withLock { $0 } && waiting.withLock { $0 } > 0 }

    /// Waits for the current line to finish, then unloads every voice model and holds the gate.
    func lendMemory() async {
        await acquireModel()
        Self.lent.withLock { $0 = true }
        unloadAll()
    }

    /// Lets the voices load and speak again.
    func takeMemoryBack() {
        Self.lent.withLock { $0 = false }
        releaseModel()
    }

    // Gate access and loading for the designer extension.
    fileprivate func acquireModelForDesign() async { await acquireModel() }
    fileprivate func releaseModelForDesign() { releaseModel() }
    fileprivate func loadForDesign(repo: String) async throws -> SpeechGenerationModel {
        loadingNow = true
        defer { loadingNow = false }
        return try await load(.design, repo: repo, evict: true)
    }

    /// Each saved voice's reference clip, read once, resampled for the model, and reused so Qwen3 can
    /// cache its encoding. Re-saving a voice changes the file date, which makes a fresh copy.
    fileprivate func reference(for v: CustomVoice, sampleRate: Int) -> MaterializedArray? {
        let url = CustomVoices.sampleURL(v.id)
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        let key = "\(v.id.uuidString)-\(date.timeIntervalSince1970)-\(sampleRate)"
        if let r = references[key] { return r }
        guard let loaded = try? loadAudioArray(from: url, sampleRate: sampleRate) else { return nil }
        let array = loaded.1
        references = references.filter { !$0.key.hasPrefix(v.id.uuidString) }
        references[key] = array
        return array
    }

    // MARK: Speaking

    /// Synthesizes one line. Returns nil (and never crashes) if the engine isn't usable right now.
    /// `wait`: wait for a download and load (story lines and previews do); false returns nil unless it's loaded.
    /// `attempt` above 0 is a second try at a line whose audio came out wrong: steady voices use a new seed.
    func synthesize(_ text: String, profile: VoiceProfile, mood: String?, repo: String,
                    wait: Bool = false, evict: Bool = true, attempt: Int = 0) async -> Audio? {
        // Not made on a phone that can't (Settings > On this phone): skipped like any line that fails.
        guard profile.engine.isNeural, !Self.isDisabled(profile.engine), ThisPhone.mayRun(.neuralVoices) else { return nil }
        if !wait && (loadingNow || models[repo] == nil) { return nil }
        // MLX models aren't safe to run twice at once. Actor calls can interleave at each await
        // (a voice preview starting while the last line is still generating), so loading and
        // generating both take turns through one gate.
        await acquireModel()
        defer { releaseModel(); Memory.clearCache() }
        if Self.shouldStop() { return nil }      // stopped, or the app went to the background, while waiting
        if models[repo] == nil {
            guard wait else { return nil }
            loadingNow = true
            defer { loadingNow = false }
            guard (try? await load(profile.engine, repo: repo, evict: evict)) != nil else { return nil }
        }
        guard let model = models[repo] else { return nil }
        let started = Date()
        let audio = await speak(text, profile: profile, mood: mood, model: model, attempt: attempt)
        // Timed for Settings > On this phone. Very short lines are mostly start-up, so they aren't counted.
        if let audio, audio.sampleRate > 0 {
            let seconds = Double(audio.samples.count) / Double(audio.sampleRate)
            if seconds >= 1 { ThisPhone.record(.neuralVoices, Date().timeIntervalSince(started) / seconds) }
        }
        return audio
    }

    /// Makes one line's audio with a loaded model. Call while holding the model gate.
    private func speak(_ text: String, profile: VoiceProfile, mood: String?, model: SpeechGenerationModel, attempt: Int) async -> Audio? {
        if profile.engine == .custom {
            return await speakInCustomVoice(text, voiceID: profile.voice, model: model, attempt: attempt)
        }
        var voice = profile.voice
        if profile.engine == .qwen3 {
            // CustomVoice checkpoints take "Speaker, how it should sound" in the voice string.
            let style = [profile.style, mood ?? ""].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !style.isEmpty { voice += ", " + style.joined(separator: ", ") }
        }
        if let kokoro = model as? KokoroModel { kokoro.speed = Float(profile.speed) }
        do {
            var samples: [Float] = []
            Self.step(profile.engine, "speaking a line", onGPU: true)
            for try await chunk in model.generateSamplesStream(
                text: text, voice: voice, refAudio: nil, refText: nil,
                language: profile.engine == .qwen3 ? "English" : nil,
                generationParameters: Self.steadiness(for: model, engine: profile.engine, hasMood: mood != nil, characters: text.count)
            ) {
                if Self.shouldStop() { Self.stepDone(); return nil }
                samples += chunk
            }
            Self.stepDone()
            return samples.isEmpty ? nil : Audio(samples: samples, sampleRate: model.sampleRate)
        } catch {
            Self.stepDone()
            return nil
        }
    }
}

// MARK: - Designed and cloned voices

extension TTSHost {
    /// Speaks a line in a saved voice: the Base model continues from the voice's reference clip and transcript.
    /// (In this mode Qwen3 copies the clip's delivery, so per-line moods don't change it.)
    fileprivate func speakInCustomVoice(_ text: String, voiceID: String, model: SpeechGenerationModel, attempt: Int = 0) async -> Audio? {
        guard let voice = CustomVoices.voice(voiceID), let ref = reference(for: voice, sampleRate: model.sampleRate) else { return nil }
        Self.seedRandom(attempt == 0 ? voiceID : voiceID + "#\(attempt)")
        do {
            var samples: [Float] = []
            Self.step(.custom, "speaking a line", onGPU: true)
            for try await chunk in model.generateSamplesStream(
                text: text, voice: nil, refAudio: ref, refText: voice.transcript, language: "English",
                generationParameters: Self.steadiness(for: model, engine: .custom, hasMood: false, characters: text.count)
            ) {
                if Self.shouldStop() { Self.stepDone(); return nil }
                samples += chunk
            }
            Self.stepDone()
            return samples.isEmpty ? nil : Audio(samples: samples, sampleRate: model.sampleRate)
        } catch {
            Self.stepDone()
            return nil
        }
    }

    nonisolated static func seedRandom(_ key: String) { MLXRandom.seed(VoiceAnchors.seed(key)) }

    /// Makes a locked voice's reference clip with the CustomVoice model. Call while holding the model gate.
    /// CustomVoice is only needed for this, so the caller unloads it afterwards to make room for the Base model.
    private func makeAnchor(_ source: VoiceProfile, qwenRepo: String, givesWay: Bool = false) async -> Bool {
        let id = VoiceAnchors.id(source)
        if CustomVoices.voice(id.uuidString) != nil { return true }
        guard !Self.isDisabled(.qwen3) else { return false }
        loadingNow = true
        let model = try? await load(.qwen3, repo: qwenRepo, evict: true)
        loadingNow = false
        guard let model else { return false }
        var voice = source.voice
        let style = source.style.trimmingCharacters(in: .whitespaces)
        if !style.isEmpty { voice += ", " + style }
        Self.seedRandom(VoiceAnchors.key(source))
        var samples: [Float] = []
        do {
            Self.step(.qwen3, "locking a voice", onGPU: true)
            for try await chunk in model.generateSamplesStream(
                text: VoiceAnchors.line, voice: voice, refAudio: nil, refText: nil, language: "English",
                generationParameters: Self.steadiness(for: model, engine: .qwen3, hasMood: false)
            ) {
                if givesWay ? mustGiveWay : Self.shouldStop() { Self.stepDone(); return false }
                samples += chunk
            }
            Self.stepDone()
        } catch {
            Self.stepDone()
            return false
        }
        // A cancelled stream just ends, so what came so far may be half a clip: never locked in.
        guard !Task.isCancelled, Double(samples.count) / Double(model.sampleRate) > 3 else { return false }
        let v = CustomVoice(id: id, name: source.voice, kind: .anchor, description: VoiceAnchors.key(source),
                            transcript: VoiceAnchors.line)
        return (try? CustomVoices.save(v, samples: samples, sampleRate: model.sampleRate)) != nil
    }

    /// Speaks a line in a locked Qwen3 voice, making its anchor first if this voice has none yet.
    func speakAnchored(_ text: String, source: VoiceProfile, qwenRepo: String, cloneRepo: String, evict: Bool, attempt: Int = 0) async -> Audio? {
        guard !Self.isDisabled(.custom) else { return nil }
        await acquireModel()
        defer { releaseModel(); Memory.clearCache() }
        if Self.shouldStop() { return nil }
        if CustomVoices.voice(VoiceAnchors.id(source).uuidString) == nil {
            guard await makeAnchor(source, qwenRepo: qwenRepo) else { return nil }
            models[qwenRepo] = nil                    // done with CustomVoice: make room for the Base model
            Memory.clearCache()
        }
        if models[cloneRepo] == nil {
            loadingNow = true
            defer { loadingNow = false }
            guard (try? await load(.custom, repo: cloneRepo, evict: evict)) != nil else { return nil }
        }
        guard let model = models[cloneRepo] else { return nil }
        return await speakInCustomVoice(text, voiceID: VoiceAnchors.id(source).uuidString, model: model, attempt: attempt)
    }

    /// Makes the voices a story still needs, one after another, whenever nothing else wants the models. It ends when
    /// `next` has nothing more, when `made` says so, when a model can't load, or when it's cancelled. While the story
    /// isn't quiet, something else uses the models or the app is off screen, it waits. `made` gets no audio for a job
    /// that made none. Returns why the designer couldn't load, if that ended it.
    func makeVoices(repos: [TTSEngine: String], isQuiet: @escaping @MainActor @Sendable () -> Bool,
                    next: @escaping @MainActor @Sendable () -> VoiceJob?,
                    starts: @escaping @MainActor @Sendable (VoiceJob) -> Void,
                    made: @escaping @MainActor @Sendable (VoiceJob, Audio?) -> Bool) async -> String? {
        while !Task.isCancelled, await next() != nil {
            // Quiet for a moment, not just between two things: a mic that opens by itself needs that long.
            var quiet = await isQuiet()
            if quiet {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                quiet = await isQuiet()
            }
            if quiet, !Self.shouldStop(), tryAcquireModel() {
                let goOn = await makeWhileFree(repos: repos, isQuiet: isQuiet, next: next, starts: starts, made: made)
                releaseModel()
                guard goOn else { return designerFailed?.why }
            }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
        return nil
    }

    /// Call while holding the model gate. Leaves neither maker loaded, however it ends. False: no use going on now.
    private func makeWhileFree(repos: [TTSEngine: String], isQuiet: @MainActor @Sendable () -> Bool,
                               next: @MainActor @Sendable () -> VoiceJob?,
                               starts: @MainActor @Sendable (VoiceJob) -> Void,
                               made: @MainActor @Sendable (VoiceJob, Audio?) -> Bool) async -> Bool {
        guard let cloneRepo = repos[.custom] else { return false }
        defer {
            for e in [TTSEngine.qwen3, .design] { free(e, repo: repos[e]) }
            Memory.clearCache()
        }
        while !mustGiveWay, await isQuiet(), let job = await next() {
            if mustGiveWay { return true }
            var audio: Audio?
            await starts(job)
            switch job {
            case .lock(let source):
                guard let repo = repos[.qwen3] else { return false }
                free(.design, repo: repos[.design])
                if await !makeAnchor(source, qwenRepo: repo, givesWay: true), mustGiveWay { return true }
            case .design(let v):
                guard let repo = repos[.design] else { return false }
                if models[repo] == nil {
                    if let d = designerFailed, Date().timeIntervalSince(d.at) < 900 { return false }
                    unloadAll()
                    do { _ = try await loadForDesign(repo: repo) } catch {
                        if !Self.isPaused { designerFailed = (Date(), error.localizedDescription) }
                        return Self.isPaused
                    }
                    designerFailed = nil
                }
                guard !mustGiveWay, let model = models[repo] else { return mustGiveWay }
                Self.seedRandom("\(v.id.uuidString)#\(v.attempt)")
                do {
                    audio = try await designClip(v.description, line: VoiceAnchors.line, model: model, givesWay: true)
                } catch is CancellationError {
                    return true
                } catch {
                    audio = nil            // counts as a try, so a description the model can't do doesn't go on forever
                }
            }
            guard await made(job, audio) else { return false }
        }
        // All made: the voice that speaks them loads now, so the next turn doesn't wait for it.
        if !mustGiveWay, await isQuiet() {
            for e in [TTSEngine.qwen3, .design] { free(e, repo: repos[e]) }
            if models[cloneRepo] == nil {
                loadingNow = true
                _ = try? await load(.custom, repo: cloneRepo, evict: false)
                loadingNow = false
            }
        }
        return true
    }

    private func free(_ e: TTSEngine, repo: String?) {
        guard let repo, models[repo] != nil else { return }
        models[repo] = nil
        Memory.clearCache()
        if states[e] == .ready { states[e] = .notLoaded }
    }

    /// One clip from the loaded designer. Throws `CancellationError` when it was stopped. Call while holding the gate.
    private func designClip(_ description: String, line: String, model: SpeechGenerationModel, givesWay: Bool) async throws -> Audio {
        var samples: [Float] = []
        var p = model.defaultGenerationParameters
        let cap = NarrationRules.maxCodecTokens(characters: line.count)
        p.maxTokens = min(p.maxTokens ?? cap, cap)
        Self.step(.design, "designing a voice", onGPU: true)
        defer { Self.stepDone(); Memory.clearCache() }
        for try await chunk in model.generateSamplesStream(
            text: line, voice: description, refAudio: nil, refText: nil, language: "English", generationParameters: p
        ) {
            if givesWay ? mustGiveWay : Self.shouldStop() { throw CancellationError() }
            samples += chunk
        }
        if Task.isCancelled { throw CancellationError() }       // a cancelled stream just ends
        guard !samples.isEmpty else { throw ImageError(message: "The designer produced no audio. Try again or change the description.") }
        return Audio(samples: samples, sampleRate: model.sampleRate)
    }

    /// Makes a sample voice from a description with the VoiceDesign model. Every other model is unloaded
    /// first, since the designer is big. Call `finishDesigning()` when done to free it again.
    func design(description: String, line: String, repo: String) async throws -> Audio {
        await acquireModelForDesign()
        defer { releaseModelForDesign() }
        if models[repo] == nil { unloadAll() }
        let model = try await loadForDesign(repo: repo)
        do {
            return try await designClip(description, line: line, model: model, givesWay: false)
        } catch is CancellationError {
            throw ImageError(message: "Stopped, because the app left the screen. Try again.")
        }
    }

    /// Frees the voice designer's memory.
    func finishDesigning(repo: String) async {
        await acquireModelForDesign()
        defer { releaseModelForDesign() }
        if models[repo] != nil { unloadAll() }
    }
}

/// A voice to make between turns: a Qwen3 voice to lock, or a character's own voice to design.
enum VoiceJob: Sendable {
    case lock(VoiceProfile)
    case design(VoiceToDesign)
}

/// Plays synthesized samples, with pitch and speed adjustable per voice.
@MainActor
final class NeuralAudioPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private var connectedRate: Double = 0
    private var pending: OnceContinuation?

    private var configObserver: NSObjectProtocol?

    init() {
        engine.attach(player)
        engine.attach(timePitch)
        // When the audio route changes (headphones, Bluetooth, a call), iOS stops the engine and a line that was
        // playing never reports finishing. Count it as finished and rewire for the next line.
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                                                queue: .main) { [weak self] _ in
            self?.connectedRate = 0
            self?.stop()
        }
    }

    /// Plays to the end (or until `stop()`).
    func play(_ audio: TTSHost.Audio, speed: Double, pitch: Double) async {
        let rate = Double(audio.sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(audio.samples.count))
        else { return }
        buffer.frameLength = AVAudioFrameCount(audio.samples.count)
        audio.samples.withUnsafeBufferPointer { src in
            buffer.floatChannelData![0].update(from: src.baseAddress!, count: audio.samples.count)
        }
        if connectedRate != rate {
            // Rewiring a running engine can raise an exception, so stop it first.
            player.stop()
            if engine.isRunning { engine.stop() }
            engine.disconnectNodeOutput(player)
            engine.disconnectNodeOutput(timePitch)
            engine.connect(player, to: timePitch, format: format)
            engine.connect(timePitch, to: engine.mainMixerNode, format: format)
            connectedRate = rate
        }
        timePitch.rate = Float(min(max(speed, 0.5), 2.0))
        timePitch.pitch = Float(1200 * log2(min(max(pitch, 0.5), 2.0)))   // cents
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { return }
        }
        var mine: OnceContinuation?
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let once = OnceContinuation(c)
            mine = once
            pending = once
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack,
                                  completionHandler: Self.completion(once))
            if !player.isPlaying { player.play() }
        }
        // A newer line may already be waiting; only clear our own.
        if pending === mine { pending = nil }
    }

    func stop() {
        player.stop()
        pending?.resume()
        pending = nil
    }

    /// Frees the audio hardware when narration is done.
    func idle() {
        player.stop()
        if engine.isRunning { engine.pause() }
    }

    nonisolated private static func completion(_ once: OnceContinuation) -> AVAudioPlayerNodeCompletionHandler {
        { _ in once.resume() }
    }
}

/// Resumes a continuation exactly once, whichever happens first (finished playing or stopped).
final class OnceContinuation: @unchecked Sendable {
    private var c: CheckedContinuation<Void, Never>?
    private let lock = NSLock()
    init(_ c: CheckedContinuation<Void, Never>) { self.c = c }
    func resume() {
        lock.lock(); let c = self.c; self.c = nil; lock.unlock()
        c?.resume()
    }
}
