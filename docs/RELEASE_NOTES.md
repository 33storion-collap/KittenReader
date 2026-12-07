# KittenReader v0.0.12 · Release Notes (EN / DE)

---

## English

### KittenReader v0.0.12 (Beta · macOS 14+ · Apple Silicon)

**KittenReader** is a lightweight, native macOS text-to-speech reader for Apple Silicon. Read selected text in any app, documents (PDF, EPUB, Markdown, RTF, TXT) and web articles aloud with word-level highlighting and a floating overlay.

#### What's New in v0.0.12

- **Apple Silicon scaling (Max/Ultra):** Dynamically reads P-/E-core clusters and scales Mini/Supertonic ONNX threads up to 8 threads on 10+ P-core chips.
- **Instant stop & daemon stability:** Aborting multi-chunk Pure-MLX playback stops synthesis immediately instead of blocking subsequent requests; model errors no longer disrupt streaming workers and `HF_HUB_OFFLINE=1` is preserved.
- **ONNX profile selection & loading:** Identifies Nano vs. Mini via model metadata instead of parent folder names, eliminating redundant file lookups and double loads of corrupted weights.
- **Pure-MLX streaming & voice references:** Enforces the reference cache limit during streaming, reloads overwritten or language-switched voice-cloning samples, and aligns inter-chunk gaps, completion markers and word timings with WAV export.
- **Text splitting, currency & TXT/Markdown import:** Splits long unpunctuated paragraphs cleanly at word boundaries, normalizes thousands-separated USD/EUR amounts (`$1,000.50`, `1.000,50 €`), preserves standalone numeric lines (`2026`, `12345`), decodes UTF-16/UTF-32 BOM files cleanly without NUL bytes, and rejects oversized TXT/Markdown files (`> 25 MB`) instead of silently truncating them.

#### Downloads

- `KittenReader-0.0.12-arm64.dmg` — Styled macOS installer (drag **KittenReader.app** into **Applications**)
- `KittenReader-0.0.12-arm64.zip` — Standalone app archive
- `SHA256SUMS.txt` — Checksum manifest for verification (`shasum -a 256 -c SHA256SUMS.txt`)

#### Requirements & First Launch

- **Apple Silicon (`arm64`)** with **macOS 14.0 (Sonoma) or later** (Intel Macs are not supported).
- **Ad-hoc signed (not Apple-notarized):** If Gatekeeper warns on first launch, allow the app under **System Settings -> Privacy & Security -> Open Anyway** ([Apple Support](https://support.apple.com/en-us/102445)).
- **Feedback & bugs:** Please share beta feedback or report issues in [GitHub Issues](https://github.com/33storion-collap/KittenReader/issues).
- **Licenses & GPL/LGPL source offer:** KittenReader source code is MIT-licensed. Standalone bundles also include third-party Apache-2.0, MIT, GPL-3.0 (`eSpeak NG`, `phonemizer`) and LGPL-2.1 (`num2words`) components; full license details and the corresponding source offer are in [THIRD_PARTY_NOTICES.md](https://github.com/33storion-collap/KittenReader/blob/main/THIRD_PARTY_NOTICES.md).

[Changelog](https://github.com/33storion-collap/KittenReader/blob/main/CHANGELOG.md) · [Third-Party Notices](https://github.com/33storion-collap/KittenReader/blob/main/THIRD_PARTY_NOTICES.md) · [Issues](https://github.com/33storion-collap/KittenReader/issues)

---

## Deutsch

### KittenReader v0.0.12 (Beta · macOS 14+ · Apple Silicon)

**KittenReader** ist eine schlanke, native macOS-Vorlese-App für Apple Silicon. Liest markierten Text aus anderen Apps, Dokumente (PDF, EPUB, Markdown, RTF, TXT) sowie Webartikel lokal mit Wortmarkierung und schwebendem Overlay vor.

#### Neu & behoben in v0.0.12

- **Apple-Silicon-Skalierung (Max/Ultra):** P-/E-Core-Cluster werden dynamisch ausgelesen; Mini-/Supertonic-ONNX-Threads skalieren ab 10 P-Kernen auf bis zu 8 Threads.
- **Stopp & Daemon-Stabilität verbessert:** Abbrüche bei mehrteiliger Pure-MLX-Wiedergabe beenden die Synthese sofort statt Folgeaufträge zu blockieren; Modellfehler hindern Streaming-Worker nicht mehr und `HF_HUB_OFFLINE=1` bleibt erhalten.
- **ONNX-Profilwahl & Ladeverhalten:** Erkennt Nano vs. Mini über Modellmetadaten statt übergeordneter Ordnernamen, vermeidet doppelte Dateisuchen sowie zweifaches Laden defekter Gewichte.
- **Pure-MLX-Streaming & Stimmreferenzen:** Begrenzt den Referenz-Cache auch beim Streaming, lädt überschriebene oder sprachgewechselte Voice-Cloning-Samples neu und gleicht Pausen, Abschlussmarkierungen sowie Wortzeiten an den WAV-Export an.
- **Textaufteilung, Währungen & TXT-/Markdown-Import:** Teilt lange Absätze ohne Satzzeichen an Wortgrenzen, normalisiert USD-/EUR-Beträge mit Tausendertrennzeichen (`$1,000.50`, `1.000,50 €`), erhält alleinstehende Zahlenzeilen (`2026`, `12345`), dekodiert UTF-16-/UTF-32-BOM-Dateien sauber ohne Nullbytes und lehnt zu große TXT-/Markdown-Dateien (`> 25 MB`) sauber ab statt still abzuschneiden.

#### Downloads

- `KittenReader-0.0.12-arm64.dmg` — macOS-Installer (**KittenReader.app** in **Programme** ziehen)
- `KittenReader-0.0.12-arm64.zip` — Eigenständiges App-Archiv
- `SHA256SUMS.txt` — Prüfsummendatei zur Verifikation (`shasum -a 256 -c SHA256SUMS.txt`)

#### Voraussetzungen & erster Start

- **Apple Silicon (`arm64`)** ab **macOS 14.0 (Sonoma)** (Intel-Macs werden nicht unterstützt).
- **Ad-hoc signiert (nicht von Apple notarisiert):** Falls Gatekeeper beim ersten Start warnt, unter **Systemeinstellungen -> Datenschutz & Sicherheit -> Dennoch öffnen** freigeben ([Apple-Hilfe](https://support.apple.com/de-de/102445)).
- **Feedback & Fehler:** Rückmeldungen und Fehlerberichte gerne direkt über [GitHub Issues](https://github.com/33storion-collap/KittenReader/issues).
- **Lizenzen & GPL/LGPL-Quellcode-Angebot:** Der eigene KittenReader-Code steht unter MIT. Eigenständige Pakete enthalten zusätzlich Apache-2.0-, MIT-, GPL-3.0- (`eSpeak NG`, `phonemizer`) und LGPL-2.1-Komponenten (`num2words`); alle Hinweise und das Quellcode-Angebot stehen in [THIRD_PARTY_NOTICES.md](https://github.com/33storion-collap/KittenReader/blob/main/THIRD_PARTY_NOTICES.md).

[Änderungsprotokoll](https://github.com/33storion-collap/KittenReader/blob/main/CHANGELOG-de.md) · [Fremdlizenzen](https://github.com/33storion-collap/KittenReader/blob/main/THIRD_PARTY_NOTICES.md) · [Issues](https://github.com/33storion-collap/KittenReader/issues)
