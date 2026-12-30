import AudioToolbox
import Foundation
import UIKit

// The iPhone's side of the shared session (Engine/GameSession.swift): the phone's own objects behind its ports
// (Engine/SessionPorts.swift), and typed access to them for the code that only runs on an iPhone.
extension GameSession {
    /// A story run by this iPhone: its voices, listening, nearby and iCloud tables, settings and pictures.
    convenience init(story: StoryMeta, settings: AppSettings) {
        self.init(story: story, settings: settings, narrator: Narrator(), listener: Listener(), table: TableHost(),
                  cloud: CloudHost(), platform: PhonePlatform(), pictures: PhonePictures(),
                  records: SessionRecords(telemetry: PhoneStats.telemetry))
    }

    // The session was made with the phone's objects (above), so these always hold.
    var phoneNarrator: Narrator { narrator as! Narrator }
    var phoneListener: Listener { listener as! Listener }
    var phoneTable: TableHost { table as! TableHost }
    var phoneCloud: CloudHost { cloud as! CloudHost }
    var phoneSettings: AppSettings { settings as! AppSettings }

    /// The next voice this story needs made: a Qwen3 voice to lock (see VoiceAnchors), so its next lines already
    /// sound like they always will, or a character's own voice to design. Never one that needs a download first.
    fileprivate func nextVoiceJob() -> VoiceJob? {
        if voiceBeingMade != nil { voiceBeingMade = nil }
        guard !closed, ThisPhone.mayRun(.neuralVoices), !TTSHost.isDisabled(.custom),
              let speaks = settings.ttsRepos[.custom], TTSHost.wasDownloaded(speaks) else { return nil }
        if VoiceAnchors.enabled, let q = settings.ttsRepos[.qwen3], TTSHost.wasDownloaded(q), !TTSHost.isDisabled(.qwen3),
           let source = (Array(voices.values) + [narratorProfile]).first(where: { $0.engine == .qwen3 && !$0.voice.isEmpty && !VoiceAnchors.exists($0) && !VoiceAnchors.failed.contains(VoiceAnchors.key($0)) }) {
            return .lock(source)
        }
        guard !TTSHost.isDisabled(.design), VoiceMakerDownload.missing.isEmpty else { return nil }
        while let v = nextVoiceToDesign() {
            guard CustomVoices.voice(v.id.uuidString) != nil else { return .design(v) }
            voiceMade(v)            // saved just before the app closed
            if stillNeeds(v) { return nil }
        }
        return nil
    }

    /// What came of a job. False stops the work until the next time.
    fileprivate func finished(_ job: VoiceJob, _ audio: TTSHost.Audio?) -> Bool {
        switch job {
        case .lock(let source):
            guard VoiceAnchors.exists(source) else {
                VoiceAnchors.failed.insert(VoiceAnchors.key(source))
                return true
            }
            notice = "Made a steady Qwen3 voice so it sounds the same every line."
        case .design(let v):
            guard stillNeeds(v) else { return true }
            guard let audio, VoicePitch.clipFits(audio.samples, sampleRate: audio.sampleRate, text: VoiceAnchors.line,
                                                             asked: v.description, facts: v.facts) else {
                voiceCameOutWrong(v)
                return true
            }
            let voice = CustomVoice(id: v.id, name: v.name, kind: .designed, description: v.isOpen ? v.description : "", transcript: VoiceAnchors.line,
                                    female: v.facts.sex.map { $0 == .female }, madeFor: story.id)
            guard (try? CustomVoices.save(voice, samples: audio.samples, sampleRate: audio.sampleRate)) != nil else { return false }
            voiceMade(v)
        }
        return true
    }
}

/// What the shared session needs from an iPhone besides its voices, listening, tables and pictures.
@MainActor
final class PhonePlatform: PlatformPort {
    private weak var session: GameSession?
    private var makingVoices: Task<Void, Never>?

    /// Whether the app is in front, and a call when it comes back.
    func attach(_ session: GameSession) {
        self.session = session
        session.appPresence = {
            switch UIApplication.shared.applicationState {
            case .active: return .active
            case .inactive: return .inactive
            case .background: return .background
            @unknown default: return .inactive
            }
        }
        session.platformHooks.append(PhoneHook(UIApplication.willEnterForegroundNotification) { [weak session] in
            Task { @MainActor in session?.returnedToApp() }
        })
    }

    func configureAudio() { AudioSessionSetup.configure() }

    func beginBackgroundTime(_ name: String) -> @MainActor () -> Void {
        let time = BackgroundTime.begin(name)
        return { time.end() }
    }

    func alert(_ title: String, _ body: String, id: String) { StayActive.alert(title, body, id: id) }

    func haptic(_ cue: HapticCue) {
        switch cue {
        case .micOpens: Haptics.micOpens()
        case .needsYou: Haptics.needsYou()
        case .accepted: Haptics.accepted()
        }
    }

