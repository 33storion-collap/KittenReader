<div align="center">
  <img src="assets/kitten-logo.svg" alt="KittenReader" width="84" height="84">
  <h1>KittenReader</h1>
  <p>
    <strong>Read selected text, documents and web articles aloud locally on your Mac.</strong><br>
    Built for fast everyday use with a focus on low memory and power consumption.
  </p>
  <p>
    <a href="https://github.com/33storion-collap/KittenReader/releases"><img src="https://img.shields.io/badge/version-0.0.12%20(beta)-FF9408?style=flat-square&labelColor=18120D" alt="Version 0.0.12 beta"></a>
    <img src="https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-221A13?style=flat-square&labelColor=18120D" alt="macOS 14+ Apple Silicon">
    <img src="https://img.shields.io/badge/TTS-Local%20(ONNX%20%26%20MLX)-221A13?style=flat-square&labelColor=18120D" alt="Local TTS (ONNX and MLX)">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-221A13?style=flat-square&labelColor=18120D" alt="MIT License"></a>
  </p>
  <p>
    <strong>English</strong> · <a href="README-de.md">Deutsch</a>
  </p>
  <p>
    <a href="#features">Features</a> · <a href="#models-and-hardware">Models &amp; Benchmarks</a> · <a href="#install">Install</a> · <a href="#shortcuts">Shortcuts</a> · <a href="#troubleshooting">Troubleshooting</a>
  </p>
</div>

KittenReader is a lightweight, native macOS reader for KittenML and Supertonic text-to-speech models. Select text in another app, drop a document (PDF, EPUB, Markdown, RTF, TXT, etc.) into the window, or simply paste an article link to listen right away. Speech synthesis and voice cloning run locally on your Mac with no cloud account.

<p align="center">
  <img src="assets/preview_en.png" alt="KittenReader main reader window and floating word-highlight overlay (Smoky Fire)" width="880">
</p>

<details>
<summary><strong>More themes: Pine &amp; Ember · Obsidian Plum</strong></summary>

<table>
  <tr>
    <td align="center">
      <img src="assets/theme_pine_ember.png" alt="KittenReader Pine &amp; Ember theme" width="420"><br>
      <sub><strong>Pine &amp; Ember</strong></sub>
    </td>
    <td align="center">
      <img src="assets/theme_obsidian_plum.png" alt="KittenReader Obsidian Plum theme" width="420"><br>
      <sub><strong>Obsidian Plum</strong></sub>
    </td>
  </tr>
</table>

</details>

