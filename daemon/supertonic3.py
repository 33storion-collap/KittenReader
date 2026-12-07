"""Pure-ONNX CPU adapter for Supertone/supertonic-3 (31 languages, 44.1 kHz, zero extra deps).

Uses pinned HuggingFace commit SHA for weight integrity, strictly CPUExecutionProvider
(CoreML EP suffers dynamic-shape recompilation and 2.8 GB RAM spikes on macOS),
ORT memory arena shrinkage, 6-step flow matching (measured sweet spot: 725 ms TTFA,
0.158 RTF, 7.43% DE WER matching 8-step), and targeted German/multilingual number &
currency normalization via bundled `num2words`.
"""

from __future__ import annotations

import json
import os
import re
from unicodedata import normalize as _unicode_normalize

import numpy as np

SUPERTONIC3_REPO_ID = "Supertone/supertonic-3"
SUPERTONIC3_REVISION = "724fb5abbf5502583fb520898d45929e62f02c0b"
SUPERTONIC3_STEPS = 6
SUPERTONIC3_VOICES = ["M1", "M2", "M3", "M4", "M5", "F1", "F2", "F3", "F4", "F5"]
SUPERTONIC3_LANGS = [
    "en", "de", "fr", "es", "it", "pt", "nl", "pl", "sv", "da", "fi",
    "cs", "sk", "sl", "hr", "hu", "ro", "bg", "el", "tr", "ru", "uk",
    "ar", "hi", "id", "vi", "ko", "ja", "et", "lt", "lv",
]
_SUPERTONIC_ALLOW_PATTERNS = [
    "onnx/*",
    "voice_styles/*.json",
    "config.json",
    "LICENSE*",
]

_EMOJI_RE = re.compile(
    "[\U0001f600-\U0001f64f"
    "\U0001f300-\U0001f5ff"
    "\U0001f680-\U0001f6ff"
    "\U0001f700-\U0001f77f"
    "\U0001f780-\U0001f7ff"
    "\U0001f800-\U0001f8ff"
    "\U0001f900-\U0001f9ff"
    "\U0001fa00-\U0001fa6f"
    "\U0001fa70-\U0001faff"
    "\u2600-\u26ff"
    "\u2700-\u27bf"
    "\U0001f1e6-\U0001f1ff]+",
    flags=re.UNICODE,
)

_DE_CURRENCY_RE = re.compile(r"(?<![\d.])(\d{1,3}(?:\.\d{3})+|\d{1,6})(?:,(\d{1,2}))?\s*€")
_EN_CURRENCY_RE = re.compile(r"\$(\d{1,3}(?:,\d{3})+|\d{1,6})(?:\.(\d{1,2}))?(?!\d|,\d)")
_PERCENT_RE = re.compile(r"(\d+(?:[.,]\d+)?)\s*%")
_DE_ABBREV_MAP = [
    (re.compile(r"\bbzw\.", re.IGNORECASE), "beziehungsweise"),
    (re.compile(r"\bz\.\s*B\.", re.IGNORECASE), "zum Beispiel"),
    (re.compile(r"\bd\.\s*h\.", re.IGNORECASE), "das heißt"),
    (re.compile(r"\bu\.\s*a\.", re.IGNORECASE), "unter anderem"),
    (re.compile(r"\busw\.", re.IGNORECASE), "und so weiter"),
    (re.compile(r"\bca\.", re.IGNORECASE), "zirka"),
]


def is_supertonic_dir(path: str) -> bool:
    if not path or not os.path.isdir(path):
        return False
    return (
        os.path.isfile(os.path.join(path, "onnx", "vocoder.onnx"))
        and os.path.isfile(os.path.join(path, "onnx", "tts.json"))
    )


def is_supertonic_target(target: str, logical_id: str = "") -> bool:
    for candidate in (logical_id, target):
        c = (candidate or "").strip().rstrip("/")
        if not c:
            continue
        cl = c.lower()
        if cl in ("supertone/supertonic-3", "supertone/supertonic-2", "supertone/supertonic"):
            return True
        if is_supertonic_dir(c):
            return True
    return False


