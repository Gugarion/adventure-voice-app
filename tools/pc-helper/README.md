# PC helper

A tiny always-light program that starts ComfyUI and the table relay when the app asks for them, and stops each one after it has sat unused (20 minutes by default), so the graphics card is free the rest of the time. Python standard library only.

    python pc_helper.py --comfy-dir "<ComfyUI_Windows_portable folder>" --relay-dir "<folder for table files>"

Options: `--port` (default 8789), `--comfy-port` (8188), `--relay-port` (8790), `--idle-minutes` (20), `--log-dir`.

Make it reachable from your phone only through your tailnet:

    tailscale serve --bg --https=8444 8789

The app calls `POST /start?what=comfy` (or `relay`, `all`) before it needs a service and polls `GET /status` until it says `running`. `POST /stop` stops one now. ComfyUI counts as used while it has jobs queued; the relay counts as used while table files change.
