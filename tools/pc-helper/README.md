# PC helper

A tiny always-light program that starts ComfyUI when the app asks for it, and stops it after it has sat unused (20 minutes by default), so the graphics card is free the rest of the time. Python standard library only.

    python pc_helper.py --comfy-dir "<ComfyUI_Windows_portable folder>"

Options: `--port` (default 8789), `--comfy-port` (8188), `--idle-minutes` (20), `--log-dir`, `--debug-dir`, `--token`.

Set a token (any long random string) with `--token` or the `ADVENTURE_HELPER_TOKEN` environment variable, and type the same token in the app under Settings > Your PC. The app sends it in the `X-Adventure-Token` header; requests without it get 401. Keep the token out of shared files and the repository.

Make it reachable from your phone only through your tailnet:

    tailscale serve --bg --https=8444 8789

The app calls `POST /start?what=comfy` before it needs ComfyUI and polls `GET /status` until it says `running`. `POST /stop` stops it now. ComfyUI counts as used while it has jobs queued, until `--idle-minutes` after its last finished job (checked every 30 seconds).

A ComfyUI that something else started (you, a script) is never stopped or killed. After the same idle time the helper sends it `POST /free` (`unload_models`, `free_memory`) once, so its models leave graphics memory; it asks again only after new work.

Checking character sheets (off unless turned on in the app under Settings > Pictures on my PC): `POST /check?tag=...` has a vision model look at a finished sheet for faults such as an extra figure, the wrong sex or tusks out of place, and `GET /check?tag=...` gives the answer. It needs [Ollama](https://ollama.com) with `ollama pull gemma4:12b` (8 GB) and about 9 GB of free graphics memory. The painter and the checker don't fit on one card together, so a check waits until ComfyUI has no work, has it free its memory, and unloads the model again afterwards: about 12 seconds a sheet, plus about 40 for the change. Without Ollama, the model or the memory the sheet counts as unchecked and is used as it is. The answers are kept in `<log-dir>/sheet-checks.jsonl`.

Debug mirror (off unless turned on in the app under Settings > Developer, which only TestFlight and debug copies have): the host phone sends each picture it paints to `POST /debug/picture` (JSON: the prompt fields, the final words the painter got, the picture and its reference pictures), and "Send this story to my PC" sends one story's backup to `POST /debug/story`. They are saved under `--debug-dir` (default `<log-dir>/debug`), one folder per story: `<time>_<tag>.png`, `.json` and `_refN.jpg`, and `story_<time>.json`. The debug routes work only when a token is set. A story backup holds the whole story, its secrets and pictures included (up to 1 GB). Keep the debug folder out of shared places. 

Looks from older stories (when one is opened, or "Convert old stories on my PC" under Developer): the app sends only a story's look files to `POST /convert/in`, kept as `<debug-dir>/convert/in/<id>.json`, and takes what was made of them from `GET /convert/out?id=...` once `<debug-dir>/convert/out/<id>.json` is there. With `--look-converter <script.py>` the helper runs `script.py <debug-dir>/convert --only <id>` as soon as looks arrive; without it, it converts nothing. These routes work only when a token is set. Looks can hold a story's secrets too.

Tests: `python -m unittest -v` here.
