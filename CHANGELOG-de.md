# Änderungsprotokoll (Changelog)

Alle wesentlichen Änderungen für Nutzerinnen und Nutzer von **KittenReader** sind hier dokumentiert.
Format orientiert an [Keep a Changelog](https://keepachangelog.com/de/1.1.0/).

[English](CHANGELOG.md) · **Deutsch**

## [0.0.11] - 2026-12-06

Closed-Beta-Update für Apple Silicon (`macOS 14.0+`, `arm64`).

### Neu

- **Finder-Integration & native macOS-Menüs:** PDF-, EPUB-, Markdown-, RTF- und TXT-Dateien direkt über Finder **Öffnen mit -> KittenReader** öffnen, mit nativen Kontextmenüs und **Auf Standard zurücksetzen** in den Einstellungen.
- **Apple-Silicon-Abstimmung & sicherer HF-Cache:** Skalierte P-Core-Threads für Mini, 8-GB-optimierte Absatzgrößen und Speicherbereinigung für Ternary sowie referenzgeprüfte Hugging-Face-Cache-Bereinigung ohne Beeinträchtigung anderer Modelle.

### Behoben

- **Speicherschonender Audio-Export:** Blockweise `-16 LUFS`-Lautheitsnormalisierung und 16-/24-Bit-WAV-Ausgabe vermeiden RAM-Spitzen bei langen Kapiteln; Exporte mit Ternary und eigenen Stimmen übernehmen das gewählte Tempo mit Tonhöhenerhalt.
- **Zuverlässige Kapitel & Export-Fortsetzung:** Erhält kurze EPUB-/Markdown-Kapitel bei sauberer Filterung leerer Wrapper-Überschriften und trennt Export-Zwischenspeicher bei geändertem Startpunkt oder geänderten Synthese-Optionen.
- **Wiedergabe & Downloads:** Ruhigere Live-Tempowechsel im Overlay, exakte Fortschrittsanzeige für geteilte/laufende Hugging-Face-Downloads, sauberer Abbruch und klare Hinweise bei verschobenen lokalen Modellordnern.
