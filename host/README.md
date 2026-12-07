# Host box: run your own table service

The host box runs two small programs: the table service below, and the stats collector (`stats/README.md`),
which keeps the anonymous stats that testers' phones send when their player chose "Share stats". One
`docker compose up -d` starts both.

The table service is a small program that keeps a shared table's files on your own computer, so players whose phones can't use
iCloud (and, later, Android and desktop players) can join your table. It costs nothing, needs no account, and
stores only what the app sends it. The app signs and seals those files before sending them; the service keeps
them as they are and never looks inside.

It runs in Docker. The first target is a Windows PC with Docker Desktop; any computer with Docker works the same.

## Start it

1. Install Docker Desktop and start it.
2. Open a terminal (on Windows: PowerShell) in this `host` folder.
3. Run:

       docker compose up -d

   The first time, this builds the service on your computer. Nothing is downloaded except Python's official
   base image, and nothing is uploaded anywhere.

It starts again by itself when the computer or Docker restarts. Check it is running with
`docker compose ps` (both should say "healthy"), or open http://127.0.0.1:8790/health in a browser. The stats
page is at http://127.0.0.1:8792.

## The token

On first start the service makes a secret token. The app needs it to read and write tables. To see it:

    docker compose exec table-service cat /data/token

(It is also printed once in `docker compose logs table-service` the first time.) Treat it like a password:
anyone with the token and a way to reach the service can read, change or delete every table on it.

To use a token of your own instead, uncomment the `environment` lines in `docker-compose.yml`, put a long
random string there, and run `docker compose up -d` again.

## Stop it

    docker compose down

Your tables and stats are kept. `docker compose up -d` brings them back.

## Wipe it

To delete every table, the token and the stats for good:

    docker compose down -v

The next start makes a new, empty store with a new token.

## Who can reach it

Only this computer. The service is published on 127.0.0.1 (port 8790), so other computers, phones on your
Wi-Fi and the internet cannot reach it. Reaching it from phones, from elsewhere in your home or from outside
your home network is a later step, with its own instructions; until then, please don't change the `ports`
line in `docker-compose.yml` or forward the port on your router. The service has no encryption of its own
(plain HTTP), so it must not be put on the open internet as it is. The same goes for the stats collector's
ports, 8791 and 8792.

This box runs the table service and the stats collector only. It never exposes your picture server (ComfyUI);
keep that on 127.0.0.1.

## Without Docker

The service is one Python 3 file with no extra packages:

    python table-service/table_service.py --data ./table-data

It listens on 127.0.0.1:8790. Options: `--host`, `--port`, `--data`, `--max-body` (largest file, in bytes,
16 MB by default), or the environment variables `TABLE_SERVICE_HOST`, `TABLE_SERVICE_PORT`,
`TABLE_SERVICE_DATA`, `TABLE_SERVICE_MAX_BODY` and `TABLE_SERVICE_TOKEN`.

## For developers

Routes (all but `/health` need `Authorization: Bearer <token>`; a missing or wrong token gets 401):

| Route | Answer |
| --- | --- |
| `GET /health` | 200 `{"ok": true}` |
| `GET /files/<path>` | 200 with the bytes, or 404 |
| `PUT /files/<path>` | 204 stored; 411 without Content-Length, 413 too big, 409 if a folder is in the way |
| `DELETE /files/<path>` | 204, also when the file was never there |
| `GET /list?dir=<folder>` | 200 `{"files": [{"name", "size", "updated"}]}`, files directly in that folder, sorted by name; `updated` is seconds since 1970; `dir=` (empty) is the top |

A path is 1 to 16 parts joined by `/`; each part is 1 to 128 of `A-Z a-z 0-9 . _ -` and doesn't start with a
dot; 512 characters in all. Anything else gets 400. Writes go to a temporary file first and are swapped in, so
a reader never sees half a file. Tests: `cd table-service && python -m unittest`.

The app's side is `AdventureVoice/Engine/HTTPDrop.swift`.
