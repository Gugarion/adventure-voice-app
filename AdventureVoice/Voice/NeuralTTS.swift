import AVFoundation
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
/// Free sideloading gives the app the normal iOS memory limit, so this host is defensive:
/// - it checks the memory iOS says the app can still use before loading a model,
/// - it leaves a marker while a model loads, so if iOS kills the app for using too much memory,
///   the next launch turns that engine off and explains why instead of crashing again,
/// - any failure returns nil and the caller falls back to an Apple voice for that line.
actor TTSHost {
    static let shared = TTSHost()

    struct Audio: Sendable { var samples: [Float]; var sampleRate: Int }

    enum State: Equatable { case notLoaded, loading, ready, failed(String) }

    /// Roughly how much free memory each engine needs to load and run safely.
    static let memoryNeededMB: [TTSEngine: Int] = [.kokoro: 700, .qwen3: 1600]   // Qwen3 figure is for the 8-bit model

    private var models: [String: SpeechGenerationModel] = [:]     // by model repo
    private(set) var states: [TTSEngine: State] = [:]
    private var loadTasks: [String: Task<ModelBox, Error>] = [:]

    /// Lets a loaded model cross into the load task's result. Only this actor ever uses the model.
    final class ModelBox: @unchecked Sendable {
        let model: SpeechGenerationModel
        init(_ m: SpeechGenerationModel) { model = m }
    }

    private static let loadingMarker = "tts.loadingEngine"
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
    nonisolated static func step(_ e: TTSEngine, _ what: String) {
        let name = e == .qwen3 ? "Qwen3-TTS" : "Kokoro"
        UserDefaults.standard.set("\(name): \(what) (\(availableMemoryMB()) MB free)", forKey: stepKey)
    }

    nonisolated static func stepDone() { UserDefaults.standard.removeObject(forKey: stepKey) }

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
        let name = engine == .qwen3 ? "Qwen3-TTS" : "Kokoro"
        let strikes = d.integer(forKey: strikesKey(engine)) + 1
        d.set(strikes, forKey: strikesKey(engine))
        if strikes < 2 {
            return "The app closed while loading the \(name) voice. It will try once more; if it happens again, \(name) is switched off and Apple voices are used instead."
        }
        d.set(true, forKey: crashedKey(engine))
        return "The app closed twice while loading the \(name) voice, most likely because it needed more memory than iOS allows a sideloaded app. That engine is switched off and Apple voices are used instead. You can try it again from Settings > Test voice engines."
    }

    /// A model that loaded and spoke a line fits, so its strikes are cleared.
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
    /// the one that doesn't fit falls back to an Apple voice instead of the two swapping every line.
    private func load(_ e: TTSEngine, repo: String, evict: Bool = false) async throws -> SpeechGenerationModel {
        if let m = models[repo] { return m }
        if let task = loadTasks[repo] { return try await task.value.model }
        guard !Self.isDisabled(e) else {
            throw ImageError(message: "This voice engine was switched off after the app ran out of memory.")
        }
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
        UserDefaults.standard.set(e.rawValue, forKey: Self.loadingMarker)
        let task = Task<ModelBox, Error> {
            Self.step(e, "downloading")
            try await Self.download(e, repo: repo)
            Self.step(e, "loading the model into memory")
            let m = try await TTS.loadModel(modelRepo: repo)
            Self.step(e, "model loaded")
            return ModelBox(m)
        }
        loadTasks[repo] = task
        defer { loadTasks[repo] = nil }
        do {
            let model = try await task.value.model
            models[repo] = model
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
    private static func download(_ e: TTSEngine, repo: String) async throws {
        guard let id = Repo.ID(rawValue: repo) else { return }
        await MainActor.run { VoiceDownloads.shared.progress[e] = 0 }
        defer { Task { @MainActor in VoiceDownloads.shared.progress[e] = nil } }
        _ = try await ModelUtils.resolveOrDownloadModel(
            client: HubClient(cache: .default), cache: .default, repoID: id, requiredExtension: "safetensors",
            progressHandler: { p in VoiceDownloads.shared.progress[e] = p.fractionCompleted }
        )
    }

    /// Loads a model without handing it out (for callers outside this actor).
    func prepare(_ e: TTSEngine, repo: String) async throws {
        await acquireModel()
        defer { releaseModel() }
        loadingNow = true
        defer { loadingNow = false }
        _ = try await load(e, repo: repo)
    }

    struct TestResult: Sendable {
        var freeBeforeMB: Int
        var freeAfterMB: Int
        var loadSeconds: Double
        var speakSeconds: Double
        var audio: Audio?
        var error: String?
    }

    /// Loads an engine and voices one line, measuring memory and time, for Settings > Test voice engines.
    func test(_ profile: VoiceProfile, repo: String, line: String) async -> TestResult {
        let before = Self.availableMemoryMB()
        let t0 = Date()
        do {
            try await prepare(profile.engine, repo: repo)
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

    private func acquireModel() async {
        if !modelBusy { modelBusy = true; return }
        await withCheckedContinuation { modelWaiters.append($0) }
    }

    private func releaseModel() {
        if modelWaiters.isEmpty { modelBusy = false } else { modelWaiters.removeFirst().resume() }
    }

    // MARK: Speaking

    /// Synthesizes one line. Returns nil (and never crashes) if the engine isn't usable right now.
    /// `wait` is true for previews: they wait for a download. Story lines don't; Apple reads them instead.
    func synthesize(_ text: String, profile: VoiceProfile, mood: String?, repo: String, wait: Bool = false) async -> Audio? {
        guard profile.engine.isNeural, !Self.isDisabled(profile.engine) else { return nil }
        if loadingNow && !wait { return nil }
        // MLX models aren't safe to run twice at once. Actor calls can interleave at each await
        // (a voice preview starting while the last line is still generating), so loading and
        // generating both take turns through one gate.
        await acquireModel()
        defer { releaseModel(); Memory.clearCache() }
        if models[repo] == nil {
            guard wait else { return nil }
            loadingNow = true
            defer { loadingNow = false }
            guard (try? await load(profile.engine, repo: repo, evict: true)) != nil else { return nil }
        }
        guard let model = models[repo] else { return nil }
        var voice = profile.voice
        if profile.engine == .qwen3 {
            // CustomVoice checkpoints take "Speaker, how it should sound" in the voice string.
            let style = [profile.style, mood ?? ""].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !style.isEmpty { voice += ", " + style.joined(separator: ", ") }
        }
        if let kokoro = model as? KokoroModel { kokoro.speed = Float(profile.speed) }
        do {
            var samples: [Float] = []
            Self.step(profile.engine, "speaking a line")
            for try await chunk in model.generateSamplesStream(
                text: text, voice: voice, refAudio: nil, refText: nil,
                language: profile.engine == .qwen3 ? "English" : nil
            ) {
                samples += chunk
            }
            // The first successful line proves the model fits; clear the crash marker.
            UserDefaults.standard.removeObject(forKey: Self.loadingMarker)
            Self.clearStrikes(profile.engine)
            Self.stepDone()
            return samples.isEmpty ? nil : Audio(samples: samples, sampleRate: model.sampleRate)
        } catch {
            return nil
        }
    }
}

/// Plays synthesized samples, with pitch and speed adjustable per voice.
@MainActor
final class NeuralAudioPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private var connectedRate: Double = 0
    private var pending: OnceContinuation?

    init() {
        engine.attach(player)
        engine.attach(timePitch)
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
