# Third-Party Notices

[README (EN)](README.md) · [README (DE)](README-de.md) · [Release Checklist](docs/GITHUB_CHECKLIST.md)

The root [MIT License](LICENSE) covers **KittenReader's own source code** only. **Not all components bundled out of the box run freely under MIT:** the standalone app ships with Apache-2.0, MIT, GPL-3.0-family and LGPL-2.1-family software whose respective terms apply when redistributing binaries.

## Bundled Out of the Box (No Download Required)

| Component | Version | License | Freely MIT? | Role |
| --- | --- | --- | --- | --- |
| **KittenReader source code** | `0.0.11` | **MIT** | Yes | Native macOS app, UI, Rust CLI & daemon |
| [Apple MLX](https://github.com/ml-explore/mlx) (`mlx`, `mlx-metal`) | `0.32.5` | **MIT** | Yes | Apple Silicon GPU backend |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) | `1.32.0` | **MIT** | Yes | CPU inference backend |
| [KittenML](https://github.com/KittenML) (`kittenml`) & bundled [Nano model](https://huggingface.co/KittenML/kitten-tts-2-nano) | `0.9.8` | **Apache-2.0** | No (permissive, patent/notice terms) | Default offline DE/EN TTS ([License](licenses/KittenML-Apache-2.0.txt) · [Checksums](scripts/nano-model.json)) |
| [phonemizer](https://github.com/bootphon/phonemizer) & [eSpeak NG](https://github.com/espeak-ng/espeak-ng) | `3.6.0` / `espeakng-loader 0.2.4` | **GPL-3.0-family** | **No (Copyleft)** | Text-to-phoneme frontend (`espeakng-loader` wrapper license does not replace eSpeak NG's GPL license) |
| [num2words](https://github.com/savoirfairelinux/num2words) | `0.5.14` | **LGPL-2.1-family** | **No (Weak Copyleft)** | Number & currency text normalization |

All pinned Python packages in the standalone runtime are listed in [requirements-runtime.txt](requirements-runtime.txt).

## Adapted Upstream Code

- **`daemon/mlx_s3/`:** Derived from [mlx-audio](https://github.com/Blaizzy/mlx-audio) (**MIT**; [bundled license](daemon/mlx_s3/LICENSE_MLX_AUDIO.txt)).
- **`daemon/mlx_s3/whisper_mlx/`:** Adapted from Apple MLX examples and OpenAI Whisper (**MIT**; [Apple notice](licenses/MLX-Examples-MIT.txt) · [OpenAI notice](licenses/Whisper-MIT.txt)).
- **`daemon/mlx_speaker.py` & `daemon/mlx_s3/s3gen/xvector.py`:** Adapted from KittenML's speaker encoder and upstream `pyannote/embedding` / FunASR implementations.

## Optional In-App Downloads

- **[Supertonic 3](https://huggingface.co/Supertone/supertonic-3):** **MIT** code + **OpenRAIL-M** model weights (requires explicit in-app acceptance before download).
- **[KittenTTS 2 Mini](https://huggingface.co/KittenML/kitten-tts-2-mini) & [Ternary](https://huggingface.co/KittenML/kitten-tts-2):** **Apache-2.0** (KittenML).
- **Ternary & Voice Cloning dependencies:** Downloads `s3gen_meanflow.safetensors` from [Chatterbox Turbo](https://huggingface.co/ResembleAI/chatterbox-turbo) and optionally [Whisper Small MLX](https://huggingface.co/mlx-community/whisper-small-mlx). License terms follow the downloaded Hugging Face revisions.

## Redistributing Standalone Binaries (DMG / ZIP) & Corresponding Source Offer

When publishing standalone DMG or ZIP packages, full license notices for all shipped components (including native Conda libraries) apply.

For the bundled GPL-3.0-family and LGPL-2.1-family components shipped unmodified in official KittenReader standalone builds:

- **eSpeak NG** (`espeakng-loader 0.2.4`): upstream source at [espeak-ng/espeak-ng](https://github.com/espeak-ng/espeak-ng) and [thewh1teagle/espeakng-loader](https://github.com/thewh1teagle/espeakng-loader) (GPL-3.0-or-later / MIT wrapper).
- **phonemizer** (`3.6.0`): upstream source at [bootphon/phonemizer](https://github.com/bootphon/phonemizer) (GPL-3.0-or-later).
- **num2words** (`0.5.14`): upstream source at [savoirfairelinux/num2words](https://github.com/savoirfairelinux/num2words) (LGPL-2.1-only).

**Written offer for corresponding source code:** In accordance with GPLv3 Section 6(b) and LGPLv2.1 Section 6, anyone who receives a standalone binary build of KittenReader may obtain the complete corresponding source code for these bundled GPL/LGPL components (valid for at least three years from the release date, at no charge) by opening a request at [github.com/33storion-collap/KittenReader/issues](https://github.com/33storion-collap/KittenReader/issues).
