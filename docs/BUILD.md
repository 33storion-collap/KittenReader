# Build KittenReader

[README (EN)](../README.md) · [README (DE)](../README-de.md) · [Release Checklist](GITHUB_CHECKLIST.md) · [Release Notes](RELEASE_NOTES.md)

## Requirements

- **Apple Silicon Mac (`arm64`)** running **macOS 14.0 (Sonoma) or later** (Intel Macs and macOS 13 are not supported).
- **Xcode Command Line Tools** (`xcode-select --install`), **Rust** (`cargo`, `clippy`) and **Node.js**.
- **Conda with Python 3.12** for standalone bundles (standard `venv` works for local tests only).

## 1. Set up the runtime

```sh
git clone https://github.com/33storion-collap/KittenReader.git
cd KittenReader
conda create --prefix "$PWD/.venv-onnx" python=3.12 pip -y
.venv-onnx/bin/python -m pip install --no-deps -r requirements-runtime.txt
```

`--no-deps` skips unused PyTorch backends declared by `kittenml`. On **macOS 15+ build hosts**, install the macOS 14 MLX wheels so standalone bundles remain compatible with macOS 14:

```sh
(
  set -e
  wheel_dir="$(mktemp -d)"
  trap 'rm -rf "$wheel_dir"' EXIT
  .venv-onnx/bin/python -m pip download --dest "$wheel_dir" --no-deps --only-binary=:all: \
    --platform macosx_14_0_arm64 --python-version 3.12 --implementation cp --abi cp312 mlx==0.32.5
  .venv-onnx/bin/python -m pip download --dest "$wheel_dir" --no-deps --only-binary=:all: \
    --platform macosx_14_0_arm64 --python-version 3.12 --implementation py --abi none mlx-metal==0.32.5
  .venv-onnx/bin/python -m pip install --force-reinstall --no-deps --no-compile "$wheel_dir"/*.whl
)
```

Download and verify the pinned DE/EN Nano weights:

```sh
.venv-onnx/bin/python -B scripts/download_nano.py
```

## 2. Checks and smoke test

```sh
PYTHON="$PWD/.venv-onnx/bin/python" PYTHONDONTWRITEBYTECODE=1 ./scripts/check.sh
.venv-onnx/bin/python -B scripts/smoke_tts.py
```

- `scripts/check.sh` runs Rust tests, Clippy, Python unit tests (`tests/test_documents.py`, requires `numpy` via `.venv-onnx`), syntax/version checks and `clang -Wall -Wextra -Werror`.
- `scripts/smoke_tts.py` verifies offline DE/EN Nano synthesis (network blocked) and word timings.

## 3. Build app and release archives

```sh
# Standalone .app bundle (ad-hoc signed, outputs to build/KittenReader.app)
PYTHONDONTWRITEBYTECODE=1 ./scripts/build_app.sh --standalone

# Full release (outputs DMG, ZIP and SHA256SUMS.txt to dist/)
PYTHONDONTWRITEBYTECODE=1 ./scripts/build_release.sh
```

Quit any running KittenReader before launching a new build. See [GITHUB_CHECKLIST.md](GITHUB_CHECKLIST.md) and [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) before distributing binaries.

## Repository layout

```text
macos/     Native macOS app, WebKit bridge, Carbon hotkeys, AX capture, AVAudioEngine
src/       Rust CLI (kitten-read), sentence chunking, streaming audio export
daemon/    Python TTS daemon, Apple MLX & Supertonic backends, document/URL import
ui/        HTML/CSS/JS reader, floating overlay, settings
scripts/   Checks, offline smoke test, app/DMG/ZIP packaging
tests/     Python unit tests
```
