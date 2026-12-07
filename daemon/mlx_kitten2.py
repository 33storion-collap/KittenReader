"""100% Zero-PyTorch Pure-MLX KittenTTS 2 Engine for Apple Silicon.

Combines:
- 2-bit lossless FastMLXBackend (Qwen3 1.7B LM + audio-only lm_head + Prefix-KV-Cache + async_eval)
- Pure-MLX S3Gen (2-Step MeanFlow in bfloat16 + HiFi-GAN in float32 + causal `inference_stream`)
- Lazy Pure-MLX S3TokenizerV2 + MLXXVectorSincNet + Pure-MLX Whisper (loaded only on refcache miss,
  immediately freed after saving to `~/.kitten-reader/voices/.refcache/` and `.transcripts/`)
- Rust `tokenizers` directly on `lm/tokenizer.json` (zero `transformers`, zero `torch`, zero `librosa`,
  zero `scipy`, zero `diffusers`).
"""

from __future__ import annotations

import gc
import hashlib
import json
import os
import pathlib
import re

import mlx.core as mx
import numpy as np
from huggingface_hub import hf_hub_download, snapshot_download

from mlx_fast import FastMLXBackend, load_kitten2_module

_prompt_mod = load_kitten2_module("prompt.py")
_tokens_mod = load_kitten2_module("tokens.py")
build_generation_prompt = _prompt_mod.build_generation_prompt
build_reference_prefix = _prompt_mod.build_reference_prefix
TokenMap = _tokens_mod.TokenMap

_EXPR_RE = re.compile(r"(^\s*\[[^\]]+\]|<[^>]+>|\(\(\(.*?\)\)\))")


def _has_expression_tag(text: str) -> bool:
    return bool(_EXPR_RE.search(text or ""))


def _split_by_words(text: str, max_chars: int) -> list[str]:
    out: list[str] = []
    cur = ""
    for word in text.split():
        if len(word) > max_chars:
            if cur:
                out.append(cur)
                cur = ""
            for i in range(0, len(word), max_chars):
                out.append(word[i : i + max_chars])
            continue
        if not cur:
            cur = word
        elif len(cur) + 1 + len(word) <= max_chars:
            cur = f"{cur} {word}"
        else:
            out.append(cur)
            cur = word
    if cur:
        out.append(cur)
    return out


def _split_long_sentence(sent: str, max_chars: int) -> list[str]:
    if len(sent) <= max_chars:
        return [sent]
    clauses = re.split(r"(?<=[,;:–—])\s+", sent)
    pieces: list[str] = []
    for cl in clauses:
        if len(cl) <= max_chars:
            pieces.append(cl)
        else:
            pieces.extend(_split_by_words(cl, max_chars))
    out: list[str] = []
    cur = ""
    for cl in pieces:
        if not cur:
            cur = cl
        elif len(cur) + 1 + len(cl) <= max_chars:
            cur = f"{cur} {cl}"
        else:
            out.append(cur)
            cur = cl
    if cur:
        out.append(cur)
    return out


def _split_for_synthesis(text: str, max_chars: int = 380, min_chars: int = 130) -> list[str]:
    s = " ".join((text or "").split())
    if not s:
        return []
    if len(s) <= max_chars:
        return [s]
    raw_sentences = re.split(r"(?<=[.!?…])\s+", s)
    sentences: list[str] = []
    for sent in raw_sentences:
        sentences.extend(_split_long_sentence(sent, max_chars))
    chunks: list[str] = []
    cur = ""
    for sent in sentences:
        if not cur:
            cur = sent
        elif len(cur) + 1 + len(sent) <= max_chars:
            cur = f"{cur} {sent}"
        else:
            chunks.append(cur)
            cur = sent
    if cur:
        if chunks and len(cur) < min_chars and len(chunks[-1]) + 1 + len(cur) <= max_chars:
            chunks[-1] = f"{chunks[-1]} {cur}"
        else:
            chunks.append(cur)
    return chunks


