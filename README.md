# Adventure Together

A small iPhone app for playing the choose-your-own-adventure stories. Claude is the Dungeon Master; voices on your iPhone read every turn aloud, a different one for each character; you answer by tapping A, B or C, saying a letter, typing, or just talking. Each scene can be illustrated on the phone, and the pictures you keep become a timeline of the story.

Written without a Mac: GitHub's cloud Macs compile it, run the tests and send each build of main to TestFlight.

## What it does

- **A voice for everyone.** Replies stream in and are spoken sentence by sentence as they arrive. A new install starts with Apple voices; in Settings you can switch the narrator to Kokoro (natural-sounding, runs on the iPhone) or Qwen3-TTS (on-device, the most expressive, needs much more memory), and pick the voice, speed and pitch. The DM marks who is speaking and how (whispered, furious...), and every character gets their own voice the first time they speak, chosen from how the DM describes them. Change or fine-tune any character's engine, voice, speed, pitch and (for Qwen3) speaking style from the play screen's menu > Character voices; it's saved per story.
- **Three ways to answer.** Tap an A/B/C card, type anything in the box, or talk. Hands-free mode starts listening as soon as narration ends and sends your reply after a short pause (adjustable). "Skip to my turn" cuts the narration short. Saying "A", "option B", "repeat" or "stop listening" works as you'd expect; anything else goes to the DM as freeform.
- **On-device listening.** Speech is transcribed on the iPhone (Apple's Speech framework).
- **Your framework and bibles.** The Story DM Framework is built in. Each story has its own bible, which the DM keeps up to date with a hidden save every 10 to 15 turns, after big events and at chapter breaks. Every earlier version of the bible is kept as a backup.
- **Spoilers stay hidden.** The bible is never shown anywhere in the app or in the Files app, and never leaves the host's phone. Tool calls and saves are invisible. The Codex (in the story menu, on every phone at a table) holds Story so far, which shows only the parts of what the DM remembers that are known to be safe for players: about this story, the chapter log, where things stand and open threads; and the names of the people, places and other parts of the world that phone's character knows (never the DM's secrets or another character's version). On the host's phone the Codex also lists the entries hidden from the host, by name only once the story showed them, and can reveal one to the host alone as a spoiler; Open world is a table setting in Table rules. "That's not right" on Story so far sends the DM a short correction with the next turn, and the host sees it. The host can also tap Apply now (on the Story so far page, under their own waiting changes in Ask the DM, or after changing the table rules) to send everything waiting at once: the DM answers with a short note under the turn and, only if the change made them wrong, new options in place of the old ones, on every phone.
- **Chapters.** When the DM ends a chapter, a "Begin Chapter N" button appears and the next chapter starts fresh from the updated bible, with a "Previously..." recap.
- **Illustrations.** Each turn ends with a hidden scene line the app uses to draw a picture. Tap Re-illustrate for another version, swipe to pick your favorite, and the chosen one goes into Memories, a chapter-by-chapter timeline.
- **Consistency.** The DM keeps a visual guide: one fixed art style for the story and a fixed written look for every recurring character, place, vehicle and object. Every picture is built from those exact words, and you can pin any picture as the reference image for a character or place so later scenes are drawn from it. You can edit any look yourself.
- **Characters from a photo.** Any character (in the Codex's Looks, a player's setup, or a joined player's own menu) can be drawn from a photo taken with the camera or picked from the library. The iPhone picture model or your PC (ComfyUI with Qwen Edit) draws the character's reference sheet so they look like the person, and Claude rewrites the character's fixed look to match, so every engine follows it. The photo is kept on the host's phone at about one megapixel; it isn't synced to your other devices or shared with other players.
- **Looks that change.** When a character, place or vehicle changes in the story (years pass, an arm is lost, the ship is refitted), the DM records a new look from that chapter on, and pictures of earlier chapters keep the old one. The host can do the same in Looks, and a joined player can describe a change to their own character from their menu. After a fix rather than a change (a new photo, a reimagined ship, a new art style), the host gets a card to redraw the pictures that show it: all of them, from a chapter on, or none. Redraws queue on the PC, and the old pictures stay a swipe away.
- **Image engines.** On iPhone (FLUX.2 klein 4B, a free open model run with MLX; a one-time 4.6 GB download; automatic, paints from the reference sheets so characters stay the same, and only while nothing is being read, since it borrows the voices' memory), Apple Image Playground (opens Apple's own screen already filled in; one tap per picture), a free automatic web generator, or your PC running ComfyUI (automatic, best consistency). Every picture, whichever engine drew it, is saved into the story, its Memories and can be pinned as a reference. Adding another engine means one new file.
- **Deep story setup.** A new story starts with a session zero: your character, genre and inspirations, the opening, must-have elements, hard lines and content dials, moments you hope to experience, how real the puzzles, dilemmas and dangers should be (including whether companions or you can die), how often risk comes up, and how long the story should run. The DM then asks a few questions to shape the plot and records your answers at the top of the bible as the rules of the table. "Quick start" asks only the essentials.
- **Universes.** Stories can share a world. A universe has its own bible (history, factions, places, rules, recurring characters, a timeline and a spoiler-sealed Universe Vault). New stories in a universe can follow new characters in other places or eras, and the DM weaves in what happened in the universe's other stories, updating the shared canon as you play. New stories inherit the universe's art style and character looks. "Universe notes" shows the universe bible without its Vault.
- **Play together.** Friends join from their own iPhones, nearby (Wi-Fi or Bluetooth, no accounts) or from anywhere over iCloud, live or on their own time. The host's phone runs the story; each player sees only their own secrets, gets a "Your turn" notification even with the app closed, and is asked before the host undoes their turn.

## Honest limits on pictures

Since iOS 27, Apple only lets apps use its generator through its own Image Playground screen (Apple discontinued the background ImageCreator API: developer.apple.com/news/?id=dz9wvq0r), so Apple pictures take one tap each. If it says Image Playground isn't available: turn on Apple Intelligence (Settings > Apple Intelligence & Siri) with a language that matches your iPhone's, open Apple's Image Playground app once so it finishes downloading, and check Screen Time isn't blocking Image Creation. Apple's generator is free and private, but it only has a few cartoon-like styles (Illustration, Animation, Sketch), it won't do photorealistic people, and it keeps a character only roughly the same from picture to picture, even with the fixed looks and a reference image. If consistency matters most, use On iPhone or your PC: ComfyUI with a character LoRA or IP-Adapter, driven by the same visual guide, gives much tighter control. The app already talks to ComfyUI; you'd export your workflow in API format, put `"%PROMPT%"` and `"%SEED%"` (and optionally `%REF_IMAGE%`) in it, and paste it into Settings. Away from home, Tailscale on the PC and phone lets the phone reach it.

## Installing through TestFlight

The app needs a paid Apple Developer account. The "TestFlight" workflow signs every build of main and uploads it to TestFlight, so you and your friends install and update from the TestFlight app. It stays switched off until the repository has:

- **Secrets** (Settings > Secrets and variables > Actions > Secrets): `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (the whole contents of the App Store Connect API key's .p8 file) and `APPLE_TEAM_ID`. Secrets never appear in the repo or in build logs.
- **Variable** (same page > Variables): `BUNDLE_ID`, the bundle ID of the app record in App Store Connect.

Make the API key under App Store Connect > Users and Access > Integrations > Team Keys with the **Admin** role: the cloud build signs with an Apple-managed distribution certificate, which only Admin keys can use. The app gets push notifications, iCloud (CloudKit) and the extra memory for Qwen voices (`AdventureVoice/AdventureVoice.entitlements`), and shows a Live Activity while a table is open ("Your turn · 2 waiting" on the Lock Screen and in the Dynamic Island).

**iCloud tables and story sync (one-time, in CloudKit Console).** TestFlight builds use iCloud's production environment, whose record types have to be set up once by hand: open icloud.developer.apple.com > CloudKit Console > the app's container (`iCloud.` followed by the bundle ID) > Development > Schema > Record Types, add:
- a record type named `Item` with four fields: `path` (String), `updated` (Date/Time), `data` (Encrypted Bytes) and `file` (Asset);
- the share record type `cloudkit.share`, which sharing a table creates. Production can't create it on the fly ("Cannot create new type cloudkit.share in production schema"), so it has to be in the Development schema before deploying. It needs no fields of its own;
- a record type named `Nudge` with four String fields: `to`, `story`, `title` and `body`. Then under Schema > Indexes, add a **Queryable** index on `Nudge`'s `to` field. Nudges are the "Your turn" notifications: the host's phone leaves one in the public database for the player who is up, and each phone subscribes to the ones addressed to it, so the alert arrives even when the app was swiped away.

Then choose Deploy Schema Changes to send all three to Production. That one index is the only one needed: everything else is read by record name and by zone changes. Shared tables (Table > Anywhere, over iCloud) and Sync stories with iCloud (in Settings > Stories and backups) need nothing else.


## What it costs

Building is free (a public repository gets free build minutes); installing through TestFlight needs the Apple Developer account. The Claude API is billed per use (it isn't part of a Claude subscription): create a key at platform.claude.com and add a little credit. Rough guide, not a quote: Opus 5.5 costs about 1 to 2 cents a turn, Sonnet 5.5 about half that, and Haiku 5.5 a small fraction of a cent, with simpler storytelling. Switch models in Settings any time. Kokoro, Qwen3-TTS and Apple voices, listening and Apple's pictures are free.

## First run on the phone

1. Download a Premium voice: Settings, Accessibility, Read & Speak (Spoken Content), Voices, English, then pick one marked Premium (for example Ava or Zoe).
2. For pictures, pick an engine in Settings: On iPhone (download the picture model there first), Apple (needs Apple Intelligence), the free web generator, or your PC.
3. Open the app, tap the gear, paste your Anthropic API key (platform.claude.com), and pick your voice.
4. Tap your story (or "Start a brand-new story" for a session zero), allow the microphone, and play.

## Moving stories to another copy of the app

In Settings > Stories and backups, "Back up all stories" saves one file (stories, chapters, pictures, looks, voices, universes and framework notes) to Files; "Import a story backup" restores it in another copy, for example on a new phone or in an install with a different bundle ID. Press and hold a story to export just that one. Stories already present are left untouched.

## Adding a story bible

Story bibles never go in the repository: they're personal and full of spoilers. Instead, get the bible file onto the iPhone (for example save it to iCloud Drive or the Files app) and use "Import a story bible file" on the library screen. Its first heading becomes the title, and the app never displays it. Or tap "Start a brand-new story" and the DM writes the bible with you in a session zero.

## How it talks to Claude

- Model: Claude Opus 5.5 (`claude-opus-5-5`) by default, at medium effort. Sonnet 5.5 and Haiku 5.5 are cheaper; low effort answers faster; Fast mode (Opus only) is about twice the price for quicker replies. All in Settings.
- Streaming over HTTPS straight to the Anthropic API with your key (stored in the iPhone Keychain).
- The framework, app rules and the bible as of the chapter's start form a cached system prompt (1-hour cache), and the conversation itself is cached too, so each turn only pays full price for the new part.
- Server-side fallbacks are switched on for Opus and Sonnet: if a safety check ever declines a turn (dark themes can occasionally trip one), the API retries it on a suitable fallback model automatically.
- The DM saves through hidden tools. `save_bible` replaces only the sections it names; the app refuses a section that looks cut short and asks the DM to resend it.

## On-device voices: what to expect

- **My voices** (Settings > Voices > Voice library): design a voice by describing it (Qwen3-TTS 1.7B VoiceDesign, 4-bit, about 2 GB, loaded only while designing), or clone one from a 5 to 15 second recording. Saved voices can be picked for the narrator or any character, re-rolled, renamed and deleted, and the play menu's Character voices can design a voice for every character from the DM's descriptions. Lines are then spoken by the Qwen3-TTS 0.6B Base model from the saved clip. A cloned voice keeps the delivery of its clip, so per-line moods don't change it. Clone only your own voice or a voice whose owner agreed; the app asks you to confirm that. Voices stay on the phone and in story backups.

- Kokoro (about 350 MB) and Qwen3-TTS (0.6B, 8-bit, about 2 GB, since its audio decoder stays full size) download from Hugging Face inside the app the first time they're used. Nothing is bundled, so the app stays small. A line is only ever read in its own voice: the first time, the story waits for the download (in hands-free, those lines are skipped meanwhile).
- Even with the increased memory limit, the bigger models come close to what iOS allows. The app checks free memory before loading a model and never loads one while it's off screen. If iOS closes the app twice in a row while a model loads or speaks on screen, that engine is switched off (and says so) and its lines are skipped. Each new build clears that, so a fixed crash does not keep an engine off. In TestFlight copies, Settings > Developer > Test voice engines downloads each engine, shows the memory it used and how fast it speaks, and turns a switched-off engine back on.
- iOS doesn't let apps use the GPU in the background, so with the app in the background or the screen locked, lines already voiced keep playing and new ones are skipped (the text stays on screen).
- Kokoro reads faster than real time on recent iPhones. Qwen3-TTS may be slower, which shows up as short pauses between lines.

## Files

- `AdventureVoice/App`: the play session, settings, picture queue, iCloud tables and story sync, notifications.
- `AdventureVoice/Engine`: stores and services that need nothing from Apple (the story store, the DM tools); built and tested with the rules.
- `AdventureVoice/Core`: pure rules (turn parsing, table moves, undo, nudges, the event log), covered by `AdventureVoiceTests`.
- `AdventureVoice/Multiplayer`: tables for phones nearby (MultipeerConnectivity) and anywhere (iCloud).
- `AdventureVoice/Claude`: API client (streaming, caching, fallbacks), DM tools, JSON helper.
- `AdventureVoice/Voice`: multi-voice narration (`Narrator`), the on-device voice engines (`NeuralTTS`), voice profiles and casting (`VoiceProfile`), and hands-free listening (`Listener`).
- `AdventureVoice/Story`: storage, bible backups, spoiler-free view, turn parsing.
- `AdventureVoice/Art`: image engines (iPhone FLUX.2 klein, Apple, the free web generator, ComfyUI) and the consistency prompt builder. Third-party code notices are in THIRD_PARTY_NOTICES.md.
- `AdventureVoice/Views`: library, play screen, settings, voice editors and engine test, story notes, visual guide, memories.
- `AdventureVoice/Resources`: the framework and the app-specific DM rules.
- `AdventureVoiceWidget`: the Live Activity on the Lock Screen and in the Dynamic Island.
- `project.yml`: Xcode project definition (generated in the cloud by XcodeGen).
- `.github/workflows`: "TestFlight" (signed build of main, uploaded to TestFlight) and "Build check" (compile and tests on every push).
- `tools/pc-helper`: starts ComfyUI on your PC when the app needs pictures and stops it when idle.
