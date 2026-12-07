(() => {
  "use strict";

  const I18N = {
    de: {
      "nav.read": "Vorlesen",
      "nav.models": "Modelle",
      "nav.settings": "Einstellungen",
      "nav.about": "Info",
      "sidebar.activeModel": "Aktives Modell",
      "read.model": "Modell",
      "read.language": "Sprache",
      "read.voice": "Stimme",
      "read.textLabel": "Text",
      "read.viewMode": "Ansichtsmodus",
      "read.modeReader": "Lesen",
      "read.modeEdit": "Bearbeiten",
      "read.stageAria": "Vorlesetext mit Wortmarkierung",
      "read.clickHint": "Klick auf Wort startet dort · ←/→ Satz · ⌘F Suchen · Datei/Link reinziehen",
      "read.editHint": "Text eingeben, reinziehen oder einfügen · Klick auf „Lesen“ oder ⌘↩ zum Vorlesen",
      "read.dropCue": "Datei, Link oder Text hier ablegen",
      "read.importDoc": "Dokument importieren (PDF, EPUB, MD, TXT · ⌘O)",
      "read.chapterAria": "Kapitel wählen",
      "read.hideChapterBar": "Kapitelleiste ausblenden",
      "export.title": "Audio exportieren",
      "export.format": "Audioformat",
      "export.lufsLabel": "Podcast-Lautheit (-16 LUFS)",
      "export.save": "Speichern…",
      "find.inputAria": "Im Text suchen",
      "find.placeholder": "Im Text suchen…",
      "find.prev": "Vorheriger Treffer (⇧↩)",
      "find.next": "Nächster Treffer (↩)",
      "find.close": "Suche schließen (Esc)",
      "read.previewVoice": "Stimme kurz anhören",
      "read.fontSize": "Textgröße",
      "read.fontSmaller": "Text kleiner (⌘-)",
      "read.fontLarger": "Text größer (⌘+)",
      "read.exportAudio": "Audio exportieren (M4A/WAV · ⌘E)",
      "read.clear": "Leeren",
      "read.speak": "Vorlesen",
      "read.speakTip": "Vorlesen / Pause (Leertaste · ⌘↩)",
      "read.resume": "Weiter",
      "read.pause": "Pause",
      "read.pauseTip": "Pausieren (Leertaste · ⌘↩)",
      "read.resetPos": "Zurück zum Anfang",
      "read.word": "Wort",
      "read.clipboard": "Zwischenablage",
      "read.clipboardTip": "Zwischenablage direkt vorlesen (still laden: ⌥⇧V)",
      "read.speed": "Tempo",
      "models.heading": "Standard- & installierte Modelle",
      "models.importHeading": "Weitere Modelle importieren",
      "models.importHint": "Lokalen Modellordner oder HuggingFace-Repo hinzufügen (KittenTTS 2, ONNX oder Supertonic).",
      "models.importFolder": "Lokalen Modellordner wählen…",
      "models.add": "HuggingFace-Repo hinzufügen",
      "models.cloningHeading": "Eigene Stimme (Voice Cloning)",
      "models.cloningDesc": "5 bis 30 Sekunden per Mikrofon aufnehmen oder eine Sprachdatei (WAV, M4A, MP3) wählen.",
      "models.recStart": "Per Mikrofon aufnehmen (5-30 s)",
      "models.recStop": "Aufnahme stoppen",
      "models.pickAudio": "Audio-Datei wählen (WAV, M4A, MP3)",
      "models.noAudio": "Kein Sample · Mikrofon starten oder Datei wählen",
      "models.recordedLabel": "Mikrofon-Aufnahme",
      "models.previewSample": "Sample anhören",
      "models.stopSample": "Wiedergabe stoppen",
      "models.discardSample": "Sample verwerfen",
      "models.openMicSettings": "macOS Mikrofon-Einstellungen öffnen",
      "models.hfRepoAria": "HuggingFace Repo-ID",
      "models.hfEmptyHint": "Bitte HuggingFace Repo-ID eingeben (z. B. KittenML/kitten-tts-nano-0.8-int8).",
      "models.cloneNameAria": "Stimmenname",
      "models.cloneTranscriptAria": "Gesprochener Text im Sample",
      "models.fileMissing": "Datei fehlt",
      "models.namePlaceholder": "Name (z. B. Meine Stimme)",
      "models.transcriptPlaceholder": "Optional: Gesprochener Text im Sample",
      "models.save": "Stimme speichern & aktivieren",
      "models.removeCustom": "Importiertes Modell entfernen",
      "models.deleteClone": "Geklonte Stimme löschen",
      "models.downloading": "Lädt herunter…",
      "models.cancelDownload": "Download abbrechen",
      "models.cachePrefix": "HuggingFace-Cache (KittenReader):",
      "models.openCache": "Im Finder zeigen",
      "models.instantReady": "Sofortstart",
      "models.tight8gb": "8 GB: knapp",
      "models.startUnit": "Start",
      "settings.appearance": "Farbschema & Modus",
      "settings.palette": "Farbpalette",
      "settings.mode": "Modus",
      "settings.modeSystem": "System",
      "settings.modeLight": "Hell",
      "settings.modeDark": "Dunkel",
      "settings.hideHairlines": "Trennlinien ausblenden",
      "settings.hideHairlinesHint": "Blendet feine Rahmen und Trennlinien in App und Overlay aus.",
      "settings.langUpdates": "Sprache & Leistung",
      "settings.languages": "Oberfläche & Vorlesesprache",
      "settings.uiLang": "App-Oberfläche",
      "settings.speechLang": "Standard-Vorlesesprache",
      "settings.sentencePause": "Satzpause",
      "settings.sentencePauseHint": "Sprech Pausen unabhängig vom Tempo.",
      "settings.modelQuality": "Modell-Qualität",
      "settings.modelQualityHint": "Unterstützte Stufen des aktiven Modells.",
      "settings.modelNormalize": "Modell-Normalisierung",
      "settings.modelNormalizeHint": "Gleicht Lautstärke und Grundtempo über alle Modelle an.",
      "settings.pauseTight": "Straff",
      "settings.pauseNatural": "Natürlich",
      "settings.pauseRelaxed": "Entspannt",
      "settings.idleTtl": "Speicher-Freigabe",
      "settings.idleTtlHint": "Gibt Modell-RAM nach Inaktivität automatisch frei.",
      "settings.ttlAuto": "Auto",
      "settings.ttlLong": "5 Min",
      "settings.freeMemoryNow": "Modell-Speicher sofort freigeben (0 MB)",
      "settings.overlay": "Schwebendes Overlay, Kürzel & Anleitung",
      "settings.overlayVis": "Overlay anzeigen",
      "settings.visBackground": "Hintergrund",
      "settings.visAlways": "Immer",
      "settings.visOff": "Aus",
      "settings.overlayStylePos": "Stil & Position",
      "settings.overlayMode": "Overlay-Stil",
      "settings.modeClassic": "Classic",
      "settings.modeMini": "Mini",
      "settings.overlayPos": "Position",
      "settings.posBottom": "Unten",
      "settings.posTopRight": "Oben rechts",
      "settings.overlayEnd": "Nach Vorlese-Ende",
      "settings.endFade": "Sanft ausblenden",
      "settings.endStay": "Eingeblendet lassen",
      "settings.preview": "Overlay-Vorschau anzeigen",
      "settings.shortcutTitle": "Tastenkürzel & Anleitung",
      "settings.shortcutHint": "⌥⇧↩ Markierung / Start-Stopp · ⌥⇧V Vorbereiten · ⌘O Import · ⌘F Suche",
      "settings.openKb": "Eigene Tastenkürzel & Markierung einrichten",
      "settings.openGuide": "Anleitung öffnen",
      "settings.resetDefaults": "Auf Standard zurücksetzen",
      "settings.resetDefaultsHint": "Setzt Darstellung, Sprache, Tempo, Overlay & Kürzel zurück. Modelle & Stimmen bleiben erhalten.",
      "settings.resetDefaultsBtn": "Zurücksetzen",
      "guide.title": "KittenReader Anleitung",
      "guide.subtitle": "Tastenkürzel, Markierter Text, Dokument-Import & Voice Cloning",
      "guide.close": "Anleitung schließen",
      "guide.secService": "1. Kürzel, Markierter Text, Dienste & Dateien",
      "guide.secServiceText": "Markiere Text in Browsern (Firefox, Safari, Chrome), PDFs oder Apps und drücke direkt ⌥⇧↩ zum Vorlesen oder ⌥⇧V zum Vorbereiten im Overlay (einmalige Freigabe unter Bedienungshilfen; deine Zwischenablage bleibt dabei unverändert). Ohne Freigabe funktioniert weiterhin ⌘C → ⌥⇧↩ sowie im Finder Rechtsklick → Öffnen mit → KittenReader und Rechtsklick → Dienste. Web-Links laden nur den Artikeltext ohne Werbung.",
      "guide.keyGlobalPrep": "Markierung / Zwischenablage vorbereiten",
      "guide.keyGlobalToggle": "Markierten Text überall vorlesen oder stoppen",
      "guide.keyDocFind": "Dokument importieren · Im Text suchen",
      "guide.keySentences": "Zum vorherigen / nächsten Satz springen",
      "guide.keySpace": "Play / Pause im Lesemodus & Overlay",
      "guide.keyExport": "Audio exportieren · Textgröße ändern",
      "guide.secReader": "2. Lesemodus & Schwebendes Overlay",
      "guide.secReaderText": "Die Wortmarkierung läuft beim Vorlesen zeilenruhig mit. Ein Klick auf ein Wort startet genau dort, markierte Bereiche setzen ein Lesezeichen und bei Dokumenten mit Kapiteln wird die Leseposition gespeichert. Am oberen Balken verschiebst du App und Overlay; ein Klick auf das Tempo im Overlay schaltet von 0.9× bis 1.6× weiter.",
      "guide.secModels": "3. Modelle & eigene Stimmen",
      "guide.secModelsText": "Nano (DE/EN, ~104 MB RAM), Mini (16 Sprachen, ~176 MB RAM) und Supertonic 3 (31 Sprachen, 44,1 kHz, ~368 MB RAM) laufen sparsam auf der CPU. Ternary und Voice Cloning (5-30 s Aufnahme oder Audiodatei, ~1,1 GB RAM) nutzen Apple MLX auf der GPU. Inaktive Modelle werden nach der eingestellten Zeit automatisch wieder aus dem Speicher entfernt.",
      "guide.secCli": "4. CLI-Befehle (Terminal & Kurzbefehle)",
      "guide.openKb": "Kürzel & Markierung einrichten",
      "guide.done": "Fertig",
      "shortcuts.title": "Tastenkürzel & Markierter Text",
      "shortcuts.subtitle": "Systemweit in allen Apps & Browsern (macOS 14-26)",
      "shortcuts.close": "Schließen",
      "shortcuts.toggleLabel": "Sofort vorlesen / pausieren",
      "shortcuts.toggleSub": "Spricht markierten Text (oder Zwischenablage) direkt los; erneutes Drücken pausiert.",
      "shortcuts.prepareLabel": "Erst im Overlay laden",
      "shortcuts.prepareSub": "Öffnet markierten Text (oder Zwischenablage) still im Overlay zum Prüfen oder Wort-Klick.",
      "shortcuts.pressKeys": "Kürzel drücken…",
      "shortcuts.needMod": "Bitte ⌥, ⌘ oder ⌃ mit einer Taste kombinieren.",
      "shortcuts.axTitle": "Direkt markierten Text nutzen (ohne ⌘C)",
      "shortcuts.axActive": "✓ Freigabe erteilt",
      "shortcuts.axNeeded": "Freigabe nötig",
      "shortcuts.axDesc": "Erfasst markierten Text direkt aus Browsern, PDFs und Apps ohne ⌘C. Falls der Schalter nach einem App-Update bereits aktiv aussieht, in Bedienungshilfen einmal aus- und wieder einschalten.",
      "shortcuts.axDescGranted": "Bedienungshilfen sind für KittenReader freigegeben. Markierter Text wird direkt ohne ⌘C erfasst (Zwischenablage bleibt unverändert).",
      "shortcuts.axButton": "Bedienungshilfen öffnen",
      "shortcuts.axReview": "Bedienungshilfen öffnen",
      "shortcuts.reset": "Standard",
      "shortcuts.openMacos": "macOS Tastatur…",
      "shortcuts.confirm": "Bestätigen",
      "shortcuts.directTag": "✓ Freigabe erteilt",
      "about.subtitle": "Lokale Vorlese-App für macOS auf Apple Silicon.",
      "about.updatesTitle": "Updates",
      "about.updateIdle": "Prüft 1× täglich automatisch · Installation immer manuell",
      "about.updatePaused": "Automatische Prüfung aus · Nur manuelle Suche",
      "about.statusUnchecked": "Nicht geprüft",
      "about.statusCurrent": "Aktuell",
      "about.statusAvailable": "Update verfügbar",
      "about.statusChecking": "Prüft…",
      "about.statusInstalling": "Installiert…",
      "about.statusError": "Prüfung fehlgeschlagen",
      "about.statusInstallError": "Installation fehlgeschlagen",
      "footer.local": "KittenTTS 2 · Lokal",
      "about.appUpdateLabel": "KittenReader App (GitHub)",
      "about.noGithubRepo": "Kein GitHub-Repo",
      "about.appUpdateAvailable": "verfügbar",
      "about.appCurrent": "Aktuell",
      "about.installAppNow": "App-Update laden",
      "about.installedEngine": "TTS-Engine (kittenml)",
      "about.latestEngine": "Neueste Engine-Version",
      "about.lastChecked": "Zuletzt geprüft",
      "about.autoCheckLabel": "Automatisch prüfen (1× täglich)",
      "about.autoCheckHint": "Prüft nur nach neuen Versionen und installiert nichts von selbst.",
      "about.checkNow": "Nach Updates suchen",
      "about.installNow": "Update installieren",
      "about.systemTitle": "System & Lizenzen",
      "about.rowHardware": "Hardware",
      "about.rowAudio": "Audio & Speicher",
      "about.rowRuntime": "Laufzeit",
      "about.onnxBase": "ONNX & Apple MLX",
      "about.workerIdle": "Ruht (0 MB)",
      "about.workerActive": "Aktiv",
      "about.rowCli": "Kommandozeile",
      "about.rowPrivacy": "Datenschutz",
      "about.rowPrivacyVal": "Lokal auf dem Mac · ohne Cloud",
      "about.rowLicenses": "Lizenzen",
      "btn.active": "Aktiv",
      "btn.select": "Wählen",
      "btn.install": "Herunterladen",
      "btn.uninstall": "Deinstallieren",
      "btn.test": "Testen",
      "btn.use": "Aktivieren",
      "status.bundled": "In App",
      "status.installed": "Installiert",
      "status.notInstalled": "Nicht installiert",
      "chars": "Zeichen"
    },
    en: {
      "nav.read": "Read",
      "nav.models": "Models",
      "nav.settings": "Settings",
      "nav.about": "About",
      "sidebar.activeModel": "Active Model",
      "read.model": "Model",
      "read.language": "Language",
      "read.voice": "Voice",
      "read.textLabel": "Text",
      "read.viewMode": "View mode",
      "read.modeReader": "Read",
      "read.modeEdit": "Edit",
      "read.stageAria": "Reading text with word highlight",
      "read.clickHint": "Click word to start · ←/→ sentence · ⌘F find · Drop file or link",
      "read.editHint": "Type, drop, or paste text · Switch to Read or press ⌘↩ to speak",
      "read.dropCue": "Drop file, link, or text here",
      "read.importDoc": "Import document (PDF, EPUB, MD, TXT · ⌘O)",
      "read.chapterAria": "Choose chapter",
      "read.hideChapterBar": "Hide chapter bar",
      "export.title": "Export Audio",
      "export.format": "Audio format",
      "export.lufsLabel": "Podcast loudness (-16 LUFS)",
      "export.save": "Save…",
      "find.inputAria": "Find in text",
      "find.placeholder": "Find in text…",
      "find.prev": "Previous match (⇧↩)",
      "find.next": "Next match (↩)",
      "find.close": "Close search (Esc)",
      "read.previewVoice": "Audition voice",
      "read.fontSize": "Text size",
      "read.fontSmaller": "Smaller text (⌘-)",
      "read.fontLarger": "Larger text (⌘+)",
      "read.exportAudio": "Export audio (M4A/WAV · ⌘E)",
      "read.clear": "Clear",
      "read.speak": "Speak",
      "read.speakTip": "Speak / Pause (Space · ⌘↩)",
      "read.resume": "Resume",
      "read.pause": "Pause",
      "read.pauseTip": "Pause (Space · ⌘↩)",
      "read.resetPos": "Restart from beginning",
      "read.word": "Word",
      "read.clipboard": "Clipboard",
      "read.clipboardTip": "Read clipboard immediately (load silently: ⌥⇧V)",
      "read.speed": "Speed",
      "models.heading": "Default & Installed Models",
      "models.importHeading": "Import Additional Models",
      "models.importHint": "Add a local model folder or HuggingFace repo (KittenTTS 2, ONNX, or Supertonic).",
      "models.importFolder": "Choose local model folder…",
      "models.add": "Add HuggingFace repo",
      "models.cloningHeading": "Custom Voice (Voice Cloning)",
      "models.cloningDesc": "Record 5 to 30 seconds with your microphone or pick an audio file (WAV, M4A, MP3).",
      "models.recStart": "Record via microphone (5-30 s)",
      "models.recStop": "Stop recording",
      "models.pickAudio": "Choose audio file (WAV, M4A, MP3)",
      "models.noAudio": "No sample · Start mic or choose audio file",
      "models.recordedLabel": "Mic recording",
      "models.previewSample": "Preview sample",
      "models.stopSample": "Stop preview",
      "models.discardSample": "Discard sample",
      "models.openMicSettings": "Open macOS Microphone Settings",
      "models.hfRepoAria": "HuggingFace repo ID",
      "models.hfEmptyHint": "Enter a HuggingFace repo ID (e.g. KittenML/kitten-tts-nano-0.8-int8).",
      "models.cloneNameAria": "Voice name",
      "models.cloneTranscriptAria": "Spoken sample transcript",
      "models.fileMissing": "File missing",
      "models.namePlaceholder": "Name (e.g. My Voice)",
      "models.transcriptPlaceholder": "Optional: Spoken transcript of sample",
      "models.save": "Save & activate voice",
      "models.removeCustom": "Remove imported model",
      "models.deleteClone": "Delete cloned voice",
      "models.downloading": "Downloading…",
      "models.cancelDownload": "Cancel download",
      "models.cachePrefix": "HuggingFace cache (KittenReader):",
      "models.openCache": "Reveal in Finder",
      "models.instantReady": "Instant",
      "models.tight8gb": "8 GB: tight",
      "models.startUnit": "start",
      "settings.appearance": "Color Scheme & Mode",
      "settings.palette": "Palette",
      "settings.mode": "Mode",
      "settings.modeSystem": "System",
      "settings.modeLight": "Light",
      "settings.modeDark": "Dark",
      "settings.hideHairlines": "Hide divider lines",
      "settings.hideHairlinesHint": "Hides thin borders and dividers in the app and overlay.",
      "settings.langUpdates": "Language & Performance",
      "settings.languages": "Interface & Speech Language",
      "settings.uiLang": "App Interface",
      "settings.speechLang": "Default speech language",
      "settings.sentencePauseHint": "Speech pauses independent of speed.",
      "settings.modelQuality": "Model quality",
      "settings.modelQualityHint": "Supported tiers of the active model.",
      "settings.modelNormalize": "Model Normalize",
      "settings.modelNormalizeHint": "Matches loudness and base speed across all models.",
      "settings.pauseTight": "Tight",
      "settings.pauseNatural": "Natural",
      "settings.pauseRelaxed": "Relaxed",
      "settings.idleTtl": "Memory Release",
      "settings.idleTtlHint": "Frees model RAM automatically after inactivity.",
      "settings.ttlAuto": "Auto",
      "settings.ttlLong": "5 min",
      "settings.freeMemoryNow": "Free model memory now (0 MB)",
      "settings.overlay": "Floating Overlay, Shortcut & Guide",
      "settings.overlayVis": "Show overlay",
      "settings.visBackground": "Background",
      "settings.visAlways": "Always",
      "settings.visOff": "Off",
      "settings.overlayStylePos": "Style & Position",
      "settings.overlayMode": "Overlay style",
      "settings.modeClassic": "Classic",
      "settings.modeMini": "Mini",
      "settings.overlayPos": "Position",
      "settings.posBottom": "Bottom",
      "settings.posTopRight": "Top right",
      "settings.overlayEnd": "After reading ends",
      "settings.endFade": "Fade out",
      "settings.endStay": "Keep visible",
      "settings.preview": "Show overlay preview",
      "settings.shortcutTitle": "Shortcuts & Guide",
      "settings.shortcutHint": "⌥⇧↩ selection / start-stop · ⌥⇧V prepare · ⌘O import · ⌘F find",
      "settings.openKb": "Configure custom shortcuts & selection access",
      "settings.openGuide": "Open Guide",
      "settings.resetDefaults": "Reset to defaults",
      "settings.resetDefaultsHint": "Restores appearance, language, speed, overlay & shortcuts. Models & voices stay intact.",
      "settings.resetDefaultsBtn": "Reset",
      "guide.title": "KittenReader Guide",
      "guide.subtitle": "Shortcuts, selected text, document import & voice cloning",
      "guide.close": "Close guide",
      "guide.secService": "1. Shortcuts, Selected Text, Services & Files",
      "guide.secServiceText": "Select text in any browser (Firefox, Safari, Chrome), PDF, or app and press ⌥⇧↩ to speak or ⌥⇧V to prepare in the overlay (one-time Accessibility permission; your clipboard stays untouched). Without Accessibility, ⌘C → ⌥⇧↩, Finder Right-click → Open With → KittenReader, and Right-click → Services still work seamlessly. Web links extract only the article text without ads.",
      "guide.keyGlobalPrep": "Prepare selection / clipboard anywhere",
      "guide.keyGlobalToggle": "Read selected text anywhere or stop",
      "guide.keyDocFind": "Import document · Find in text",
      "guide.keySentences": "Jump to previous / next sentence",
      "guide.keySpace": "Play / Pause in Reader & Overlay",
      "guide.keyExport": "Export audio · Change text size",
      "guide.secReader": "2. Reader Mode & Floating Overlay",
      "guide.secReaderText": "Word highlighting tracks speech smoothly without jumping lines. Click any word to start there, select a span to set a bookmark, and chapters remember where you stopped. Drag the top bar to move the window or overlay; click the overlay speed button to step from 0.9× to 1.6×.",
      "guide.secModels": "3. Models & Custom Voices",
      "guide.secModelsText": "Nano (DE/EN, ~104 MB RAM), Mini (16 languages, ~176 MB RAM), and Supertonic 3 (31 languages, 44.1 kHz, ~368 MB RAM) run lightly on CPU. Ternary and Voice Cloning (5-30 s recording or audio file, ~1.1 GB RAM) use Apple MLX on the GPU. Inactive models are unloaded from memory automatically after the timeout.",
      "guide.secCli": "4. CLI Commands (Terminal & Shortcuts)",
      "guide.openKb": "Shortcuts & Selection Setup",
      "guide.done": "Done",
      "shortcuts.title": "Shortcuts & Selected Text",
      "shortcuts.subtitle": "System-wide in all apps & browsers (macOS 14-26)",
      "shortcuts.close": "Close",
      "shortcuts.toggleLabel": "Speak / Pause immediately",
      "shortcuts.toggleSub": "Reads highlighted text (or clipboard) right away; press again to pause.",
      "shortcuts.prepareLabel": "Load in Overlay first",
      "shortcuts.prepareSub": "Opens highlighted text (or clipboard) silently in the overlay to inspect or click a word.",
      "shortcuts.pressKeys": "Press shortcut…",
      "shortcuts.needMod": "Combine ⌥, ⌘, or ⌃ with a key.",
      "shortcuts.axTitle": "Use selected text directly (no ⌘C needed)",
      "shortcuts.axActive": "✓ Permission granted",
      "shortcuts.axNeeded": "Permission needed",
      "shortcuts.axDesc": "Captures highlighted text directly from browsers, PDFs, and apps without ⌘C. After an app update, toggle KittenReader off and on once in Accessibility if it already looks enabled.",
      "shortcuts.axDescGranted": "Accessibility permission is granted for KittenReader. Highlighted text is captured directly without ⌘C (clipboard stays untouched).",
      "shortcuts.axButton": "Open Accessibility Settings",
      "shortcuts.axReview": "Open Accessibility Settings",
      "shortcuts.reset": "Defaults",
      "shortcuts.openMacos": "macOS Keyboard…",
      "shortcuts.confirm": "Confirm",
      "shortcuts.directTag": "✓ Permission granted",
      "about.subtitle": "Local read-aloud app for macOS on Apple Silicon.",
      "about.updatesTitle": "Updates",
      "about.updateIdle": "Checks once daily automatically · Always installs manually",
      "about.updatePaused": "Automatic check off · Manual search only",
      "about.statusUnchecked": "Not checked",
      "about.statusCurrent": "Up to date",
      "about.statusAvailable": "Update available",
      "about.statusChecking": "Checking…",
      "about.statusInstalling": "Installing…",
      "about.statusError": "Check failed",
      "about.statusInstallError": "Install failed",
      "footer.local": "KittenTTS 2 · Local",
      "about.appUpdateLabel": "KittenReader App (GitHub)",
      "about.noGithubRepo": "No GitHub repo",
      "about.appUpdateAvailable": "available",
      "about.appCurrent": "Up to date",
      "about.installAppNow": "Download App Update",
      "about.installedEngine": "TTS Engine (kittenml)",
      "about.latestEngine": "Latest engine version",
      "about.lastChecked": "Last checked",
      "about.autoCheckLabel": "Check automatically (once daily)",
      "about.autoCheckHint": "Checks for new versions only; never installs automatically.",
      "about.checkNow": "Check for Updates",
      "about.installNow": "Install Update",
      "about.systemTitle": "System & Licenses",
      "about.rowHardware": "Hardware",
      "about.rowAudio": "Audio & Memory",
      "about.rowRuntime": "Runtime",
      "about.onnxBase": "ONNX & Apple MLX",
      "about.workerIdle": "Idle (0 MB)",
      "about.workerActive": "Active",
      "about.rowCli": "Command Line",
      "about.rowPrivacy": "Privacy",
      "about.rowPrivacyVal": "Local on Mac · no cloud",
      "about.rowLicenses": "Licenses",
      "btn.active": "Active",
      "btn.select": "Select",
      "btn.install": "Download",
      "btn.uninstall": "Uninstall",
      "btn.test": "Test",
      "btn.use": "Use",
      "status.bundled": "Bundled",
      "status.installed": "Installed",
      "status.notInstalled": "Not installed",
      "chars": "chars"
    }
  };

  const FONT_SIZES = ["sm", "md", "lg", "xl"];
  const DEFAULT_READ_TEXT = {
    en: "Good writing deserves to be heard at a calm, unhurried pace. Whether you are catching up on an article, reviewing your own draft, or reading through a longer document, listening lets your eyes rest while every word stays easy to follow.",
    de: "Gute Texte verdienen ein ruhiges, angenehmes Lesetempo. Ob beim Anhören eines Artikels, beim Prüfen eigener Entwürfe oder bei längeren Dokumenten: Das Vorlesen entlastet die Augen, während jedes einzelne Wort mühelos mitverfolgt werden kann."
  };
  const DEFAULT_READ_TEXT_SET = new Set([DEFAULT_READ_TEXT.en, DEFAULT_READ_TEXT.de]);

  let state = {
    uiLang: "en",
    theme: "smokyFire",
    appearance: "dark",
    hideHairlines: false,
    sentencePause: "natural",
    modelQuality: "int8",
    modelQualityOptions: [{ id: "int8", labelDE: "INT8", labelEN: "INT8", detailDE: "24 kHz ONNX (Standard)", detailEN: "24 kHz ONNX (Default)" }],
    modelQualityHintDE: "",
    modelQualityHintEN: "",
    modelNormalize: false,
    idleTtlMode: "auto",
    readerFontSize: "md",
    exportFormat: "m4a",
    exportLufs: true,
    docTitle: "",
    docChapters: [],
    docChapterIdx: 0,
    systemDark: true,
    autoUpdateCheck: true,
    overlayVisibility: "background",
    overlayMode: "classic",
    overlayPos: "bottom",
    overlayAfterEnd: "fade",
    selectedModelId: "KittenML/kitten-tts-2-nano",
    speechLang: "en",
    selectedVoice: "Eleanor",
    speed: 1.1,
    activeCloneId: "",
    models: [],
    voices: ["Eleanor", "Martha", "Serena", "Iris", "Grace", "Edith", "Otis", "Vincent", "Max", "Danny"],
    languages: [
      { code: "en", de: "Englisch", en: "English" },
      { code: "de", de: "Deutsch", en: "German" }
    ],
    clonedVoices: [],
    cacheTotalBytes: 0,
    cacheTotalLabel: "",
    downloadProgress: null,
    pendingAudioPath: "",
    pendingAudioQuality: null,
    statusText: "Ready · KittenTTS 2 Nano",
    hydrated: false,
    warmingUp: false,
    engineProbing: false,
    busy: false,
    speaking: false,
    error: false,
    versions: {
      app: "0.0.11",
      kittenml: "0.9.8",
      python: "3.12",
      rust: "kitten-read 0.0.11 (arm64)"
    },
    update: {
      checking: false,
      installing: false,
      updateAvailable: false,
      currentVersion: "0.9.8",
      latestVersion: "",
      lastChecked: "",
      message: "",
      error: "",
      installError: ""
    }
  };

  let activeTab = "read";
  let readMode = "reader";
  let isDraggingSpeed = false;
  let docBarDismissed = false;
  let lastDocSig = "";

  const SPEED_MIN = 0.9;
  const SPEED_MAX = 1.6;
  function clampSpeed(val) {
    const n = Number(val);
    if (!Number.isFinite(n)) return 1.1;
    return Math.min(SPEED_MAX, Math.max(SPEED_MIN, Math.round(n * 10) / 10));
  }

  const $ = (id) => document.getElementById(id);
  const t = (key) => (I18N[state.uiLang] && I18N[state.uiLang][key]) || I18N.en[key] || key;

  function post(action, payload = {}) {
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kitten) {
      window.webkit.messageHandlers.kitten.postMessage({ action, ...payload });
    }
  }

  let readerSync = null;

  function updateReaderTransportUI(info) {
    const bm = info ? info.bookmarkWord : (readerSync ? readerSync.getBookmark() : -1);
    const cur = info ? info.currentWord : (readerSync ? readerSync.getCurrentWord() : -1);
    const total = info ? info.wordCount : (readerSync ? readerSync.getWordCount() : 0);
    const speaking = !!state.speaking || !!(info && info.isSpeaking);

    const hasMidBookmark = !speaking && bm > 0 && total > 0;
    const playBtn = $("btn-play-pause");
    if (playBtn) {
      playBtn.disabled = false;
      const playIcon = $("icon-play");
      const pauseIcon = $("icon-pause");
      if (playIcon) playIcon.classList.toggle("is-hidden", speaking);
      if (pauseIcon) pauseIcon.classList.toggle("is-hidden", !speaking);
      const lbl = speaking ? t("read.pause") : (hasMidBookmark ? t("read.resume") : t("read.speak"));
      const playLabel = $("btn-play-label");
      if (playLabel) playLabel.textContent = lbl;
      playBtn.setAttribute("aria-label", lbl);
      playBtn.title = speaking ? t("read.pauseTip") : t("read.speakTip");
    }
    const clipBtn = $("btn-clipboard");
    if (clipBtn) clipBtn.title = t("read.clipboardTip");

    const resetBtn = $("btn-reset-pos");
    if (resetBtn) {
      resetBtn.hidden = !hasMidBookmark;
      resetBtn.title = t("read.resetPos");
      resetBtn.setAttribute("aria-label", t("read.resetPos"));
    }

    const expBtn = $("btn-export-audio");
    const ta = $("read-textarea");
    if (expBtn) expBtn.disabled = !!state.busy || !(ta && ta.value.trim().length > 0);

    const fIdx = FONT_SIZES.indexOf(state.readerFontSize || "md");
    const decBtn = $("btn-font-dec");
    const incBtn = $("btn-font-inc");
    if (decBtn) decBtn.disabled = (fIdx <= 0);
    if (incBtn) incBtn.disabled = (fIdx >= FONT_SIZES.length - 1);

    const posEl = $("read-pos-label");
    const charEl = $("read-char-count");
    let showPos = false;
    if (posEl) {
      const idx = speaking ? cur : bm;
      if (readMode === "reader" && total > 0 && idx >= 0) {
        posEl.textContent = `${t("read.word")} ${idx + 1} / ${total}`;
        posEl.hidden = false;
        showPos = true;
      } else {
        posEl.hidden = true;
      }
    }
    if (charEl) {
      charEl.hidden = (readMode === "reader" && showPos);
    }

    const prepBar = $("reader-prep-bar");
    if (prepBar) {
      const preparing = !!state.warmingUp || !!(info && info.isPreparing) || !!(readerSync && readerSync.isPreparing && readerSync.isPreparing());
      prepBar.hidden = !preparing;
    }
  }

  function setReadMode(mode, focusEditor) {
    const ta = $("read-textarea");
    const stage = $("read-stage");
    const hint = $("reader-hint");
    if (!ta || !stage) return;

    const target = (mode === "reader" && ta.value.trim().length > 0) ? "reader" : "edit";
    readMode = target;

    if (target === "reader") {
      if (readerSync) readerSync.setText(ta.value);
      ta.hidden = true;
      stage.hidden = false;
      if (hint) hint.textContent = t("read.clickHint");
    } else {
      stage.hidden = true;
      ta.hidden = false;
      if (hint) hint.textContent = t("read.editHint");
      if (focusEditor) ta.focus();
    }

    document.querySelectorAll("[data-read-mode]").forEach((b) => {
      const active = b.dataset.readMode === target;
      b.classList.toggle("is-active", active);
      b.setAttribute("aria-selected", active ? "true" : "false");
    });
    const modeSeg = document.querySelector(".mode-seg");
    if (modeSeg) Glide.seg(modeSeg, false);
    updateReaderTransportUI();
  }

  function speakFromTab(forcedWord) {
    const ta = $("read-textarea");
    const text = ta ? ta.value : "";
    if (!text.trim()) {
      post("speak", { text: "", startWord: 0, source: "tab" });
      return;
    }
    setReadMode("reader", false);
    const startWord = typeof forcedWord === "number"
      ? Math.max(0, forcedWord)
      : (readerSync && readerSync.getBookmark() >= 0 ? readerSync.getBookmark() : 0);
    post("speak", { text, startWord, source: "tab" });
  }

  function initReaderSync() {
    if (!window.KittenReaderSync || !$("read-stage")) return;
    readerSync = window.KittenReaderSync.createReaderSync({
      container: $("read-stage"),
      onWordClick: (wi) => {
        state.speaking = true;
        updateReaderTransportUI();
        speakFromTab(wi);
      },
      onRangeSelect: (startWi, endWi) => {
        state.speaking = false;
        post("setBookmark", { wordIndex: startWi, rangeEnd: endWi });
        updateReaderTransportUI();
      },
      onStateChange: (info) => {
        updateReaderTransportUI(info);
      }
    });
    const ta = $("read-textarea");
    if (ta) readerSync.setText(ta.value, true);
  }

  function resolvedMode() {
    if (state.appearance === "light" || state.appearance === "dark") return state.appearance;
    return state.systemDark ? "dark" : "light";
  }

  function setAttrIfChanged(el, attr, val) {
    if (el.getAttribute(attr) !== val) el.setAttribute(attr, val);
  }

  function applyTheme() {
    const root = document.documentElement;
    setAttrIfChanged(root, "data-theme", state.theme || "smokyFire");
    setAttrIfChanged(root, "data-mode", resolvedMode());
    setAttrIfChanged(root, "data-hairlines", state.hideHairlines ? "off" : "on");
    setAttrIfChanged(root, "data-font-size", state.readerFontSize || "md");
    if (root.lang !== state.uiLang) root.lang = state.uiLang;
  }

  let appliedUiLang = "";
  function applyTranslations(force = false) {
    if (!force && appliedUiLang === state.uiLang) return;
    appliedUiLang = state.uiLang;
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      el.textContent = t(key);
    });
    document.querySelectorAll("[data-i18n-aria]").forEach((el) => {
      const key = el.getAttribute("data-i18n-aria");
      const label = t(key);
      el.setAttribute("aria-label", label);
      if (el.tagName === "BUTTON") el.title = label;
    });
    const cloneName = $("input-clone-name");
    if (cloneName) cloneName.placeholder = t("models.namePlaceholder");
    const cloneTr = $("input-clone-transcript");
    if (cloneTr) cloneTr.placeholder = t("models.transcriptPlaceholder");
    const findInp = $("reader-find-input");
    if (findInp) findInp.placeholder = t("find.placeholder");
    const hint = $("reader-hint");
    if (hint) hint.textContent = readMode === "edit" ? t("read.editHint") : t("read.clickHint");
    const ta = $("read-textarea");
    if (ta && !state.docTitle && DEFAULT_READ_TEXT_SET.has(ta.value.trim())) {
      const nextDefault = DEFAULT_READ_TEXT[state.uiLang === "de" ? "de" : "en"];
      if (ta.value !== nextDefault) {
        ta.value = nextDefault;
        if (readerSync) readerSync.setText(ta.value, false);
      }
    }
    updateCharCount();
  }

  // Unified GPU-composited glide controller (Tab Bar, all Segmented Controls, and Speed Slider).
  // Single motion curve & duration from --motion-dur / --motion-ease in tokens.css, batched read->write (0 thrash).
  const Glide = (() => {
    let cachedDurMs = 0;

    function durationMs() {
      if (!cachedDurMs) {
        const raw = getComputedStyle(document.documentElement).getPropertyValue("--motion-dur").trim();
        const n = parseFloat(raw);
        cachedDurMs = Number.isFinite(n) && n > 0 ? (raw.endsWith("s") && !raw.endsWith("ms") ? n * 1000 : n) : 200;
      }
      return cachedDurMs;
    }

    function ensureSegIndicator(container) {
      let ind = container.querySelector(":scope > .seg-indicator");
      if (!ind) {
        ind = document.createElement("span");
        ind.className = "seg-indicator";
        ind.setAttribute("aria-hidden", "true");
        ["is-l", "is-m", "is-r"].forEach((cls) => {
          const piece = document.createElement("i");
          piece.className = `seg-piece ${cls}`;
          ind.appendChild(piece);
        });
        container.insertBefore(ind, container.firstChild);
      }
      return ind;
    }

    function measureTab(tabId, instant) {
      const btn = document.querySelector(`.tab-btn[data-tab="${tabId}"]`);
      const ind = $("tab-indicator");
      if (!btn || !ind) return null;
      const y = btn.offsetTop;
      const key = String(y);
      const snap = instant || !ind.dataset.glideReady;
      if (!snap && ind.dataset.glideKey === key) return null;
      return {
        el: ind,
        snap,
        key,
        apply: () => { ind.style.transform = `translate3d(0, ${y}px, 0)`; }
      };
    }

    function measureSeg(container, instant) {
      if (!container || container.clientWidth <= 0) return null;
      const active = container.querySelector("[aria-checked='true'], .is-active");
      if (!active) return null;
      const cr = container.getBoundingClientRect();
      const ar = active.getBoundingClientRect();
      const left = ar.left - cr.left - container.clientLeft;
      const width = ar.width;
      if (width <= 0) return null;
      const ind = ensureSegIndicator(container);
      const r = container.classList.contains("mode-seg") ? 6 : 7;
      const key = `${left.toFixed(2)}:${width.toFixed(2)}:${r}`;
      const snap = instant || !ind.dataset.glideReady;
      if (!snap && ind.dataset.glideKey === key) return null;
      const midW = Math.max(0, width - 2 * r);
      const [pL, pM, pR] = ind.children;
      return {
        el: ind,
        snap,
        key,
        apply: () => {
          pL.style.transform = `translate3d(${left.toFixed(2)}px, 0, 0)`;
          pM.style.transform = `translate3d(${(left + r).toFixed(2)}px, 0, 0) scaleX(${midW.toFixed(3)})`;
          pR.style.transform = `translate3d(${(left + width - r - 1).toFixed(2)}px, 0, 0)`;
          ind.classList.add("is-ready");
        }
      };
    }

    function measureRange(el, instant) {
      if (!el) return null;
      const wrap = el.closest(".studio-range");
      if (!wrap) return null;
      const min = parseFloat(el.min) || SPEED_MIN;
      const max = parseFloat(el.max) || SPEED_MAX;
      const val = clampSpeed(parseFloat(el.value));
      const ratio = Math.max(0, Math.min(1, (val - min) / (max - min)));
      const dragging = wrap.classList.contains("is-dragging");
      const w = (dragging && wrap.dataset.glideW) ? Number(wrap.dataset.glideW) : (wrap.clientWidth || 124);
      if (w > 0) wrap.dataset.glideW = String(w);
      const tx = ratio * Math.max(0, w - 16);
      const key = `${ratio.toFixed(4)}:${tx.toFixed(2)}`;
      const snap = (instant || !wrap.dataset.glideReady) && !dragging;
      if (!snap && wrap.dataset.glideKey === key) return null;
      return {
        el: wrap,
        snap,
        key,
        apply: () => {
          wrap.style.setProperty("--slider-ratio", ratio.toFixed(4));
          wrap.style.setProperty("--thumb-x", `${tx.toFixed(2)}px`);
        }
      };
    }

    function commit(ops) {
      const valid = ops.filter(Boolean);
      if (valid.length === 0) return;
      const snaps = valid.filter((o) => o.snap);
      snaps.forEach((o) => o.el.classList.add("is-instant"));
      valid.forEach((o) => {
        o.el.dataset.glideKey = o.key;
        o.el.dataset.glideReady = "1";
        o.apply();
      });
      if (snaps.length > 0) {
        void document.body.offsetWidth;
        snaps.forEach((o) => o.el.classList.remove("is-instant"));
      }
    }

    return {
      durationMs,
      tab: (tabId, instant = false) => commit([measureTab(tabId, instant)]),
      seg: (container, instant = false) => commit([measureSeg(container, instant)]),
      range: (el, instant = false) => commit([measureRange(el, instant)]),
      all: ({ instant = false, skipTab = false, exclude = null } = {}) => {
        const ops = [];
        if (!skipTab) ops.push(measureTab(activeTab, instant));
        document.querySelectorAll(".seg-group, .mode-seg").forEach((grp) => {
          if (exclude && grp === exclude) return;
          ops.push(measureSeg(grp, instant));
        });
        if (!isDraggingSpeed) ops.push(measureRange($("read-speed"), instant));
        commit(ops);
      }
    };
  })();

  let tabRefreshTimer = null;

  function switchTab(tabId, silent = false) {
    if (tabId === activeTab && !silent) return;
    setExportPopoverOpen(false, false);
    activeTab = tabId;
    document.querySelectorAll(".tab-btn").forEach((b) => {
      const active = b.dataset.tab === tabId;
      b.classList.toggle("is-active", active);
      b.setAttribute("aria-selected", active ? "true" : "false");
      b.setAttribute("tabindex", active ? "0" : "-1");
    });
    document.querySelectorAll(".tab-panel").forEach((p) => {
      const active = p.id === `panel-${tabId}`;
      p.hidden = !active;
      p.classList.toggle("is-active", active);
    });
    const scroller = document.querySelector(".content-scroll");
    if (scroller) scroller.scrollTop = 0;
    Glide.tab(tabId, silent);
    Glide.all({ instant: true, skipTab: true });
    if (tabRefreshTimer !== null) {
      clearTimeout(tabRefreshTimer);
      tabRefreshTimer = null;
    }
    if (!silent && (tabId === "models" || tabId === "about" || tabId === "settings")) {
      tabRefreshTimer = setTimeout(() => {
        tabRefreshTimer = null;
        if (activeTab === "models") post("refreshModels");
        else if (activeTab === "about" || activeTab === "settings") post("refreshEngineStatus");
      }, Glide.durationMs() + 20);
    }
  }

  function updateCharCount() {
    const ta = $("read-textarea");
    if (ta) $("read-char-count").textContent = `${ta.value.length} ${t("chars")}`;
  }

  function syncSpeedUI(val, instant = false) {
    const v = clampSpeed(val);
    const label = `${v.toFixed(1)}×`;
    const sl = $("read-speed");
    if (sl) {
      if (!isDraggingSpeed && sl.value !== String(v)) sl.value = String(v);
      Glide.range(sl, instant);
    }
    const valEl = $("read-speed-val");
    if (valEl && valEl.textContent !== label) valEl.textContent = label;
  }

  function populateLangSelect(sel) {
    if (!sel) return;
    sel.innerHTML = "";
    state.languages.forEach((item) => {
      const opt = document.createElement("option");
      opt.value = item.code;
      opt.textContent = state.uiLang === "en" ? item.en : item.de;
      if (item.code === state.speechLang) opt.selected = true;
      sel.appendChild(opt);
    });
  }

  let lastReadSelectsSig = "";
  function renderReadControls() {
    const sig = JSON.stringify([
      state.uiLang,
      state.selectedModelId,
      state.speechLang,
      state.selectedVoice,
      state.activeCloneId,
      state.models.map((m) => [m.id, m.name]),
      state.voices,
      state.clonedVoices.map((c) => [c.id, c.name]),
      state.languages.map((l) => l.code)
    ]);
    if (sig !== lastReadSelectsSig) {
      lastReadSelectsSig = sig;
      const mSel = $("read-model-select");
      mSel.innerHTML = "";
      state.models.forEach((m) => {
        const opt = document.createElement("option");
        opt.value = m.id;
        opt.textContent = m.name;
        if (m.id === state.selectedModelId) opt.selected = true;
        mSel.appendChild(opt);
      });

      populateLangSelect($("read-lang-select"));

      const vSel = $("read-voice-select");
      vSel.innerHTML = "";
      state.voices.forEach((v) => {
        const opt = document.createElement("option");
        opt.value = `v:${v}`;
        opt.textContent = v;
        if (!state.activeCloneId && v === state.selectedVoice) opt.selected = true;
        vSel.appendChild(opt);
      });
      if (state.clonedVoices.length > 0) {
        const grp = document.createElement("optgroup");
        grp.label = state.uiLang === "en" ? "Cloned Voices" : "Geklonte Stimmen";
        state.clonedVoices.forEach((c) => {
          const opt = document.createElement("option");
          opt.value = `c:${c.id}`;
          opt.textContent = `${c.name} (Custom)`;
          if (state.activeCloneId === c.id) opt.selected = true;
          grp.appendChild(opt);
        });
        vSel.appendChild(grp);
      }
    }

    renderDocBar();
    renderExportPopover();
    updateReaderTransportUI();
  }

  function renderDocBar() {
    const bar = $("reader-doc-bar");
    const sel = $("reader-chapter-select");
    if (!bar || !sel) return;
    const chs = Array.isArray(state.docChapters) ? state.docChapters : [];
    const sig = `${state.docTitle || ""}|${chs.length}|${chs[0] || ""}`;
    if (sig !== lastDocSig) {
      lastDocSig = sig;
      docBarDismissed = false;
    }
    const show = (chs.length >= 2 && !docBarDismissed);
    bar.hidden = !show;
    if (!show) return;
    sel.innerHTML = "";
    chs.forEach((title, idx) => {
      const opt = document.createElement("option");
      opt.value = String(idx);
      opt.textContent = `${idx + 1}/${chs.length} · ${title}`;
      if (idx === Number(state.docChapterIdx || 0)) opt.selected = true;
      sel.appendChild(opt);
    });
  }

  function updateExportEstimate() {
    const lbl = $("export-est-label");
    if (!lbl) return;
    const ta = $("read-textarea");
    const txt = ta ? ta.value.trim() : "";
    const words = txt ? txt.split(/\s+/).length : 0;
    const spd = clampSpeed(state.speed);
    // ~2.55 spoken words/sec at 1.0x -> scaled by speed
    const estSec = Math.max(1, Math.round(words / (2.55 * spd)));
    const sr = (state.selectedModelId === "Supertone/supertonic-3") ? 44100 : 24000;
    const fmt = state.exportFormat || "m4a";
    let bytes = estSec * 16000; // M4A 128 kbps
    if (fmt === "wav16") bytes = estSec * sr * 2;
    else if (fmt === "wav24") bytes = estSec * sr * 3;
    const mb = bytes / (1024 * 1024);
    const sep = state.uiLang === "en" ? "." : ",";
    const sizeStr = mb >= 10 ? `~${Math.round(mb)} MB` : `~${Math.max(0.1, mb).toFixed(1).replace(".", sep)} MB`;
    lbl.textContent = `${sizeStr} · ~${formatDurationMMSS(estSec)}`;
  }

  function renderExportPopover() {
    const fmt = state.exportFormat || "m4a";
    document.querySelectorAll("[data-export-fmt]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.exportFmt === fmt ? "true" : "false");
    });
    const lufs = $("toggle-export-lufs");
    if (lufs) lufs.checked = (state.exportLufs !== false);
    updateExportEstimate();
  }

  function setExportPopoverOpen(open, restoreFocus = true) {
    const pop = $("export-popover");
    const btn = $("btn-export-audio");
    if (!pop || !btn) return;
    const want = !!open && !btn.disabled;
    if (pop.hidden === !want) return;
    pop.hidden = !want;
    btn.setAttribute("aria-expanded", want ? "true" : "false");
    if (want) {
      renderExportPopover();
      const seg = $("export-fmt-picker");
      if (seg) Glide.seg(seg, true);
      const confirmBtn = $("btn-export-confirm");
      if (confirmBtn) confirmBtn.focus();
    } else if (restoreFocus) {
      btn.focus();
    }
  }

  function setFindOpen(open, restoreFocus = true) {
    const bar = $("reader-find-bar");
    const inp = $("reader-find-input");
    if (!bar || !inp) return;
    if (open) {
      if (activeTab !== "read") switchTab("read");
      if (readMode !== "reader") setReadMode("reader", false);
      bar.hidden = false;
      inp.focus();
      inp.select();
      runReaderFind();
    } else if (!bar.hidden) {
      bar.hidden = true;
      if (readerSync) readerSync.clearSearch();
      if ($("reader-find-count")) $("reader-find-count").textContent = "0/0";
      if (restoreFocus && $("read-stage")) $("read-stage").focus();
    }
  }

  function updateFindCountUI(info) {
    const el = $("reader-find-count");
    if (!el) return;
    const cnt = info ? info.count : 0;
    const cur = (info && cnt > 0) ? (info.activeIndex + 1) : 0;
    el.textContent = `${cur}/${cnt}`;
  }

  function runReaderFind() {
    const inp = $("reader-find-input");
    if (!inp || !readerSync) return;
    updateFindCountUI(readerSync.setSearchQuery(inp.value));
  }

  function stepReaderFind(delta) {
    if (!readerSync) return;
    updateFindCountUI(readerSync.stepSearch(delta));
  }

  const SVG_NS = "http://www.w3.org/2000/svg";
  const SVG_DEFS = {
    download: { size: 15, sw: 2, shapes: [["path", { d: "M12 3v12" }], ["polyline", { points: "7 10 12 15 17 10" }], ["path", { d: "M5 21h14" }]] },
    trash: { size: 15, sw: 1.9, shapes: [["polyline", { points: "3 6 5 6 21 6" }], ["path", { d: "M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6" }], ["path", { d: "M10 11v6" }], ["path", { d: "M14 11v6" }], ["path", { d: "M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2" }]] },
    check: { size: 15, sw: 2.2, shapes: [["polyline", { points: "20 6 9 17 4 12" }]] },
    select: { size: 15, sw: 1.9, shapes: [["circle", { cx: "12", cy: "12", r: "8" }], ["polyline", { points: "9 12 11 14 15 10" }]] },
    play: { size: 14, filled: true, shapes: [["polygon", { points: "7 4 20 12 7 20 7 4" }]] },
    close: { size: 15, sw: 2, shapes: [["line", { x1: "18", y1: "6", x2: "6", y2: "18" }], ["line", { x1: "6", y1: "6", x2: "18", y2: "18" }]] }
  };

  function createSvgIcon(icon) {
    const def = SVG_DEFS[icon];
    if (!def) return null;
    const svg = document.createElementNS(SVG_NS, "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("width", String(def.size));
    svg.setAttribute("height", String(def.size));
    svg.setAttribute("aria-hidden", "true");
    if (def.filled) {
      svg.setAttribute("fill", "currentColor");
    } else {
      svg.setAttribute("fill", "none");
      svg.setAttribute("stroke", "currentColor");
      svg.setAttribute("stroke-width", String(def.sw || 2));
      svg.setAttribute("stroke-linecap", "round");
      svg.setAttribute("stroke-linejoin", "round");
    }
    def.shapes.forEach(([tag, attrs]) => {
      const el = document.createElementNS(SVG_NS, tag);
      Object.entries(attrs).forEach(([k, v]) => el.setAttribute(k, v));
      svg.appendChild(el);
    });
    return svg;
  }

  function makeIconBtn({ icon, label, cls = "", disabled = false, onClick }) {
    const b = document.createElement("button");
    b.type = "button";
    b.className = ("icon-btn " + cls).trim();
    const svg = createSvgIcon(icon);
    if (svg) b.appendChild(svg);
    b.title = label;
    b.setAttribute("aria-label", label);
    b.disabled = !!disabled;
    if (onClick) b.onclick = onClick;
    return b;
  }

  function formatDurationMMSS(sec) {
    const s = Math.max(0, Math.round(Number(sec) || 0));
    const mm = String(Math.floor(s / 60)).padStart(2, "0");
    const ss = String(s % 60).padStart(2, "0");
    return `${mm}:${ss}`;
  }

  function updateRecorderMeterUI(info) {
    const live = !!(info && info.recording);
    const timerEl = $("rec-timer");
    if (timerEl) {
      const el = formatDurationMMSS(info ? info.elapsedSec : 0);
      const mx = formatDurationMMSS(info ? info.maxSec : 30);
      timerEl.textContent = `${el} / ${mx}`;
    }
    const bars = document.querySelectorAll("#rec-meter .rec-bar");
    const lvl = live ? Math.max(0.08, Math.min(1, Number(info.level) || 0.1)) : 0.18;
    const weights = [0.42, 0.68, 0.85, 0.96, 1.0, 0.94, 0.84, 0.72, 0.56, 0.38];
    const tSec = Number(info && info.elapsedSec) || 0;
    bars.forEach((bar, i) => {
      const ripple = live ? (0.78 + 0.22 * Math.sin(tSec * 14 + i * 0.9)) : 1;
      const sy = live ? Math.max(0.18, Math.min(1, lvl * weights[i % weights.length] * ripple)) : 0.18;
      bar.style.transform = `scaleY(${sy.toFixed(2)})`;
    });
  }

  function renderRecorderUI() {
    const recording = !!state.isRecording;
    const hasSample = !recording && !!state.pendingAudioPath;
    const micBtn = $("btn-record-mic");
    if (micBtn) {
      micBtn.classList.toggle("is-recording", recording);
      const lbl = recording ? t("models.recStop") : t("models.recStart");
      micBtn.title = lbl;
      micBtn.setAttribute("aria-label", lbl);
      $("icon-mic-start").classList.toggle("is-hidden", recording);
      $("icon-mic-stop").classList.toggle("is-hidden", !recording);
    }

    const pickBtn = $("btn-pick-audio");
    if (pickBtn) pickBtn.disabled = recording;

    const q = state.pendingAudioQuality || null;
    const isInvalid = !!(hasSample && q && q.state === "invalid");

    const capsule = $("rec-capsule");
    if (capsule) {
      capsule.classList.toggle("is-recording", recording);
      capsule.classList.toggle("is-ready", hasSample && !isInvalid);
      capsule.classList.toggle("is-invalid", isInvalid);
    }
    $("rec-placeholder").hidden = recording || hasSample;
    $("rec-live-wrap").hidden = !recording;
    $("rec-ready-wrap").hidden = !hasSample;

    const dot = $("sample-quality-dot");
    if (dot) {
      if (hasSample && q && q.state) {
        dot.hidden = false;
        dot.className = "sample-dot" + (q.state === "warn" ? " is-warn" : (q.state === "invalid" ? " is-invalid" : ""));
        const reason = state.uiLang === "en" ? (q.reasonEN || "") : (q.reasonDE || "");
        dot.setAttribute("aria-label", reason || q.state);
        dot.title = reason || q.state;
      } else {
        dot.hidden = true;
        dot.className = "sample-dot";
        dot.removeAttribute("aria-label");
        dot.title = "";
      }
    }

    if (hasSample) {
      const durStr = state.pendingAudioDuration > 0 ? ` · ${formatDurationMMSS(state.pendingAudioDuration)}` : "";
      const baseName = state.pendingAudioIsRecorded
        ? t("models.recordedLabel")
        : String(state.pendingAudioPath).split("/").pop();
      $("clone-audio-label").textContent = `${baseName}${durStr}`;

      const playing = !!state.pendingAudioPlaying;
      const pvBtn = $("btn-preview-sample");
      const pvLbl = playing ? t("models.stopSample") : t("models.previewSample");
      pvBtn.title = pvLbl;
      pvBtn.setAttribute("aria-label", pvLbl);
      $("icon-sample-play").classList.toggle("is-hidden", playing);
      $("icon-sample-stop").classList.toggle("is-hidden", !playing);
    }

    const micSetBtn = $("btn-open-mic-settings");
    if (micSetBtn) micSetBtn.hidden = !state.micDenied;

    const saveBtn = $("btn-save-clone");
    if (saveBtn) saveBtn.disabled = recording || !hasSample || isInvalid;
  }

  function formatCompactMB(mb) {
    const n = Number(mb) || 0;
    if (n <= 0) return "";
    const sep = state.uiLang === "en" ? "." : ",";
    if (n >= 1000) return `~${(n / 1024).toFixed(1).replace(".", sep)} GB`;
    return `~${Math.round(n)} MB`;
  }

  function formatDownloadProgressText(prog) {
    if (!prog) return t("models.downloading");
    const done = Number(prog.doneBytes) || 0;
    const total = Number(prog.totalBytes) || 0;
    const bps = Number(prog.bps) || 0;
    const pct = Math.max(0, Math.min(100, Number(prog.pct) || 0));
    if (total <= 0 || done <= 0) return t("models.downloading");
    const fmt = (b) => {
      const mb = b / (1024 * 1024);
      return mb >= 1000 ? `${(mb / 1024).toFixed(1)} GB` : `${Math.round(mb)} MB`;
    };
    const parts = [`${pct} %`, `${fmt(done)} / ${fmt(total)}`];
    if (bps >= 1024 * 256) parts.push(`${(bps / (1024 * 1024)).toFixed(1)} MB/s`);
    return parts.join(" · ");
  }

  let lastModelsSig = "";
  function renderModels() {
    const list = $("models-list");
    const clist = $("clones-list");
    const cacheRow = $("models-cache-row");
    const cacheLabel = $("models-cache-label");
    const dlId = state.downloadingModelId || "";

    // In-place fast path during an active download: preserves smooth GPU scaleX transition and Cancel button focus.
    if (
      state.hydrated &&
      dlId &&
      list.dataset.dlId === dlId &&
      list.dataset.uiLang === state.uiLang &&
      list.childElementCount === state.models.length
    ) {
      const activeRow = list.querySelector(`.model-row[data-dl-id="${CSS.escape(dlId)}"]`);
      if (activeRow) {
        const prog = state.downloadProgress || null;
        const pct = prog ? Math.max(0, Math.min(100, Number(prog.pct) || 0)) : 0;
        const dlText = activeRow.querySelector(".model-dl-text");
        if (dlText) dlText.textContent = formatDownloadProgressText(prog);
        const track = activeRow.querySelector(".model-dl-track");
        if (track) {
          track.setAttribute("aria-valuenow", String(pct));
          let fill = track.querySelector(".model-dl-fill");
          if (pct > 0) {
            if (!fill) {
              track.textContent = "";
              fill = document.createElement("div");
              fill.className = "model-dl-fill";
              fill.style.setProperty("--dl-ratio", "0");
              track.appendChild(fill);
              void fill.offsetWidth;
            }
            fill.style.setProperty("--dl-ratio", (pct / 100).toFixed(4));
          }
        }
        renderRecorderUI();
        return;
      }
    }

    const estimates = (state.engine && state.engine.hardware && state.engine.hardware.modelEstimates) || {};
    const sig = JSON.stringify([
      !!state.hydrated,
      state.uiLang,
      !!state.busy,
      !!state.speaking,
      dlId,
      state.cacheTotalBytes,
      state.cacheTotalLabel,
      state.activeCloneId,
      state.models,
      state.clonedVoices,
      estimates
    ]);
    if (sig === lastModelsSig) {
      renderRecorderUI();
      return;
    }
    lastModelsSig = sig;

    list.innerHTML = "";
    list.dataset.dlId = dlId;
    list.dataset.uiLang = state.uiLang;
    if (clist) clist.innerHTML = "";
    if (!state.hydrated) {
      if (cacheRow) cacheRow.hidden = true;
      for (let i = 0; i < 5; i++) {
        const row = document.createElement("div");
        row.className = "model-row";
        row.setAttribute("aria-hidden", "true");
        const info = document.createElement("div");
        info.className = "model-skel-info";
        const l1 = document.createElement("div");
        l1.className = "skel-line w-60";
        const l2 = document.createElement("div");
        l2.className = "skel-line w-40";
        info.append(l1, l2);
        const actions = document.createElement("div");
        actions.className = "model-actions";
        if (i > 0) {
          const b1 = document.createElement("div");
          b1.className = "skel-line skel-box";
          actions.appendChild(b1);
        }
        const b2 = document.createElement("div");
        b2.className = "skel-line skel-box";
        actions.appendChild(b2);
        row.append(info, actions);
        list.appendChild(row);
      }
      renderRecorderUI();
      return;
    }

    if (cacheRow && cacheLabel) {
      const hasCache = Number(state.cacheTotalBytes) > 0 && !!state.cacheTotalLabel;
      cacheRow.hidden = !hasCache;
      if (hasCache) cacheLabel.textContent = `${t("models.cachePrefix")} ${state.cacheTotalLabel}`;
    }

    const sep = state.uiLang === "en" ? "." : ",";

    state.models.forEach((m) => {
      const isDownloading = dlId === m.id;
      const row = document.createElement("div");
      row.className = "model-row" + (m.active ? " is-active" : "");
      row.dataset.modelId = m.id;
      if (isDownloading) row.dataset.dlId = m.id;

      const info = document.createElement("div");
      info.className = "model-info";
      const dlSizeHint = (!m.bundled && !m.cached && Number(m.downloadMB) > 0) ? ` (${formatCompactMB(m.downloadMB)})` : "";
      const statusText = isDownloading
        ? t("models.downloading")
        : (m.bundled
            ? (m.sizeLabel ? `${t("status.bundled")} (${m.sizeLabel})` : t("status.bundled"))
            : (m.cached
                ? (m.sizeLabel ? `${t("status.installed")} (${m.sizeLabel})` : t("status.installed"))
                : `${t("status.notInstalled")}${dlSizeHint}`));
      const title = document.createElement("div");
      title.className = "model-title";
      title.textContent = `${m.name} · ${statusText}`;
      info.appendChild(title);

      if (isDownloading) {
        const prog = state.downloadProgress || null;
        const pct = prog ? Math.max(0, Math.min(100, Number(prog.pct) || 0)) : 0;
        const dlText = document.createElement("div");
        dlText.className = "model-dl-text";
        dlText.textContent = formatDownloadProgressText(prog);
        const track = document.createElement("div");
        track.className = "model-dl-track";
        track.setAttribute("role", "progressbar");
        track.setAttribute("aria-valuemin", "0");
        track.setAttribute("aria-valuemax", "100");
        track.setAttribute("aria-valuenow", String(pct));
        if (pct > 0) {
          const fill = document.createElement("div");
          fill.className = "model-dl-fill";
          fill.style.setProperty("--dl-ratio", (pct / 100).toFixed(4));
          track.appendChild(fill);
        } else {
          const sk = document.createElement("div");
          sk.className = "skel-line";
          sk.setAttribute("aria-hidden", "true");
          track.appendChild(sk);
        }
        info.append(dlText, track);
      } else {
        const sub = document.createElement("div");
        sub.className = "model-sub";
        const baseSub = state.uiLang === "en" ? m.subEN : m.subDE;
        const est = estimates[m.id] || null;
        if (est && est.ramMB) {
          const ttfaSec = (Number(est.ttfaMs || 400) / 1000).toFixed(1).replace(".", sep);
          const ramStr = `${formatCompactMB(est.ramMB)} RAM`;
          const metricStr = `~${ttfaSec} s ${t("models.startUnit")} · ${ramStr}`;
          if (est.fit === "tight") {
            const warnSpan = document.createElement("span");
            warnSpan.className = "warn-prefix";
            warnSpan.textContent = `${t("models.tight8gb")} · `;
            const rest = `${ramStr} · ${baseSub}`;
            sub.append(warnSpan, document.createTextNode(rest));
            sub.title = `${t("models.tight8gb")} · ${metricStr} · ${baseSub}`;
          } else {
            const fullText = `${baseSub} · ${metricStr}`;
            sub.textContent = fullText;
            sub.title = fullText;
          }
        } else {
          sub.textContent = baseSub;
          sub.title = baseSub;
        }
        info.appendChild(sub);
      }

      const actions = document.createElement("div");
      actions.className = "model-actions";

      if (!m.builtin && !isDownloading) {
        actions.appendChild(makeIconBtn({
          icon: "close",
          label: t("models.removeCustom"),
          cls: "is-danger-hover",
          disabled: !!state.busy,
          onClick: () => post("deleteCustomModel", { id: m.id })
        }));
      }

      if (m.isHF && !m.bundled) {
        if (isDownloading) {
          actions.appendChild(makeIconBtn({
            icon: "close",
            label: t("models.cancelDownload"),
            cls: "is-danger-hover",
            disabled: false,
            onClick: () => post("cancelDownload")
          }));
        } else if (m.cached) {
          actions.appendChild(makeIconBtn({
            icon: "trash",
            label: `${t("btn.uninstall")} (${m.short})`,
            cls: "is-danger-hover",
            disabled: !!state.busy,
            onClick: () => post("uninstallModel", { id: m.id })
          }));
        } else {
          actions.appendChild(makeIconBtn({
            icon: "download",
            label: `${t("btn.install")} (${m.short})`,
            disabled: !!state.busy,
            onClick: () => post("downloadModel", { id: m.id })
          }));
        }
      }

      actions.appendChild(makeIconBtn({
        icon: m.active ? "check" : "select",
        label: m.active ? `${t("btn.active")}: ${m.name}` : `${t("btn.select")}: ${m.name}`,
        cls: m.active ? "is-accent is-active-check" : "",
        disabled: !!m.active,
        onClick: () => post("selectModel", { id: m.id })
      }));

      row.append(info, actions);
      list.appendChild(row);
    });

    state.clonedVoices.forEach((c) => {
      const active = c.id === state.activeCloneId;
      const row = document.createElement("div");
      row.className = "model-row" + (active ? " is-active" : "");
      row.dataset.cloneId = c.id;

      const info = document.createElement("div");
      info.className = "model-info";
      const title = document.createElement("div");
      title.className = "model-title";
      title.textContent = c.name;
      const sub = document.createElement("div");
      sub.className = "model-sub";
      const durStr = c.durationSec > 0 ? ` (${formatDurationMMSS(c.durationSec)})` : "";
      const fLabel = c.isRecorded ? `${t("models.recordedLabel")}${durStr}` : (c.fileName || c.audioPath);
      const cloneSub = c.missing
        ? `${t("models.fileMissing")} · ${fLabel}`
        : (c.refCached ? `${t("models.instantReady")} · ${fLabel}` : fLabel);
      sub.textContent = cloneSub;
      sub.title = cloneSub;
      info.append(title, sub);

      const actions = document.createElement("div");
      actions.className = "model-actions";
      actions.append(
        makeIconBtn({
          icon: "play",
          label: c.missing ? `${t("models.fileMissing")}: ${c.name}` : `${t("btn.test")}: ${c.name}`,
          disabled: !!c.missing || !!state.busy,
          onClick: () => post("testClone", { id: c.id })
        }),
        makeIconBtn({
          icon: "trash",
          label: `${t("models.deleteClone")}: ${c.name}`,
          cls: "is-danger-hover",
          disabled: !!state.busy || !!state.speaking,
          onClick: () => post("deleteClone", { id: c.id })
        }),
        makeIconBtn({
          icon: active ? "check" : "select",
          label: active ? `${t("btn.active")}: ${c.name}` : `${t("btn.use")}: ${c.name}`,
          cls: active ? "is-accent" : "",
          onClick: () => post("toggleClone", { id: c.id })
        })
      );

      row.append(info, actions);
      clist.appendChild(row);
    });

    renderRecorderUI();
  }

  function renderSettings() {
    document.querySelectorAll("[data-theme-choice]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.themeChoice === state.theme ? "true" : "false");
    });
    document.querySelectorAll("[data-mode-choice]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.modeChoice === state.appearance ? "true" : "false");
    });
    document.querySelectorAll("[data-uilang]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.uilang === state.uiLang ? "true" : "false");
    });
    document.querySelectorAll("[data-sentence-pause]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.sentencePause === (state.sentencePause || "natural") ? "true" : "false");
    });
    const qualPicker = $("model-quality-picker");
    const qualHint = $("model-quality-hint");
    const qualOpts = Array.isArray(state.modelQualityOptions) && state.modelQualityOptions.length > 0
      ? state.modelQualityOptions
      : [{ id: "standard", labelDE: "Standard", labelEN: "Standard", detailDE: "", detailEN: "" }];
    const activeQual = qualOpts.some((o) => o.id === state.modelQuality) ? state.modelQuality : qualOpts[0].id;
    if (qualHint) {
      const hTxt = state.uiLang === "en" ? (state.modelQualityHintEN || "") : (state.modelQualityHintDE || "");
      qualHint.textContent = hTxt || t("settings.modelQualityHint");
    }
    if (qualPicker) {
      const isEn = state.uiLang === "en";
      const qSig = `${state.uiLang}|${qualOpts.map((o) => `${o.id}:${isEn ? o.labelEN : o.labelDE}`).join(",")}`;
      const rebuilt = qualPicker.dataset.qualSig !== qSig;
      if (rebuilt) {
        qualPicker.dataset.qualSig = qSig;
        qualPicker.querySelectorAll(".seg-btn").forEach((el) => el.remove());
        const ind = qualPicker.querySelector(":scope > .seg-indicator");
        if (ind) delete ind.dataset.glideReady;
        qualOpts.forEach((opt) => {
          const btn = document.createElement("button");
          btn.type = "button";
          btn.className = "seg-btn";
          btn.dataset.modelQuality = opt.id;
          btn.setAttribute("role", "radio");
          btn.setAttribute("aria-checked", opt.id === activeQual ? "true" : "false");
          const lbl = isEn ? (opt.labelEN || opt.id) : (opt.labelDE || opt.id);
          const det = isEn ? (opt.detailEN || "") : (opt.detailDE || "");
          btn.textContent = lbl;
          if (det) btn.title = det;
          if (qualOpts.length <= 1) {
            btn.setAttribute("aria-disabled", "true");
          }
          btn.addEventListener("click", () => {
            if (qualOpts.length <= 1 || state.modelQuality === opt.id) return;
            state.modelQuality = opt.id;
            qualPicker.querySelectorAll(".seg-btn").forEach((b) => {
              b.setAttribute("aria-checked", b.dataset.modelQuality === opt.id ? "true" : "false");
            });
            Glide.seg(qualPicker, false);
            post("setPref", { key: "modelQuality", value: opt.id });
          });
          qualPicker.appendChild(btn);
        });
        Glide.seg(qualPicker, true);
      } else {
        qualPicker.querySelectorAll(".seg-btn").forEach((b) => {
          b.setAttribute("aria-checked", b.dataset.modelQuality === activeQual ? "true" : "false");
        });
        Glide.seg(qualPicker, false);
      }
    }
    document.querySelectorAll("[data-idle-ttl]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.idleTtl === (state.idleTtlMode || "auto") ? "true" : "false");
    });
    const eng = state.engine || {};
    const hw = eng.hardware || {};
    const ttlHint = $("idle-ttl-hint");
    if (ttlHint) {
      if (hw.chip && hw.ramGB && hw.idleTtlS) {
        ttlHint.textContent = state.uiLang === "en"
          ? `Frees model RAM after inactivity (Auto: ${hw.idleTtlS} s for ${hw.chip} · ${hw.ramGB} GB).`
          : `Gibt Modell-RAM nach Inaktivität frei (Auto: ${hw.idleTtlS} s für ${hw.chip} · ${hw.ramGB} GB).`;
      } else {
        ttlHint.textContent = t("settings.idleTtlHint");
      }
    }
    const freeMemBtn = $("btn-free-memory");
    if (freeMemBtn) {
      freeMemBtn.disabled = !!state.busy || !!state.speaking || (eng.workerActive === false);
    }
    document.querySelectorAll("[data-overlay-vis]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.overlayVis === state.overlayVisibility ? "true" : "false");
    });
    document.querySelectorAll("[data-pos]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.pos === state.overlayPos ? "true" : "false");
    });
    document.querySelectorAll("[data-overlay-mode]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.overlayMode === state.overlayMode ? "true" : "false");
    });
    document.querySelectorAll("[data-overlay-end]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.overlayEnd === state.overlayAfterEnd ? "true" : "false");
    });
    const settingsLangEl = $("settings-speech-lang");
    if (settingsLangEl) {
      const lSig = `${state.uiLang}|${state.speechLang}|${state.languages.map((l) => l.code).join(",")}`;
      if (settingsLangEl.dataset.langSig !== lSig) {
        settingsLangEl.dataset.langSig = lSig;
        populateLangSelect(settingsLangEl);
      }
    }
    if ($("toggle-hide-hairlines")) $("toggle-hide-hairlines").checked = !!state.hideHairlines;
    if ($("toggle-model-normalize")) $("toggle-model-normalize").checked = !!state.modelNormalize;
    if ($("toggle-auto-update-about")) $("toggle-auto-update-about").checked = !!state.autoUpdateCheck;

    const sc = state.shortcuts || {};
    const togLbl = sc.toggleLabel || "⌥⇧↩";
    const prepLbl = sc.prepareLabel || "⌥⇧V";
    const axOk = !!sc.accessibilityGranted;
    const scHint = $("settings-shortcut-hint");
    if (scHint) {
      const base = state.uiLang === "en"
        ? `${togLbl} Speak · ${prepLbl} Overlay · ⌘O Import · ⌘F Find`
        : `${togLbl} Vorlesen · ${prepLbl} Overlay · ⌘O Import · ⌘F Suche`;
      scHint.textContent = axOk ? `${base} · ${t("shortcuts.directTag")}` : base;
    }
    const clipBtn = $("btn-clipboard");
    if (clipBtn) {
      clipBtn.title = state.uiLang === "en"
        ? `Read clipboard immediately (load silently: ${prepLbl})`
        : `Zwischenablage direkt vorlesen (still laden: ${prepLbl})`;
    }
    if ($("guide-kbd-toggle")) $("guide-kbd-toggle").textContent = togLbl;
    if ($("guide-kbd-prepare")) $("guide-kbd-prepare").textContent = prepLbl;
    syncShortcutsModalUI();
  }

  function renderAbout() {
    const u = state.update || {};
    const v = state.versions || {};

    const appVer = `v${v.app || "0.0.11"}`;
    const bundledRt = !!u.bundledRuntime;
    const appAvail = !!u.appUpdateAvailable;
    const engAvail = !bundledRt && !!u.updateAvailable;
    const anyAvail = appAvail || engAvail;
    $("about-app-version").textContent = appVer;
    const appUpdEl = $("about-app-update-status");
    if (appUpdEl) {
      if (!u.appRepoConfigured) {
        appUpdEl.textContent = `${appVer} · ${t("about.noGithubRepo")}`;
      } else if (appAvail && u.appLatestVersion) {
        appUpdEl.textContent = `${appVer} → v${u.appLatestVersion} ${t("about.appUpdateAvailable")}`;
      } else if (!u.lastChecked) {
        appUpdEl.textContent = `${appVer} · ${t("about.statusUnchecked")}`;
      } else {
        appUpdEl.textContent = `${appVer} · ${t("about.appCurrent")}`;
      }
      appUpdEl.title = appUpdEl.textContent;
    }
    $("about-engine-current").textContent = `kittenml ${u.currentVersion || v.kittenml || "0.9.8"}`;
    if ($("about-engine-latest-row")) $("about-engine-latest-row").hidden = bundledRt;
    if ($("update-skel-row-4")) $("update-skel-row-4").hidden = bundledRt;
    $("about-engine-latest").textContent = u.latestVersion ? `kittenml ${u.latestVersion}` : "-";
    $("about-last-checked").textContent = u.lastChecked || (state.uiLang === "en" ? "Not yet checked" : "Noch nicht geprüft");
    $("about-python-ver").textContent = `Python ${v.python || "3.12"} · ${t("about.onnxBase")}`;
    $("about-rust-ver").textContent = v.rust || "kitten-read 0.0.11 (arm64)";
    const eng = state.engine || {};
    const hw = eng.hardware || {};
    const probingEng = !!state.engineProbing || !state.hydrated;

    const hwSkel = $("about-hw-skel");
    const hwEl = $("about-hw-profile");
    if (hwSkel) hwSkel.hidden = !probingEng;
    if (hwEl) {
      hwEl.hidden = probingEng;
      if (hw.chip) {
        const coreInfo = (hw.pCores && hw.eCores != null) ? `${hw.pCores}P/${hw.eCores}E` : `${hw.totalCores || 8}C`;
        const ttlEff = eng.idleTtlS != null ? eng.idleTtlS : (hw.idleTtlS || 120);
        hwEl.textContent = `${hw.chip} · ${hw.ramGB || 16} GB (${coreInfo}) · TTL ${ttlEff} s`;
      } else {
        hwEl.textContent = "Apple Silicon · Auto";
      }
    }

    const workerSkel = $("about-worker-skel");
    const audioEl = $("about-audio-worker");
    if (workerSkel) workerSkel.hidden = !probingEng;
    if (audioEl) {
      audioEl.hidden = probingEng;
      if (eng.workerActive) {
        const wm = String(eng.workerModel || "");
        const shortWm = wm.includes("nano") ? "Nano" : (wm.includes("mini") ? "Mini" : (wm.includes("supertonic") ? "Supertonic 3" : (wm.includes("kitten-tts-2") ? "Ternary" : (wm.split("/").pop() || "Model"))));
        audioEl.textContent = `AVAudioEngine · ${t("about.workerActive")} (${shortWm})`;
      } else {
        audioEl.textContent = `AVAudioEngine · ${t("about.workerIdle")}`;
      }
    }
    $("update-summary-text").textContent = state.autoUpdateCheck ? t("about.updateIdle") : t("about.updatePaused");

    const loading = !!(u.checking || u.installing);
    $("update-skeleton").hidden = !loading;
    $("update-details").hidden = loading;

    const badge = $("update-state-badge");
    badge.className = "state-badge";
    if (u.installing) {
      badge.textContent = t("about.statusInstalling");
      badge.classList.add("has-update");
    } else if (u.checking) {
      badge.textContent = t("about.statusChecking");
      badge.classList.add("is-neutral");
    } else if (u.installError) {
      badge.textContent = t("about.statusInstallError");
      badge.classList.add("is-error");
    } else if (u.error) {
      badge.textContent = t("about.statusError");
      badge.classList.add("is-error");
    } else if (anyAvail) {
      badge.textContent = t("about.statusAvailable");
      badge.classList.add("has-update");
    } else if (!u.lastChecked) {
      badge.textContent = t("about.statusUnchecked");
      badge.classList.add("is-neutral");
    } else {
      badge.textContent = t("about.statusCurrent");
    }

    $("sidebar-update-dot").hidden = !anyAvail;
    $("btn-check-updates").disabled = loading;
    const appInstallBtn = $("btn-install-app-update");
    if (appInstallBtn) {
      appInstallBtn.hidden = !appAvail;
      appInstallBtn.disabled = loading;
    }
    const installBtn = $("btn-install-update");
    installBtn.hidden = !engAvail || appAvail;
    installBtn.disabled = loading;

    const fb = $("update-feedback");
    const errText = u.installError || u.error;
    if (errText) {
      fb.textContent = errText;
      fb.className = "feedback-line is-error";
    } else {
      fb.textContent = u.message || "";
      fb.className = "feedback-line";
    }
  }

  function renderStatus() {
    const activeModel = state.models.find((m) => m.active);
    const activeClone = state.clonedVoices.find((c) => c.id === state.activeCloneId);
    const modelNameEl = $("sidebar-model-name");
    const modelSkelEl = $("sidebar-model-skel");
    if (modelNameEl) {
      modelNameEl.hidden = !state.hydrated;
      modelNameEl.textContent = activeClone
        ? `Custom · ${activeClone.name}`
        : (activeModel ? activeModel.short : "Nano");
    }
    if (modelSkelEl) modelSkelEl.hidden = !!state.hydrated;

    const dotClass = "status-dot" + (state.error ? " is-error" : (state.busy || state.speaking ? " is-busy" : ""));
    $("sidebar-status-dot").className = dotClass;
    $("footer-status-dot").className = dotClass;
    $("footer-status-text").textContent = state.statusText || "";
  }

  function renderAll(instantIndicators = false) {
    applyTheme();
    applyTranslations();
    renderReadControls();
    renderModels();
    renderSettings();
    renderAbout();
    renderStatus();
    if (!isDraggingSpeed) {
      const v = clampSpeed(state.speed);
      const sl = $("read-speed");
      if (sl && sl.value !== String(v)) sl.value = String(v);
      const valEl = $("read-speed-val");
      const lbl = `${v.toFixed(1)}×`;
      if (valEl && valEl.textContent !== lbl) valEl.textContent = lbl;
    }
    requestAnimationFrame(() => Glide.all({ instant: instantIndicators }));
  }

  // Native Bridge receiver
  window.__kittenState = (incoming) => {
    const wasHydrated = state.hydrated;
    const heldSpeed = isDraggingSpeed ? state.speed : null;
    state = { ...state, ...incoming, hydrated: true };
    state.speed = clampSpeed(heldSpeed !== null ? heldSpeed : state.speed);
    renderAll(!wasHydrated);
  };

  window.__kittenChunk = (ev) => {
    if (!ev || !readerSync) return;
    if (ev.status === "speaking" || ev.status === "preparing") {
      state.speaking = true;
      if (readMode !== "reader") setReadMode("reader", false);
    } else if (ev.status === "stopped" || ev.status === "idle") {
      state.speaking = false;
    }
    readerSync.applyChunk(ev);
    updateReaderTransportUI();
  };

  window.__kittenSetReadText = (text) => {
    const ta = $("read-textarea");
    if (!ta) return;
    ta.value = String(text || "");
    updateCharCount();
    if (readerSync) readerSync.setText(ta.value, true);
    setReadMode("reader", false);
  };

  window.__kittenSwitchTab = (tabId) => {
    const guideModal = $("guide-modal");
    if (guideModal && !guideModal.hidden) return;
    const shortcutsModal = $("shortcuts-modal");
    if (shortcutsModal && !shortcutsModal.hidden) return;
    if (["read", "models", "settings", "about"].includes(tabId)) {
      switchTab(tabId);
    }
  };

  window.__kittenRecMeter = (info) => {
    state.isRecording = !!(info && info.recording);
    renderRecorderUI();
    updateRecorderMeterUI(info);
  };

  let guideReturnFocus = null;
  function setGuideOpen(open) {
    const modal = $("guide-modal");
    if (!modal) return;
    if (open) {
      if (modal.hidden) guideReturnFocus = document.activeElement;
      modal.hidden = false;
      post("guideState", { open: true });
      const body = $("guide-modal-body");
      if (body) body.scrollTop = 0;
      const closeBtn = $("btn-close-guide");
      if (closeBtn) closeBtn.focus();
    } else if (!modal.hidden) {
      modal.hidden = true;
      post("guideState", { open: false });
      if (guideReturnFocus && typeof guideReturnFocus.focus === "function" && document.contains(guideReturnFocus)) {
        guideReturnFocus.focus();
      }
      guideReturnFocus = null;
    }
  }

  window.__kittenOpenGuide = (open = true) => setGuideOpen(!!open);

  // Physical KeyboardEvent.code -> macOS Carbon virtual keyCode (layout-independent hardware mapping)
  const CODE_TO_CARBON = {
    KeyA: 0, KeyS: 1, KeyD: 2, KeyF: 3, KeyH: 4, KeyG: 5, KeyZ: 6, KeyX: 7, KeyC: 8, KeyV: 9,
    KeyB: 11, KeyQ: 12, KeyW: 13, KeyE: 14, KeyR: 15, KeyY: 16, KeyT: 17,
    Digit1: 18, Digit2: 19, Digit3: 20, Digit4: 21, Digit6: 22, Digit5: 23, Equal: 24,
    Digit9: 25, Digit7: 26, Minus: 27, Digit8: 28, Digit0: 29, BracketRight: 30, KeyO: 31,
    KeyU: 32, BracketLeft: 33, KeyI: 34, KeyP: 35, Enter: 36, KeyL: 37, KeyJ: 38, Quote: 39,
    KeyK: 40, Semicolon: 41, Backslash: 42, Comma: 43, Slash: 44, KeyN: 45, KeyM: 46,
    Period: 47, Tab: 48, Space: 49, Backquote: 50, Backspace: 51, Delete: 117, NumpadEnter: 76,
    ArrowLeft: 123, ArrowRight: 124, ArrowDown: 125, ArrowUp: 126,
    F1: 122, F2: 120, F3: 99, F4: 118, F5: 96, F6: 97, F7: 98, F8: 100, F9: 101, F10: 109, F11: 103, F12: 111
  };
  const SPECIAL_KEY_GLYPHS = {
    Enter: "↩", NumpadEnter: "⌤", Space: "␣", Tab: "⇥", Backspace: "⌫", Delete: "⌦",
    ArrowLeft: "←", ArrowRight: "→", ArrowDown: "↓", ArrowUp: "↑"
  };

  let shortcutDraft = null;
  let recordingSlot = null; // "toggle" | "prepare" | null
  let shortcutsReturnFocus = null;
  let axPollTimer = null;

  function formatDraftLabel(code, mods, keyLabel) {
    let s = "";
    if (mods.ctrl) s += "⌃";
    if (mods.opt) s += "⌥";
    if (mods.shift) s += "⇧";
    if (mods.cmd) s += "⌘";
    return s + (keyLabel || `#${code}`);
  }

  function syncShortcutsModalUI() {
    const modal = $("shortcuts-modal");
    if (!modal || modal.hidden) return;
    const sc = state.shortcuts || {};
    const draft = shortcutDraft || {
      toggleCode: typeof sc.toggleCode === "number" ? sc.toggleCode : 36,
      toggleMods: sc.toggleMods || { cmd: false, opt: true, shift: true, ctrl: false },
      toggleLabel: sc.toggleLabel || "⌥⇧↩",
      prepareCode: typeof sc.prepareCode === "number" ? sc.prepareCode : 9,
      prepareMods: sc.prepareMods || { cmd: false, opt: true, shift: true, ctrl: false },
      prepareLabel: sc.prepareLabel || "⌥⇧V"
    };
    const tBtn = $("btn-rec-toggle");
    if (tBtn) {
      const rec = recordingSlot === "toggle";
      tBtn.classList.toggle("is-recording", rec);
      tBtn.textContent = rec ? t("shortcuts.pressKeys") : draft.toggleLabel;
    }
    const pBtn = $("btn-rec-prepare");
    if (pBtn) {
      const rec = recordingSlot === "prepare";
      pBtn.classList.toggle("is-recording", rec);
      pBtn.textContent = rec ? t("shortcuts.pressKeys") : draft.prepareLabel;
    }
    const axOk = !!sc.accessibilityGranted;
    const badge = $("shortcuts-ax-badge");
    if (badge) {
      badge.textContent = axOk ? t("shortcuts.axActive") : t("shortcuts.axNeeded");
      badge.className = axOk ? "state-badge" : "state-badge is-neutral";
    }
    const axDesc = $("shortcuts-ax-desc");
    if (axDesc) {
      axDesc.textContent = axOk ? t("shortcuts.axDescGranted") : t("shortcuts.axDesc");
    }
    const axBtn = $("btn-grant-accessibility");
    if (axBtn) {
      axBtn.textContent = axOk ? t("shortcuts.axReview") : t("shortcuts.axButton");
      axBtn.className = axOk ? "ghost-btn" : "secondary-btn";
    }
  }

  function stopAxPolling() {
    if (axPollTimer !== null) {
      clearInterval(axPollTimer);
      axPollTimer = null;
    }
  }

  function stopShortcutRecording() {
    if (!recordingSlot) return;
    recordingSlot = null;
    post("setShortcutRecording", { active: false });
    syncShortcutsModalUI();
  }

  window.__kittenShortcutsSaved = (ok, shouldClose) => {
    if (ok && shouldClose) {
      setShortcutsModalOpen(false);
    }
  };

  function setShortcutsModalOpen(open) {
    const modal = $("shortcuts-modal");
    if (!modal) return;
    if (open) {
      setGuideOpen(false);
      if (modal.hidden) shortcutsReturnFocus = document.activeElement;
      const sc = state.shortcuts || {};
      shortcutDraft = {
        toggleCode: typeof sc.toggleCode === "number" ? sc.toggleCode : 36,
        toggleMods: { ...(sc.toggleMods || { cmd: false, opt: true, shift: true, ctrl: false }) },
        toggleLabel: sc.toggleLabel || "⌥⇧↩",
        prepareCode: typeof sc.prepareCode === "number" ? sc.prepareCode : 9,
        prepareMods: { ...(sc.prepareMods || { cmd: false, opt: true, shift: true, ctrl: false }) },
        prepareLabel: sc.prepareLabel || "⌥⇧V"
      };
      recordingSlot = null;
      window.__kittenFeedback("shortcuts-feedback", "", false);
      modal.hidden = false;
      post("guideState", { open: true });
      post("checkAccessibility", { force: true });
      stopAxPolling();
      axPollTimer = setInterval(() => post("checkAccessibility"), 1000);
      syncShortcutsModalUI();
      const confirmBtn = $("btn-shortcuts-confirm");
      if (confirmBtn) confirmBtn.focus();
    } else if (!modal.hidden) {
      stopAxPolling();
      stopShortcutRecording();
      shortcutDraft = null;
      modal.hidden = true;
      post("guideState", { open: false });
      if (shortcutsReturnFocus && typeof shortcutsReturnFocus.focus === "function" && document.contains(shortcutsReturnFocus)) {
        shortcutsReturnFocus.focus();
      }
      shortcutsReturnFocus = null;
    }
  }

  function requestExportAudio() {
    if (activeTab !== "read") switchTab("read");
    const pop = $("export-popover");
    setExportPopoverOpen(pop ? pop.hidden : true);
  }
  window.__kittenRequestExport = requestExportAudio;
  window.__kittenOpenFind = () => setFindOpen(true);
  window.__kittenSpeakFromTab = () => {
    if (activeTab !== "read") switchTab("read");
    speakFromTab();
  };
  window.__kittenSpeakFromWord = (wi) => {
    if (activeTab !== "read") switchTab("read");
    if (typeof wi === "number" && wi >= 0) {
      if (readerSync) readerSync.setBookmark(wi, wi);
      state.speaking = true;
      updateReaderTransportUI();
      speakFromTab(wi);
    }
  };
  window.__kittenSetBookmark = (wi) => {
    if (typeof wi !== "number" || wi < 0) return;
    if (readerSync) readerSync.setBookmark(wi, wi);
    state.speaking = false;
    post("setBookmark", { wordIndex: wi, rangeEnd: wi });
    updateReaderTransportUI();
  };
  window.__kittenClearReaderText = () => {
    state.speaking = false;
    const ta = $("read-textarea");
    if (ta) ta.value = "";
    updateCharCount();
    if (readerSync) readerSync.setText("", true);
    setReadMode("edit", true);
    post("clearBookmark");
  };

  function stepFontSize(delta) {
    let next = "md";
    if (delta !== 0) {
      const idx = Math.max(0, FONT_SIZES.indexOf(state.readerFontSize || "md"));
      next = FONT_SIZES[Math.max(0, Math.min(FONT_SIZES.length - 1, idx + delta))];
    }
    if (next === state.readerFontSize) return;
    state.readerFontSize = next;
    applyTheme();
    updateReaderTransportUI();
    post("setPref", { key: "readerFontSize", value: next });
  }
  window.__kittenStepFontSize = stepFontSize;

  function stopFromTab() {
    if (!state.speaking) return;
    const wi = readerSync ? readerSync.getCurrentWord() : -1;
    state.speaking = false;
    if (readerSync) readerSync.applyChunk({ status: "stopped", wordStart: wi, seq: -1, localOptimistic: true });
    updateReaderTransportUI();
    post("stop", { wordIndex: wi });
  }

  function togglePlayPauseFromTab() {
    if (state.speaking) stopFromTab();
    else speakFromTab();
  }

  function jumpSentenceInTab(dir) {
    if (!readerSync || activeTab !== "read" || readMode !== "reader") return;
    const wi = readerSync.getAdjacentSentenceWord(dir);
    if (wi < 0) return;
    if (state.speaking) {
      speakFromTab(wi);
    } else {
      readerSync.setBookmark(wi, wi);
      post("setBookmark", { wordIndex: wi, rangeEnd: wi });
      updateReaderTransportUI();
    }
  }

  let snapSavedModels = null;
  let snapSavedClones = null;
  window.__kittenSnap = (opts = {}) => {
    if (!snapSavedModels && state.models.length > 0) snapSavedModels = state.models.map((m) => ({ ...m }));
    if (!snapSavedClones && state.clonedVoices.length > 0) snapSavedClones = state.clonedVoices.map((c) => ({ ...c }));
    if (opts.theme) state.theme = opts.theme;
    if (opts.mode) state.appearance = opts.mode;
    if (opts.uiLang) {
      state.uiLang = opts.uiLang;
      state.speechLang = opts.uiLang === "de" ? "de" : "en";
      state.voices = opts.uiLang === "de"
        ? ["Paul", "Anna", "Mia", "Lukas"]
        : ["Eleanor", "Martha", "Serena", "Iris", "Grace", "Edith", "Otis", "Vincent", "Max", "Danny"];
      state.selectedVoice = state.voices[0];
      state.selectedModelId = "KittenML/kitten-tts-2-nano";
      state.activeCloneId = "";
      state.speed = 1.1;
    }
    if (typeof opts.speed === "number") state.speed = opts.speed;
    state.hideHairlines = !!opts.hideHairlines;
    const tab = opts.tab || "read";
    const isSpeaking = !!(tab === "read" && opts.chunk && (opts.chunk.status === "snapshot" || opts.chunk.status === "speaking"));
    state.hydrated = opts.skeleton ? false : true;
    state.warmingUp = !!opts.warmingUp;
    state.engineProbing = !!opts.engineProbing;
    state.speaking = isSpeaking;
    state.busy = !!(opts.skeleton || opts.warmingUp || opts.updateLoading);
    state.models = opts.skeleton ? [] : (snapSavedModels ? snapSavedModels.map((m) => ({ ...m })) : state.models);
    state.clonedVoices = opts.skeleton ? [] : (snapSavedClones ? snapSavedClones.map((c) => ({ ...c })) : state.clonedVoices);
    if (opts.updateLoading) {
      state.update = { ...state.update, checking: true, installing: false };
    } else {
      state.update = { ...state.update, checking: false, installing: false, lastChecked: state.update.lastChecked || "25.11.2026" };
    }
    const activeClone = state.clonedVoices.find((c) => c.id === state.activeCloneId);
    const activeModel = state.models.find((m) => m.active);
    const disp = activeClone ? `Custom · ${activeClone.name}` : (activeModel ? activeModel.name : "KittenML/kitten-tts-2-nano");
    if (opts.skeleton) {
      state.statusText = state.uiLang === "en" ? "Loading local models…" : "Lädt lokale Modelle…";
    } else if (isSpeaking) {
      state.statusText = state.uiLang === "en" ? `Speaking (${disp})…` : `Spricht (${disp})…`;
    } else {
      state.statusText = state.uiLang === "en" ? `Ready · ${disp}` : `Bereit · ${disp}`;
    }
    switchTab(tab, true);
    renderAll(true);
    Glide.all({ instant: true });
    if (tab === "read" && opts.chunk && readerSync) {
      setReadMode("reader", false);
      readerSync.applyChunk(opts.chunk);
      updateReaderTransportUI();
    }
    setGuideOpen(!!opts.openGuide);
  };

  window.__kittenClearInputs = (ids) => {
    if (!Array.isArray(ids)) return;
    ids.forEach((id) => {
      const el = $(id);
      if (el) el.value = "";
    });
  };

  window.__kittenFeedback = (target, text, isError) => {
    const el = $(target);
    if (!el) return;
    el.textContent = text || "";
    const isErr = (isError === true || isError === "error");
    const isWarn = (isError === "warn");
    el.className = "feedback-line" + (isErr ? " is-error" : (isWarn ? " is-warn" : ""));
  };

  function setReaderDropHover(on) {
    const box = $("reader-box");
    const ov = $("reader-drop-overlay");
    if (box) box.classList.toggle("is-drop-target", !!on);
    if (ov) ov.hidden = !on;
  }
  window.__kittenDropHover = setReaderDropHover;

  const readerBox = $("reader-box");
  if (readerBox) {
    readerBox.addEventListener("dragover", (e) => {
      const types = Array.from((e.dataTransfer && e.dataTransfer.types) || []);
      if (types.includes("text/plain") || types.includes("text/uri-list") || types.includes("text/html")) {
        e.preventDefault();
        e.dataTransfer.dropEffect = "copy";
        setReaderDropHover(true);
      }
    });
    readerBox.addEventListener("dragleave", (e) => {
      if (!readerBox.contains(e.relatedTarget)) setReaderDropHover(false);
    });
    readerBox.addEventListener("drop", (e) => {
      setReaderDropHover(false);
      if (!e.dataTransfer) return;
      const uri = (e.dataTransfer.getData("text/uri-list") || "").split("\n").find((l) => /^https?:\/\//i.test(l.trim())) || "";
      const txt = uri.trim() || e.dataTransfer.getData("text/plain") || "";
      const htmlStr = uri ? "" : (e.dataTransfer.getData("text/html") || "");
      if (txt.trim()) {
        e.preventDefault();
        post("dropText", { text: txt, html: htmlStr });
      }
    });
  }

  // Event bindings
  document.querySelectorAll(".tab-btn").forEach((btn) => {
    btn.addEventListener("click", () => switchTab(btn.dataset.tab));
  });

  // Keyboard shortcuts: Esc closes modal, Focus trap in modal, Cmd+1..4 tabs, Cmd+Enter speak, Cmd+. stop
  window.addEventListener("keydown", (e) => {
    const shortcutsModal = $("shortcuts-modal");
    if (shortcutsModal && !shortcutsModal.hidden) {
      if (recordingSlot) {
        e.preventDefault();
        e.stopPropagation();
        if (e.key === "Escape") {
          stopShortcutRecording();
          return;
        }
        if (["Shift", "Alt", "Meta", "Control"].includes(e.key)) return;
        const carbonCode = CODE_TO_CARBON[e.code];
        if (typeof carbonCode !== "number") return;
        const mods = { cmd: !!e.metaKey, opt: !!e.altKey, shift: !!e.shiftKey, ctrl: !!e.ctrlKey };
        if (!mods.cmd && !mods.opt && !mods.ctrl) {
          window.__kittenFeedback("shortcuts-feedback", t("shortcuts.needMod"), true);
          return;
        }
        let keyLbl = SPECIAL_KEY_GLYPHS[e.code];
        if (!keyLbl) {
          if (/^F\d+$/.test(e.code)) keyLbl = e.code;
          else if (/^Digit\d$/.test(e.code)) keyLbl = e.code.slice(5);
          else if (/^Key[A-Z]$/.test(e.code)) {
            const rawK = String(e.key || "");
            keyLbl = (/^[a-zA-ZäöüÄÖÜß]$/.test(rawK)) ? rawK.toUpperCase() : e.code.slice(3);
          } else {
            keyLbl = String(e.key || e.code).toUpperCase().slice(0, 3);
          }
        }
        const label = formatDraftLabel(carbonCode, mods, keyLbl);
        if (recordingSlot === "toggle") {
          shortcutDraft.toggleCode = carbonCode;
          shortcutDraft.toggleMods = mods;
          shortcutDraft.toggleLabel = label;
        } else {
          shortcutDraft.prepareCode = carbonCode;
          shortcutDraft.prepareMods = mods;
          shortcutDraft.prepareLabel = label;
        }
        window.__kittenFeedback("shortcuts-feedback", "", false);
        stopShortcutRecording();
        return;
      }
      if (e.key === "Escape") {
        e.preventDefault();
        setShortcutsModalOpen(false);
        return;
      }
      return;
    }
    const guideModal = $("guide-modal");
    if (guideModal && !guideModal.hidden) {
      if (e.key === "Escape") {
        e.preventDefault();
        setGuideOpen(false);
        return;
      }
      if (e.key === "Tab") {
        const focusables = Array.from(guideModal.querySelectorAll("button:not(:disabled), [tabindex='0']"));
        if (focusables.length > 0) {
          const first = focusables[0];
          const last = focusables[focusables.length - 1];
          if (!guideModal.contains(document.activeElement) || !focusables.includes(document.activeElement)) {
            e.preventDefault();
            (e.shiftKey ? last : first).focus();
          } else if (e.shiftKey && document.activeElement === first) {
            e.preventDefault();
            last.focus();
          } else if (!e.shiftKey && document.activeElement === last) {
            e.preventDefault();
            first.focus();
          }
        }
        return;
      }
      return;
    }
    const exportPop = $("export-popover");
    if (exportPop && !exportPop.hidden && e.key === "Escape") {
      e.preventDefault();
      setExportPopoverOpen(false, true);
      return;
    }
    const findBar = $("reader-find-bar");
    if (findBar && !findBar.hidden && e.key === "Escape") {
      e.preventDefault();
      setFindOpen(false, true);
      return;
    }
    if (e.metaKey && !e.altKey && !e.ctrlKey) {
      const map = { "1": "read", "2": "models", "3": "settings", "4": "about" };
      if (map[e.key]) {
        e.preventDefault();
        switchTab(map[e.key]);
        return;
      }
      if (e.key.toLowerCase() === "f" && !e.shiftKey) {
        e.preventDefault();
        setFindOpen(true);
        return;
      }
      if (e.key.toLowerCase() === "o" && !e.shiftKey) {
        e.preventDefault();
        post("importDocument");
        return;
      }
      if (e.key === "Enter" && activeTab === "read") {
        e.preventDefault();
        if (state.speaking) {
          stopFromTab();
        } else {
          const matchWi = (findBar && !findBar.hidden && readerSync) ? readerSync.getActiveMatchWord() : -1;
          speakFromTab(matchWi >= 0 ? matchWi : undefined);
        }
        return;
      }
      if (e.key === ".") {
        if (!state.speaking) return;
        e.preventDefault();
        stopFromTab();
        return;
      }
      if (e.key.toLowerCase() === "e" && !e.shiftKey) {
        e.preventDefault();
        requestExportAudio();
        return;
      }
      if (e.key === "+" || e.key === "=") {
        e.preventDefault();
        stepFontSize(1);
        return;
      }
      if (e.key === "-") {
        e.preventDefault();
        stepFontSize(-1);
        return;
      }
      if (e.key === "0") {
        e.preventDefault();
        stepFontSize(0);
        return;
      }
      if (e.key.toLowerCase() === "v" && !e.shiftKey && activeTab === "read" && readMode === "reader") {
        const tag = (document.activeElement && document.activeElement.tagName || "").toLowerCase();
        if (tag !== "input" && tag !== "textarea") {
          e.preventDefault();
          post("pasteClipboardIntoTab");
          return;
        }
      }
    }
    // Keyboard sentence navigation (← / →) & Space Play/Pause in Reader mode
    if (!e.metaKey && !e.ctrlKey && !e.altKey && activeTab === "read" && readMode === "reader") {
      const ae = document.activeElement;
      const tag = (ae && ae.tagName || "").toLowerCase();
      const inFormControl = (tag === "input" || tag === "textarea" || tag === "select" || (ae && ae.closest && ae.closest("[role='radiogroup']")));
      if (!inFormControl) {
        if (e.key === "ArrowLeft") {
          e.preventDefault();
          jumpSentenceInTab(-1);
          return;
        }
        if (e.key === "ArrowRight") {
          e.preventDefault();
          jumpSentenceInTab(1);
          return;
        }
        if (e.key === " " && tag !== "button") {
          e.preventDefault();
          togglePlayPauseFromTab();
          return;
        }
      }
    }
  });

  // Fallback paste listener: Reader mode accepts text/URL/HTML; Edit mode only auto-fetches URL when field was empty.
  window.addEventListener("paste", (e) => {
    const guideModal = $("guide-modal");
    if (guideModal && !guideModal.hidden) return;
    const shortcutsModal = $("shortcuts-modal");
    if (shortcutsModal && !shortcutsModal.hidden) return;
    if (activeTab !== "read") return;
    const ae = document.activeElement;
    const tag = (ae && ae.tagName || "").toLowerCase();
    const pasted = (e.clipboardData && e.clipboardData.getData("text/plain")) || "";
    const pastedHtml = (e.clipboardData && e.clipboardData.getData("text/html")) || "";
    if (!pasted.trim()) return;
    if (ae === $("read-textarea")) {
      // UX rule: only auto-fetch a single URL in Edit mode when the editor was empty beforehand.
      if (!$("read-textarea").value.trim() && /^https?:\/\/\S+$/i.test(pasted.trim())) {
        e.preventDefault();
        post("dropText", { text: pasted.trim(), html: "" });
      }
      return;
    }
    if (tag === "input" || tag === "textarea") return;
    if (readMode !== "reader") return;
    e.preventDefault();
    post("dropText", { text: pasted, html: pastedHtml });
  });

  const tabbar = document.querySelector(".tabbar");
  tabbar.addEventListener("keydown", (e) => {
    const tabs = Array.from(document.querySelectorAll(".tab-btn"));
    const idx = tabs.indexOf(document.activeElement);
    if (idx < 0) return;
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      const next = tabs[(idx + (e.key === "ArrowDown" ? 1 : tabs.length - 1)) % tabs.length];
      next.focus();
      switchTab(next.dataset.tab);
    }
  });

  document.querySelectorAll("[data-read-mode]").forEach((b) => {
    b.addEventListener("click", () => {
      const target = b.dataset.readMode;
      if (target === "edit" && state.speaking) {
        const wi = readerSync ? readerSync.getCurrentWord() : -1;
        state.speaking = false;
        if (readerSync) readerSync.applyChunk({ status: "stopped", wordStart: wi, seq: -1, localOptimistic: true });
        post("stop", { wordIndex: wi });
      }
      setReadMode(target, target === "edit");
    });
  });

  $("read-textarea").addEventListener("input", () => {
    updateCharCount();
    const empty = !$("read-textarea").value.trim();
    if (state.speaking) {
      state.speaking = false;
      post("clearBookmark");
    } else if (empty || (readerSync && readerSync.getBookmark() >= 0)) {
      post("clearBookmark");
    }
    if (readerSync) readerSync.setText($("read-textarea").value, true);
  });
  $("btn-clear-text").addEventListener("click", () => {
    state.speaking = false;
    $("read-textarea").value = "";
    updateCharCount();
    if (readerSync) readerSync.setText("", true);
    setReadMode("edit", true);
    post("clearBookmark");
  });
  $("btn-play-pause").addEventListener("click", togglePlayPauseFromTab);
  $("btn-reset-pos").addEventListener("click", () => {
    if (readerSync) readerSync.setBookmark(-1);
    post("clearBookmark");
    updateReaderTransportUI();
  });
  $("btn-clipboard").addEventListener("click", () => post("speakClipboard", { fromTab: true }));
  if ($("btn-preview-voice")) $("btn-preview-voice").addEventListener("click", () => post("previewVoice"));
  if ($("btn-import-doc")) $("btn-import-doc").addEventListener("click", () => post("importDocument"));
  if ($("btn-export-audio")) $("btn-export-audio").addEventListener("click", requestExportAudio);
  if ($("btn-export-confirm")) {
    $("btn-export-confirm").addEventListener("click", () => {
      const ta = $("read-textarea");
      setExportPopoverOpen(false, false);
      post("exportAudio", { text: ta ? ta.value : "", format: state.exportFormat || "m4a", lufs: state.exportLufs !== false });
    });
  }
  document.querySelectorAll("[data-export-fmt]").forEach((b) => {
    b.addEventListener("click", () => {
      state.exportFormat = b.dataset.exportFmt;
      renderExportPopover();
      Glide.seg($("export-fmt-picker"), false);
      post("setPref", { key: "exportFormat", value: state.exportFormat });
    });
  });
  if ($("toggle-export-lufs")) {
    $("toggle-export-lufs").addEventListener("change", (e) => {
      state.exportLufs = !!e.target.checked;
      post("setPref", { key: "exportLufs", value: state.exportLufs });
    });
  }
  document.addEventListener("mousedown", (e) => {
    const pop = $("export-popover");
    const anchor = pop && pop.closest(".export-anchor");
    if (pop && !pop.hidden && anchor && !anchor.contains(e.target)) {
      setExportPopoverOpen(false, false);
    }
  });
  if ($("reader-chapter-select")) {
    $("reader-chapter-select").addEventListener("change", (e) => {
      post("selectChapter", { index: Number(e.target.value) || 0 });
    });
  }
  if ($("btn-hide-doc-bar")) {
    $("btn-hide-doc-bar").addEventListener("click", () => {
      docBarDismissed = true;
      renderDocBar();
    });
  }
  if ($("reader-find-input")) {
    $("reader-find-input").addEventListener("input", runReaderFind);
    $("reader-find-input").addEventListener("keydown", (e) => {
      if (e.key === "Enter" && !e.metaKey) {
        e.preventDefault();
        stepReaderFind(e.shiftKey ? -1 : 1);
      }
    });
  }
  if ($("btn-find-prev")) $("btn-find-prev").addEventListener("click", () => stepReaderFind(-1));
  if ($("btn-find-next")) $("btn-find-next").addEventListener("click", () => stepReaderFind(1));
  if ($("btn-find-close")) $("btn-find-close").addEventListener("click", () => setFindOpen(false, true));
  if ($("btn-font-dec")) $("btn-font-dec").addEventListener("click", () => stepFontSize(-1));
  if ($("btn-font-inc")) $("btn-font-inc").addEventListener("click", () => stepFontSize(1));

  $("read-model-select").addEventListener("change", (e) => post("selectModel", { id: e.target.value }));
  $("read-lang-select").addEventListener("change", (e) => post("setPref", { key: "speechLang", value: e.target.value }));
  $("read-voice-select").addEventListener("change", (e) => {
    const val = e.target.value;
    if (val.startsWith("c:")) post("selectClone", { id: val.slice(2) });
    else if (val.startsWith("v:")) post("selectVoice", { voice: val.slice(2) });
  });
  const onSpeedInput = (e) => {
    const v = clampSpeed(parseFloat(e.target.value));
    state.speed = v;
    syncSpeedUI(v);
  };
  const onSpeedCommit = (e) => {
    const v = clampSpeed(parseFloat(e.target.value));
    state.speed = v;
    syncSpeedUI(v);
    post("setPref", { key: "speed", value: v, currentWord: readerSync ? readerSync.getCurrentWord() : -1 });
  };
  const readSpeedEl = $("read-speed");
  if (readSpeedEl) {
    const wrap = readSpeedEl.closest(".studio-range");
    let downX = null;
    readSpeedEl.addEventListener("pointerdown", (e) => {
      downX = e.clientX;
      isDraggingSpeed = true;
    });
    readSpeedEl.addEventListener("pointermove", (e) => {
      if (downX !== null && Math.abs(e.clientX - downX) > 2 && wrap) {
        wrap.classList.add("is-dragging");
      }
    });
    const endDrag = () => {
      downX = null;
      isDraggingSpeed = false;
      if (wrap) wrap.classList.remove("is-dragging");
    };
    readSpeedEl.addEventListener("pointerup", endDrag);
    readSpeedEl.addEventListener("pointercancel", endDrag);
    readSpeedEl.addEventListener("lostpointercapture", endDrag);
    window.addEventListener("pointerup", endDrag);
    window.addEventListener("blur", endDrag);
    readSpeedEl.addEventListener("dblclick", () => {
      state.speed = 1.1;
      syncSpeedUI(1.1);
      post("setPref", { key: "speed", value: 1.1, currentWord: readerSync ? readerSync.getCurrentWord() : -1 });
    });
    readSpeedEl.addEventListener("input", onSpeedInput);
    readSpeedEl.addEventListener("change", onSpeedCommit);
  }
  if ($("settings-speech-lang")) {
    $("settings-speech-lang").addEventListener("change", (e) => {
      state.speechLang = e.target.value;
      post("setPref", { key: "speechLang", value: state.speechLang });
    });
  }

  if ($("btn-open-cache")) $("btn-open-cache").addEventListener("click", () => post("openModelsCache"));
  $("btn-import-folder").addEventListener("click", () => post("importLocalFolder"));
  const submitHFRepo = () => {
    const inp = $("input-hf-repo");
    const repo = inp.value.trim();
    if (!repo) {
      window.__kittenFeedback("import-feedback", t("models.hfEmptyHint"), true);
      inp.focus();
      return;
    }
    post("addHFModel", { repo });
  };
  $("btn-add-hf").addEventListener("click", submitHFRepo);
  $("input-hf-repo").addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); submitHFRepo(); }
  });

  $("btn-record-mic").addEventListener("click", () => post("toggleMicRecording"));
  $("btn-pick-audio").addEventListener("click", () => post("pickCloneAudio"));
  $("btn-preview-sample").addEventListener("click", () => post("togglePreviewPendingAudio"));
  $("btn-discard-sample").addEventListener("click", () => post("discardPendingAudio"));
  $("btn-open-mic-settings").addEventListener("click", () => post("openMicSettings"));

  const submitClone = () => {
    const name = $("input-clone-name").value.trim();
    const transcript = $("input-clone-transcript").value.trim();
    post("saveClone", { name, transcript });
  };
  $("btn-save-clone").addEventListener("click", submitClone);
  $("input-clone-name").addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); submitClone(); }
  });
  $("input-clone-transcript").addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); submitClone(); }
  });

  function bindChoiceGroup(selector, dataKey, stateKey, prefKey, afterFn) {
    document.querySelectorAll(selector).forEach((b) => {
      b.addEventListener("click", () => {
        state[stateKey] = b.dataset[dataKey];
        if (afterFn) afterFn();
        post("setPref", { key: prefKey, value: state[stateKey] });
      });
    });
  }

  bindChoiceGroup("[data-theme-choice]", "themeChoice", "theme", "theme", () => { applyTheme(); renderSettings(); });
  bindChoiceGroup("[data-mode-choice]", "modeChoice", "appearance", "appearance", () => { applyTheme(); renderSettings(); Glide.seg($("mode-picker"), false); });
  bindChoiceGroup("[data-uilang]", "uilang", "uiLang", "uiLang", () => {
    const prevLang = document.documentElement.lang;
    applyTheme();
    applyTranslations();
    renderReadControls();
    renderModels();
    renderSettings();
    renderAbout();
    renderStatus();
    if (prevLang !== state.uiLang) {
      Glide.all({ instant: true, skipTab: true, exclude: $("uilang-picker") });
    }
    Glide.seg($("uilang-picker"), false);
  });
  bindChoiceGroup("[data-sentence-pause]", "sentencePause", "sentencePause", "sentencePause", () => { renderSettings(); Glide.seg($("sentence-pause-picker"), false); });
  bindChoiceGroup("[data-idle-ttl]", "idleTtl", "idleTtlMode", "idleTtlMode", () => { renderSettings(); Glide.seg($("idle-ttl-picker"), false); });
  if ($("btn-free-memory")) $("btn-free-memory").addEventListener("click", () => post("freeMemoryNow"));
  bindChoiceGroup("[data-overlay-vis]", "overlayVis", "overlayVisibility", "overlayVisibility", () => { renderSettings(); Glide.seg($("overlay-vis-picker"), false); });
  bindChoiceGroup("[data-pos]", "pos", "overlayPos", "overlayPos", () => { renderSettings(); Glide.seg($("overlay-pos-picker"), false); });
  bindChoiceGroup("[data-overlay-mode]", "overlayMode", "overlayMode", "overlayMode", () => { renderSettings(); Glide.seg($("overlay-mode-picker"), false); });
  bindChoiceGroup("[data-overlay-end]", "overlayEnd", "overlayAfterEnd", "overlayAfterEnd", () => { renderSettings(); Glide.seg($("overlay-end-picker"), false); });

  // Keyboard ArrowLeft/ArrowRight navigation across all ARIA radiogroups
  document.querySelectorAll("[role='radiogroup']").forEach((grp) => {
    grp.addEventListener("keydown", (e) => {
      if (e.key !== "ArrowRight" && e.key !== "ArrowLeft") return;
      const items = Array.from(grp.querySelectorAll("[role='radio']"));
      const idx = items.indexOf(document.activeElement);
      if (idx < 0 || items.length < 2) return;
      e.preventDefault();
      const next = items[(idx + (e.key === "ArrowRight" ? 1 : items.length - 1)) % items.length];
      next.focus();
      next.click();
    });
  });

  if ($("toggle-hide-hairlines")) {
    $("toggle-hide-hairlines").addEventListener("change", (e) => {
      state.hideHairlines = !!e.target.checked;
      applyTheme();
      post("setPref", { key: "hideHairlines", value: state.hideHairlines });
    });
  }

  if ($("toggle-model-normalize")) {
    $("toggle-model-normalize").addEventListener("change", (e) => {
      state.modelNormalize = !!e.target.checked;
      post("setPref", { key: "modelNormalize", value: state.modelNormalize });
    });
  }

  const onAutoUpdateToggle = (checked) => {
    state.autoUpdateCheck = checked;
    if ($("toggle-auto-update-about")) $("toggle-auto-update-about").checked = checked;
    renderAbout();
    post("setPref", { key: "autoUpdateCheck", value: checked });
  };
  if ($("toggle-auto-update-about")) {
    $("toggle-auto-update-about").addEventListener("change", (e) => onAutoUpdateToggle(e.target.checked));
  }

  $("btn-preview-overlay").addEventListener("click", () => post("previewOverlay"));
  $("btn-open-kb").addEventListener("click", () => setShortcutsModalOpen(true));
  $("btn-open-guide").addEventListener("click", () => setGuideOpen(true));
  if ($("btn-reset-settings")) $("btn-reset-settings").addEventListener("click", () => post("resetSettings"));
  $("btn-close-guide").addEventListener("click", () => setGuideOpen(false));
  $("btn-guide-done").addEventListener("click", () => setGuideOpen(false));
  $("btn-guide-open-kb").addEventListener("click", () => setShortcutsModalOpen(true));
  if ($("btn-close-shortcuts")) $("btn-close-shortcuts").addEventListener("click", () => setShortcutsModalOpen(false));
  if ($("btn-rec-toggle")) {
    $("btn-rec-toggle").addEventListener("click", () => {
      if (recordingSlot === "toggle") { stopShortcutRecording(); return; }
      recordingSlot = "toggle";
      post("setShortcutRecording", { active: true });
      syncShortcutsModalUI();
    });
  }
  if ($("btn-rec-prepare")) {
    $("btn-rec-prepare").addEventListener("click", () => {
      if (recordingSlot === "prepare") { stopShortcutRecording(); return; }
      recordingSlot = "prepare";
      post("setShortcutRecording", { active: true });
      syncShortcutsModalUI();
    });
  }
  if ($("btn-grant-accessibility")) $("btn-grant-accessibility").addEventListener("click", () => post("requestAccessibility"));
  if ($("btn-shortcuts-macos")) $("btn-shortcuts-macos").addEventListener("click", () => post("openKeyboardSettings"));
  if ($("btn-shortcuts-reset")) {
    $("btn-shortcuts-reset").addEventListener("click", () => {
      stopShortcutRecording();
      shortcutDraft = {
        toggleCode: 36, toggleMods: { cmd: false, opt: true, shift: true, ctrl: false }, toggleLabel: "⌥⇧↩",
        prepareCode: 9, prepareMods: { cmd: false, opt: true, shift: true, ctrl: false }, prepareLabel: "⌥⇧V"
      };
      syncShortcutsModalUI();
      post("resetCustomShortcuts");
    });
  }
  if ($("btn-shortcuts-confirm")) {
    $("btn-shortcuts-confirm").addEventListener("click", () => {
      stopShortcutRecording();
      if (!shortcutDraft) return;
      post("saveCustomShortcuts", {
        toggleCode: shortcutDraft.toggleCode,
        toggleMods: shortcutDraft.toggleMods,
        prepareCode: shortcutDraft.prepareCode,
        prepareMods: shortcutDraft.prepareMods,
        close: true
      });
    });
  }
  let shortcutsBackdropDown = false;
  if ($("shortcuts-modal")) {
    $("shortcuts-modal").addEventListener("mousedown", (e) => {
      shortcutsBackdropDown = (e.target === $("shortcuts-modal"));
    });
    $("shortcuts-modal").addEventListener("click", (e) => {
      if (shortcutsBackdropDown && e.target === $("shortcuts-modal")) setShortcutsModalOpen(false);
      shortcutsBackdropDown = false;
    });
  }
  let guideBackdropMouseDown = false;
  $("guide-modal").addEventListener("mousedown", (e) => {
    guideBackdropMouseDown = (e.target === $("guide-modal"));
  });
  $("guide-modal").addEventListener("click", (e) => {
    if (guideBackdropMouseDown && e.target === $("guide-modal")) setGuideOpen(false);
    guideBackdropMouseDown = false;
  });

  $("btn-check-updates").addEventListener("click", () => post("checkUpdates", { manual: true }));
  if ($("btn-install-app-update")) $("btn-install-app-update").addEventListener("click", () => post("installAppUpdate"));
  $("btn-install-update").addEventListener("click", () => post("installUpdate"));

  window.addEventListener("resize", () => {
    const sl = $("read-speed");
    const wrap = sl && sl.closest(".studio-range");
    if (wrap) delete wrap.dataset.glideW;
    Glide.all({ instant: true });
  });

  // Context-sensitive native macOS right-click menu (suppresses all WebKit browser menus)
  window.addEventListener("contextmenu", (e) => {
    e.preventDefault();
    const target = e.target;
    if (!target || typeof target.closest !== "function") return;

    const guideModal = $("guide-modal");
    if (guideModal && !guideModal.hidden) return;
    const shortcutsModal = $("shortcuts-modal");
    if (shortcutsModal && !shortcutsModal.hidden) return;

    const inputEl = target.closest("textarea, input[type='text'], input[type='search'], input:not([type])");
    if (inputEl && !inputEl.disabled) {
      const start = Number(inputEl.selectionStart) || 0;
      const end = Number(inputEl.selectionEnd) || 0;
      if (document.activeElement !== inputEl && end <= start) inputEl.focus();
      const val = String(inputEl.value || "");
      const selectedText = end > start ? val.slice(start, end).trim() : "";
      post("showContextMenu", {
        kind: "input",
        isReadEditor: inputEl.id === "read-textarea",
        hasSelection: end > start,
        selectedText,
        hasValue: val.length > 0
      });
      return;
    }

    const rBox = $("reader-box");
    if (activeTab === "read" && rBox && rBox.contains(target) && readMode === "reader" && !target.closest(".reader-find-bar, .reader-doc-bar")) {
      const ta = $("read-textarea");
      const hasText = !!(ta && ta.value.trim().length > 0);
      const stage = $("read-stage");
      const sel = window.getSelection();
      let selectedText = "";
      if (sel && !sel.isCollapsed && sel.rangeCount > 0 && stage && stage.contains(sel.getRangeAt(0).commonAncestorContainer)) {
        selectedText = sel.toString().trim();
      }
      const wordEl = target.closest(".w");
      const clickedWi = wordEl ? Number(wordEl.dataset.wi) : -1;
      if (!selectedText && readerSync && clickedWi >= 0) {
        const bm = readerSync.getBookmark();
        const re = readerSync.getRangeEnd();
        if (bm >= 0 && re > bm && clickedWi >= bm && clickedWi <= re) {
          selectedText = readerSync.getWordRangeText(bm, re).trim();
        }
      }
      if (selectedText) {
        post("showContextMenu", { kind: "readerSelection", selectedText });
        return;
      }
      if (clickedWi >= 0 && readerSync) {
        const ctx = readerSync.getSentenceContextAt(clickedWi);
        if (ctx) {
          post("showContextMenu", {
            kind: "readerWord",
            wordIndex: ctx.wordIndex,
            wordText: ctx.wordText,
            sentenceStart: ctx.sentenceStart,
            sentenceText: ctx.sentenceText
          });
          return;
        }
      }
      post("showContextMenu", { kind: "readerEmpty", hasText });
      return;
    }

    const modelRow = target.closest("#models-list .model-row[data-model-id]");
    if (modelRow && modelRow.dataset.modelId) {
      post("showContextMenu", { kind: "modelCard", modelId: modelRow.dataset.modelId });
      return;
    }

    const cloneRow = target.closest("#clones-list .model-row[data-clone-id]");
    if (cloneRow && cloneRow.dataset.cloneId) {
      post("showContextMenu", { kind: "cloneCard", cloneId: cloneRow.dataset.cloneId });
      return;
    }

    if (activeTab === "about" && target.closest("#about-system-card, .about-hero")) {
      post("showContextMenu", { kind: "aboutInfo" });
      return;
    }
  });

  // Initial local render + notify native shell
  initReaderSync();
  setReadMode("reader", false);
  renderAll(true);
  post("ready");
})();