def _join_chunks(wavs: list[np.ndarray], sr: int, gap_s: float = 0.08) -> np.ndarray | None:
    non_empty = [np.asarray(w, dtype=np.float32) for w in wavs if w is not None and len(w) > 0]
    if not non_empty:
        return None
    if len(non_empty) == 1:
        return non_empty[0]
    gap = np.zeros(max(0, int(round(gap_s * sr))), dtype=np.float32)
    parts: list[np.ndarray] = []
    for idx, w in enumerate(non_empty):
        if idx > 0 and gap.size > 0:
            parts.append(gap)
        parts.append(w)
    return np.concatenate(parts)
from mlx_s3.loader import (
    CFM_TIMESTEPS,
    CHATTERBOX_REPO,
    DECODER_COND_SECONDS,
    DECODER_MIN_SECONDS,
    S3GEN_SIL,
    S3GEN_SR,
    S3GEN_WEIGHTS,
    S3_SR,
    SPEECH_VOCAB_SIZE,
    load_mlx_campplus,
    load_mlx_s3gen,
    load_mlx_s3tokenizer,
    tokenize_audio_16k,
)
from mlx_s3.resample import resample_audio_array
from mlx_speaker import MLXXVectorSincNet, load_audio_mono

TOKENS_PER_SECOND = 25
CHARS_PER_SECOND = 20.0
CHUNK_BUDGET_SLACK = 1.8
MIN_CHUNK_BUDGET = 200
WHISPER_MLX_REPO = "mlx-community/whisper-small-mlx"

ADVANCED_OPTIONS = {
    "repetition_penalty": 1.1,
    "repetition_window": None,
    "token_run_penalty": 1.3,
    "token_run_grace": 10,
    "chunk_chars": None,
    "chunk_min_chars": None,
    "chunk_gap_s": 0.08,
    "use_emotion": None,
    "seed": None,
}


def _file_fingerprint(path: str) -> tuple[int, int]:
    st = os.stat(path)
    return (st.st_mtime_ns, st.st_size)


