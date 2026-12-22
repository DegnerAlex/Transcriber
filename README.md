# Transcriber

A desktop app that turns speech into text: talk into your microphone — or capture the audio playing through a system output device — and the recognized text is automatically typed into whatever application has focus. 

<img width="800" height="600" alt="image" src="https://github.com/user-attachments/assets/bff57a74-23d5-45fd-8f52-4155ad219d61" />


## Features

### Audio capture

- **Input devices** — microphones and other capture devices (ALSA host via cpal; ALSA routes are collapsed per physical device, preferring `plughw`);
- **Output devices** — speakers, headsets, HDMI: select a sink and the app captures whatever is playing through it (PipeWire host, monitor capture) — useful for transcribing calls, videos, meetings;
- Hot-plug friendly: devices plugged in after the app starts appear after pressing Refresh (bind-mounted `/dev/snd` + a device-cgroup rule for the whole ALSA major);
- A live oscilloscope of the currently monitored stream, rendered on the
  GPU with pixi.js.

### Transcription

- **Automatic speech-to-text**: a built-in voice activity detector (adaptive noise floor, pre-roll capture, ~0.9 s end-of-speech pause) slices the audio into utterances — no button pressing needed;
- **Live drafts**: while you are still speaking, a partial transcription of the growing phrase is shown on top of the chat (updated every ~2 s);
- **Chat-style transcript**: each finalized utterance is a message in a full-height chat column; newest on top, with auto-scroll;
- **Language selection** — every language the loaded model supports, plus `auto` (see the table below);
- **On-the-fly model switching** — every `ggml` model found in `models/` is available as a chip in the UI;
- **Supported models** — any `ggml` file in `models/`: tiny/base/small/medium/large (incl. quantized q5_0/q5_1/q8_0 variants and large-v3-turbo); switching reloads the whisper context without restarting the app (~1 s).

### Text insertion

- **Auto-insert** — each finalized phrase is typed into whatever application has focus (enigo, X11 XTest); suppressed while the Transcriber window itself is focused, so text never ends up in the app's own UI;
- **Insert on/off** toggle persisted across restarts;
- **Copy to clipboard** — the whole transcript in chronological order (native clipboard plugin with web-API and `execCommand` fallbacks);
- **Mirror to file** — pick a `.txt` file via the native save dialog and the
  transcript is continuously written there (one utterance per line); the
  choice is remembered across restarts and can be unlinked with a single
  click;
- Transcription errors are surfaced as inline notifications.

### Supported languages

99 languages via the whisper language table, selectable per transcription:

| `en` | `zh` | `de` | `es` | `ru` | `ko` | `fr` | `ja` | `pt` | `tr` |
|---|---|---|---|---|---|---|---|---|---|
| `pl` | `ca` | `nl` | `ar` | `sv` | `it` | `id` | `hi` | `fi` | `vi` |
| `he` | `uk` | `el` | `ms` | `cs` | `ro` | `da` | `hu` | `ta` | `no` |
| `th` | `ur` | `hr` | `bg` | `lt` | `la` | `mi` | `ml` | `cy` | `sk` |
| `te` | `fa` | `lv` | `bn` | `sr` | `az` | `sl` | `kn` | `et` | `mk` |
| `br` | `eu` | `is` | `hy` | `ne` | `mn` | `bs` | `kk` | `sq` | `sw` |
| `gl` | `mr` | `pa` | `si` | `km` | `sn` | `yo` | `so` | `af` | `oc` |
| `ka` | `be` | `tg` | `sd` | `gu` | `am` | `yi` | `lo` | `uz` | `fo` |
| `ht` | `ps` | `tk` | `nn` | `mt` | `sa` | `lb` | `my` | `bo` | `tl` |
| `mg` | `as` | `tt` | `haw` | `ln` | `ha` | `ba` | `jw` | `su` | `yue` |


Plus `auto` (language detection). The language is persisted across restarts and applied to every transcription.


### GPU acceleration

- whisper.cpp is built with **both GPU backends**: `GGML_CUDA` (NVIDIA) and `GGML_VULKAN` (AMD, Intel, and NVIDIA as well) — the app picks the one matching the hardware;
- NVIDIA: the runtime CUDA libraries (`libcudart`, `libcublas`, `libcublasLt`) are bundled inside the AppImage; the NVIDIA driver (`libcuda.so`) comes from the target machine;
- AMD/Intel: transcription runs through Vulkan (`libvulkan` is bundled); the Vulkan driver comes from the target machine (RADV from Mesa is preinstalled on most Linux desktops);
- automatic CPU fallback when no GPU device nodes are present (no `/dev/nvidia*`, no `/dev/kfd`) or when the backend fails to initialize — the same build runs on GPU-only and CPU-only machines;
- model loading speed on the reference GPU (GTX 1650 SUPER): ~0.2–0.6 s regardless of model size;
- the CUDA 13.1 toolkit supports Turing (sm_75) and newer — older GPUs fall back to the CPU.

### Supported GPUs

