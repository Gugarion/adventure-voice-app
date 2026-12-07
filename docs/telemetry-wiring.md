# Telemetry: wiring at merge (rework step 11)

The spike adds new files only. These are the edits to existing files that connect it, for whoever merges it
into `rework` (GameSession is moving into Engine, so the lines below name the code, not line numbers).

## New files

| File | What it is |
| --- | --- |
| `AdventureVoice/Core/TelemetryEvents.swift` | Events, allowed values, bands, `StatsRecord` builders, `StatsHeader`, `StatsBatch`, `StatsDay` |
| `AdventureVoice/Engine/Telemetry.swift` | `TelemetryPort`, `OffTelemetry`, `LocalTelemetry` (on `RecordFile`, file `Device/stats.json`), `HostBoxTelemetry`, `StatsOutcome.of(error)` |
| `AdventureVoice/Views/StatsViews.swift` | `StatsModel`, `StatsQuestionView`, `PrivacySettingsView`, `SharedStatsView`, `TableStatsView` |
| `AdventureVoiceTests/TelemetryTests.swift` | 15 tests; one sends to a real collector when `STATS_SERVICE_URL` is set |
| `host/stats/` | Collector (`stats_service.py`), `schema.json`, tests, Dockerfile, `compose.yml`, README |
| `.github/workflows/stats-service.yml` | Collector tests plus the delivery test against it |

## 1. One telemetry object for the app

In the app's setup (where `UsageStore.shared` / `TrialStore.shared` are used today), make one port and keep it on
the session or a `shared` holder:

```swift
let local = LocalTelemetry(url: LocalTelemetry.appFile(), header: {
    StatsHeader(app: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
                build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0",
                platform: "ios", osVersion: ThisPhone.facts.osVersion,
                tier: ThisPhone.answer(.pictures).verdict)
})
let telemetry: TelemetryPort = settings.statsAddress.flatMap(URL.init(string:))
    .map { HostBoxTelemetry(local: local, base: $0) } ?? local
```

`settings.statsAddress` is a new `AppSettings` string (UserDefaults key `statsAddress`), empty by default. Until
the publisher has its own domain it is the host box's tailnet address for testers (http://<pc>:8791), set by hand.
Then it becomes the public Cloudflare Tunnel address as the default.

Call `await telemetry.flush()` when the app comes to the foreground (the existing foreground hook in
`App/SessionOnPhone.swift`) and once after launch. It never blocks play and fails quietly.

## 2. Counting

| Where | After | Add |
| --- | --- | --- |
| `GameSession` turn, next to `UsageStore.shared.count(.turn)` | a DM turn succeeds | `telemetry.record(.dmTurn(model: settings.model, effort: settings.effort, firstWordsSeconds: <first onText minus start>, totalSeconds: <now minus start>, characters: liveText.count, retries: autoRetried ? 1 : 0, outcome: .ok))`. Needs a `let started = Date()` before `engine.run` and a `firstWords: Date?` set in the first `onText`. |
| `GameSession` turn, its `catch` | a DM turn fails | the same with `outcome: StatsOutcome.of(error)` |
| `ArtQueue.attach(_:to:by:)`, next to `UsageStore.shared.count(.picture)` | a PC or phone picture arrives | `telemetry.record(.picture(kind: job.key != nil ? .sheet : job.lore != nil ? .design : .scene, backend: by == "PC" ? .pc : .onPhone, model: .from(<workflow or engine name>), width: image.width, height: image.height, steps: <the recipe's steps>, waitSeconds: <sent to PC minus job.created>, paintSeconds: <now minus sent>, outcome: .ok, redo: job.redraw == true))`. Needs a `sent: Date?` on `PendingArt`, set in `sentToPC`. |
| `ArtQueue.appleSheetFinished` | an Apple picture arrives | as above with `backend: .apple, model: .apple` |
| `ArtQueue` catch blocks around painting (PC and phone) | a picture fails | as above with `outcome: StatsOutcome.of(error)` |
| `NeuralTTS.prepare` (or `Narrator.prepareInBackground`) | a voice loads or fails | `telemetry.record(.voice(engine: e, readySeconds: <now minus start>, outcome: .ok or StatsOutcome.of(error)))` |
| Narrator, where a line is skipped because its voice isn't ready | narration skipped | `telemetry.record(.feature(.narrationSkipped))` |
| Redo picture, Fix a detail, Rewind, Story so far, fate check, Review lore, joining by link, listening Cancel | the feature is used | `telemetry.record(.feature(.redoPicture))` and so on, one line each |
| Host phone, when a story opens and after table settings change | always (counted at most weekly) | `telemetry.recordSettings(StatsRecord.TableSettings(players: party.players.count, playStyle: ..., voteLimitHours: ..., autoPictures: settings.autoIllustrate, pictureBackend: ..., pcPreset: settings.comfyPreset.rawValue, autoSheets: settings.autoSheets, narrator: settings.narratorProfile.engine, characterVoices: settings.characterEngine, handsFree: settings.handsFree, sendMode: settings.sendMode.rawValue, readOptions: settings.readOptions, dmModel: settings.model, effort: settings.effort, fastMode: settings.fastMode, hosting: UsageStore.shared.hosting))`. Lore review and design cards fill in once the World record's settings exist. Only on the host phone. |

## 3. Screens

- **The question.** After the player's first chapter ends (the chapter-break point in GameSession), if
  `telemetry.consent == .notAsked`: `windows.show { StatsQuestionView(model: statsModel) }` from the screen's
  root. Each phone, joined phones included, asks for itself. TestFlight builds ask too.
- **Settings.** In `SettingsView`, a new section near About:
  `NavigationLink("Privacy") { PrivacySettingsView(model: statsModel) }`.
- **Table stats.** For the host, beside the usage meter: `NavigationLink("Table stats") { TableStatsView(model: statsModel) }`.
- `statsModel` is one `StatsModel(stats: local)` kept with the app's settings object.

## 4. App Store files

- `PrivacyInfo.xcprivacy`, `NSPrivacyCollectedDataTypes`: add three entries, each with
  `NSPrivacyCollectedDataTypeLinked` false, `NSPrivacyCollectedDataTypeTracking` false, purposes
  `NSPrivacyCollectedDataTypePurposeAnalytics` and `NSPrivacyCollectedDataTypePurposeAppFunctionality`:
  `NSPrivacyCollectedDataTypeProductInteraction`, `NSPrivacyCollectedDataTypePerformanceData`,
  `NSPrivacyCollectedDataTypeOtherDiagnosticData`. `NSPrivacyTracking` stays false.
- `project.yml`: `PRIVACY_POLICY_URL` must become the publisher's real page before App Store review (not hosted
  in this repo).
- App Store Connect privacy answers: Usage Data > Product Interaction; Diagnostics > Performance Data and Other
  Diagnostic Data; all "not linked to you", "not used for tracking".

## 5. Host box

Move the `stats` service from `host/stats/compose.yml` into `host/docker-compose.yml` beside `table-service`
(build context `./stats`). Port 8791 can go to the tailnet like the table service; 8792 (the Stats page) stays on
127.0.0.1 or the tailnet. The Cloudflare Tunnel, later, routes only `POST /stats` to 8791.