def download_supertonic3(repo_id: str = SUPERTONIC3_REPO_ID, local_files_only: bool = False) -> str:
    """Resolve or download Supertonic ONNX assets into the standard HuggingFace cache."""
    if is_supertonic_dir(repo_id):
        return repo_id
    from huggingface_hub import snapshot_download

    kwargs = {
        "repo_id": repo_id,
        "allow_patterns": _SUPERTONIC_ALLOW_PATTERNS,
        "local_files_only": bool(local_files_only),
    }
    if repo_id.strip().lower() == SUPERTONIC3_REPO_ID.lower():
        kwargs["revision"] = SUPERTONIC3_REVISION
    return snapshot_download(**kwargs)


def _num_to_words(n: int, lang: str) -> str:
    try:
        from num2words import num2words
        return str(num2words(n, lang=lang))
    except Exception:
        return str(n)


def _normalize_text(text: str, lang: str) -> str:
    t = text or ""
    # Targeted currency / symbol / abbreviation normalization (fixes 199,50 € & bzw. on German).
    if lang == "de":
        def _rep_eur(m: re.Match) -> str:
            val = int(m.group(1).replace(".", ""))
            euros = "ein" if val == 1 else _num_to_words(val, "de")
            cents = m.group(2)
            if cents is not None:
                c_val = int(cents.ljust(2, "0"))
                if c_val > 0:
                    return f"{euros} Euro {_num_to_words(c_val, 'de')}"
            return f"{euros} Euro"

        t = _DE_CURRENCY_RE.sub(_rep_eur, t)
        t = _PERCENT_RE.sub(r"\1 Prozent", t)
        for pat, rep in _DE_ABBREV_MAP:
            t = pat.sub(rep, t)
    elif lang == "en":
        def _rep_usd(m: re.Match) -> str:
            val = int(m.group(1).replace(",", ""))
            dollars = _num_to_words(val, "en")
            unit = "dollar" if val == 1 else "dollars"
            cents = m.group(2)
            if cents is not None:
                c_val = int(cents.ljust(2, "0"))
                if c_val > 0:
                    return f"{dollars} {unit} {_num_to_words(c_val, 'en')}"
            return f"{dollars} {unit}"

        t = _EN_CURRENCY_RE.sub(_rep_usd, t)
        t = _PERCENT_RE.sub(r"\1 percent", t)

    t = _unicode_normalize("NFKD", t)
    t = _EMOJI_RE.sub("", t)
    for k, v in {
        "\u2013": "-", "\u2011": "-", "\u2014": "-", "_": " ",
        "\u201c": '"', "\u201d": '"', "\u2018": "'", "\u2019": "'",
        "\u00b4": "'", "`": "'", "[": " ", "]": " ", "|": " ",
        "/": " ", "#": " ", "\u2192": " ", "\u2190": " ",
    }.items():
        t = t.replace(k, v)
    t = re.sub(r"[\u2665\u2606\u2661\u00a9\\]", "", t)
    t = t.replace("@", " at ")
    t = re.sub(r"\s+([,.!?;:])", r"\1", t)
    t = re.sub(r"\s+", " ", t).strip()
    if not t:
        return ""
    if not re.search(r"[.!?;:,'\"')\]}\u2026]$", t):
        t += "."
    eff_lang = lang if lang in SUPERTONIC3_LANGS else "en"
    return f"<{eff_lang}>{t}</{eff_lang}>"


def _split_by_words(text: str, max_len: int) -> list[str]:
    out: list[str] = []
    cur = ""
    for word in text.split():
        if len(word) > max_len:
            if cur:
                out.append(cur)
                cur = ""
            for i in range(0, len(word), max_len):
                out.append(word[i : i + max_len])
            continue
        if not cur:
            cur = word
        elif len(cur) + 1 + len(word) <= max_len:
            cur = f"{cur} {word}"
        else:
            out.append(cur)
            cur = word
    if cur:
        out.append(cur)
    return out