def _file_sha256(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            buf = f.read(1 << 20)
            if not buf:
                break
            h.update(buf)
    return h.hexdigest()


class PureMLXWhisperTranscriber:
    """Zero-PyTorch, zero-ffmpeg, zero-librosa Whisper transcriber on Apple Silicon Metal."""

    def __init__(self, cache_dir: str, repo_id: str = WHISPER_MLX_REPO) -> None:
        self.cache_dir = cache_dir
        self.repo_id = repo_id
        self.current_lang = "en"

    def set_language(self, lang: str) -> None:
        self.current_lang = (lang or "en").strip().lower()

    def _cache_path(self, wav_path: str, lang: str) -> str:
        real = os.path.realpath(wav_path)
        digest = hashlib.sha256(f"{real}|{lang}".encode("utf-8")).hexdigest()[:24]
        return os.path.join(self.cache_dir, f"{digest}.json")

    def _read_cache(self, wav_path: str, lang: str) -> str | None:
        try:
            st = os.stat(wav_path)
            with open(self._cache_path(wav_path, lang), encoding="utf-8") as f:
                data = json.load(f)
            if (
                data.get("mtime_ns") == st.st_mtime_ns
                and data.get("size") == st.st_size
                and isinstance(data.get("text"), str)
                and data["text"].strip()
            ):
                return data["text"].strip()
        except Exception:
            pass
        return None

    def _write_cache(self, wav_path: str, lang: str, text: str) -> None:
        try:
            st = os.stat(wav_path)
            os.makedirs(self.cache_dir, mode=0o700, exist_ok=True)
            with open(self._cache_path(wav_path, lang), "w", encoding="utf-8") as f:
                json.dump(
                    {"mtime_ns": st.st_mtime_ns, "size": st.st_size, "lang": lang, "text": text},
                    f,
                    ensure_ascii=False,
                )
        except Exception:
            pass

    def __call__(self, wav_path: str) -> str:
        lang = self.current_lang or "en"
        cached = self._read_cache(wav_path, lang)
        if cached:
            return cached

        from mlx_s3.whisper_mlx.audio import N_FRAMES, log_mel_spectrogram, pad_or_trim
        from mlx_s3.whisper_mlx.decoding import DecodingOptions, decode as whisper_decode
        from mlx_s3.whisper_mlx.load_models import load_model

        wav16 = load_audio_mono(str(wav_path), 16000)
        # Reference clips are 5-30s, which fits in a single 30s Whisper window!
        wav16 = wav16[: 30 * 16000]
        model = None
        try:
            model = load_model(self.repo_id, dtype=mx.float16)
            mel = log_mel_spectrogram(mx.array(wav16), n_mels=model.dims.n_mels, padding=0)
            mel = pad_or_trim(mel, N_FRAMES, axis=-2).astype(mx.float16)
            opts = DecodingOptions(
                task="transcribe",
                language=lang if len(lang) == 2 else None,
                temperature=0.0,
                fp16=True,
                without_timestamps=True,
            )
            res = whisper_decode(model, mel, opts)
            transcript = (res.text or "").strip()
        finally:
            del model
            gc.collect()
            mx.clear_cache()

        if transcript:
            self._write_cache(wav_path, lang, transcript)
        return transcript


class PureMLXS3Codec:
    """Zero-PyTorch Pure-MLX S3Gen codec with lazy S3TokenizerV2 & persistent disk refcache."""

    sample_rate = S3GEN_SR

    def __init__(
        self,
        refcache_dir: str,
        cache_dir: str | None = None,
        flow_bf16: bool = True,
        hifi_fp16: bool = False,
    ) -> None:
        self.refcache_dir = refcache_dir
        os.makedirs(self.refcache_dir, mode=0o700, exist_ok=True)
        self.weights_path = hf_hub_download(
            repo_id=CHATTERBOX_REPO, filename=S3GEN_WEIGHTS, cache_dir=cache_dir
        )
        self.s3gen = load_mlx_s3gen(self.weights_path, flow_bf16=flow_bf16, hifi_fp16=hifi_fp16)
        self._ref_cache: dict[tuple[str, bool], dict[str, mx.array]] = {}

    def _tokenize_16k_lazy(self, wav_16k: np.ndarray) -> list[int]:
        tok = load_mlx_s3tokenizer(self.weights_path)
        try:
            return tokenize_audio_16k(tok, wav_16k)
        finally:
            del tok
            gc.collect()
            mx.clear_cache()

    def encode_reference(self, wav_path: str) -> list[int]:
        key = _file_sha256(str(wav_path))
        fp = os.path.join(self.refcache_dir, f"tok_{key}.npy")
        if os.path.isfile(fp):
            return np.load(fp).astype(np.int32).tolist()
        wav16 = load_audio_mono(str(wav_path), S3_SR)
        toks = self._tokenize_16k_lazy(wav16)
        tmp = f"{fp}.{os.getpid()}.tmp.npy"
        np.save(tmp, np.asarray(toks, dtype=np.int32))
        os.replace(tmp, fp)
        return toks

    def reference_conditioning(self, wav_path: str, normalize_ref: bool = False) -> dict[str, mx.array]:
        spath = os.path.realpath(str(wav_path))
        norm = bool(normalize_ref)
        fp_stat = _file_fingerprint(spath)
        cache_key = (spath, fp_stat, norm)
        if cache_key in self._ref_cache:
            return self._ref_cache[cache_key]

        key = _file_sha256(spath)
        prefix = "cond_mlx_norm_" if norm else "cond_mlx_"
        fp = os.path.join(self.refcache_dir, f"{prefix}{key}.npz")
        if os.path.isfile(fp):
            with np.load(fp) as z:
                ref = {k: mx.array(np.array(z[k])) for k in z.files}
            mx.eval(ref)
            for old_k in [k for k in self._ref_cache if len(k) == 3 and k[0] == spath and k[2] == norm and k[1] != fp_stat]:
                self._ref_cache.pop(old_k, None)
            self._ref_cache[cache_key] = ref
            return ref

        wav24 = load_audio_mono(spath, S3GEN_SR)
        if len(wav24) == 0:
            raise ValueError(f"reference audio is empty: {spath}")
        if norm:
            # Level reference audio to ~-18 dBFS active RMS when Model Normalize is enabled,
            # so quiet/loud mic recordings and built-in voices produce uniform S3Gen loudness.
            wav24 = wav24 - float(np.mean(wav24, dtype=np.float64))
            active = wav24[np.abs(wav24) > 0.015]
            src = active if active.size >= 256 else wav24
            ref_rms = float(np.sqrt(np.mean(src.astype(np.float64) ** 2)))
            if ref_rms >= 1e-4:
                target_rms = 10.0 ** (-18.0 / 20.0)
                gain_db = max(-9.0, min(14.0, float(20.0 * np.log10(target_rms / ref_rms))))
                wav24 = np.clip(wav24 * float(10.0 ** (gain_db / 20.0)), -0.95, 0.95).astype(np.float32)
        min_len = int(DECODER_MIN_SECONDS * S3GEN_SR)
        if len(wav24) < min_len:
            wav24 = np.tile(wav24, int(np.ceil(min_len / float(len(wav24)))))
        wav24 = wav24[: int(DECODER_COND_SECONDS * S3GEN_SR)]
        wav16 = resample_audio_array(wav24, S3GEN_SR, S3_SR)
        toks_10s = self._tokenize_16k_lazy(wav16)

        camp = load_mlx_campplus(self.weights_path)
        try:
            ref = self.s3gen.embed_ref(
                mx.array(wav24),
                S3GEN_SR,
                ref_speech_tokens=mx.array([toks_10s], dtype=mx.int32),
                speaker_encoder=camp,
            )
            mx.eval(ref)
        finally:
            del camp
            gc.collect()
            mx.clear_cache()
        save_dict = {k: np.asarray(v) for k, v in ref.items()}
        tmp = f"{fp}.{os.getpid()}.tmp.npz"
        np.savez(tmp, **save_dict)
        os.replace(tmp, fp)
        for old_k in [k for k in self._ref_cache if len(k) == 3 and k[0] == spath and k[2] == norm and k[1] != fp_stat]:
            self._ref_cache.pop(old_k, None)
        self._ref_cache[cache_key] = ref
        return ref

    def decode(self, ref_conditioning: dict[str, mx.array], audio_ids: list[int]) -> np.ndarray | None:
        valid = [t for t in audio_ids if 0 <= t < SPEECH_VOCAB_SIZE]
        if not valid:
            return None
        # Flush LM Metal cache buffers before S3Gen/HiFi-GAN allocates waveform tensors.
        mx.clear_cache()
        toks = mx.array([valid + [S3GEN_SIL, S3GEN_SIL, S3GEN_SIL]], dtype=mx.int32)
        wav, _ = self.s3gen.inference(toks, ref_dict=ref_conditioning, n_cfm_timesteps=CFM_TIMESTEPS)
        mx.eval(wav)
        out = np.asarray(wav[0], dtype=np.float32).copy()
        del wav, toks
        mx.clear_cache()
        return out


class PureMLXKitten2:
    """Zero-PyTorch Pure-MLX drop-in engine for KittenML/kitten-tts-2 on Apple Silicon."""

    def __init__(
        self,
        repo_id_or_dir: str,
        refcache_dir: str,
        transcript_cache_dir: str,
        max_prefix_cache: int = 2,
        flow_bf16: bool = True,
        hifi_fp16: bool = False,
        cache_dir: str | None = None,
        max_chunk_chars: int | None = None,
    ) -> None:
        if os.path.isdir(repo_id_or_dir):
            self.repo_dir = pathlib.Path(repo_id_or_dir)
        else:
            # Prefer already-cached local snapshot immediately (zero network calls in offline mode).
            local = None
            try:
                cfg_fp = hf_hub_download(
                    repo_id=repo_id_or_dir,
                    filename="config.json",
                    cache_dir=cache_dir,
                    local_files_only=True,
                )
                cand = pathlib.Path(cfg_fp).parent
                if (cand / "lm" / "model-ternary.safetensors").is_file():
                    local = str(cand)
            except Exception:
                pass
            if local is None:
                local = snapshot_download(
                    repo_id=repo_id_or_dir,
                    cache_dir=cache_dir,
                    allow_patterns=["config.json", "lm/*", "speaker/*", "voices/*"],
                )
            self.repo_dir = pathlib.Path(local)

        with open(self.repo_dir / "config.json", encoding="utf-8") as f:
            self.config = json.load(f)

        self.backend = "mlx"
        self.weights = self.config.get("default_weights", "packed")
        self.token_map = TokenMap.from_config(self.config)
        gen = self.config.get("generation", {})
        self.decode_presets = self.config.get("decode_presets", {})
        self.default_preset = self.config.get("default_preset", "stable")
        self.emotion_control = gen.get("emotion_control")
        self.repetition_window = gen.get("repetition_window")
        self.use_reference_prompt = gen.get("use_reference_prompt", True)
        cfg_chunk = int(gen.get("chunk_chars", 380))
        cfg_min = int(gen.get("chunk_min_chars", 130))
        if max_chunk_chars is not None and max_chunk_chars > 0:
            self.chunk_chars = min(cfg_chunk, int(max_chunk_chars))
            self.chunk_min_chars = min(cfg_min, max(60, self.chunk_chars // 2))
        else:
            self.chunk_chars = cfg_chunk
            self.chunk_min_chars = cfg_min
        self.refcache_dir = refcache_dir

        self.tokenizer = None
        self.model = FastMLXBackend(self, max_prefix_cache=max_prefix_cache)
        self.codec = PureMLXS3Codec(
            refcache_dir=refcache_dir,
            cache_dir=cache_dir,
            flow_bf16=flow_bf16,
            hifi_fp16=hifi_fp16,
        )
        self._spk_weights = str(self.repo_dir / self.config.get("speaker_embedding", "speaker/model.safetensors"))
        self._spk_encoder = MLXXVectorSincNet(self._spk_weights)
        self.transcriber = PureMLXWhisperTranscriber(cache_dir=transcript_cache_dir)
        self.voices = self._load_voices()
        self._reference_cache: dict = {}

    @property
    def sample_rate(self) -> int:
        return self.codec.sample_rate

    @property
    def available_voices(self) -> list[str]:
        return list(self.voices)

    def _weights_path(self, name: str) -> pathlib.Path:
        if name == "packed" and "lm_packed" in self.config:
            return self.repo_dir / self.config["lm_packed"]
        return self.repo_dir / self.config.get("lm_dir", "lm") / "model-ternary.safetensors"

    def _load_voices(self) -> dict:
        vp = self.repo_dir / self.config.get("voices", "voices/voices.json")
        if not vp.is_file():
            return {}
        with open(vp, encoding="utf-8") as f:
            entries = json.load(f)
        root = vp.parent
        return {
            name: {
                **spec,
                "reference": str(root / spec["reference"]),
                "artifacts": str(root / spec["artifacts"]),
            }
            for name, spec in entries.items()
        }

    def _cached_speaker_embedding(self, wav_path: str) -> np.ndarray:
        os.makedirs(self.refcache_dir, mode=0o700, exist_ok=True)
        key = _file_sha256(str(wav_path))
        fp = os.path.join(self.refcache_dir, f"spk_{key}.npy")
        if os.path.isfile(fp):
            return np.load(fp).astype(np.float32)
        emb = self._spk_encoder(wav_path)
        tmp = f"{fp}.{os.getpid()}.tmp.npy"
        np.save(tmp, emb)
        os.replace(tmp, fp)
        return emb

    def _build_reference(self, embedding, reference_tokens, transcript, reference_wav, normalize_ref: bool = False):
        transcript_ids = self.tokenizer.encode(transcript.strip(), add_special_tokens=False)
        return {
            "prefix": build_reference_prefix(self.token_map, transcript_ids, reference_tokens),
            "embedding": self.model.speaker_embedding(np.asarray(embedding, np.float32)),
            "conditioning": self.codec.reference_conditioning(reference_wav, normalize_ref=normalize_ref),
            "transcript": transcript,
        }

    def _speaker(self, voice=None, reference=None, reference_text=None, normalize_ref: bool = False):
        norm = bool(normalize_ref)
        if reference is not None:
            if not os.path.isfile(reference):
                raise FileNotFoundError(f"Referenz-Audio nicht gefunden: {reference}")
            real_ref = os.path.realpath(reference)
            fp_stat = _file_fingerprint(real_ref)
            explicit_text = reference_text.strip() if isinstance(reference_text, str) and reference_text.strip() else None
            eff_lang = None if explicit_text else (getattr(self.transcriber, "current_lang", None) or "en")
            key = ("clone", real_ref, fp_stat, explicit_text, eff_lang, norm)
            if key not in self._reference_cache:
                transcript = explicit_text
                if not transcript:
                    transcript = self.transcriber(reference)
                    if not (transcript and transcript.strip()):
                        raise ValueError(f"Keine Sprache im Referenz-Audio erkannt: {reference}")
                for old_k in [
                    k for k in self._reference_cache
                    if isinstance(k, tuple) and len(k) >= 3 and k[:2] == ("clone", real_ref) and k[2] != fp_stat
                ]:
                    self._reference_cache.pop(old_k, None)
                self._reference_cache[key] = self._build_reference(
                    embedding=self._cached_speaker_embedding(reference),
                    reference_tokens=self.codec.encode_reference(reference),
                    transcript=transcript,
                    reference_wav=reference,
                    normalize_ref=norm,
                )
            return self._reference_cache[key]

        vname = voice or self.config.get("default_voice")
        if vname not in self.voices:
            vname = self.config.get("default_voice") or next(iter(self.voices))
        key = ("voice", vname, norm)
        if key not in self._reference_cache:
            spec = self.voices[vname]
            art = np.load(spec["artifacts"])
            self._reference_cache[key] = self._build_reference(
                embedding=art["embedding"],
                reference_tokens=art["reference_tokens"].tolist(),
                transcript=spec["transcript"],
                reference_wav=spec["reference"],
                normalize_ref=norm,
            )
        return self._reference_cache[key]

    def _resolve_advanced(self, advanced=None) -> dict:
        res = dict(ADVANCED_OPTIONS)
        if advanced:
            for k, v in advanced.items():
                if v is not None:
                    res[k] = v
        if res["repetition_window"] is None:
            res["repetition_window"] = self.repetition_window
        if res["chunk_chars"] is None:
            res["chunk_chars"] = self.chunk_chars
        if res["chunk_min_chars"] is None:
            res["chunk_min_chars"] = self.chunk_min_chars
        return res

    def _chunk_budget(self, chunk: str, max_new_tokens: int, single_chunk: bool) -> int:
        if single_chunk:
            return int(max_new_tokens)
        expected = len(chunk) / CHARS_PER_SECOND * TOKENS_PER_SECOND * CHUNK_BUDGET_SLACK
        return max(MIN_CHUNK_BUDGET, min(int(max_new_tokens), int(expected)))

    def _prepare_chunks(self, text: str, normalize: bool, options: dict):
        spoken = " ".join((text or "").split())
        if normalize and spoken:
            try:
                text_mod = load_kitten2_module("text.py")
                spoken = text_mod.normalize_text(spoken, normalize=True)
            except Exception:
                pass
        if not spoken:
            raise ValueError("no text to speak")
        chunks = _split_for_synthesis(
            spoken, max_chars=options["chunk_chars"], min_chars=options["chunk_min_chars"]
        )
        use_emotion = options["use_emotion"]
        if use_emotion is None:
            use_emotion = _has_expression_tag(text)
        emotion_ids = (
            self.tokenizer.encode(self.emotion_control, add_special_tokens=False)
            if (self.emotion_control and use_emotion)
            else None
        )
        return chunks, emotion_ids

    def generate(
        self,
        text: str,
        voice: str | None = None,
        reference: str | None = None,
        reference_text: str | None = None,
        preset: str | None = None,
        max_new_tokens: int = 1000,
        normalize: bool = False,
        normalize_ref: bool = False,
        advanced: dict | None = None,
    ) -> np.ndarray:
        options = self._resolve_advanced(advanced)
        if options["seed"] is not None:
            self.model.seed(int(options["seed"]))
        ref = self._speaker(
            voice=voice,
            reference=reference,
            reference_text=reference_text,
            normalize_ref=normalize_ref,
        )
        settings = dict(self.decode_presets[preset or self.default_preset])
        chunks, emotion_ids = self._prepare_chunks(text, normalize=normalize, options=options)

        wavs = []
        for ch in chunks:
            budget = self._chunk_budget(ch, max_new_tokens, single_chunk=(len(chunks) == 1))
            prompt = build_generation_prompt(
                self.token_map,
                self.tokenizer.encode(ch, add_special_tokens=False),
                reference_prefix=ref["prefix"] if self.use_reference_prompt else None,
                emotion_ids=emotion_ids,
            )
            audio_ids = self.model.generate_tokens(prompt, ref["embedding"], settings, budget, options)
            wav = self.codec.decode(ref["conditioning"], audio_ids)
            if wav is not None:
                wavs.append(wav)
        joined = _join_chunks(wavs, self.sample_rate, gap_s=options["chunk_gap_s"])
        if joined is None:
            raise RuntimeError("Modell hat keine Audio-Tokens erzeugt.")
        return joined

    def generate_pcm_stream(
        self,
        text: str,
        voice: str | None = None,
        reference: str | None = None,
        reference_text: str | None = None,
        preset: str | None = None,
        max_new_tokens: int = 1000,
        normalize: bool = False,
        normalize_ref: bool = False,
        first_emit_tokens: int = 0,
        advanced: dict | None = None,
    ):
        """Yield one clean full-chunk `(pcm_float32, is_final)` waveform per chunk without mid-word splices."""
        _ = first_emit_tokens  # Kept in signature for caller compatibility; full-chunk decode prevents splice cuts & underruns.
        options = self._resolve_advanced(advanced)
        if options["seed"] is not None:
            self.model.seed(int(options["seed"]))
        ref = self._speaker(
            voice=voice,
            reference=reference,
            reference_text=reference_text,
            normalize_ref=normalize_ref,
        )
        settings = dict(self.decode_presets[preset or self.default_preset])
        chunks, emotion_ids = self._prepare_chunks(text, normalize=normalize, options=options)

        gap_samples = max(0, int(round(float(options["chunk_gap_s"]) * self.sample_rate)))
        gap = np.zeros(gap_samples, dtype=np.float32) if gap_samples > 0 else None
        pending: np.ndarray | None = None

        for ch in chunks:
            budget = self._chunk_budget(ch, max_new_tokens, single_chunk=(len(chunks) == 1))
            prompt = build_generation_prompt(
                self.token_map,
                self.tokenizer.encode(ch, add_special_tokens=False),
                reference_prefix=ref["prefix"] if self.use_reference_prompt else None,
                emotion_ids=emotion_ids,
            )
            audio_ids = self.model.generate_tokens(prompt, ref["embedding"], settings, budget, options)
            wav = self.codec.decode(ref["conditioning"], audio_ids)
            if wav is None or wav.size == 0:
                continue
            wav_f32 = np.asarray(wav, dtype=np.float32)
            if pending is not None:
                out_blk = np.concatenate((pending, gap)) if gap is not None else pending
                yield out_blk, False
            pending = wav_f32

        if pending is None:
            raise RuntimeError("Modell hat keine Audio-Tokens erzeugt.")
        yield pending, True
