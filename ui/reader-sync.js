(() => {
  "use strict";

  const WS_CTRL_RE = /[\u000B\u000C]/g;
  const CTRL_RE = /[\u0000-\u0008\u000E-\u001F\u007F-\u009F]/g;
  const VOWEL_RE = /[aeiouyäöüàáâãåæèéêëìíîïòóôõøùúûœ]+/gi;
  const DIGRAPH_RE = /(sch|ch|ck|tz|ng|ph|th|qu|ss|ß)/gi;
  // Calibrated CoreAudio output buffer lead-in (~30 ms net after state.txt dispatch).
  const AUDIO_OUTPUT_LEAD_MS = 30;

  function spokenSymbolWeight(word) {
    let w = 0;
    for (let i = 0; i < word.length; i++) {
      const ch = word[i];
      if (ch === "%") w += 4.6;
      else if (ch === "€" || ch === "$" || ch === "£" || ch === "¥") w += 4.4;
      else if (ch === "°") w += 2.5;
      else if (ch === "&" || ch === "+") w += 2.4;
    }
    return w;
  }

  function wordWeight(word, isLast) {
    const core = word.replace(/[^\p{L}\p{N}]/gu, "");
    const symW = spokenSymbolWeight(word);
    const stripped = word.replace(/["'»”)\]]+$/g, "");
    const isOrdinal = /^\d{1,2}\.$/.test(stripped);
    if (!core) {
      let w = symW > 0 ? symW : (isLast ? 0.6 : 1.8);
      if (symW > 0 && !isLast) {
        if (/[.!?…]$/.test(stripped)) w += 4.2;
        else if (/[,;:]$/.test(stripped)) w += 2.6;
      }
      return w;
    }

    const digits = (core.match(/\d/g) || []).length;
    const letters = core.replace(/\d/g, "");
    const decBonus = /\d[.,:]\d/.test(word) ? 2.6 : 0;
    let w;
    if (digits > 0 && letters.length === 0) {
      const base = digits >= 3 ? (3.0 + Math.min(digits, 4) * 3.1 + Math.max(0, digits - 4) * 1.8) : (2.4 + digits * 2.5);
      w = base + decBonus + symW;
    } else if (letters.length >= 2 && letters.length <= 5 && letters === letters.toUpperCase() && letters !== letters.toLowerCase()) {
      w = letters.length * 2.3 + digits * 2.5 + decBonus + symW + 1.0;
    } else {
      const syllables = (letters.match(VOWEL_RE) || []).length;
      const phonLen = letters.replace(DIGRAPH_RE, "x").length;
      w = Math.max(1.6, syllables * 1.95 + phonLen * 0.42 + digits * 3.1 + decBonus + symW + 0.9);
    }

    if (isOrdinal) w += 1.8;

    // Only non-final words carry intra-chunk pause weight; trailing silence is trimmed by daemon.
    if (!isLast) {
      if (/[.!?…]$/.test(stripped) && !isOrdinal) w += 4.2;
      else if (/[,;:]$/.test(stripped)) w += 2.6;
      else if (/[-–—]$/.test(stripped)) w += 1.4;
    }
    return w;
  }

  function findWordSpan(node, root) {
    let cur = node;
    while (cur && cur !== root) {
      if (cur.nodeType === 1 && cur.classList && cur.classList.contains("w")) {
        return cur;
      }
      cur = cur.parentNode;
    }
    return null;
  }

  function nearestWordIndex(node, offset, root, spans, preferNext) {
    const direct = findWordSpan(node, root);
    if (direct) return Number(direct.dataset.wi);
    if (node === root && spans.length > 0) {
      if (offset >= root.childNodes.length) {
        return preferNext ? -1 : spans.length - 1;
      }
      if (offset <= 0 && preferNext) {
        return 0;
      }
      const idx = Math.min(offset, root.childNodes.length - 1);
      const child = root.childNodes[idx];
      const found = findWordSpan(child, root);
      if (found) return Number(found.dataset.wi);
      let sib = preferNext ? child : child.previousSibling;
      while (sib) {
        if (sib.nodeType === 1 && sib.classList && sib.classList.contains("w")) {
          return Number(sib.dataset.wi);
        }
        sib = preferNext ? sib.nextSibling : sib.previousSibling;
      }
      return preferNext ? -1 : spans.length - 1;
    }
    let cur = node;
    while (cur && cur !== root) {
      let sib = preferNext ? cur.nextSibling : cur.previousSibling;
      while (sib) {
        if (sib.nodeType === 1 && sib.classList && sib.classList.contains("w")) {
          return Number(sib.dataset.wi);
        }
        sib = preferNext ? sib.nextSibling : sib.previousSibling;
      }
      cur = cur.parentNode;
    }
    return -1;
  }

  function createReaderSync(opts) {
    const container = opts.container;
    const onWordClick = opts.onWordClick || (() => {});
    const onRangeSelect = opts.onRangeSelect || (() => {});
    const onStateChange = opts.onStateChange || (() => {});

    let rawText = "";
    let spans = [];
    let spaceAfter = [];
    let wordTexts = [];
    let sentenceStarts = [];
    let timer = null;
    let activeStart = -1;
    let activeEnd = -1;
    let activeStartedAt = 0;
    let activeThresholds = [];
    let activeDurMs = 0;
    let currentWord = -1;
    let bookmarkWord = -1;
    let rangeEnd = -1;
    let isSpeaking = false;
    let isPreparing = false;
    let lastChunkSeq = -1;
    let scrollTimer = null;
    let userScrolledUntil = 0;
    let searchMatches = [];
    let searchTermLen = 1;
    let searchCursor = -1;

    function reducedMotion() {
      return window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    }

    function stopScrollAnim() {
      if (scrollTimer !== null) {
        clearInterval(scrollTimer);
        scrollTimer = null;
      }
    }

    function stopTimer() {
      if (timer !== null) {
        clearInterval(timer);
        timer = null;
      }
    }

    function clearLiveClasses() {
      for (let i = 0; i < spans.length; i++) {
        spans[i].classList.remove("is-chunk", "is-chunk-start", "is-chunk-end", "is-spoken", "is-current");
        if (spaceAfter[i]) spaceAfter[i].classList.remove("is-chunk");
      }
    }

    function clearBookmarkClasses() {
      for (let i = 0; i < spans.length; i++) {
        spans[i].classList.remove("is-bookmark", "is-range", "is-range-start", "is-range-end");
        if (spaceAfter[i]) spaceAfter[i].classList.remove("is-range");
      }
    }

    function animateScrollTo(targetTop) {
      stopScrollAnim();
      const maxTop = Math.max(0, container.scrollHeight - container.clientHeight);
      const clamped = Math.max(0, Math.min(maxTop, targetTop));
      const startTop = container.scrollTop;
      const delta = clamped - startTop;
      if (Math.abs(delta) < 1.5) return;
      if (reducedMotion()) {
        container.scrollTop = clamped;
        return;
      }
      const duration = 260;
      const started = performance.now();
      scrollTimer = setInterval(() => {
        const p = Math.min(1, (performance.now() - started) / duration);
        // Smooth cubic ease-out (works even in unfocused/non-activating HUD webviews)
        const eased = 1 - Math.pow(1 - p, 3);
        container.scrollTop = startTop + delta * eased;
        if (p >= 1) {
          stopScrollAnim();
        }
      }, 16);
    }

    function scrollWordIntoView(wi, forceCenter, instant) {
      if (wi < 0 || wi >= spans.length || !container) return;
      if (!forceCenter && performance.now() < userScrolledUntil) return;
      if (container.scrollHeight <= container.clientHeight + 2) return;

      const el = spans[wi];
      if (!el) return;
      const cRect = container.getBoundingClientRect();
      const eRect = el.getBoundingClientRect();
      const relTop = eRect.top - cRect.top;
      const relBottom = eRect.bottom - cRect.top;
      const h = cRect.height;

      // Keep the active reading line in the comfortable 34% upper-middle sweet spot
      // so the reader always sees context above AND upcoming lines below.
      const bandTop = h * 0.20;
      const bandBottom = h * 0.58;
      if (forceCenter || relTop < bandTop || relBottom > bandBottom) {
        const absoluteWordTop = container.scrollTop + relTop;
        const desired = absoluteWordTop - h * 0.34;
        if (instant) {
          stopScrollAnim();
          const maxTop = Math.max(0, container.scrollHeight - container.clientHeight);
          container.scrollTop = Math.max(0, Math.min(maxTop, desired));
        } else {
          animateScrollTo(desired);
        }
      }
    }

    function handleWheel() {
      stopScrollAnim();
      userScrolledUntil = performance.now() + 1800;
    }

    function emitChange() {
      onStateChange({
        wordCount: spans.length,
        currentWord,
        bookmarkWord,
        rangeEnd,
        isSpeaking,
        isPreparing,
        currentWordText: currentWord >= 0 && currentWord < wordTexts.length ? wordTexts[currentWord] : ""
      });
    }

    function paintActiveWord(wi) {
      if (wi < 0 || wi >= spans.length) return;
      if (currentWord >= 0 && currentWord < spans.length && currentWord !== wi) {
        spans[currentWord].classList.remove("is-current");
      }
      const s0 = Math.max(0, activeStart);
      const s1 = Math.min(spans.length, activeEnd);
      for (let i = s0; i < s1; i++) {
        spans[i].classList.add("is-chunk");
        spans[i].classList.toggle("is-chunk-start", i === s0);
        spans[i].classList.toggle("is-chunk-end", i === s1 - 1);
        spans[i].classList.toggle("is-spoken", i < wi);
        if (spaceAfter[i]) spaceAfter[i].classList.toggle("is-chunk", i < s1 - 1);
      }
      currentWord = wi;
      spans[wi].classList.remove("is-spoken");
      spans[wi].classList.add("is-current");
      scrollWordIntoView(wi, false);
      emitChange();
    }

    function setText(text, force) {
      const normalized = String(text || "");
      if (!force && normalized === rawText) return spans.length;
      stopTimer();
      stopScrollAnim();
      rawText = normalized;
      spans = [];
      spaceAfter = [];
      wordTexts = [];
      sentenceStarts = [];
      activeStart = -1;
      activeEnd = -1;
      currentWord = -1;
      bookmarkWord = -1;
      rangeEnd = -1;
      isSpeaking = false;
      isPreparing = false;
      searchMatches = [];
      searchCursor = -1;

      container.textContent = "";
      const cleaned = normalized.replace(WS_CTRL_RE, " ").replace(CTRL_RE, "");
      const frag = document.createDocumentFragment();
      const re = /\S+|\s+/g;
      let match;
      let wi = 0;
      let nextIsSentenceStart = true;
      while ((match = re.exec(cleaned)) !== null) {
        const tok = match[0];
        if (/\s/.test(tok[0])) {
          if (tok.includes("\n") || tok.includes("\r")) {
            nextIsSentenceStart = true;
          }
          if (wi > 0 && !tok.includes("\n") && !tok.includes("\r")) {
            const ws = document.createElement("span");
            ws.className = "ws";
            ws.textContent = tok;
            frag.appendChild(ws);
            spaceAfter[wi - 1] = ws;
          } else {
            frag.appendChild(document.createTextNode(tok));
          }
        } else {
          if (nextIsSentenceStart) {
            sentenceStarts.push(wi);
            nextIsSentenceStart = false;
          }
          const sp = document.createElement("span");
          sp.className = "w";
          sp.dataset.wi = String(wi);
          sp.textContent = tok;
          frag.appendChild(sp);
          spans.push(sp);
          spaceAfter.push(null);
          wordTexts.push(tok);
          if (/[.!?…]["'»”)\]]*$/.test(tok) && !/^\d{1,2}\.$/.test(tok)) {
            nextIsSentenceStart = true;
          }
          wi++;
        }
      }
      container.appendChild(frag);
      emitChange();
      return spans.length;
    }

    function getAdjacentSentenceWord(dir) {
      if (sentenceStarts.length === 0 || spans.length === 0) return -1;
      const cur = currentWord >= 0 ? currentWord : (bookmarkWord >= 0 ? bookmarkWord : 0);
      let sIdx = 0;
      for (let i = 0; i < sentenceStarts.length; i++) {
        if (sentenceStarts[i] <= cur) sIdx = i;
        else break;
      }
      if (dir < 0) {
        if (isSpeaking && cur > sentenceStarts[sIdx] + 1) {
          return sentenceStarts[sIdx];
        }
        return sentenceStarts[Math.max(0, sIdx - 1)];
      }
      if (sIdx + 1 < sentenceStarts.length) {
        return sentenceStarts[sIdx + 1];
      }
      return -1;
    }

    function setBookmark(wi, endWi) {
      stopTimer();
      clearLiveClasses();
      clearBookmarkClasses();
      isSpeaking = false;
      isPreparing = false;
      if (wi < 0 || wi >= spans.length) {
        bookmarkWord = -1;
        rangeEnd = -1;
        currentWord = -1;
        emitChange();
        return;
      }
      bookmarkWord = wi;
      rangeEnd = typeof endWi === "number" && endWi >= wi ? Math.min(endWi, spans.length - 1) : wi;
      currentWord = wi;
      if (rangeEnd > wi) {
        for (let i = wi; i <= rangeEnd; i++) {
          spans[i].classList.add("is-range");
          spans[i].classList.toggle("is-range-start", i === wi);
          spans[i].classList.toggle("is-range-end", i === rangeEnd);
          if (i < rangeEnd && spaceAfter[i]) spaceAfter[i].classList.add("is-range");
        }
      } else {
        spans[wi].classList.add("is-bookmark");
      }
      scrollWordIntoView(wi, true);
      emitChange();
    }

    function applyChunk(ev) {
      if (!ev || typeof ev !== "object") return;
      if (typeof ev.seq === "number" && ev.seq >= 0 && ev.seq === lastChunkSeq && ev.status !== "snapshot") return;
      if (typeof ev.seq === "number" && ev.seq >= 0) lastChunkSeq = ev.seq;

      const status = ev.status || "idle";
      if (status === "idle") {
        stopTimer();
        clearLiveClasses();
        clearBookmarkClasses();
        isSpeaking = false;
        isPreparing = false;
        activeStart = -1;
        activeEnd = -1;
        currentWord = -1;
        bookmarkWord = -1;
        rangeEnd = -1;
        emitChange();
        return;
      }

      if (status === "stopped") {
        const hasAuthoritative = !ev.localOptimistic && typeof ev.wordStart === "number" && ev.wordStart >= 0;
        const freezeIdx = hasAuthoritative
          ? ev.wordStart
          : (currentWord >= 0 ? currentWord : bookmarkWord);
        const freezeEnd = typeof ev.rangeEnd === "number" && ev.rangeEnd >= freezeIdx ? ev.rangeEnd : freezeIdx;
        if (spans.length > 0 && freezeIdx >= 0) {
          setBookmark(Math.min(freezeIdx, spans.length - 1), Math.min(freezeEnd, spans.length - 1));
        } else {
          setBookmark(-1);
        }
        return;
      }

      const wStart = Math.max(0, Math.min(Number(ev.wordStart) || 0, Math.max(0, spans.length - 1)));
      const wEnd = Math.max(wStart + 1, Math.min(Number(ev.wordEnd) || spans.length, spans.length));

      if (status === "preparing") {
        stopTimer();
        clearLiveClasses();
        clearBookmarkClasses();
        activeStart = wStart;
        activeEnd = wEnd;
        activeStartedAt = 0;
        bookmarkWord = wStart;
        rangeEnd = wStart;
        isSpeaking = true;
        isPreparing = true;
        paintActiveWord(wStart);
        return;
      }

      if (status === "snapshot") {
        // Static highlight state used for deterministic Retina snapshots
        stopTimer();
        clearLiveClasses();
        clearBookmarkClasses();
        activeStart = wStart;
        activeEnd = wEnd;
        activeStartedAt = 0;
        bookmarkWord = wStart;
        rangeEnd = wStart;
        isSpeaking = true;
        isPreparing = false;
        const target = typeof ev.highlightWord === "number" ? ev.highlightWord : wStart;
        const clamped = Math.max(wStart, Math.min(target, wEnd - 1));
        paintActiveWord(clamped);
        scrollWordIntoView(clamped, true, true);
        return;
      }

      if (status === "speaking") {
        const count = wEnd - wStart;
        const durMs = Math.max(120, Number(ev.durationMs) || 1500);
        const buildThresholds = () => {
          const rawEnds = Array.isArray(ev.wordEndsMs) ? ev.wordEndsMs : null;
          if (rawEnds && rawEnds.length === count && count > 0) {
            const out = [];
            let prev = 0;
            for (let i = 0; i < count; i++) {
              const v = Math.max(prev + 1, Number(rawEnds[i]) || prev + 1);
              out.push(v);
              prev = v;
            }
            out[count - 1] = Math.max(out[count - 1], durMs);
            return out;
          }
          const weights = [];
          let totalWeight = 0;
          for (let i = wStart; i < wEnd; i++) {
            const wt = wordWeight(wordTexts[i] || "", i === wEnd - 1);
            weights.push(wt);
            totalWeight += wt;
          }
          const out = [];
          let acc = 0;
          for (let i = 0; i < weights.length; i++) {
            acc += weights[i];
            out.push((acc / totalWeight) * durMs);
          }
          return out;
        };

        const isRecal = !!ev.recalibrate && isSpeaking && activeStart === wStart && activeEnd === wEnd && activeStartedAt > 0;
        const thresholds = buildThresholds();
        activeThresholds = thresholds;
        activeDurMs = durMs;

        if (!isRecal) {
          stopTimer();
          clearLiveClasses();
          clearBookmarkClasses();
          activeStart = wStart;
          activeEnd = wEnd;
          bookmarkWord = wStart;
          rangeEnd = wStart;
          isSpeaking = true;
          isPreparing = false;
          const initialElapsed = Math.max(0, Number(ev.elapsedMs) || 0);
          activeStartedAt = performance.now() - initialElapsed;
        }

        const pickWordAt = (elapsed, monotonicFloor) => {
          const adj = Math.max(0, elapsed - AUDIO_OUTPUT_LEAD_MS);
          let targetIdx = activeEnd - 1;
          for (let i = 0; i < activeThresholds.length; i++) {
            if (adj < activeThresholds[i]) {
              targetIdx = activeStart + i;
              break;
            }
          }
          if (monotonicFloor >= activeStart && monotonicFloor < activeEnd) {
            return Math.max(monotonicFloor, targetIdx);
          }
          return targetIdx;
        };

        const curElapsed = performance.now() - activeStartedAt;
        // Strict monotonic floor inside an active chunk: recalibration can NEVER jump backwards!
        const floorIdx = isRecal ? currentWord : -1;
        const targetNow = pickWordAt(curElapsed, floorIdx);
        if (!isRecal || targetNow > currentWord) {
          paintActiveWord(targetNow);
        }

        stopTimer();
        if (curElapsed < activeDurMs + AUDIO_OUTPUT_LEAD_MS) {
          timer = setInterval(() => {
            const elapsed = performance.now() - activeStartedAt;
            const targetIdx = pickWordAt(elapsed, currentWord);
            if (targetIdx > currentWord) {
              paintActiveWord(targetIdx);
            }
            if (elapsed >= activeDurMs + AUDIO_OUTPUT_LEAD_MS) {
              stopTimer();
            }
          }, 20);
        }
      }
    }

    function handleMouseUp(e) {
      if (e.button !== 0 || spans.length === 0) return;
      const sel = window.getSelection();
      if (sel && !sel.isCollapsed && sel.rangeCount > 0) {
        const range = sel.getRangeAt(0);
        if (container.contains(range.commonAncestorContainer)) {
          const sWi = nearestWordIndex(range.startContainer, range.startOffset, container, spans, true);
          const eWi = nearestWordIndex(range.endContainer, range.endOffset, container, spans, false);
          if (sWi >= 0 && eWi >= sWi && (eWi > sWi || sel.toString().trim().length >= 2)) {
            sel.removeAllRanges();
            setBookmark(sWi, eWi);
            onRangeSelect(sWi, eWi);
            return;
          }
        }
      }
      const sp = findWordSpan(e.target, container);
      if (sp) {
        const wi = Number(sp.dataset.wi);
        if (!Number.isNaN(wi)) {
          setBookmark(wi, wi);
          onWordClick(wi);
        }
      }
    }

    function clearSearch() {
      for (let i = 0; i < searchMatches.length; i++) {
        const start = searchMatches[i];
        for (let k = 0; k < searchTermLen; k++) {
          const sp = spans[start + k];
          if (sp) sp.classList.remove("is-match", "is-match-active");
        }
      }
      searchMatches = [];
      searchTermLen = 1;
      searchCursor = -1;
      return { count: 0, activeIndex: -1, wordIndex: -1 };
    }

    function applyActiveMatch(idx) {
      if (searchMatches.length === 0) return { count: 0, activeIndex: -1, wordIndex: -1 };
      if (searchCursor >= 0 && searchCursor < searchMatches.length) {
        const prevStart = searchMatches[searchCursor];
        for (let k = 0; k < searchTermLen; k++) {
          const prev = spans[prevStart + k];
          if (prev) prev.classList.remove("is-match-active");
        }
      }
      searchCursor = ((idx % searchMatches.length) + searchMatches.length) % searchMatches.length;
      const wi = searchMatches[searchCursor];
      for (let k = 0; k < searchTermLen; k++) {
        const sp = spans[wi + k];
        if (sp) sp.classList.add("is-match-active");
      }
      scrollWordIntoView(wi, true);
      return { count: searchMatches.length, activeIndex: searchCursor, wordIndex: wi };
    }

    function setSearchQuery(query) {
      clearSearch();
      const q = String(query || "").trim().toLowerCase();
      if (!q || spans.length === 0) return { count: 0, activeIndex: -1, wordIndex: -1 };
      const qTerms = q.split(/\s+/).filter(Boolean);
      searchTermLen = qTerms.length || 1;
      if (qTerms.length === 1) {
        const needle = qTerms[0];
        for (let i = 0; i < wordTexts.length; i++) {
          if (wordTexts[i].toLowerCase().includes(needle)) {
            searchMatches.push(i);
            spans[i].classList.add("is-match");
          }
        }
      } else {
        for (let i = 0; i <= wordTexts.length - qTerms.length; i++) {
          let ok = true;
          for (let k = 0; k < qTerms.length; k++) {
            if (!wordTexts[i + k].toLowerCase().includes(qTerms[k])) { ok = false; break; }
          }
          if (ok) {
            searchMatches.push(i);
            for (let k = 0; k < qTerms.length; k++) spans[i + k].classList.add("is-match");
          }
        }
      }
      if (searchMatches.length === 0) return { count: 0, activeIndex: -1, wordIndex: -1 };
      return applyActiveMatch(0);
    }

    function stepSearch(delta) {
      if (searchMatches.length === 0) return { count: 0, activeIndex: -1, wordIndex: -1 };
      return applyActiveMatch(searchCursor + (delta < 0 ? -1 : 1));
    }

    function getSentenceContextAt(wi) {
      if (wi < 0 || wi >= wordTexts.length) return null;
      let sIdx = 0;
      for (let i = 0; i < sentenceStarts.length; i++) {
        if (sentenceStarts[i] <= wi) sIdx = i;
        else break;
      }
      const sentenceStart = sentenceStarts.length > 0 ? sentenceStarts[sIdx] : 0;
      const sentenceEnd = (sIdx + 1 < sentenceStarts.length) ? (sentenceStarts[sIdx + 1] - 1) : (wordTexts.length - 1);
      return {
        wordIndex: wi,
        wordText: wordTexts[wi] || "",
        sentenceStart,
        sentenceEnd,
        sentenceText: wordTexts.slice(sentenceStart, sentenceEnd + 1).join(" ")
      };
    }

    function getWordRangeText(startWi, endWi) {
      if (wordTexts.length === 0) return "";
      const s = Math.max(0, Math.min(startWi, endWi));
      const e = Math.min(wordTexts.length - 1, Math.max(startWi, endWi));
      return wordTexts.slice(s, e + 1).join(" ");
    }

    container.addEventListener("mouseup", handleMouseUp);
    container.addEventListener("wheel", handleWheel, { passive: true });

    return {
      setText,
      setBookmark,
      applyChunk,
      setSearchQuery,
      stepSearch,
      clearSearch,
      getActiveMatchWord: () => (searchCursor >= 0 && searchCursor < searchMatches.length ? searchMatches[searchCursor] : -1),
      getBookmark: () => bookmarkWord,
      getRangeEnd: () => rangeEnd,
      getCurrentWord: () => (currentWord >= 0 ? currentWord : bookmarkWord),
      getCurrentWordText: () => {
        const idx = currentWord >= 0 ? currentWord : bookmarkWord;
        return idx >= 0 && idx < wordTexts.length ? wordTexts[idx] : "";
      },
      getWordCount: () => spans.length,
      getAdjacentSentenceWord,
      getSentenceContextAt,
      getWordRangeText,
      isSpeaking: () => isSpeaking,
      isPreparing: () => isPreparing,
      getRawText: () => rawText,
      destroy: () => {
        stopTimer();
        stopScrollAnim();
        container.removeEventListener("mouseup", handleMouseUp);
        container.removeEventListener("wheel", handleWheel);
      }
    };
  }

  window.KittenReaderSync = { createReaderSync };
})();
