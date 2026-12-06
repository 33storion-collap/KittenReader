<div align="center">
  <img src="assets/kitten-logo.svg" alt="KittenReader" width="84" height="84">
  <h1>KittenReader</h1>
  <p>
    <strong>Markierten Text, Dokumente und Webartikel lokal auf deinem Mac vorlesen lassen.</strong><br>
    Entwickelt für den schnellen täglichen Einsatz mit Fokus auf geringen RAM- und Energieverbrauch.
  </p>
  <p>
    <a href="https://github.com/33storion-collap/KittenReader/releases"><img src="https://img.shields.io/badge/Version-0.0.11%20(Beta)-FF9408?style=flat-square&labelColor=18120D" alt="Version 0.0.11 Beta"></a>
    <img src="https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-221A13?style=flat-square&labelColor=18120D" alt="macOS 14+ Apple Silicon">
    <img src="https://img.shields.io/badge/TTS-Lokal%20(ONNX%20%26%20MLX)-221A13?style=flat-square&labelColor=18120D" alt="Lokales TTS (ONNX und MLX)">
    <a href="LICENSE"><img src="https://img.shields.io/badge/Lizenz-MIT-221A13?style=flat-square&labelColor=18120D" alt="MIT-Lizenz"></a>
  </p>
  <p>
    <a href="README.md">English</a> · <strong>Deutsch</strong>
  </p>
  <p>
    <a href="#funktionen">Funktionen</a> · <a href="#modelle-und-hardware">Modelle &amp; Benchmarks</a> · <a href="#installation">Installation</a> · <a href="#tastenkürzel">Tastenkürzel</a> · <a href="#problembehebung">Problembehebung</a>
  </p>
</div>

KittenReader ist eine schlanke, native macOS-Vorlese-App für KittenML- und Supertonic-Sprachmodelle. Markiere Text in einer anderen App, ziehe eine Textdatei (PDF, EPUB, Markdown, RTF, TXT usw.) ins Fenster oder füge einfach einen Artikellink ein, um direkt zuzuhören. Spracherzeugung und Voice Cloning laufen lokal auf deinem Mac ohne Cloud-Konto.

<p align="center">
  <img src="assets/preview.png" alt="KittenReader Hauptfenster und schwebendes Overlay mit Wortmarkierung (Smoky Fire)" width="880">
</p>

<details>
<summary><strong>Weitere Farbschemata: Pine &amp; Ember · Obsidian Plum</strong></summary>

<table>
  <tr>
    <td align="center">
      <img src="assets/theme_pine_ember.png" alt="KittenReader Farbschema Pine &amp; Ember" width="420"><br>
      <sub><strong>Pine &amp; Ember</strong></sub>
    </td>
    <td align="center">
      <img src="assets/theme_obsidian_plum.png" alt="KittenReader Farbschema Obsidian Plum" width="420"><br>
      <sub><strong>Obsidian Plum</strong></sub>
    </td>
  </tr>
</table>

</details>

