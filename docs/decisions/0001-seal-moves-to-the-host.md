# 0001: Every move over iCloud is sealed for the host's phone

Status: accepted, 2026-12-20; open question 1 must be answered before release. Checked against `rework` at e58c31e.

## Context
A table over iCloud is one zone that everyone with the invite link can read and write. The host seals each player's file, but a player's move (`sendThroughCloud`, `CloudHost.swift`) is only signed: every phone at the table can read it until the host removes it, which can take days if the host's app is closed. Moves carry a player's real photo, secret moves, questions for the DM, content limits and confessionals.
In scope: moves from a player's phone to the host over iCloud, and whether the host key they are sealed for is real. Out of scope: nearby play (`MCSession`, encryption already `.required`), `table.json`, pictures and voices (shared on purpose), hiding who plays when.

## Options
1. **Do less: seal the photo only.** Smallest change, but secrets, questions and limits stay readable, and there are two formats.
2. **Seal private moves only.** Needs a list of what is private; one forgotten case leaks silently, and an unsealed file tells everyone what kind of move it is.
3. **Every move, with the existing static key (ECDH + HKDF).** Today's key is the same in both directions, so a host-to-player file could be reflected as a move. It would need a second HKDF label and our own binding of story, sender and time.
4. **Every move, HPKE (RFC 9180) with a fresh key per move.** A standard construction with less code of ours. CryptoKit has it from iOS 17 and macOS 14 (documentation; our targets are iOS 18.1 and macOS 14.0). swift-crypto 3.15.1, pinned in `Package.resolved`, has the same `Curve25519_SHA256_ChachaPoly` suite (source read).

## Decision
Option 4: one code path, no unsealed fallback.

**Envelope**, the JSON at `<story>/moves/<phone>-<ms>.json`:
`struct SealedMove: Codable { var to: String; var key: Data; var sealed: Data; var signature: Data }`
- `to`: the host key it is sealed for. `key`: HPKE's 32-byte encapsulated key. `sealed`: the `SharedMove` JSON, encrypted.
- `context` = UTF-8 of `"adventure-together move 1\n" + path + "\n" + to`. The path holds the story, the sender's public keys and the time.
- Seal first: HPKE base mode, `info = context`, no extra associated data. Then sign: Ed25519 over `context + "\n" + key + sealed`.
- The host takes the sender from the file name, checks the signature, checks `to`, opens, then checks `SharedMove.phone` is the sender. Before the signature it checks that `to` and `key` are whole 32-byte keys, or bytes could shift between the signed parts.
- So a copy at another table, under a later time or under another name fails the signature. A player who re-signs someone else's sealed bytes as their own fails to open, because the path is in the HPKE key. Putting the same file back is dropped by the existing `seen` times (kept on the host's phone).
- **Key reuse is safe.** The host's agreement key also makes the player-file keys. HPKE's "HPKE-v1" label keeps its secrets apart even when another scheme uses the same Diffie-Hellman result (RFC 9180, 9.6). Player files keep their format.
- Still visible to the table: the sender's phone id, the time and the size.

**Is the host key real?** Today, no: any participant can rewrite `table.json` with their own key and read what follows. In scope now: `CloudDrop.read` on a player's phone returns a file only if `lastModifiedUserRecordID` is the zone's owner. iCloud's server sets that field, not the app. A player's phone reads only files the host wrote, so this also stops forged tables, pictures and voices. The host rewrites `table.json` at every check, so a forged one lasts seconds while the host's app is open. Rejected: pinning the first key (Keychain items are `ThisDeviceOnly`, so every new host phone is a legitimate change), signing `table.json` (nothing vouches for the signing key), the key in the invite (iCloud's own link, the one sent today, can't carry it).

**Sending.** The outbox keeps the plain move on the player's own phone; it is sealed when written, never earlier.
- `TableGuest.moveKey` comes only from an owner-checked `table.json` whose version is 14 or later (`TableWire.hostOpensMoves`: the version that began sealing, not this app's own, so a later version bump doesn't strand moves). `open` already reads the table before `join`, so the first `.present`, `.claim` or `.newPlayer` has a key. With no key, `flushOutbox` writes nothing and the next refresh tries again.
- `markWritten` drops a move that isn't a Party choice at once, so a photo leaves the player's phone when iCloud has it.
- `CloudOutbox.load(_:phone:)` replaces the silent `try?`: an outbox from an older build, or moves named for this phone's former id, are deleted and the player is told: "Something you sent earlier may not have gone out. Check your last move and send it again if it's missing."

**On the host**, `TableSeal.openMove` gives one of four results:
| Result | What the host does |
| --- | --- |
| `move(phone, body)` | As today. While the DM is busy the file stays in iCloud, sealed. |
| `otherKey(phone)`: good signature, sealed for an earlier host key | Remove it. A seated player gets a private message (which also sends a notification): "The host's game moved to another iPhone, so something you sent may not have arrived. If your last move is missing, please send it again." Without a seat, the host's notice says, once per connection, to ask them to choose their character again. One message per phone per check, and its time goes into `seen` under `<phone>\|key`, so putting the file back can't repeat the message. |
| `unknown`: not an envelope, or signed for this key but unreadable | Remove it; once per connection: "A player's phone has a different version of Adventure Together, so what it sent didn't arrive. Everyone needs the latest build." |
| `forged`: wrong signature or file name | Remove it, say nothing. |

