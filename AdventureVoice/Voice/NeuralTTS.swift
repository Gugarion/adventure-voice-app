import AVFoundation
import Foundation
import os
import MLXAudioTTS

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
    static let memoryNeededMB: [TTSEngine: Int] = [.kokoro: 700, .qwen3: 2600]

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

    /// Call at app launch. If the app died while loading a model last time, disable that engine.
    nonisolated static func checkLastLaunch() -> String? {
        let d = UserDefaults.standard
        guard let raw = d.string(forKey: loadingMarker), let engine = TTSEngine(rawValue: raw) else { return nil }
        d.removeObject(forKey: loadingMarker)
        d.set(true, forKey: crashedKey(engine))
        return "The app closed while loading the \(engine == .qwen3 ? "Qwen3-TTS" : "Kokoro") voice, probably because it needed more memory than iOS allows a sideloaded app. That engine is switched off and Apple voices are used instead. You can try it again from Settings > Test voice engines."
    }

    nonisolated static func isDisabled(_ e: TTSEngine) -> Bool {
        UserDefaults.standard.bool(forKey: crashedKey(e))
    }

    nonisolated static func reenable(_ e: TTSEngine) {
        UserDefaults.standard.removeObject(forKey: crashedKey(e))
    }

    nonisolated static func availableMemoryMB() -> Int {
        Int(os_proc_available_memory() / 1_048_576)
    }

    // MARK: Loading

    func state(_ e: TTSEngine) -> State { states[e] ?? .notLoaded }

    func isReady(_ e: TTSEngine, repo: String) -> Bool { models[repo] != nil }

    /// Loads (downloading first if needed). Throws with a readable reason instead of risking a crash.
    @discardableResult
    private func load(_ e: TTSEngine, repo: String) async throws -> SpeechGenerationModel {
        if let m = models[repo] { return m }
        if let task = loadTasks[repo] { return try await task.value.model }
        guard !Self.isDisabled(e) else {
            throw ImageError(message: "This voice engine was switched off after the app ran out of memory.")
        }
        let need = Self.memoryNeededMB[e] ?? 1000
        let free = Self.availableMemoryMB()
        guard free >= need else {
            states[e] = .failed("Not enough memory: iOS allows the app about \(free) MB more, and this voice needs about \(need) MB.")
            throw ImageError(message: "Not enough memory for this voice (\(free) MB free, about \(need) MB needed).")
        }
        states[e] = .loading
        UserDefaults.standard.set(e.rawValue, forKey: Self.loadingMarker)
        let task = Task<ModelBox, Error> { ModelBox(try await TTS.loadModel(modelRepo: repo)) }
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

    /// Loads a model without handing it out (for callers outside this actor).
    func prepare(_ e: TTSEngine, repo: String) async throws {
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
        for e in TTSEngine.allCases where states[e] == .ready { states[e] = .notLoaded }
    }

    // MARK: One generation at a time

    private var modelBusy = false
    private var modelWaiters: [CheckedContinuation<Void, Never>] = []

    private func acquireModel() async {
        if !modelBusy { modelBusy = true; return }
        await withCheckedContinuation { modelWaiters.append($0) }
    }

    private func releaseModel() {
        if modelWaiters.isEmpty { modelBusy = false } else { modelWaiters.removeFirst().resume() }
    }

    // MARK: Speaking

    /// Synthesizes one line. Returns nil (and never crashes) if the engine isn't usable right now.
    func synthesize(_ text: String, profile: VoiceProfile, mood: String?, repo: String) async -> Audio? {
        guard profile.engine.isNeural, !Self.isDisabled(profile.engine) else { return nil }
        guard let model = try? await load(profile.engine, repo: repo) else { return nil }
        // MLX models aren't safe to run twice at once. Actor calls can interleave at each await
        // (a voice preview starting while the last line is still generating), so take turns.
        await acquireModel()
        defer { releaseModel() }
        var voice = profile.voice
        if profile.engine == .qwen3 {
            // CustomVoice checkpoints take "Speaker, how it should sound" in the voice string.
            let style = [profile.style, mood ?? ""].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !style.isEmpty { voice += ", " + style.joined(separator: ", ") }
        }
        if let kokoro = model as? KokoroModel { kokoro.speed = Float(profile.speed) }
        do {
            var samples: [Float] = []
            for try await chunk in model.generateSamplesStream(
                text: text, voice: voice, refAudio: nil, refText: nil,
                language: profile.engine == .qwen3 ? "English" : nil
            ) {
                samples += chunk
            }
            // The first successful line proves the model fits; clear the crash marker.
            UserDefaults.standard.removeObject(forKey: Self.loadingMarker)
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
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let once = OnceContinuation(c)
            pending = once
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack,
                                  completionHandler: Self.completion(once))
            if !player.isPlaying { player.play() }
        }
        pending = nil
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