> [!WARNING]
> **Early beta.** KittenReader is under active development on Apple Silicon Macs (tested primarily on macOS 15; standalone builds target macOS 14+). Prebuilt packages are ad-hoc signed rather than Apple-notarized. Bug reports are welcome in [Issues](https://github.com/33storion-collap/KittenReader/issues).

---

## Features

| Feature | Description |
| --- | --- |
| **Read from any app** | Reads selected text directly from other apps (with optional Accessibility permission), or via clipboard and macOS Services. |
| **Floating overlay** | Word-level highlighting in **Classic** or **Mini** mode, click any word to jump, and adjust playback speed (`0.9×` to `1.6×`) live with pitch preservation. |
| **Documents & web articles** | Opens **PDF, EPUB, Markdown, RTF and TXT** via drag & drop or Finder (*Open With*) and web articles via URL, with chapter navigation, search and saved reading positions. |
| **Offline out of the box** | **KittenTTS 2 Nano** (English & German, 24 kHz) is bundled inside the app; additional multilingual and MLX models download on demand. |
| **Local voice cloning** | Create custom voices locally on Apple Silicon from a 5–30 s microphone recording or audio file (WAV, M4A, MP3, etc.). |
| **Audio export** | Export as **M4A**, **WAV 16-bit** or **WAV 24-bit** with optional `-16 LUFS` loudness normalization, true-peak limiting and resumable caching for long chapters. |
| **Light when idle** | An isolated worker unloads models automatically after idle time (Auto `60–300 s`, or `60 s` / `300 s`) and returns all model memory to macOS. |
| **Native macOS polish** | Three themes (**Smoky Fire**, **Pine & Ember**, **Obsidian Plum**), English & German UI, customizable shortcuts, native context menus and one-click Reset to defaults. |

---

## Models and hardware

> [!IMPORTANT]
> **Apple Silicon Macs only (`arm64`, M1 or newer) running macOS 14.0 (Sonoma) or later.** **Intel Macs are not supported.**

Language menus update automatically whenever a model is loaded or switched, showing only languages supported by that model.

| Model | Engine | Languages & voices | Download size | Distribution & license |
| --- | --- | --- | --- | --- |
| **KittenTTS 2 Nano** (`KittenML/kitten-tts-2-nano`) | ONNX (CPU) | 2 languages: EN, DE · 14 voices (24 kHz) | ~40 MB | Bundled offline · Apache-2.0 |
| **KittenTTS 2 Mini** (`KittenML/kitten-tts-2-mini`) | ONNX (CPU) | 15 languages · per-language voices (24 kHz) | ~97 MB | Optional in-app download · Apache-2.0 |
| **Supertonic 3** (`Supertone/supertonic-3`) | ONNX (CPU) | 31 languages · 10 styles `M1–M5`, `F1–F5` (44.1 kHz) | ~383 MB | Optional in-app download · Code MIT, weights OpenRAIL-M |
| **KittenTTS 2 Ternary** (`KittenML/kitten-tts-2`) | Apple MLX (GPU) | 16 languages · 115 voices | ~2.0 GB total* | Optional in-app download · Apache-2.0 + Chatterbox Turbo |
| **Custom (Voice Cloning)** | Apple MLX (GPU) | 16 languages · 5–30 s reference sample | Uses Ternary cache* | Optional in-app download |

> **Notes:**
> - Nano, Mini and Supertonic 3 run comfortably on **8 GB Macs**. Ternary and Voice Cloning work best with **16 GB+ unified memory** (may become tight on 8 GB Macs during extended use).
> - \* Ternary downloads `KittenML/kitten-tts-2` (~1.0 GB) and the `s3gen_meanflow.safetensors` decoder (~1.0 GB) from `ResembleAI/chatterbox-turbo`. Voice Cloning downloads `mlx-community/whisper-small-mlx` (~460 MB) once if automatic transcription of your reference recording is used.
> - Speech quality varies by language and model.

<details>
<summary><strong>Supported languages per model</strong></summary>

- **KittenTTS 2 Nano (2):** English, German.
- **KittenTTS 2 Mini (15):** English, German, Danish, Dutch, Finnish, French, Hindi, Italian, Korean, Portuguese, Russian, Spanish, Swahili, Swedish, Turkish.
- **Supertonic 3 (31):** English, German, Arabic, Bulgarian, Croatian, Czech, Danish, Dutch, Estonian, Finnish, French, Greek, Hindi, Hungarian, Indonesian, Italian, Japanese, Korean, Latvian, Lithuanian, Polish, Portuguese, Romanian, Russian, Slovak, Slovenian, Spanish, Swedish, Turkish, Ukrainian, Vietnamese.
- **KittenTTS 2 Ternary & Voice Cloning (16):** English, German, Arabic, Chinese, Dutch, French, Hindi, Indonesian, Italian, Japanese, Korean, Polish, Portuguese, Russian, Spanish, Turkish.

</details>

### Live benchmarks (Startup, CPU, GPU & RAM)

| Model | Cold / Warm start | Length | Synthesis (RTF) | CPU (Avg / Peak) | GPU (Avg / Peak) | RAM (Avg / Peak) |
| --- | --- | --- | --- | --- | --- | --- |
| **KittenTTS 2 Nano** | 1.9 s / 0.38 s | 50 words | 1.1 s (0.06×) | 2% / 40% | 0% (CPU) | 115 / 236 MB |
| | | 500 words | 12.0 s (0.05×) | 2% / 44% | 0% (CPU) | 122 / 276 MB |
| **KittenTTS 2 Mini** | 2.9 s / 1.41 s | 50 words | 4.1 s (0.21×) | 11% / 61% | 0% (CPU) | 188 / 368 MB |
| | | 500 words | 46.6 s (0.20×) | 11% / 73% | 0% (CPU) | 211 / 477 MB |
| **Supertonic 3** | 2.3 s / 1.25 s | 50 words | 3.7 s (0.18×) | 10% / 69% | 0% (CPU) | 428 / 437 MB |
| | | 500 words | 41.4 s (0.17×) | 10% / 78% | 0% (CPU) | 437 / 446 MB |
| **KittenTTS 2 Ternary** | 4.5 s / 1.97 s | 50 words | 5.3 s (0.22×) | 1.5% / 11% | 16% / 100% | 1.16 / 2.47 GB |
| | | 500 words | 63.3 s (0.21×) | 1.5% / 13% | 15% / 100% | 1.16 / 2.51 GB |
| **Custom (Voice Cloning)** | 4.4 s / 1.79 s | 50 words | 5.1 s (0.23×) | 1.6% / 11% | 18% / 100% | 1.18 / 2.46 GB |
| | | 500 words | 57.6 s (0.22×) | 1.6% / 13% | 17% / 100% | 1.17 / 2.64 GB |

> Tested on a **MacBook Pro M2 Pro (16 GB)** running **macOS 15.8.1**.

---

## Install

Download the latest Apple Silicon package from [GitHub Releases](https://github.com/33storion-collap/KittenReader/releases):

1. **DMG installer** (`KittenReader-0.0.12-arm64.dmg`): Open the disk image and drag `KittenReader.app` into **Applications**.
   **ZIP archive** (`KittenReader-0.0.12-arm64.zip`): Extract and move `KittenReader.app` into **Applications**.
2. **First launch:** Packages from this repository are **ad-hoc signed and not Apple-notarized**. If macOS Gatekeeper warns on first launch, allow the app under **System Settings -> Privacy & Security -> Open Anyway** ([Apple Support](https://support.apple.com/en-us/102445)).

*(In-app updates verify SHA-256 checksums automatically. A `SHA256SUMS.txt` file is also attached to each release if you want to verify the initial download manually.)*

---

## Shortcuts

Global shortcuts can be changed under **Settings -> Shortcuts & Guide** (with checks against reserved macOS shortcuts).

| Shortcut | Where | Action |
| --- | --- | --- |
| `⌥⇧↩` | Global (customizable) | Read selected text (or clipboard) anywhere, or stop |
| `⌥⇧V` | Global (customizable) | Load selected text (or clipboard) into overlay without stealing focus |
| `⌘↩` | Read tab / Overlay | Start or stop playback |
| `Space` | Reader / Overlay | Play or pause |
| `⌘.` | In-app | Stop playback |
| `←` / `→` | Reader | Previous / next sentence |
| `⌘O` / `⌘F` / `⌘E` | In-app | Open document / Find in text / Export audio |
| `⌘+` / `⌘-` / `⌘0` | In-app | Increase / decrease / reset reader font size |
| `⌘1` – `⌘4` | In-app | Switch between Read, Models, Settings and About tabs |

<details>
<summary><strong>Command-line usage (<code>kitten-read</code>)</strong></summary>

The bundled Rust CLI can speak text directly or render WAV files from Terminal:

```sh
# Speak English using the bundled Nano model
/Applications/KittenReader.app/Contents/MacOS/kitten-read --lang en --voice Eleanor "Hello from KittenReader."

# Speak German
/Applications/KittenReader.app/Contents/MacOS/kitten-read --lang de --voice Paul "Hallo von KittenReader."

# Save speech to a WAV file
/Applications/KittenReader.app/Contents/MacOS/kitten-read --lang en --voice Eleanor --output ~/Desktop/sample.wav "Saved locally."
```

Run `kitten-read --help` for all flags (`--model`, `--speed`, `--quality`, `--ref-audio`, `--lufs`, `--bits`, etc.).

</details>

---

## Voice cloning and responsible use

> **Clone only your own voice, or a voice whose owner has given you explicit permission.** Never use recordings from calls, videos, podcasts or other sources without consent, and do not use generated speech to impersonate or deceive anyone. You are responsible for complying with local laws on voice rights and synthetic media.

---

## Privacy

- **Local processing:** Text, documents and voice recordings stay on your Mac and are never sent to cloud TTS services.
- **Updates & downloads:** Updates and model downloads are only started manually (optional update notices can be disabled under **About -> Updates**). Web imports fetch article HTML only without running page JavaScript or loading images.

---

## Troubleshooting

| Symptom | Solution |
| --- | --- |
| **macOS blocks first launch** | Allow the app under **System Settings -> Privacy & Security -> Open Anyway** (ad-hoc signed build). |
| **Accessibility stops working after an update** | Quit KittenReader, remove old copies (including from Trash), run `tccutil reset Accessibility local.orion.KittenReader`, and grant permission again. |
| **Short pause on the first sentence** | Models load on demand after idle time or switching models; subsequent sentences start immediately. |
| **High memory use on Ternary / Cloning** | Close memory-heavy apps on 8 GB Macs, or switch to **Nano**, **Mini** or **Supertonic 3**. |

---

## Documentation

| Page | Contents |
| --- | --- |
| [Changelog](CHANGELOG.md) | Version history ([Deutsch](CHANGELOG-de.md)) |
| [Release Notes](docs/RELEASE_NOTES.md) | GitHub release overview (EN & DE) |
| [Third-Party Notices](THIRD_PARTY_NOTICES.md) | Upstream code, model and runtime licenses |

## License

KittenReader's original source code is licensed under the [MIT License](LICENSE). Adapted code, bundled runtime packages and model weights keep their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Standalone bundles include GPL/LGPL runtime components (`eSpeak NG`, `phonemizer`, `num2words`) whose redistribution terms apply when distributing binaries.
