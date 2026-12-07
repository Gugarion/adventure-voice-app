# Stats collector

Takes the anonymous daily stats that phones send when their player chose "Share stats", and shows the totals on a
small page. It costs nothing, needs no account, and keeps only what passes its checks. One Python 3 file, standard
library only.

What phones may send is fixed by the app (`AdventureVoice/Core/TelemetryEvents.swift`). `schema.json` here is the
same list; a test fails when the two differ. Regenerate it with
`STATS_WRITE_SCHEMA=1 swift test --filter TelemetryTests` from the repo's top folder.

## Start it

It is part of the host box: from the `host` folder, `docker compose up -d` starts it beside the table service
(`docker compose up -d stats` starts it alone). Or without Docker:

    python stats/stats_service.py --data ./stats-data

Then open http://127.0.0.1:8792 for the Stats page.

## Two listeners

| Port | Routes | Who may reach it |
| --- | --- | --- |
| 8791 (upload) | `POST /stats`, `GET /health` | Phones. Today over your tailnet; later through a Cloudflare Tunnel that routes only `/stats` |
| 8792 (page) | `GET /`, `GET /summary.json` | You only: this computer or your tailnet. Never public |

Both listen on 127.0.0.1 by default (in `host/docker-compose.yml` too). Don't forward either port on your router.
A phone sends only when its player chose "Share stats" and Settings > Privacy > "Send stats to" has this
collector's address (http://<this computer>:8791); there is no built-in address.

## What it keeps

- A batch is one phone's counts for one day. It is refused (422) unless every field and value is on the list, the
  day is within the last 15 days, and nothing extra is there. Free text can't get in.
- No IP address, header or request line is logged or stored. There is no access log.
- Raw batches are deleted after 30 days. Daily totals (added up per day, app version, platform and phone tier)
  are deleted after 25 months.
- The page shows the last 30 days, per field. Any value seen fewer than 5 times is folded into "fewer than 5".
- A batch's `nonce` is random per batch. It only lets a resend (after a lost answer) count once.

## Answers

| Route | Answer |
| --- | --- |
| `POST /stats` | 204 taken (also for a resend); 400 not JSON; 411 no length; 413 over 256 KB; 422 not on the list; 429 too many for now |
| `GET /health` | 200 `{"ok": true}` |

Options: `--host`, `--upload-port`, `--page-host`, `--page-port`, `--data`, `--schema`, or `STATS_HOST`,
`STATS_UPLOAD_PORT`, `STATS_PAGE_HOST`, `STATS_PAGE_PORT`, `STATS_DATA`, `STATS_SCHEMA`.

Tests: `cd stats && python -m unittest`. The app's side is `AdventureVoice/Engine/Telemetry.swift`
(`HostBoxTelemetry`).