A read that returns nil stays for the next check. The "half-synced" branch goes: a CloudKit record arrives whole. Old readable photos and moves come back `unknown`, so they are deleted at the first check after the host updates and opens that story. No separate sweep.

**Versions.** `TableWire.version` = 14 ("14: moves over iCloud are sealed for the host").
- New player, old host: moves wait on the player's phone. `checkVersion` over iCloud says: "The host's app is older than yours. Ask them to update it. Until then, what you send waits on this phone." Party choices still expire after 10 minutes.
- Old player, new host: the old app already says to update. What it sends is deleted unread, with the `unknown` notice.

## Consequences
- **The privacy policy may say:** "What you send to the host over iCloud, including your photo and secret moves, is encrypted on your iPhone so that only the host's iPhone can open it. What the host sends to you alone is encrypted so that only your iPhone can open it. Others at the table can see that your phone sent something, when, and roughly how much." It may not say "only that player's iPhone can read it" (the host's phone reads it too), nor that the whole table is encrypted from other players. It must still say where the host's phone sends a photo or move next (the AI service, the host's own picture computer).
- **One story open on two of the host's devices:** each publishes its own key and removes moves sealed for the other, whose senders are asked to send them again. Two devices hosting one story already overwrote each other's table before this change.
- **Residual risks:** size hints at the kind of move (a photo stands out; no padding). A stolen host key opens old copies of moves (HPKE has no forward secrecy for the recipient). Anyone with the link can still delete or overwrite files. An older build still sends readable moves until it is updated. Photos sent before this change may already have been read.
- A host who changes phones can't open moves already waiting; their senders are asked to send them again. That message is an ordinary private message (a `PrivateBeat` with no `question`), so the DM also sees it when that player next asks a question (`AskSession.swift`); harmless.
- The table service needs no change: it stores bytes and never parses them (`table_service.py`). It has no author stamp, so a table hosted there needs the host key in its join link first.

## What would change this
The owner field missing on players' phones: ship the sealing without the owner check, and add to the policy that a player with a modified app could pose as the host. Hosts often switching between their own devices: sync the host key through iCloud Keychain. Tables for strangers: a zone per player, and padding.

## Open questions
1. Does a participant see the owner's real id in `lastModifiedUserRecordID` in the shared database? The documentation only says "the user who most recently modified the record". If not, no remote table opens. Check before release: two iCloud accounts, one build, open a table.
2. HPKE was checked in documentation and source, not compiled. The `tests`, `linux` and `android` jobs settle it.
3. Settled: `TableIdentity.key` made a new key whenever the Keychain couldn't be read, and a push can wake the app before the first unlock after a restart. Keys are now made only when there are none (`Keychain.read`); until the Keychain can be read, the phone has no id and sends, opens and publishes nothing.

## Implementation outline
1. `Core/CloudRules.swift`: `moveFile(phone:at:)`, `moveSender(_:)` (all before the last dash), `fromHost(editor:zoneOwner:me:)`.
2. `Core/TableSeal.swift` (new): phone id encoding, `sealMove`, `openMove`, `sealSeat`, `openSeat`, keys passed in. Core already imports CryptoKit or swift-crypto, so macOS and Linux CI run its tests with no project change.
3. `AdventureVoiceTests/TableSealTests.swift` (new): round trip, also photo-sized; no plaintext in the file; sealing twice differs; each field changed; path moved to another story, time or sender; sealed bytes re-signed by another player; another phone's key; an earlier host key; version 13 and plain moves are `unknown`; bad host keys give nil; a player file never opens as a move; player file round trip and tamper; one fixed envelope opened on every platform; the path passes `HTTPDrop.isValid`; seal, write, list, read and open through `FolderDrop`.
4. `Core/CloudOutbox.swift`: `Item.data` becomes `move`; `load`, `markWritten` and `forget` as above. `Core/TableWire.swift`: version 14, `hostOpensMoves(_:)`. Extend `CloudOutboxTests`, `CloudRulesTests`, `TableWireTests`; `WorldWireTests` pins version 13 and moves to 14.
5. `Multiplayer/TableCrypto.swift`: keep only the Keychain keys, `phoneID` and `hostKey`; delete `Signed`, `sign`, `verify`, `Sealed`, `seal`, `open` and the helpers.
6. `Multiplayer/CloudDrop.swift`: owner check in `read`; `write` returns false when a big file can't be prepared (today it saves an empty record and reports success, so a photo could vanish).
7. `Multiplayer/CloudHost.swift`: `publish`, `pickUpMoves` (`toldUnsigned` becomes the once-per-connection flag for `unknown`; the `?? move.created` time goes, and a name without a time is `forged`), `open`, `refreshFromCloud`, `flushOutbox`, `sendThroughCloud` (with no key, the notice says it waits). A changed `moveKey` clears `waitingToBeAdded`. `Multiplayer/NearbyTable.swift`: `moveKey`, cleared in `stop`; `checkVersion`.
8. Two-account check (question 1), then release, then the new policy text. Open each shared story once to clear old moves.
