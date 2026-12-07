# Join links

Every way into a table starts from one link:

- tapped in a chat app,
- scanned as a QR code (the QR code holds the same link),
- sent with the Share button,
- or pasted into **Join a friend's game > Paste a link**.

`AdventureVoice/Core/JoinLink.swift` builds and reads these links. Every entry point goes through it.

| Link | Means |
| --- | --- |
| `https://<address>/join` | look for the host's table nearby |
| `https://<address>/join#icloud=<token>` | accept a table shared over iCloud |
| `adventurevoice://join` (`#icloud=<token>` optional) | the same, with the app's own link (still works) |
| `https://www.icloud.com/share/<token>` | iCloud's own invite link, also accepted when pasted |
| `adventurevoice://rejoin?table=<id>&mode=<nearby\|cloud>` | back to this phone's seat (turn notices only, never shared) |

The iCloud token is the secret part of the link: anyone who has it can join. It always goes after `#`, and
browsers never send that part to a web server, so the site that hosts the address never sees it.

## Today: switched off

`JOIN_LINK_ADDRESS` in `project.yml` holds a placeholder (`https://example.com/...`). While it does, the app
behaves as it did before join links existed:

- the nearby QR code holds `adventurevoice://join`, and "Send how to join" sends instructions rather than a link;
- the iCloud invite sends iCloud's own link.

No https join link is shown or sent, and the app doesn't accept one.

## Turning it on (free)

1. **Pick an address you control.** Apple reads one file from the root of the host, so the host must serve
   `https://<host>/.well-known/...`. Free options include a GitHub Pages *user* site (`<name>.github.io`, from a
   repository named exactly that; a project site under `/<repo>` can't serve the host's root) or another
   free static host. Don't use a domain you'd have to pay for unless the owner agrees.
2. **Set the address.** In `project.yml`, set `JOIN_LINK_ADDRESS` to `https://<host>` or `https://<host>/<path>`.
   Join links become `<address>/join`. A repository variable passed to the build can override it instead.
3. **Add the entitlement.** In `AdventureVoice/AdventureVoice.entitlements` add:
   ```xml
   <key>com.apple.developer.associated-domains</key>
   <array>
       <string>applinks:<host></string>
   </array>
   ```
   The App ID needs the Associated Domains capability (Certificates, Identifiers & Profiles > Identifiers),
   which is free with the developer account.
4. **Host one small file** at `https://<host>/.well-known/apple-app-site-association`. It must be JSON with no
   `.json` extension and no redirects:
   ```json
   {
     "applinks": {
       "details": [
         { "appIDs": ["<TEAM_ID>.<BUNDLE_ID>"], "components": [ { "/": "/<path>/join" } ] }
       ]
     }
   }
   ```
   Use `"/join"` when the address has no path. On GitHub Pages, add an empty `.nojekyll` file so the
   `.well-known` folder is published.

The app already handles universal links (`SceneDelegate` and `onContinueUserActivity` in `LibraryView`). Once
the address is set, the QR code and the Share button use the https link.

Optional: a page at `<address>/join` for people who don't have the app yet, saying where to get it. Keep it
static, with no scripts and no analytics, so nothing reads the `#` part.

## Short table codes (not shown yet)

`TableCode` (in the same file) is a six-character code, shown as `K7M-P3X` and read out as "K, 7, M. P, 3, X."
It uses Crockford's alphabet (no I, L, O or U). Typing is forgiven: any case, spaces and dashes are fine, and
O, I, L and U are read as 0, 1, 1 and V.

A code carries nothing by itself, so something has to remember which table it stands for:
`Engine/TableCodeLookup.swift` is the port, and `MemoryTableCodes` is the only adapter, used by tests. There is
no free lookup service yet, so the app doesn't show codes. A future service adapter keeps the iCloud token, so
it must protect it as carefully as the link itself.
