(() => {
  "use strict";

  const $ = (id) => document.getElementById(id);

  const COPY = {
    de: {
      speaking: "Spricht",
      preparing: "Bereitet Audio vor…",
      ready: "Bereit · Klick oder ⌘↩",
      paused: "Pausiert · Wort",
      done: "Fertig",
      word: "Wort",
      dropCue: "Datei, Link oder Text hier ablegen",
      readerAria: "Aktiver Vorlesetext",
      stopTip: "Pausieren · Position merken (Leertaste · ⌘↩)",
      resumeTip: "Vorlesen / Fortsetzen (Leertaste · ⌘↩)",
      resetTip: "Von vorn starten",
      toMiniTip: "Kompakt-Modus (Mini)",
      toClassicTip: "Erweitert mit Live-Text (Classic)",
      closeTip: "Overlay schließen",
      speedTip: "Klick: Tempo schneller · Shift/Rechtsklick: langsamer"
    },
    en: {
      speaking: "Speaking",
      preparing: "Preparing audio…",
      ready: "Ready · Click or ⌘↩",
      paused: "Paused · Word",
      done: "Finished",
      word: "Word",
      dropCue: "Drop file, link, or text here",
      readerAria: "Active reading text",
      stopTip: "Pause · keep position (Space · ⌘↩)",
      resumeTip: "Speak / Resume (Space · ⌘↩)",
      resetTip: "Restart from beginning",
      toMiniTip: "Compact mode (Mini)",
      toClassicTip: "Expanded with live text (Classic)",
      closeTip: "Close overlay",
      speedTip: "Click: faster · Shift/right-click: slower"
    }
  };

  const SPEED_PRESETS = [0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6];
  function clampSpeed(val) {
    const n = Number(val);
    if (!Number.isFinite(n)) return 1.1;
    return Math.min(1.6, Math.max(0.9, Math.round(n * 10) / 10));
  }

  let state = {
    uiLang: "en",
    theme: "smokyFire",
    mode: "dark",
    layout: "classic",
    hideHairlines: false,
    readerFontSize: "md",
    reduceTransparency: false,
    voice: "Paul",
    model: "Nano",
    speed: 1.1,
    speaking: false,
    paused: false,
    prepared: false,
    text: "",
    bookmarkWord: -1,
    rangeEnd: -1
  };

  const tr = (k) => (COPY[state.uiLang] && COPY[state.uiLang][k]) || COPY.en[k] || k;

  function post(action, payload = {}) {
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kittenOverlay) {
      window.webkit.messageHandlers.kittenOverlay.postMessage({ action, ...payload });
    }
  }

  const sync = window.KittenReaderSync.createReaderSync({
    container: $("hud-reader"),
    onWordClick: (wi) => {
      state.bookmarkWord = wi;
      state.rangeEnd = wi;
      state.speaking = true;
      state.paused = false;
      renderControls();
      updateSubtitle();
      post("seekWord", { wordIndex: wi });
    },
    onRangeSelect: (startWi, endWi) => {
      state.bookmarkWord = startWi;
      state.rangeEnd = endWi;
      state.speaking = false;
      state.paused = true;
      post("setBookmark", { wordIndex: startWi, rangeEnd: endWi });
      renderControls();
      updateSubtitle();
    },
    onStateChange: (info) => {
      state.bookmarkWord = info.bookmarkWord;
      state.rangeEnd = info.rangeEnd;
      updateSubtitle(info);
    }
  });

  function applyTheme() {
    document.documentElement.setAttribute("data-theme", state.theme || "smokyFire");
    document.documentElement.setAttribute("data-mode", state.mode || "dark");
    document.documentElement.setAttribute("data-hairlines", state.hideHairlines ? "off" : "on");
    document.documentElement.setAttribute("data-font-size", state.readerFontSize || "md");
    document.documentElement.lang = state.uiLang || "en";
    const root = $("hud-root");
    root.setAttribute("data-layout", state.layout === "mini" ? "mini" : "classic");
    root.setAttribute("data-reduce-transparency", state.reduceTransparency ? "true" : "false");
    const reader = $("hud-reader");
    if (reader) reader.setAttribute("aria-label", tr("readerAria"));
    const dropBadge = $("hud-drop-badge");
    if (dropBadge) dropBadge.textContent = tr("dropCue");
  }

  let lastDragKey = "";
  function reportDragMetrics() {
    const hdr = $("hud-drag-bar");
    const act = document.querySelector(".hud-actions");
    const spd = $("hud-speed");
    if (!hdr || !act) return;
    const hr = hdr.getBoundingClientRect();
    const ar = act.getBoundingClientRect();
    const sr = spd ? spd.getBoundingClientRect() : null;
    const hb = Math.round(hr.bottom);
    const al = Math.round(ar.left);
    const speedRect = sr ? { x: Math.round(sr.left), y: Math.round(sr.top), w: Math.round(sr.width), h: Math.round(sr.height) } : null;
    const key = `${hb}:${al}:${speedRect ? `${speedRect.x},${speedRect.y},${speedRect.w},${speedRect.h}` : ""}`;
    if (hb > 20 && al > 40 && key !== lastDragKey) {
      lastDragKey = key;
      post("dragMetrics", { headerBottom: hb, actionsLeft: al, speedRect });
    }
  }

  function updateSubtitle(info) {
    const sub = $("hud-sub");
    const curWord = info ? info.currentWord : sync.getCurrentWord();
    const total = info ? info.wordCount : sync.getWordCount();
    const activeWord = (info && info.currentWordText) || sync.getCurrentWordText();
    const preparing = info ? !!info.isPreparing : sync.isPreparing();
    const prepBar = $("hud-prep-bar");
    if (prepBar) prepBar.hidden = !preparing;

    if (state.layout === "mini") {
      if (state.prepared && !state.speaking) {
        sub.textContent = total > 0 ? `${tr("ready")} (${total})` : tr("ready");
      } else if (state.paused && curWord >= 0) {
        sub.textContent = `${tr("paused")} ${curWord + 1}/${Math.max(1, total)}`;
      } else if (!state.speaking && !state.paused) {
        sub.textContent = tr("done");
      } else if (preparing) {
        sub.textContent = tr("preparing");
      } else if (activeWord) {
        sub.textContent = total > 0
          ? `${activeWord} · ${tr("word")} ${Math.max(1, curWord + 1)}/${total}`
          : activeWord;
      } else {
        sub.textContent = state.text.slice(0, 48) || tr("speaking");
      }
      return;
    }

    if (state.prepared && !state.speaking) {
      sub.textContent = total > 0 ? `${tr("ready")} · ${tr("word")} 1 / ${total}` : tr("ready");
    } else if (state.paused && curWord >= 0) {
      sub.textContent = `${tr("paused")} ${curWord + 1} / ${Math.max(1, total)}`;
    } else if (preparing) {
      sub.textContent = tr("preparing");
    } else if (state.speaking) {
      sub.textContent = total > 0 ? `${tr("speaking")} (${Math.max(1, curWord + 1)}/${total})` : tr("speaking");
    } else {
      sub.textContent = tr("done");
    }
  }

  function renderControls() {
    $("hud-voice").textContent = state.voice || "Eleanor";
    $("hud-model").textContent = state.model || "Nano";
    const spdBtn = $("hud-speed");
    if (spdBtn) {
      spdBtn.textContent = `${clampSpeed(state.speed).toFixed(1)}×`;
      spdBtn.title = tr("speedTip");
      spdBtn.setAttribute("aria-label", `${spdBtn.textContent} · ${tr("speedTip")}`);
    }

    const wave = $("hud-wave");
    wave.classList.toggle("is-animating", !!state.speaking && !state.paused);
    wave.classList.toggle("is-paused", !!state.paused || !state.speaking);

    const isSpeaking = !!state.speaking && !state.paused;
    $("hud-icon-stop").classList.toggle("is-hidden", !isSpeaking);
    $("hud-icon-play").classList.toggle("is-hidden", isSpeaking);
    const toggleBtn = $("hud-btn-toggle");
    toggleBtn.title = isSpeaking ? tr("stopTip") : tr("resumeTip");
    toggleBtn.setAttribute("aria-label", toggleBtn.title);

    const resetBtn = $("hud-btn-reset");
    const bm = sync.getBookmark();
    resetBtn.hidden = isSpeaking || bm <= 0;
    resetBtn.title = tr("resetTip");
    resetBtn.setAttribute("aria-label", tr("resetTip"));

    const isMini = state.layout === "mini";
    $("hud-icon-collapse").classList.toggle("is-hidden", isMini);
    $("hud-icon-expand").classList.toggle("is-hidden", !isMini);
    const modeBtn = $("hud-btn-mode");
    modeBtn.title = isMini ? tr("toClassicTip") : tr("toMiniTip");
    modeBtn.setAttribute("aria-label", modeBtn.title);

    const closeBtn = $("hud-btn-close");
    closeBtn.title = tr("closeTip");
    closeBtn.setAttribute("aria-label", tr("closeTip"));
    requestAnimationFrame(reportDragMetrics);
  }

  function setDropHover(on) {
    const root = $("hud-root");
    const badge = $("hud-drop-badge");
    if (root) root.classList.toggle("is-drop-target", !!on);
    if (badge) badge.hidden = !on;
  }
  window.__kittenOverlayDropHover = setDropHover;

  window.__kittenOverlayState = (incoming) => {
    const prevText = state.text;
    state = { ...state, ...incoming };
    applyTheme();
    if (typeof incoming.text === "string" && incoming.text !== prevText) {
      sync.setText(incoming.text, true);
    }
    if (incoming.chunk) {
      sync.applyChunk(incoming.chunk);
    } else if (state.paused && typeof state.bookmarkWord === "number" && state.bookmarkWord >= 0) {
      sync.setBookmark(state.bookmarkWord, typeof state.rangeEnd === "number" ? state.rangeEnd : state.bookmarkWord);
    }
    renderControls();
    updateSubtitle();
  };

  window.__kittenOverlayChunk = (ev) => {
    if (!ev) return;
    if (ev.status === "speaking" || ev.status === "preparing") {
      state.speaking = true;
      state.paused = false;
      state.prepared = false;
    } else if (ev.status === "stopped") {
      state.speaking = false;
      state.paused = true;
    } else if (ev.status === "idle") {
      state.speaking = false;
      state.paused = false;
      state.prepared = false;
    }
    sync.applyChunk(ev);
    renderControls();
    updateSubtitle();
  };

  function togglePlayStop() {
    if (state.speaking && !state.paused) {
      const wi = sync.getCurrentWord();
      state.speaking = false;
      state.paused = true;
      state.prepared = false;
      if (wi >= 0) sync.applyChunk({ status: "stopped", wordStart: wi, seq: -1, localOptimistic: true });
      renderControls();
      updateSubtitle();
      post("stop", { wordIndex: wi >= 0 ? wi : 0 });
    } else {
      const bm = sync.getBookmark();
      state.speaking = true;
      state.paused = false;
      state.prepared = false;
      renderControls();
      updateSubtitle();
      post("resume", { wordIndex: bm >= 0 ? bm : 0 });
    }
  }

  $("hud-btn-toggle").addEventListener("click", togglePlayStop);

  function cycleHudSpeed(dir) {
    const cur = Number(state.speed) || 1.1;
    let bestIdx = 0;
    let bestDiff = 99;
    SPEED_PRESETS.forEach((p, idx) => {
      const d = Math.abs(p - cur);
      if (d < bestDiff) { bestDiff = d; bestIdx = idx; }
    });
    const nextIdx = (bestIdx + (dir < 0 ? SPEED_PRESETS.length - 1 : 1)) % SPEED_PRESETS.length;
    const nextSpd = SPEED_PRESETS[nextIdx];
    state.speed = nextSpd;
    renderControls();
    post("setSpeed", { speed: nextSpd, currentWord: sync.getCurrentWord() });
  }

  const spdBtn = $("hud-speed");
  if (spdBtn) {
    spdBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      cycleHudSpeed(e.shiftKey ? -1 : 1);
    });
    spdBtn.addEventListener("contextmenu", (e) => {
      e.preventDefault();
      e.stopPropagation();
      cycleHudSpeed(-1);
    });
  }

  function jumpSentence(dir) {
    const wi = sync.getAdjacentSentenceWord(dir);
    if (wi < 0) return;
    state.bookmarkWord = wi;
    state.rangeEnd = wi;
    if (state.speaking && !state.paused) {
      state.prepared = false;
      post("seekWord", { wordIndex: wi });
    } else {
      state.paused = true;
      state.prepared = false;
      sync.setBookmark(wi, wi);
      post("setBookmark", { wordIndex: wi, rangeEnd: wi });
    }
    renderControls();
    updateSubtitle();
  }

  // Keyboard controls when Floating HUD has focus
  window.addEventListener("keydown", (e) => {
    if (e.metaKey && !e.altKey && !e.ctrlKey) {
      if (e.key === "Enter") {
        e.preventDefault();
        togglePlayStop();
        return;
      }
      if (e.key === ".") {
        if (state.speaking && !state.paused) {
          e.preventDefault();
          togglePlayStop();
        }
        return;
      }
      if (e.key.toLowerCase() === "v") {
        e.preventDefault();
        post("prepareClipboard");
        return;
      }
    }
    if (!e.metaKey && !e.ctrlKey && !e.altKey) {
      if (e.key === "ArrowLeft") {
        e.preventDefault();
        jumpSentence(-1);
        return;
      }
      if (e.key === "ArrowRight") {
        e.preventDefault();
        jumpSentence(1);
        return;
      }
      if (e.key === " " && (!document.activeElement || document.activeElement.tagName !== "BUTTON")) {
        e.preventDefault();
        togglePlayStop();
        return;
      }
    }
    if (e.key === "Escape") {
      e.preventDefault();
      if (state.speaking && !state.paused) togglePlayStop();
      else post("close");
    }
  });

  // Fallback DOM Drag & Drop for in-webview drags
  const hudRoot = $("hud-root");
  if (hudRoot) {
    hudRoot.addEventListener("dragover", (e) => {
      if (e.dataTransfer && Array.from(e.dataTransfer.types || []).includes("text/plain")) {
        e.preventDefault();
        e.dataTransfer.dropEffect = "copy";
        setDropHover(true);
      }
    });
    hudRoot.addEventListener("dragleave", (e) => {
      if (!hudRoot.contains(e.relatedTarget)) setDropHover(false);
    });
    hudRoot.addEventListener("drop", (e) => {
      setDropHover(false);
      const txt = e.dataTransfer && e.dataTransfer.getData("text/plain");
      if (txt && txt.trim()) {
        e.preventDefault();
        post("dropText", { text: txt });
      }
    });
  }

  window.addEventListener("resize", () => requestAnimationFrame(reportDragMetrics));

  $("hud-btn-reset").addEventListener("click", () => {
    sync.setBookmark(0);
    state.speaking = true;
    state.paused = false;
    renderControls();
    updateSubtitle();
    post("reset");
  });

  $("hud-btn-mode").addEventListener("click", () => {
    const next = state.layout === "mini" ? "classic" : "mini";
    state.layout = next;
    applyTheme();
    renderControls();
    updateSubtitle();
    post("setLayout", { layout: next });
  });

  $("hud-btn-close").addEventListener("click", () => post("close"));

  // Context-sensitive native macOS right-click menu in Overlay (preserves fast right-click on #hud-speed)
  window.addEventListener("contextmenu", (e) => {
    if (e.defaultPrevented) return;
    e.preventDefault();
    const target = e.target;
    const reader = $("hud-reader");
    if (target && typeof target.closest === "function" && reader && reader.contains(target)) {
      const sel = window.getSelection();
      let selectedText = "";
      if (sel && !sel.isCollapsed && sel.rangeCount > 0 && reader.contains(sel.getRangeAt(0).commonAncestorContainer)) {
        selectedText = sel.toString().trim();
      }
      const wordEl = target.closest(".w");
      const clickedWi = wordEl ? Number(wordEl.dataset.wi) : -1;
      if (!selectedText && clickedWi >= 0) {
        const bm = sync.getBookmark();
        const re = sync.getRangeEnd();
        if (bm >= 0 && re > bm && clickedWi >= bm && clickedWi <= re) {
          selectedText = sync.getWordRangeText(bm, re).trim();
        }
      }
      if (selectedText) {
        post("showContextMenu", { kind: "readerSelection", selectedText });
        return;
      }
      if (clickedWi >= 0) {
        const ctx = sync.getSentenceContextAt(clickedWi);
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
    }
    post("showContextMenu", { kind: "overlayChrome" });
  });

  applyTheme();
  renderControls();
  post("ready");
})();