    /// The system's "begin recording" tone; none while a shared screen plays the sound (the phone stays silent).
    func playListenTone() {
        guard session?.phoneNarrator.quiet != true else { return }
        AudioServicesPlaySystemSound(1113)
    }

    func refreshTableActivity() { session?.refreshTableActivity() }
    func resumeCloud() { session?.resumeCloud() }

    func makeVoices() {
        guard makingVoices == nil, let session, session.nextVoiceJob() != nil else { return }
        let repos = session.settings.ttsRepos
        makingVoices = Task { [weak self, weak session] in
            let problem = await TTSHost.shared.makeVoices(
                repos: repos, isQuiet: { [weak session] in session?.isQuiet ?? false },
                next: { [weak session] in session?.nextVoiceJob() },
                starts: { [weak session] job in
                    guard !Task.isCancelled, case .design(let v) = job else { return }
                    session?.voiceBeingMade = v.key
                },
                made: { [weak session] job, audio in session?.finished(job, audio) ?? false })
            guard !Task.isCancelled else { return }     // stopped: the next one may already be at work
            self?.makingVoices = nil
            guard let session else { return }
            if session.voiceBeingMade != nil { session.voiceBeingMade = nil }
            // Said only to a player who asked; otherwise it's simply tried again later.
            if let problem, !session.voiceRequests.isEmpty {
                session.voiceRequests = []
                session.notice = problem
            }
        }
    }

    func stopMakingVoices() {
        makingVoices?.cancel()
        makingVoices = nil
        if session?.voiceBeingMade != nil { session?.voiceBeingMade = nil }
    }
}

/// The phone's picture engines and painting queue (App/ArtQueue.swift, SheetFixes.swift, CharacterPhotos.swift).
@MainActor
final class PhonePictures: PicturesPort {
    weak var session: GameSession?

    func illustrate(_ entry: GameSession.Entry) { session?.illustrate(entry) }
    func collectFinished() { session?.collectFinishedPictures() }
    func makeMissingSheets() { session?.makeMissingSheets() }
    func loadSheetDrafts() { session?.loadSheetDrafts() }
    func dropOrphanDrafts() { session?.dropOrphanDrafts() }
    var canMakeSheets: Bool { session?.canMakeSheets ?? false }
    var heldHere: Bool { session?.phoneHoldsPictures ?? false }
    func queueSheet(_ key: String) { session?.queueSheet(key) }
    func repaintSheet(_ key: String) -> Bool { session?.repaintOrWait(key) ?? false }
    var paintsPlates: Bool { session?.paintsPlates ?? false }
    func add(_ job: PendingArt) { session?.addArt(job) }
    func cancel(_ job: PendingArt) { session?.cancelArt(job) }
    func fixUsers(of designKey: String, was: String) { session?.fixUsers(of: designKey, was: was) }
    func receivePhoto(_ data: Data, from id: UUID) { session?.receivePhoto(data, from: id) }
}

/// Listens for one of the phone's notices for as long as it is kept, and stops when it is let go.
final class PhoneHook {
    private let token: NSObjectProtocol

    init(_ name: Notification.Name, _ handler: @escaping @Sendable () -> Void) {
        token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in handler() }
    }

    deinit { NotificationCenter.default.removeObserver(token) }
}

// MARK: The phone's objects behind the ports

extension Narrator: NarratorPort {
    func cast(key: String, look: String, description: String, engine: TTSEngine, avoid: Set<String>) -> VoiceProfile {
        VoiceCatalog.cast(key: key, look: look, description: description, engine: engine, avoid: avoid)
    }
}

extension Listener: ListenerPort {
    func requestPermissions() async -> Bool { await Self.requestPermissions() }
    func observeChanges(_ handler: @escaping () -> Void) -> AnyObject { ChangeWatch.observe(self, handler) }
}

extension TableHost: TableHostPort {
    func savedTokens(_ story: UUID) -> [String: UUID] { Self.savedTokens(story) }
}

extension CloudHost: CloudHostPort {}

extension AppSettings: SettingsPort {
    var dm: DMProvider { client }
    var asker: DMProvider { askClient }
    var reviewer: DMProvider { ClaudeClient(apiKey: apiKey, model: "claude-sonnet-5-5", effort: "low", fastMode: false) }
    var hasBackend: Bool { backend != nil }

    var statsSettings: StatsRecord.TableSettings {
        var s = StatsRecord.TableSettings()
        // The World record's lore review and design cards don't exist yet: counted as off until they do.
        s.loreReview = .off
        s.designCards = .off
        s.autoPictures = autoIllustrate
        s.pictureBackend = backendKind.stats
        s.pcPreset = comfyPreset.rawValue
        s.autoSheets = autoSheets
        s.narrator = narratorProfile.engine
        s.characterVoices = characterEngine
        s.handsFree = handsFree
        s.sendMode = sendMode.rawValue
        s.readOptions = readOptions
        s.dmModel = model
        s.effort = effort
        s.fastMode = fastMode
        return s
    }
}
