import AVFoundation
import Foundation
import Speech

/// A voice made in the app: designed from a description, or cloned from a recording.
/// Each one is a short reference clip plus its transcript. The Qwen3-TTS Base model speaks new lines in it.
/// Voices live only on this phone (and in story backups); they are personal and never part of the app's code.
struct CustomVoice: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case designed, recorded, anchor }   // anchor: a locked Qwen3 voice (VoiceAnchors)
    var id = UUID()
    var name: String
    var kind: Kind
    var description: String = ""      // designed: the prompt it was made from
    var transcript: String            // exactly what the clip says
    var female: Bool?
    var consent = false               // recorded: the speaker is the player, or agreed to be cloned
    var created = Date()
    var shareWithTable: Bool? = nil   // recorded: the owner lets players' phones at their table use it
    var fromTable: Bool? = nil        // a host's voice kept on a joined phone only while at that table

    /// Whether a host's phone may send this voice's clip to players' phones.
    var shareable: Bool { kind != .recorded || shareWithTable == true }
}

enum CustomVoices {
    private static let fm = FileManager.default

    static var root: URL {
        let u = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Voices", isDirectory: true)
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func dir(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    static func sampleURL(_ id: UUID) -> URL { dir(id).appendingPathComponent("sample.wav") }

    static func all() -> [CustomVoice] {
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { d in
            guard let data = try? Data(contentsOf: d.appendingPathComponent("voice.json")) else { return nil }
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            return try? dec.decode(CustomVoice.self, from: data)
        }
        .filter { $0.kind != .anchor && fm.fileExists(atPath: sampleURL($0.id).path) }
        .sorted { $0.created < $1.created }
    }

    /// One voice by id, including hidden anchors.
    static func voice(_ id: String) -> CustomVoice? {
        guard let uuid = UUID(uuidString: id), fm.fileExists(atPath: sampleURL(uuid).path),
              let data = try? Data(contentsOf: dir(uuid).appendingPathComponent("voice.json")) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(CustomVoice.self, from: data)
    }

    /// Saves the voice's details (and its clip, when given).
    static func save(_ v: CustomVoice, samples: [Float]? = nil, sampleRate: Int = 24_000) throws {
        try fm.createDirectory(at: dir(v.id), withIntermediateDirectories: true)
        if let samples { try writeWAV(samples, sampleRate: sampleRate, to: sampleURL(v.id)) }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.sortedKeys]
        try enc.encode(v).write(to: dir(v.id).appendingPathComponent("voice.json"), options: .atomic)
        changed()
    }

    static func delete(_ id: UUID) {
        try? fm.removeItem(at: dir(id))
        changed()
    }

    /// Tells open voice pickers the list changed, so a voice just designed shows up without leaving the screen.
    static let changedNotification = Notification.Name("adventureVoice.customVoicesChanged")
    private static func changed() { NotificationCenter.default.post(name: changedNotification, object: nil) }

    // MARK: Audio files

    static func writeWAV(_ samples: [Float], sampleRate: Int, to url: URL) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate), channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(samples.count, 1)))
        else { throw DMError(message: "Couldn't prepare the audio.") }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { buffer.floatChannelData![0].update(from: base, count: samples.count) }
        }
        try? fm.removeItem(at: url)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Double(sampleRate), AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }

    /// Reads any audio file iOS can open as mono samples, keeping at most `maxSeconds`.
    static func readMono(_ url: URL, maxSeconds: Double = 15) throws -> TTSHost.Audio {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frames = AVAudioFrameCount(min(Double(file.length), format.sampleRate * maxSeconds))
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw DMError(message: "That recording is empty.")
        }
        try file.read(into: buffer, frameCount: frames)
        guard let data = buffer.floatChannelData else { throw DMError(message: "Couldn't read that audio file.") }
        let n = Int(buffer.frameLength), channels = Int(format.channelCount)
        var mono = [Float](repeating: 0, count: n)
        for c in 0..<channels { for i in 0..<n { mono[i] += data[c][i] / Float(channels) } }
        return TTSHost.Audio(samples: mono, sampleRate: Int(format.sampleRate))
    }

    static func load(_ id: UUID) -> TTSHost.Audio? { try? readMono(sampleURL(id), maxSeconds: 30) }

    /// Writes what a clip says, using on-device speech recognition (nothing leaves the phone).
    /// nil when recognition isn't allowed or available, or it heard nothing.
    private static var transcribing: (SFSpeechRecognizer, SFSpeechRecognitionTask?)?

    static func transcribe(_ clip: TTSHost.Audio) async -> String? {
        let allowed = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard allowed, let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else { return nil }
        let url = fm.temporaryDirectory.appendingPathComponent("transcribe-\(UUID().uuidString).wav")
        defer { try? fm.removeItem(at: url) }
        guard (try? writeWAV(clip.samples, sampleRate: clip.sampleRate, to: url)) != nil else { return nil }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        request.addsPunctuation = true
        defer { transcribing = nil }
        return await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            var done = false
            transcribing = (recognizer, nil)
            transcribing?.1 = recognizer.recognitionTask(with: request) { result, error in
                guard !done else { return }
                if let result, result.isFinal {
                    done = true
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    c.resume(returning: text.isEmpty ? nil : text)
                } else if error != nil {
                    done = true
                    c.resume(returning: nil)
                }
            }
        }
    }

    /// A stretch of a longer recording.
    static func window(of a: TTSHost.Audio, from start: Double, seconds: Double) -> TTSHost.Audio {
        let from = min(a.samples.count, max(0, Int(start * Double(a.sampleRate))))
        let to = min(a.samples.count, from + Int(seconds * Double(a.sampleRate)))
        return TTSHost.Audio(samples: Array(a.samples[from..<to]), sampleRate: a.sampleRate)
    }
}

/// Records a short clip from the microphone for cloning.
@MainActor
final class VoiceRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published private(set) var isRecording = false
    @Published private(set) var seconds: Double = 0
    @Published private(set) var lastURL: URL?

    static let maxSeconds: Double = 15
    private var recorder: AVAudioRecorder?
    private var timer: Timer?

    func start() async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw DMError(message: "Allow the microphone in iPhone Settings to record a voice.")
        }
        AudioSessionSetup.configure()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-recording.wav")
        try? FileManager.default.removeItem(at: url)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24_000.0, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        ]
        let r = try AVAudioRecorder(url: url, settings: settings)
        r.delegate = self
        guard r.record(forDuration: Self.maxSeconds) else { throw DMError(message: "Couldn't start recording.") }
        recorder = r
        lastURL = nil
        seconds = 0
        isRecording = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() { recorder?.stop() }

    private func tick() {
        guard let r = recorder else { return }
        if r.isRecording { seconds = r.currentTime }
    }

    private func finished() {
        timer?.invalidate(); timer = nil
        isRecording = false
        lastURL = recorder?.url
        recorder = nil
    }

    nonisolated func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor in self.finished() }
    }
}
