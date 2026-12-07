# Changelog

All notable user-facing changes in **KittenReader** are documented here.
Format based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

**English** · [Deutsch](CHANGELOG-de.md)

## [0.0.12] - 2026-12-07

Closed beta update for Apple Silicon (`macOS 14.0+`, `arm64`).

### Added

- **Apple Silicon scaling (Max/Ultra):** Dynamically reads P-/E-core clusters and scales Mini/Supertonic ONNX threads up to 8 threads on 10+ P-core chips.

### Fixed

- **Improved stop & daemon stability:** Aborting multi-chunk Pure-MLX playback stops synthesis immediately instead of blocking subsequent requests; model errors no longer disrupt streaming workers.
- **ONNX profile selection & loading:** Identifies Nano vs. Mini via model metadata instead of parent folder names, avoiding redundant file lookups and double loads of corrupted weights.
- **Pure-MLX streaming & voice references:** Enforces the reference cache limit during streaming, reloads overwritten or language-switched voice-cloning samples, and aligns inter-chunk gaps, completion markers and word timings with WAV export.
- **Text splitting, currency & TXT/Markdown import:** Splits long unpunctuated paragraphs at word boundaries, normalizes thousands-separated USD/EUR amounts (`$1,000.50`, `1.000,50 €`), preserves standalone numeric lines (`2026`, `12345`), decodes UTF-16/UTF-32 BOM files cleanly without NUL bytes, and rejects oversized TXT/Markdown files (`> 25 MB`) instead of silently truncating them.

## [0.0.11] - 2026-12-06

Closed beta update for Apple Silicon (`macOS 14.0+`, `arm64`).

### Added

- **Finder & native macOS integration:** Open PDF, EPUB, Markdown, RTF and TXT files via Finder **Open With -> KittenReader**, with native context menus and one-click **Reset to defaults** in Settings.
- **Apple Silicon tuning & safe HF cache:** Auto-scaled P-core threading for Mini, 8-GB-friendly chunk sizing and Pre-Decode cache cleanup for Ternary, and reference-counted Hugging Face cache cleanup that leaves unrelated models untouched.

### Fixed

- **Streaming audio export:** Block-wise `-16 LUFS` loudness normalization and 16-/24-bit WAV output eliminate memory spikes on long chapters; Ternary and cloned-voice exports now match playback speed with pitch preservation.
- **Chapter & resume accuracy:** Preserves short EPUB/Markdown chapters while skipping empty wrapper headings, and separates resumed export caches when starting position or synthesis settings change.
- **Playback & download stability:** Smoother live speed changes in the overlay, accurate download progress for shared/partial Hugging Face blobs, clean cancellation and clear warnings for moved local model folders.
