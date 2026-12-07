# Änderungsprotokoll (Changelog)

Alle wesentlichen Änderungen für Nutzerinnen und Nutzer von **KittenReader** sind hier dokumentiert.
Format orientiert an [Keep a Changelog](https://keepachangelog.com/de/1.1.0/).

[English](CHANGELOG.md) · **Deutsch**

## [0.0.12] - 2026-12-07

Closed-Beta-Update für Apple Silicon (`macOS 14.0+`, `arm64`).

### Neu

- **Apple-Silicon-Skalierung (Max/Ultra):** P-/E-Core-Cluster werden dynamisch ausgelesen; Mini-/Supertonic-ONNX-Threads skalieren ab 10 P-Kernen auf bis zu 8 Threads.

### Behoben

- **Stopp & Daemon-Stabilität verbessert:** Abbrüche bei mehrteiliger Pure-MLX-Wiedergabe beenden die Synthese sofort statt Folgeaufträge zu blockieren; Modellfehler hindern Streaming-Worker nicht mehr.
- **ONNX-Profilwahl & Ladeverhalten:** Erkennt Nano vs. Mini über Modellmetadaten statt übergeordneter Ordnernamen, vermeidet doppelte Dateisuchen sowie zweifaches Laden defekter Gewichte.
- **Pure-MLX-Streaming & Stimmreferenzen:** Begrenzt den Referenz-Cache auch beim Streaming, lädt überschriebene oder sprachgewechselte Voice-Cloning-Samples neu und gleicht Pausen, Abschlussmarkierungen sowie Wortzeiten an den WAV-Export an.
- **Textaufteilung, Währungen & TXT-/Markdown-Import:** Teilt lange Absätze ohne Satzzeichen an Wortgrenzen, normalisiert USD-/EUR-Beträge mit Tausendertrennzeichen (`$1,000.50`, `1.000,50 €`), erhält alleinstehende Zahlenzeilen (`2026`, `12345`), dekodiert UTF-16-/UTF-32-BOM-Dateien sauber ohne Nullbytes und lehnt zu große TXT-/Markdown-Dateien (`> 25 MB`) sauber ab statt still abzuschneiden.

## [0.0.11] - 2026-12-06

Closed-Beta-Update für Apple Silicon (`macOS 14.0+`, `arm64`).

### Neu

- **Finder-Integration & native macOS-Menüs:** PDF-, EPUB-, Markdown-, RTF- und TXT-Dateien direkt über Finder **Öffnen mit -> KittenReader** öffnen, mit nativen Kontextmenüs und **Auf Standard zurücksetzen** in den Einstellungen.
- **Apple-Silicon-Abstimmung & sicherer HF-Cache:** Skalierte P-Core-Threads für Mini, 8-GB-optimierte Absatzgrößen und Speicherbereinigung für Ternary sowie referenzgeprüfte Hugging-Face-Cache-Bereinigung ohne Beeinträchtigung anderer Modelle.

### Behoben

- **Speicherschonender Audio-Export:** Blockweise `-16 LUFS`-Lautheitsnormalisierung und 16-/24-Bit-WAV-Ausgabe vermeiden RAM-Spitzen bei langen Kapiteln; Exporte mit Ternary und eigenen Stimmen übernehmen das gewählte Tempo mit Tonhöhenerhalt.
- **Zuverlässige Kapitel & Export-Fortsetzung:** Erhält kurze EPUB-/Markdown-Kapitel bei sauberer Filterung leerer Wrapper-Überschriften und trennt Export-Zwischenspeicher bei geändertem Startpunkt oder geänderten Synthese-Optionen.
- **Wiedergabe & Downloads:** Ruhigere Live-Tempowechsel im Overlay, exakte Fortschrittsanzeige für geteilte/laufende Hugging-Face-Downloads, sauberer Abbruch und klare Hinweise bei verschobenen lokalen Modellordnern.
