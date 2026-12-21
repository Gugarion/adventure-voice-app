# Telemetry: what is still to wire

The anonymous stats are connected (rework step 11): `App/PhoneStats.swift` holds the phone's counter, the session
gets it through `SessionRecords` (`Engine/SessionPorts.swift`), and `Engine/SessionStats.swift`, `App/ArtQueue.swift`,
`Voice/NeuralTTS.swift`, `Voice/Narrator.swift` and the screens record what the stats list allows. What is left:

## Features that don't exist yet

| Stats value | Record it where the feature is used |
| --- | --- |
| `StatsFeature.fateCheck` | where a fate check is rolled: `records.telemetry.record(.feature(.fateCheck))` in shared code, `PhoneStats.used(.fateCheck)` in a view |
| `StatsFeature.reviewLore` | where the host opens the lore review list (World record) |
| `TableSettings.loreReview`, `.designCards` | `AppSettings.statsSettings` (`App/SessionOnPhone.swift`) counts both as `off` until the World record's own settings exist; then pass their values |

## Before App Store review

- The publisher's real addresses (`PRIVACY_POLICY_URL`, `SUPPORT_URL`, `SUPPORT_EMAIL`) are repository variables that
  `testflight.yml` puts in the build; `project.yml` holds placeholders.
- App Store Connect privacy answers: Usage Data > Product Interaction; Diagnostics > Performance Data and Other
  Diagnostic Data; all "not linked to you", "not used for tracking" (the same as `PrivacyInfo.xcprivacy`).
- The upload address is a setting with no default (Settings > Privacy > Send stats to). Once there is a public
  address (a Cloudflare Tunnel that routes only `POST /stats` to port 8791), decide whether it becomes the default.
