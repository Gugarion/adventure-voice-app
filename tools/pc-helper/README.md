# PC helper

A tiny always-light program that starts ComfyUI when the app asks for it, and stops it after it has sat unused (20 minutes by default), so the graphics card is free the rest of the time. Python standard library only.

    python pc_helper.py --comfy-dir "<ComfyUI_Windows_portable folder>"

Options: `--port` (default 8789), `--comfy-port` (8188), `--idle-minutes` (20), `--log-dir`, `--token`, `--reserve-vram` (3), `--comfy-python`.

The app draws with Qwen Image Edit 2511 through Nunchaku. ComfyUI needs the ComfyUI-nunchaku and ComfyUI-QwenImageLoraLoader custom nodes, a Nunchaku Qwen Image Edit 2511 model (`nunchaku_qwen_image_edit_2511*` in `diffusion_models`), the Lightning 4-step LoRA, the Qwen 2.5 VL text encoder and the Qwen Image VAE. Nunchaku needs a PyTorch version it has wheels for, so its ComfyUI often runs from its own venv: point the helper at that venv's Python with `--comfy-python "<folder>/venv/Scripts/python.exe"`, with `--comfy-dir` the folder that holds `ComfyUI/main.py`.

Set a token (any long random string) with `--token` or the `ADVENTURE_HELPER_TOKEN` environment variable, and type the same token in the app under Settings > Your PC. The app sends it in the `X-Adventure-Token` header; requests without it get 401. Keep the token out of shared files and the repository.

Make it reachable from your phone only through your tailnet:

    tailscale serve --bg --https=8444 8789

The app calls `POST /start?what=comfy` before it needs ComfyUI and polls `GET /status` until it says `running`. `POST /stop` stops it now. ComfyUI counts as used while it has jobs queued.