> [!WARNING]
> **Frühe Beta.** KittenReader befindet sich in aktiver Entwicklung auf Apple-Silicon-Macs (primär unter macOS 15 getestet; Standalone-Builds zielen auf macOS 14+). Vorgefertigte Pakete sind ad-hoc signiert und nicht von Apple notarisiert. Fehlerberichte sind unter [Issues](https://github.com/33storion-collap/KittenReader/issues) willkommen.

---

## Funktionen

| Funktion | Beschreibung |
| --- | --- |
| **Aus jeder App vorlesen** | Liest markierten Text direkt aus anderen Apps (mit optionaler Bedienungshilfen-Freigabe), alternativ über Zwischenablage oder macOS-Dienste. |
| **Schwebendes Overlay** | Wortgenaue Hervorhebung im **Classic**- oder **Mini**-Modus, Klick zum Springen und Live-Tempoanpassung (`0,9×` bis `1,6×`) mit Tonhöhenerhalt. |
| **Dokumente & Webartikel** | Öffnet **PDF, EPUB, Markdown, RTF und TXT** per Drag & Drop oder Finder (*Öffnen mit*) sowie Webartikel per URL, inkl. Kapitelnavigation, Textsuche und Lesepositionen. |
| **Sofort offline startklar** | **KittenTTS 2 Nano** (Englisch & Deutsch, 24 kHz) ist direkt integriert; weitere Mehrsprachen- und MLX-Modelle lassen sich in der App nachladen. |
| **Lokales Voice Cloning** | Eigene Stimmen aus 5–30 s Mikrofonaufnahme oder Audiodatei (WAV, M4A, MP3 usw.) lokal auf Apple Silicon erstellen. |
| **Audio-Export** | Export als **M4A**, **WAV 16-Bit** oder **WAV 24-Bit** mit optionaler `-16 LUFS`-Lautheitsnormalisierung, Limiter und fortsetzbarem Cache für lange Kapitel. |
| **Sparsam im Leerlauf** | Isolierter Worker entlädt Modelle nach Leerlauf automatisch (Auto `60–300 s`, oder `60 s` / `300 s`) und gibt den Modellspeicher vollständig an macOS zurück. |
| **Native macOS-Bedienung** | Drei Farbschemata (**Smoky Fire**, **Pine & Ember**, **Obsidian Plum**), deutsche & englische Oberfläche, anpassbare Kürzel, native Kontextmenüs und Werkseinstellungen-Reset. |

---

## Modelle und Hardware

> [!IMPORTANT]
> **Nur Macs mit Apple Silicon (`arm64`, M1 oder neuer) ab macOS 14.0 (Sonoma).** **Intel-Macs werden nicht unterstützt.**

Die Sprachauswahl passt sich nach jedem Laden oder Wechseln eines Modells automatisch an die tatsächlich unterstützten Sprachen an.

| Modell | Engine | Sprachen & Stimmen | Downloadgröße | Bereitstellung & Lizenz |
| --- | --- | --- | --- | --- |
| **KittenTTS 2 Nano** (`KittenML/kitten-tts-2-nano`) | ONNX (CPU) | 2 Sprachen: EN, DE · 14 Stimmen (24 kHz) | ~40 MB | In der App (offline) · Apache-2.0 |
| **KittenTTS 2 Mini** (`KittenML/kitten-tts-2-mini`) | ONNX (CPU) | 15 Sprachen · eigene Stimmen je Sprache (24 kHz) | ~97 MB | Optionaler In-App-Download · Apache-2.0 |
| **Supertonic 3** (`Supertone/supertonic-3`) | ONNX (CPU) | 31 Sprachen · 10 Stile `M1–M5`, `F1–F5` (44,1 kHz) | ~383 MB | Optionaler In-App-Download · Code MIT, Gewichte OpenRAIL-M |
| **KittenTTS 2 Ternary** (`KittenML/kitten-tts-2`) | Apple MLX (GPU) | 16 Sprachen · 115 Stimmen | ~2,0 GB gesamt* | Optionaler In-App-Download · Apache-2.0 + Chatterbox Turbo |
| **Custom (Voice Cloning)** | Apple MLX (GPU) | 16 Sprachen · 5–30 s Stimmprobe | Nutzt Ternary-Cache* | Optionaler In-App-Download |

> **Hinweise:**
> - Nano, Mini und Supertonic 3 laufen entspannt auf **8-GB-Macs**. Für Ternary und Voice Cloning sind **16 GB+ gemeinsamer Arbeitsspeicher** empfehlenswert (kann auf 8-GB-Macs im längeren Gebrauch knapp werden).
> - \* Ternary lädt `KittenML/kitten-tts-2` (~1,0 GB) sowie den Decoder `s3gen_meanflow.safetensors` (~1,0 GB) von `ResembleAI/chatterbox-turbo`. Voice Cloning lädt einmalig `mlx-community/whisper-small-mlx` (~460 MB), wenn das Transkript der Stimmprobe automatisch erkannt werden soll.
> - Die Sprachqualität variiert je nach Sprache und Modell.

<details>
<summary><strong>Unterstützte Sprachen je Modell</strong></summary>

- **KittenTTS 2 Nano (2):** Englisch, Deutsch.
- **KittenTTS 2 Mini (15):** Englisch, Deutsch, Dänisch, Finnisch, Französisch, Hindi, Italienisch, Koreanisch, Niederländisch, Portugiesisch, Russisch, Schwedisch, Spanisch, Suaheli, Türkisch.
- **Supertonic 3 (31):** Englisch, Deutsch, Arabisch, Bulgarisch, Dänisch, Estnisch, Finnisch, Französisch, Griechisch, Hindi, Indonesisch, Italienisch, Japanisch, Koreanisch, Kroatisch, Lettisch, Litauisch, Niederländisch, Polnisch, Portugiesisch, Rumänisch, Russisch, Schwedisch, Slowakisch, Slowenisch, Spanisch, Tschechisch, Türkisch, Ukrainisch, Ungarisch, Vietnamesisch.
- **KittenTTS 2 Ternary & Voice Cloning (16):** Englisch, Deutsch, Arabisch, Chinesisch, Französisch, Hindi, Indonesisch, Italienisch, Japanisch, Koreanisch, Niederländisch, Polnisch, Portugiesisch, Russisch, Spanisch, Türkisch.

</details>

### Live-Benchmarks (Startzeiten, CPU, GPU & RAM)

| Modell | Cold / Warm Start | Umfang | Synthese (RTF) | CPU (Ø / Peak) | GPU (Ø / Peak) | RAM (Ø / Peak) |
| --- | --- | --- | --- | --- | --- | --- |
| **KittenTTS 2 Nano** | 1,9 s / 0,38 s | 50 Wörter | 1,1 s (0,06×) | 2 % / 40 % | 0 % (CPU) | 115 / 236 MB |
| | | 500 Wörter | 12,0 s (0,05×) | 2 % / 44 % | 0 % (CPU) | 122 / 276 MB |
| **KittenTTS 2 Mini** | 2,9 s / 1,41 s | 50 Wörter | 4,1 s (0,21×) | 11 % / 61 % | 0 % (CPU) | 188 / 368 MB |
| | | 500 Wörter | 46,6 s (0,20×) | 11 % / 73 % | 0 % (CPU) | 211 / 477 MB |
| **Supertonic 3** | 2,3 s / 1,25 s | 50 Wörter | 3,7 s (0,18×) | 10 % / 69 % | 0 % (CPU) | 428 / 437 MB |
| | | 500 Wörter | 41,4 s (0,17×) | 10 % / 78 % | 0 % (CPU) | 437 / 446 MB |
| **KittenTTS 2 Ternary** | 4,5 s / 1,97 s | 50 Wörter | 5,3 s (0,22×) | 1,5 % / 11 % | 16 % / 100 % | 1,16 / 2,47 GB |
| | | 500 Wörter | 63,3 s (0,21×) | 1,5 % / 13 % | 15 % / 100 % | 1,16 / 2,51 GB |
| **Custom (Voice Cloning)** | 4,4 s / 1,79 s | 50 Wörter | 5,1 s (0,23×) | 1,6 % / 11 % | 18 % / 100 % | 1,18 / 2,46 GB |
| | | 500 Wörter | 57,6 s (0,22×) | 1,6 % / 13 % | 17 % / 100 % | 1,17 / 2,64 GB |

> Getestet mit einem **MacBook Pro M2 Pro (16 GB)** unter **macOS 15.8.1**.

---

## Installation

Lade das aktuelle Apple-Silicon-Paket von [GitHub Releases](https://github.com/33storion-collap/KittenReader/releases) herunter:

1. **DMG-Installer** (`KittenReader-0.0.11-arm64.dmg`): Image öffnen und `KittenReader.app` nach **Programme** (`Applications`) ziehen.
   **ZIP-Archiv** (`KittenReader-0.0.11-arm64.zip`): Entpacken und `KittenReader.app` nach **Programme** verschieben.
2. **Erster Start:** Pakete aus diesem Repository sind **ad-hoc signiert und nicht von Apple notarisiert**. Falls macOS Gatekeeper beim ersten Start warnt, die App unter **Systemeinstellungen -> Datenschutz & Sicherheit -> Dennoch öffnen** freigeben ([Apple-Hilfe](https://support.apple.com/de-de/102445)).

*(In-App-Updates prüfen ihre SHA-256-Prüfsumme automatisch. Für manuelle Prüfungen des Erstdownloads liegt jedem Release eine `SHA256SUMS.txt` bei.)*

---

## Tastenkürzel

Globale Tastenkürzel lassen sich unter **Einstellungen -> Tastenkürzel & Anleitung** frei anpassen (inkl. Prüfung auf reservierte macOS-Kürzel).

| Kürzel | Bereich | Aktion |
| --- | --- | --- |
| `⌥⇧↩` | Systemweit (anpassbar) | Markierten Text (oder Zwischenablage) überall vorlesen oder stoppen |
| `⌥⇧V` | Systemweit (anpassbar) | Markierten Text (oder Zwischenablage) ins Overlay laden (ohne Fokus-Wechsel) |
| `⌘↩` | Vorlesen-Tab / Overlay | Wiedergabe starten oder stoppen |
| `Leertaste` | Lesefenster / Overlay | Abspielen oder pausieren |
| `⌘.` | In der App | Wiedergabe stoppen |
| `←` / `→` | Lesefenster | Vorheriger / nächster Satz |
| `⌘O` / `⌘F` / `⌘E` | In der App | Dokument öffnen / Im Text suchen / Audio exportieren |
| `⌘+` / `⌘-` / `⌘0` | In der App | Schriftgröße vergrößern / verkleinern / zurücksetzen |
| `⌘1` – `⌘4` | In der App | Zwischen Vorlesen, Modelle, Einstellungen und Info wechseln |

<details>
<summary><strong>Kommandozeile (<code>kitten-read</code>)</strong></summary>

Das gebündelte Rust-CLI kann Text direkt aus dem Terminal vorlesen oder als WAV speichern:

```sh
# Deutsch mit dem gebündelten Nano-Modell vorlesen
/Applications/KittenReader.app/Contents/MacOS/kitten-read --lang de --voice Paul "Hallo von KittenReader."

# Englisch vorlesen
/Applications/KittenReader.app/Contents/MacOS/kitten-read --lang en --voice Eleanor "Hello from KittenReader."

# Sprache als WAV-Datei speichern
/Applications/KittenReader.app/Contents/MacOS/kitten-read --lang de --voice Paul --output ~/Desktop/beispiel.wav "Lokal gespeichert."
```

Mit `kitten-read --help` werden alle Optionen angezeigt (`--model`, `--speed`, `--quality`, `--ref-audio`, `--lufs`, `--bits` usw.).

</details>

---

## Voice Cloning und verantwortungsvolle Nutzung

> **Klone ausschließlich deine eigene Stimme oder eine Stimme mit ausdrücklicher Einwilligung der betroffenen Person.** Verwende niemals Aufnahmen aus Telefonaten, Videos, Podcasts oder anderen Quellen ohne Zustimmung und nutze erzeugte Sprache nicht zur Täuschung oder Nachahmung. Du bist selbst dafür verantwortlich, geltende Gesetze zu Stimmrechten und synthetischen Medien einzuhalten.

---

## Datenschutz

- **Lokale Verarbeitung:** Texte, Dokumente und Stimmaufnahmen bleiben lokal auf deinem Mac und werden an keinen Cloud-TTS-Dienst gesendet.
- **Updates & Downloads:** Updates und Modelldownloads werden nur manuell gestartet (optionale Update-Hinweise lassen sich unter **Info -> Updates** deaktivieren). Webartikel laden ausschließlich den Seitentext ohne Seiten-JavaScript oder Bilder.

---

## Problembehebung

| Problem | Lösung |
| --- | --- |
| **macOS blockiert den ersten Start** | Unter **Systemeinstellungen -> Datenschutz & Sicherheit -> Dennoch öffnen** freigeben (Ad-hoc-Signatur). |
| **Bedienungshilfen greifen nach Update nicht mehr** | App beenden, alte Kopien (auch aus dem Papierkorb) löschen, im Terminal `tccutil reset Accessibility local.orion.KittenReader` ausführen und Freigabe neu setzen. |
| **Kurze Pause beim ersten Satz** | Nach Leerlauf oder Modellwechsel wird das Modell neu geladen; alle weiteren Sätze starten direkt. |
| **Hoher Speicherbedarf bei Ternary / Cloning** | Auf 8-GB-Macs speicherintensive Apps schließen oder auf **Nano**, **Mini** oder **Supertonic 3** wechseln. |

---

## Dokumentation

| Seite | Inhalt |
| --- | --- |
| [Änderungsprotokoll](CHANGELOG-de.md) | Versionsverlauf ([English](CHANGELOG.md)) |
| [Release Notes](docs/RELEASE_NOTES.md) | GitHub-Release-Übersicht (EN & DE) |
| [Fremdlizenzen](THIRD_PARTY_NOTICES.md) | Lizenzen für Fremdcode, Modelle und Laufzeitpakete |

## Lizenz

Der eigene KittenReader-Quellcode steht unter der [MIT-Lizenz](LICENSE). Übernommener Code, Laufzeitpakete und Modellgewichte behalten ihre jeweiligen Lizenzen; siehe [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Eigenständige App-Pakete enthalten GPL-/LGPL-Laufzeitkomponenten (`eSpeak NG`, `phonemizer`, `num2words`), deren Weitergabepflichten bei der Verbreitung fertiger Binärpakete erfüllt werden müssen.
