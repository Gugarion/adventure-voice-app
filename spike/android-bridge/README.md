# Android bridge test

A throwaway test, not part of the app. It answers one question: can a Jetpack Compose screen on Android be
driven by the app's shared Swift rules?

- `swift/AdventureBridge` is the door: intents in as JSON, state out as JSON. It calls the real rules
  (`OptionLine`, `PartyChoice`) and is tested on Linux.
- `swift/CJNI` is the few lines of C that let Android call that door.
- `app` is a one-screen Android app. Its test, run on an emulator by the "Android bridge test" workflow, loads
  the Swift library, shows the options Swift read out of a DM turn, casts three votes and checks the winner
  Swift reports.
