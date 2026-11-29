# Table relay

Lets friends who aren't in the same room play a story live, each on their own iPhone. The host's phone still
runs the story and talks to Claude. The relay only passes small files between the phones. It uses
nothing but Python's standard library and costs nothing to run.

## Run it

On a computer that stays on while you play (Windows, Mac or Linux) with Python 3 installed:

    python relay.py

It listens on 127.0.0.1:8765 and keeps table files in a `tables` folder next to it. Leave the window open.

## Let the phones reach it

The app needs an https address. The easiest free way is [Tailscale](https://tailscale.com) on that computer:

- **Friends without Tailscale:** `tailscale funnel 8765` gives a public https address like
  `https://your-computer.your-tailnet.ts.net`. Anyone with the address *and* a table code can use that table,
  so keep codes private. Stop it with `tailscale funnel 8765 off`.
- **Everyone on your tailnet:** `tailscale serve 8765` gives an https address only devices in your
  tailnet can reach.

## Play

1. Host: open the story, then Players > Friends elsewhere. Enter the relay's address, tap New code, then Connect.
   Share the address and code with your friends (the Share button does this).
2. Friends: Join a table > Play live from anywhere, enter the address and code, pick the story and their player.

Moves arrive within a few seconds. Private messages and secret moves still go only to their player in the
app, but anyone with the code could read the table's files on the relay, so share it only with the players.
Tables nobody uses for 60 days are cleaned up.
