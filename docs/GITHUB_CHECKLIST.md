# GitHub & Release Checklist

Version **0.0.11** (`macOS 14.0+`, `arm64`) · [Repository](https://github.com/33storion-collap/KittenReader)

## 1. Before Pushing Source to `main`

- [x] **Align `LICENSE` copyright:** Matched local `LICENSE` with the GitHub `LICENSE` (`Copyright (c) 2026 33storion-collap`).
- [x] **Update CI workflow (`.github/workflows/check.yml`):** Updated runner to `macos-15` (`macos-14` retired) and installed `numpy` before `./scripts/check.sh` so `tests/test_documents.py` passes on GitHub-hosted Python 3.12.
- [x] **GitHub feedback & security templates:** Added `.github/ISSUE_TEMPLATE/` (bug report, feedback/feature request, troubleshooting links) and `.github/SECURITY.md`.
- [x] **Verify clean commit scope:** Source, UI, assets (`assets/*.png`, `assets/kitten-logo.svg`, `assets/AppIcon.icns`), tests, scripts, licenses and docs only; `.venv-onnx/`, `assets/models/`, `build/`, `target/`, `dist/` remain untracked.

## 2. Before Publishing Binary Releases (DMG / ZIP)

- [x] **GPL / LGPL notices & source offer:** Documented upstream sources and written corresponding source offer for `eSpeak NG`, `phonemizer` and `num2words` in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) and [RELEASE_NOTES.md](RELEASE_NOTES.md).
- [ ] **Clean-machine verification:** Test a freshly downloaded DMG/ZIP on a clean Apple Silicon Mac (ideally macOS 14) without a local dev environment: first-launch Gatekeeper flow, offline DE/EN playback, Accessibility capture, document import, audio export and an optional model download.
- [ ] **Signing decision:** Current builds are ad-hoc signed (`codesign --sign -`). Optionally sign with an Apple Developer ID and notarize to remove the Gatekeeper prompt.
- [ ] **Tag & publish `v0.0.11` (pre-release):** Push `main`, verify `shasum -a 256 -c SHA256SUMS.txt` in `dist/`, and publish `v0.0.11` with `--prerelease`, `KittenReader-0.0.11-arm64.dmg`, `KittenReader-0.0.11-arm64.zip`, `SHA256SUMS.txt` and [RELEASE_NOTES.md](RELEASE_NOTES.md).

## 3. Verified Locally (2026-12-06 · macOS 15.8.1 Apple Silicon)

- [x] `scripts/check.sh` passed (14 Rust tests, 11 Python tests, Clippy, JS/Shell/Python/JSON/Plist checks, `clang -Wall -Wextra -Werror`).
- [x] `scripts/smoke_tts.py` passed (offline DE/EN Nano synthesis with sockets blocked, 24 kHz audio & word timings).
- [x] Release archives built & verified (`codesign --verify --deep --strict`, `PYC=0`):
  - `KittenReader-0.0.11-arm64.dmg`: `50b1818a9d795e94973ad728e2ab4dd6c2ac3cd2150773542d3b4a9797f33e51`
  - `KittenReader-0.0.11-arm64.zip`: `9a31d6438ea3be74669abea38225561fc86f35a23582dedd6135687021d89322`