| Backend | Vendor / family | Example GPUs | Status |
|---|---|---|---|
| CUDA (sm_75+) | NVIDIA, Turing … Blackwell | GTX 16xx, RTX 20xx–50xx, T4, H100 | **supported** — tested on GTX 1650 SUPER |
| Vulkan | NVIDIA (Turing+) | GTX 16xx, RTX 20xx–50xx | **supported** — alternative to CUDA |
| Vulkan | AMD RDNA/CDNA | RX 5000+, Radeon VII, MI series | **supported** — requires RADV (Mesa) or the AMDGPU-pro driver |
| Vulkan | Intel Arc / iGPU | Arc A/B series, Xe iGPU | **supported** — requires Mesa ANV |
| CPU | — | any x86_64 machine | **fallback** — supported |

\* pre-Turing NVIDIA cards (Maxwell, Pascal, Volta) are not supported by CUDA 13 — on Vulkan-capable ones they still run through Vulkan, otherwise on the CPU.
\* AMD/Intel: RADV/ANV drivers ship with Mesa on virtually every Linux distribution — no extra setup is needed.

On unsupported GPUs the app runs on the CPU automatically (see GPU acceleration above).

### Persistence

Everything survives app restarts and container recreation:

- the selected device (the capture monitor auto-resumes on startup),
- sensitivity, language, model, the Insert toggle, the transcript mirror file,
- the whole transcript chat (stored in `transcript.json` inside the app data directory, which is bind-mounted from the host),
- the chat is not cleared by auto-insert — only by the **Clear** button.

## Models

Stored in `transcriber/src-tauri/models/` (downloaded from [ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp)):

| File | Size | Notes |
|---|---|---|
| `ggml-base.bin` | 148 MB | baseline quality |
| `ggml-small-q5_1.bin` | 190 MB | fast, better than base |
| `ggml-medium-q5_0.bin` | 539 MB | good quality (current default) |
| `ggml-large-v3-turbo-q5_0.bin` | 574 MB | close to large-v3 |

Pick one with the chips in the UI (the choice is remembered). On startup the best available model is loaded; the priority can be overridden via `WHISPER_MODEL_PATH`. Without a GPU the app automatically falls back to the CPU.

## Development

```bash
docker compose up 
```

- `frontend` — the Vite dev server on `http://localhost:9999`;
- `transcriber` — the Rust application, the window opens on the host desktop.


## Download

Grab the packages from the [releases page](https://github.com/DegnerAlex/Transcriber/releases) — no installation needed:

```bash
chmod +x Transcriber-*-linux-x86_64.AppImage
./Transcriber-*-linux-x86_64.AppImage
```

- **[Latest release](https://github.com/DegnerAlex/Transcriber/releases/latest)** — `Transcriber-<version>-linux-x86_64.AppImage`, includes all whisper models (base / small / medium / large-v3-turbo) and the CUDA + Vulkan GPU runtimes;
- every supported Linux package type is built: the **AppImage** (portable, models next to the binary), **.deb** and **.rpm** (models installed under `/usr/lib/Transcriber/models` via the bundle resources), and **.pacman** — an AUR-ready archive with `PKGBUILD` and `.SRCINFO` (`transcriber-bin`);
- every release page lists the checksums and the changelog (`--generate-notes` from the commit history).

The packages require only the NVIDIA driver (CUDA path) or a Vulkan driver (RADV/ANV ship with Mesa) on the target machine; on CPU-only systems they fall back automatically. Windows and macOS builds are planned (see the GPU/backend table above for the current platform support).


## Libraries

**Frontend**

- [Preact](https://preactjs.com/) + `preact/compat` + [TypeScript](https://www.typescriptlang.org/) — UI (class-based root component)
- [Vite](https://vite.dev/) — dev server and bundler
- [Bulma](https://bulma.io/) — CSS framework (light and dark themes via `data-theme`)
- [react-icons](https://github.com/react-icons/react-icons) — Font Awesome SVG icons
- [pixi.js](https://pixijs.com/) 8 — GPU rendering of the audio waveform
  (`src/components/WaveformRenderer.ts`)
- [@tauri-apps/api](https://v2.tauri.app/reference/javascript/api/) + [@tauri-apps/plugin-clipboard-manager](https://v2.tauri.app/reference/javascript/clipboard/) — IPC and native clipboard writes

**Rust / Tauri**

- [Tauri v2](https://v2.tauri.app/) — application framework (window, IPC, events)
- [tauri-plugin-clipboard-manager](https://v2.tauri.app/plugin/clipboard-manager/) — native clipboard writes (WebKit blocks the web Clipboard API)
- [tauri-plugin-dialog](https://v2.tauri.app/plugin/dialog/) — native save dialog for the transcript mirror file
- [cpal](https://github.com/RustAudio/cpal) — audio capture (ALSA host for inputs, PipeWire host for output/sink monitor capture)
- [whisper-rs](https://github.com/thewh1teagle/whisper-rs) — whisper.cpp bindings (CUDA + Vulkan features, ggml models)
- [enigo](https://github.com/enigo-rs/enigo) — keyboard input simulation (X11 XTest) for text insertion
- [serde](https://serde.rs/) / [serde_json](https://github.com/serde-rs/json) — serialization for IPC and the transcript file
- [rust-pipewire](https://gitlab.freedesktop.org/pipewire/pipewire-rs) / [alsa](https://github.com/diwic/alsa-rs) — pulled in through cpal's backends