def _split_long_chunk(text: str, max_len: int = 260) -> list[str]:
    text = text.strip()
    if len(text) <= max_len:
        return [text] if text else []
    raw_parts = re.split(r"(?<=[.!?;:])\s+", text)
    parts: list[str] = []
    for p in raw_parts:
        p = p.strip()
        if not p:
            continue
        if len(p) <= max_len:
            parts.append(p)
        else:
            for cl in re.split(r"(?<=[,–—])\s+", p):
                cl = cl.strip()
                if not cl:
                    continue
                if len(cl) <= max_len:
                    parts.append(cl)
                else:
                    parts.extend(_split_by_words(cl, max_len))
    chunks: list[str] = []
    cur = ""
    for p in parts:
        if not cur:
            cur = p
        elif len(cur) + len(p) + 1 <= max_len:
            cur = f"{cur} {p}"
        else:
            chunks.append(cur)
            cur = p
    if cur:
        chunks.append(cur)
    return chunks or [text]


class Supertonic3TTS:
    """Drop-in CPU-ONNX TTS backend compatible with KittenReader's ModelManager."""

    def __init__(
        self,
        model_ref: str = SUPERTONIC3_REPO_ID,
        threads: int = 4,
        local_files_only: bool = False,
        total_step: int = SUPERTONIC3_STEPS,
    ) -> None:
        import onnxruntime as ort

        self.model_dir = download_supertonic3(model_ref, local_files_only=local_files_only)
        self.total_step = max(4, min(12, int(total_step)))
        onnx_dir = os.path.join(self.model_dir, "onnx")
        with open(os.path.join(onnx_dir, "tts.json"), "r", encoding="utf-8") as f:
            self.cfgs = json.load(f)
        with open(os.path.join(onnx_dir, "unicode_indexer.json"), "r", encoding="utf-8") as f:
            self.indexer = json.load(f)

        self.sample_rate = int(self.cfgs["ae"]["sample_rate"])
        self.base_chunk_size = int(self.cfgs["ae"]["base_chunk_size"])
        self.chunk_compress_factor = int(self.cfgs["ttl"]["chunk_compress_factor"])
        self.ldim = int(self.cfgs["ttl"]["latent_dim"])

        styles_dir = os.path.join(self.model_dir, "voice_styles")
        found_voices = [
            v for v in SUPERTONIC3_VOICES
            if os.path.isfile(os.path.join(styles_dir, f"{v}.json"))
        ] or list(SUPERTONIC3_VOICES)
        self.available_voices: dict[str, list[str]] = {
            lcode: list(found_voices) for lcode in SUPERTONIC3_LANGS
        }
        self._style_cache: dict[str, tuple[np.ndarray, np.ndarray]] = {}

        so = ort.SessionOptions()
        so.enable_cpu_mem_arena = True
        so.enable_mem_pattern = True
        so.intra_op_num_threads = max(1, int(threads))
        so.inter_op_num_threads = 1

        # Strictly CPUExecutionProvider: CoreML EP triggers dynamic-shape recompiles (~2.8 GB RAM).
        provs = ["CPUExecutionProvider"]
        self.dp_ort = ort.InferenceSession(os.path.join(onnx_dir, "duration_predictor.onnx"), so, providers=provs)
        self.text_enc_ort = ort.InferenceSession(os.path.join(onnx_dir, "text_encoder.onnx"), so, providers=provs)
        self.vector_est_ort = ort.InferenceSession(os.path.join(onnx_dir, "vector_estimator.onnx"), so, providers=provs)
        self.vocoder_ort = ort.InferenceSession(os.path.join(onnx_dir, "vocoder.onnx"), so, providers=provs)

        self.ro = ort.RunOptions()
        self.ro.add_run_config_entry("memory.enable_memory_arena_shrinkage", "cpu:0")

    def _get_style(self, voice: str) -> tuple[np.ndarray, np.ndarray]:
        key = voice if voice in SUPERTONIC3_VOICES else "M1"
        if key not in self._style_cache:
            path = os.path.join(self.model_dir, "voice_styles", f"{key}.json")
            if not os.path.isfile(path):
                key = "M1"
                path = os.path.join(self.model_dir, "voice_styles", "M1.json")
            with open(path, "r", encoding="utf-8") as f:
                st = json.load(f)
            ttl_dims = st["style_ttl"]["dims"]
            dp_dims = st["style_dp"]["dims"]
            ttl = np.array(st["style_ttl"]["data"], dtype=np.float32).reshape(1, ttl_dims[1], ttl_dims[2])
            dp = np.array(st["style_dp"]["data"], dtype=np.float32).reshape(1, dp_dims[1], dp_dims[2])
            self._style_cache[key] = (ttl, dp)
        return self._style_cache[key]

    def _encode_text(self, text: str, lang: str) -> tuple[np.ndarray, np.ndarray]:
        norm = _normalize_text(text, lang)
        if not norm:
            return np.zeros((1, 0), dtype=np.int64), np.zeros((1, 1, 0), dtype=np.float32)
        idx_len = len(self.indexer)
        ids = [self.indexer[ord(c)] for c in norm if ord(c) < idx_len and self.indexer[ord(c)] >= 0]
        if not ids:
            return np.zeros((1, 0), dtype=np.int64), np.zeros((1, 1, 0), dtype=np.float32)
        arr = np.array([ids], dtype=np.int64)
        mask = np.ones((1, 1, arr.shape[1]), dtype=np.float32)
        return arr, mask

    def _synth_one(self, chunk: str, voice: str, language: str, speed: float) -> np.ndarray:
        text_ids, text_mask = self._encode_text(chunk, language)
        if text_ids.shape[1] == 0:
            return np.zeros(0, dtype=np.float32)

        style_ttl, style_dp = self._get_style(voice)
        eff_speed = max(0.75, min(2.0, float(speed)))
        dur_onnx, *_ = self.dp_ort.run(
            None, {"text_ids": text_ids, "style_dp": style_dp, "text_mask": text_mask}, run_options=self.ro
        )
        dur_scaled = dur_onnx / eff_speed
        text_emb, *_ = self.text_enc_ort.run(
            None, {"text_ids": text_ids, "style_ttl": style_ttl, "text_mask": text_mask}, run_options=self.ro
        )

        wav_len = int(float(dur_scaled.max()) * self.sample_rate)
        chunk_size = self.base_chunk_size * self.chunk_compress_factor
        latent_len = max(1, (wav_len + chunk_size - 1) // chunk_size)
        latent_dim = self.ldim * self.chunk_compress_factor
        rng = np.random.default_rng(42)
        xt = rng.standard_normal((1, latent_dim, latent_len)).astype(np.float32)
        latent_mask = np.ones((1, 1, latent_len), dtype=np.float32)
        total_step_np = np.array([self.total_step], dtype=np.float32)
        for step in range(self.total_step):
            cur_step = np.array([step], dtype=np.float32)
            xt, *_ = self.vector_est_ort.run(
                None,
                {
                    "noisy_latent": xt,
                    "text_emb": text_emb,
                    "style_ttl": style_ttl,
                    "text_mask": text_mask,
                    "latent_mask": latent_mask,
                    "current_step": cur_step,
                    "total_step": total_step_np,
                },
                run_options=self.ro,
            )

        wav, *_ = self.vocoder_ort.run(None, {"latent": xt}, run_options=self.ro)
        n_samples = min(wav.shape[-1], max(1, int(self.sample_rate * float(dur_scaled[0]))))
        return np.clip(np.asarray(wav[0, :n_samples], dtype=np.float32), -1.0, 1.0).copy()

    def generate(
        self,
        text: str,
        voice: str = "M1",
        language: str = "de",
        speed: float = 1.1,
    ) -> np.ndarray:
        lang = (language or "de").strip().lower()
        max_len = 120 if lang in ("ko", "ja") else 260
        chunks = _split_long_chunk(text or "", max_len=max_len)
        if not chunks:
            return np.zeros(0, dtype=np.float32)
        if len(chunks) == 1:
            return self._synth_one(chunks[0], voice, lang, speed)
        parts: list[np.ndarray] = []
        gap = np.zeros(int(self.sample_rate * 0.14), dtype=np.float32)
        for idx, ch in enumerate(chunks):
            seg = self._synth_one(ch, voice, lang, speed)
            if seg.size == 0:
                continue
            if parts:
                parts.append(gap)
            parts.append(seg)
        return np.concatenate(parts) if parts else np.zeros(0, dtype=np.float32)
