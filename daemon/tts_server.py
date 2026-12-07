#!/usr/bin/env python3
"""Warm Unix-socket TTS daemon for KittenTTS 2 (Apple Silicon Pure-MLX Zero-PyTorch, isolated idle-TTL worker, ONNX-first)."""

import base64
from contextlib import contextmanager
import ctypes
import fcntl
import gc
import importlib.util
import inspect
import json
import os
import platform
import re
import select
import signal
import socket
import subprocess
import sys
sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
import tempfile
import time

SOCK_DIR = os.path.expanduser("~/.kitten-reader")
SOCK_PATH = os.path.join(SOCK_DIR, "tts.sock")
PID_PATH = os.path.join(SOCK_DIR, "daemon.pid")
INSTANCE_LOCK_PATH = os.path.join(SOCK_DIR, "daemon.instance.lock")
TRANSCRIPT_CACHE_DIR = os.path.join(SOCK_DIR, "voices", ".transcripts")
REFCACHE_DIR = os.path.join(SOCK_DIR, "voices", ".refcache")
VOICES_CACHE_PATH = os.path.join(SOCK_DIR, "voices", ".voices_cache.json")

DEFAULT_MODEL = os.environ.get("KITTEN_MODEL", "KittenML/kitten-tts-2-nano")
DEFAULT_VOICE = os.environ.get("KITTEN_VOICE", "Paul")
DEFAULT_LANG = os.environ.get("KITTEN_LANG", "de")
SPEED_MIN = 0.70
SPEED_MAX = 2.00
LIVE_TARGET_DBFS = -15.2  # Lands ITU-R BS.1770-4 integrated loudness cleanly at ~-17.5 to -18.8 LUFS
LIVE_CEIL = 0.85114  # -1.4 dBTP soft-knee ceiling (leaves transient headroom for AVAudioUnitTimePitch)


def _clamp_speed(val) -> float:
    try:
        s = float(val)
    except (TypeError, ValueError):
        s = 1.1
    return max(SPEED_MIN, min(SPEED_MAX, round(s, 3)))


def _normalize_live_audio(audio, fixed_gain: float | None = None):
    """DC-remove, level active speech to ~-15.2 dBFS RMS (~-18 LUFS), and apply -1.4 dBTP soft-knee ceiling."""
    import numpy as np

    x = np.asarray(audio, dtype=np.float32)
    if x.size == 0:
        return x, (1.0 if fixed_gain is None else float(fixed_gain))

    x = x - float(np.mean(x, dtype=np.float64))

    if fixed_gain is not None:
        gain = float(fixed_gain)
    else:
        abs_x = np.abs(x)
        active = x[abs_x > 0.015]
        src = active if active.size >= 256 else x
        rms = float(np.sqrt(np.mean(src.astype(np.float64) ** 2)))
        if rms < 1e-4:
            return np.clip(x, -LIVE_CEIL, LIVE_CEIL).astype(np.float32, copy=False), 1.0
        target_rms = 10.0 ** (LIVE_TARGET_DBFS / 20.0)
        gain_db = max(-9.0, min(12.0, float(20.0 * np.log10(target_rms / rms))))
        gain = float(10.0 ** (gain_db / 20.0))

    y = x * gain
    peak = float(np.max(np.abs(y)))
    if peak > LIVE_CEIL:
        thresh = LIVE_CEIL * 0.85
        knee = LIVE_CEIL * 0.15
        ab = np.abs(y)
        excess = np.maximum(0.0, ab - thresh)
        y = np.sign(y) * np.where(
            ab > thresh,
            thresh + knee * np.tanh(excess / knee),
            ab,
        )
    return np.clip(y, -0.999, 0.999).astype(np.float32, copy=False), gain

NANO_REPO_ID = "KittenML/kitten-tts-2-nano"
TERNARY_REPO_ID = "KittenML/kitten-tts-2"
SUPERTONIC3_REPO_ID = "Supertone/supertonic-3"

IS_APPLE_SILICON = (platform.system() == "Darwin" and platform.machine() == "arm64")


def _sysctl_int(libc, name: str) -> int | None:
    try:
        val = ctypes.c_uint64(0)
        size = ctypes.c_size_t(ctypes.sizeof(val))
        if libc.sysctlbyname(name.encode("ascii"), ctypes.byref(val), ctypes.byref(size), None, 0) == 0:
            if size.value == 4:
                val32 = ctypes.c_uint32(0)
                size32 = ctypes.c_size_t(4)
                libc.sysctlbyname(name.encode("ascii"), ctypes.byref(val32), ctypes.byref(size32), None, 0)
                return int(val32.value)
            return int(val.value)
    except Exception:
        pass
    return None


def _sysctl_str(libc, name: str) -> str:
    try:
        size = ctypes.c_size_t(0)
        if libc.sysctlbyname(name.encode("ascii"), None, ctypes.byref(size), None, 0) == 0 and 0 < size.value < 256:
            buf = ctypes.create_string_buffer(size.value)
            if libc.sysctlbyname(name.encode("ascii"), buf, ctypes.byref(size), None, 0) == 0:
                return buf.value.decode("utf-8", errors="ignore").strip()
    except Exception:
        pass
    return ""


def estimate_model_profiles(hw: dict) -> dict:
    """Estimate per-model warm TTFA, active RAM, 1.6x RTF, and fit for this Mac (calibrated on M2 Pro)."""
    chip = str(hw.get("chip") or "").lower()
    ram_gb = int(hw.get("ramGB") or 16)
    p_cores = max(1, int(hw.get("pCores") or 4))
    is_as = bool(hw.get("appleSilicon"))

    # Approximate unified memory bandwidth (GB/s) relative to M2 Pro (200 GB/s baseline).
    if not is_as:
        bw_factor = 0.45
    elif "ultra" in chip:
        bw_factor = 3.2
    elif "max" in chip:
        bw_factor = 2.0
    elif "pro" in chip:
        bw_factor = 1.15 if ("m4" in chip or "m5" in chip) else (0.95 if "m3" in chip else 1.0)
    else:
        # Base M1 (68 GB/s), M2 (100 GB/s), M3 (100 GB/s), M4 (120 GB/s)
        bw_factor = 0.62 if ("m4" in chip or "m5" in chip) else (0.52 if ("m2" in chip or "m3" in chip) else 0.38)

    cpu_factor = max(0.55, min(1.35, (p_cores / 6.0) * (1.12 if ("m5" in chip or "m4" in chip or "m3" in chip) else 1.0)))
    ternary_ram_mb = 1055 if ram_gb <= 16 else 1110
    ternary_fit = "tight" if ram_gb <= 10 else ("good" if ram_gb <= 16 else "optimal")

    return {
        NANO_REPO_ID: {
            "ttfaMs": int(round(270 / cpu_factor)),
            "ramMB": 104,
            "downloadMB": 40,
            "rtf16x": round(0.06 / cpu_factor, 2),
            "fit": "optimal",
        },
        "KittenML/kitten-tts-2-mini": {
            "ttfaMs": int(round(850 / cpu_factor)),
            "ramMB": 176,
            "downloadMB": 97,
            "rtf16x": round(0.26 / cpu_factor, 2),
            "fit": "optimal",
        },
        SUPERTONIC3_REPO_ID: {
            "ttfaMs": int(round(725 / cpu_factor)),
            "ramMB": 368,
            "downloadMB": 383,
            "rtf16x": round(0.16 / cpu_factor, 2),
            "fit": "optimal" if ram_gb >= 8 else "good",
        },
        TERNARY_REPO_ID: {
            "ttfaMs": int(round(460 / max(0.45, bw_factor ** 0.55))),
            "ramMB": ternary_ram_mb,
            "downloadMB": 1840,
            "rtf16x": round(0.37 / max(0.42, bw_factor ** 0.72), 2),
            "fit": ternary_fit,
        },
        "__custom_voice_cloning__": {
            "ttfaMs": int(round(480 / max(0.45, bw_factor ** 0.55))),
            "ramMB": ternary_ram_mb,
            "downloadMB": 1840,
            "rtf16x": round(0.37 / max(0.42, bw_factor ** 0.72), 2),
            "fit": ternary_fit,
        },
    }


def _mini_threads_for_pcores(p_cores: int) -> int:
    """Scale P-core ONNX threads dynamically across Base/Pro/Max/Ultra without cross-die UltraFusion penalty."""
    if p_cores <= 4:
        return max(2, p_cores - 1)
    if p_cores == 5:
        return 4
    if p_cores < 10:
        return 6
    return 8


def detect_hardware_profile() -> dict:
    """Auto-tune threads, caches, and Idle-TTL across Apple M1-M5+ (8 GB Air to 192 GB Ultra) & Intel Macs."""
    total_cores = os.cpu_count() or 4
    p_cores = max(1, total_cores // 2)
    e_cores = max(0, total_cores - p_cores)
    p_cluster: int | None = None
    e_cluster: int | None = None
    ram_gb = 16
    chip = platform.processor() or platform.machine()

    if platform.system() == "Darwin":
        try:
            libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
            ncpu = _sysctl_int(libc, "hw.ncpu")
            if ncpu:
                total_cores = ncpu
            mem = _sysctl_int(libc, "hw.memsize")
            if mem:
                ram_gb = max(4, int(round(mem / float(1024 ** 3))))
            brand = _sysctl_str(libc, "machdep.cpu.brand_string")
            if brand:
                chip = brand
            pc = _sysctl_int(libc, "hw.perflevel0.physicalcpu")
            ec = _sysctl_int(libc, "hw.perflevel1.physicalcpu")
            pcl = _sysctl_int(libc, "hw.perflevel0.cpusperl2")
            ecl = _sysctl_int(libc, "hw.perflevel1.cpusperl2")
            if pc:
                p_cores = pc
            if ec is not None:
                e_cores = ec
            if pcl:
                p_cluster = pcl
            if ecl:
                e_cluster = ecl
        except Exception:
            pass

    if ram_gb <= 10:
        tier = "compact"
        idle_ttl_s = 60
        mlx_cache_limit_mb = 64
        max_ref_cache = 2
    elif ram_gb <= 26:
        tier = "balanced"
        idle_ttl_s = 120
        mlx_cache_limit_mb = 64 if ram_gb <= 16 else 128
        max_ref_cache = 4
    else:
        tier = "studio"
        idle_ttl_s = 300
        mlx_cache_limit_mb = 256
        max_ref_cache = 8

    env_ttl = os.environ.get("KITTEN_IDLE_TTL_S")
    if env_ttl is not None:
        try:
            idle_ttl_s = max(0, int(env_ttl))
        except ValueError:
            pass

    if IS_APPLE_SILICON:
        env_ecores = os.environ.get("KITTEN_NANO_ECORES", "1").strip().lower()
        nano_use_ecores = (e_cores >= 2) and (env_ecores not in ("0", "false", "no"))
        e_width = e_cluster if (e_cluster and e_cluster > 0) else e_cores
        nano_threads = min(4, max(2, e_width)) if nano_use_ecores else min(4, max(2, p_cores))
        mini_threads = _mini_threads_for_pcores(p_cores)
    else:
        nano_use_ecores = False
        nano_threads = min(4, max(2, total_cores // 2))
        mini_threads = min(6, max(2, total_cores - 1))

    env_nt = os.environ.get("KITTEN_NANO_THREADS")
    if env_nt and env_nt.isdigit():
        nano_threads = max(1, min(total_cores, int(env_nt)))
        if nano_use_ecores and e_cores > 0 and nano_threads > e_cores:
            nano_use_ecores = False

    env_mt = os.environ.get("KITTEN_MINI_THREADS")
    if env_mt and env_mt.isdigit():
        mini_threads = max(1, min(total_cores, int(env_mt)))

    prof = {
        "chip": chip,
        "appleSilicon": IS_APPLE_SILICON,
        "tier": tier,
        "ramGB": ram_gb,
        "totalCores": total_cores,
        "pCores": p_cores,
        "eCores": e_cores,
        "pCluster": p_cluster,
        "eCluster": e_cluster,
        "nanoThreads": nano_threads,
        "nanoUseECores": nano_use_ecores,
        "miniThreads": mini_threads,
        "mlxCacheLimitMB": mlx_cache_limit_mb,
        "hifiFp16": (ram_gb <= 16),
        "maxRefCache": max_ref_cache,
        "idleTtlS": idle_ttl_s,
    }
    prof["modelEstimates"] = estimate_model_profiles(prof)
    return prof


HW_PROFILE = detect_hardware_profile()


def _apply_macos_qos(utility: bool) -> None:
    if not IS_APPLE_SILICON:
        return
    try:
        libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
        # QOS_CLASS_UTILITY = 0x11 (E-core cluster), QOS_CLASS_USER_INITIATED = 0x19 (P-cores).
        qos_class = 0x11 if utility else 0x19
        libc.pthread_set_qos_class_self_np(ctypes.c_uint(qos_class), ctypes.c_int(0))
    except Exception:
        pass


def _find_bundled_nano_dir() -> str | None:
    here = os.path.dirname(os.path.abspath(__file__))
    candidates = [
        os.environ.get("KITTEN_BUNDLED_NANO_DIR", ""),
        os.path.normpath(os.path.join(here, "..", "models", "nano")),
        os.path.expanduser("~/Applications/KittenReader.app/Contents/Resources/models/nano"),
        os.path.normpath(os.path.join(here, "..", "assets", "models", "nano")),
    ]
    for cand in candidates:
        if cand and os.path.isfile(os.path.join(cand, "config.json")):
            return cand
    return None


def _dir_size_bytes(path: str) -> int:
    total = 0
    if not os.path.isdir(path):
        return 0
    for root, _dirs, files in os.walk(path):
        for fn in files:
            fp = os.path.join(root, fn)
            try:
                if not os.path.islink(fp):
                    total += os.path.getsize(fp)
            except OSError:
                pass
    return total


def _has_bundled_pure_mlx() -> bool:
    if not IS_APPLE_SILICON:
        return False
    return all(importlib.util.find_spec(m) is not None for m in ("mlx", "tokenizers", "tiktoken"))


def get_engine_status(bundled_nano_dir: str | None) -> dict:
    """Report bundled ONNX + Pure-MLX runtime status and Apple Silicon profile (zero RAM cost)."""
    mlx_ok = _has_bundled_pure_mlx()
    nano_mb = round(_dir_size_bytes(bundled_nano_dir) / (1024 * 1024)) if bundled_nano_dir else 0
    return {
        "mode": "ready" if mlx_ok else "onnx-only",
        "engineType": "pure-mlx" if mlx_ok else "onnx",
        "source": "bundled" if mlx_ok else "none",
        "mlxAvailable": mlx_ok,
        "ternaryReady": mlx_ok,
        "bundledNano": bundled_nano_dir is not None,
        "bundledNanoSizeMB": nano_mb,
        "hardware": HW_PROFILE,
    }


class EspeakEnShim:
    """Zero-PyTorch, zero-spaCy English G2P for Nano & Mini using espeak-ng."""

    def __init__(self, vocab: dict) -> None:
        from misaki.espeak import EspeakG2P
        from kittenml.kittentts2_tiny.frontend import phonemize_v1, G2PResult
        self.vocab = vocab
        self._pm = phonemize_v1
        self._res_cls = G2PResult
        self.g2p = EspeakG2P(language="en-us")

    def __call__(self, text: str, normalise: bool = True):
        ps = self._pm.phonemize_lang(self.g2p, text, "en")
        dropped = sorted({c for c in ps if c not in self.vocab})
        if dropped:
            ps = "".join(c for c in ps if c in self.vocab)
        return self._res_cls(text, ps, [], [], dropped)


class ModelManager:
    def __init__(self, bundled_nano_dir: str | None = None) -> None:
        self.bundled_nano_dir = bundled_nano_dir if bundled_nano_dir is not None else _find_bundled_nano_dir()
        self.hw = HW_PROFILE
        self.model_id: str | None = None
        self.loaded_target: str | None = None
        self.loaded_quality: str = "standard"
        self.tts = None
        self._offline: bool = False

    @staticmethod
    def _env_offline_enabled() -> bool:
        return (os.environ.get("HF_HUB_OFFLINE") or "").strip().lower() in ("1", "true", "yes", "on")

    def _set_offline(self, offline: bool) -> None:
        self._offline = bool(offline)
        if offline:
            os.environ["HF_HUB_OFFLINE"] = "1"
        else:
            os.environ.pop("HF_HUB_OFFLINE", None)
        hf_const = sys.modules.get("huggingface_hub.constants")
        if hf_const is None:
            try:
                import huggingface_hub.constants as hf_const
            except Exception:
                hf_const = None
        if hf_const is not None:
            hf_const.HF_HUB_OFFLINE = bool(offline)

    @contextmanager
    def _offline_scope(self, offline: bool):
        prev_flag = self._offline
        prev_env = os.environ.get("HF_HUB_OFFLINE")
        hf_const = sys.modules.get("huggingface_hub.constants")
        prev_hf = getattr(hf_const, "HF_HUB_OFFLINE", None) if hf_const is not None else None
        self._set_offline(offline)
        try:
            yield
        finally:
            self._offline = prev_flag
            if prev_env is None:
                os.environ.pop("HF_HUB_OFFLINE", None)
            else:
                os.environ["HF_HUB_OFFLINE"] = prev_env
            hf_const_now = sys.modules.get("huggingface_hub.constants")
            if hf_const_now is not None:
                if prev_hf is not None:
                    hf_const_now.HF_HUB_OFFLINE = prev_hf
                else:
                    hf_const_now.HF_HUB_OFFLINE = (prev_env or "").strip().lower() in ("1", "true", "yes", "on")

    def _free_memory(self) -> None:
        gc.collect()
        try:
            import mlx.core as mx
            mx.clear_cache()
        except Exception:
            pass

    def _resolve_target(self, model_id: str, lang: str = "en") -> str:
        target = model_id.strip() or DEFAULT_MODEL
        if target == NANO_REPO_ID and self.bundled_nano_dir:
            # Prefer bundled Nano in app whenever the requested language ONNX is bundled (DE/EN).
            cfg_path = os.path.join(self.bundled_nano_dir, "config.json")
            try:
                with open(cfg_path, encoding="utf-8") as f:
                    cfg = json.load(f)
                lang_entry = cfg.get("languages", {}).get(lang or "en")
                if lang_entry and os.path.isfile(os.path.join(self.bundled_nano_dir, lang_entry["model_file"])):
                    return self.bundled_nano_dir
            except Exception:
                return self.bundled_nano_dir
        return target

    def _attach_lightweight_en_g2p(self, tts) -> None:
        # Lazy English G2P (only attached when lang == "en"): saves ~24.3% cold start on German
        # and keeps Nano/Mini English 100% PyTorch-free & spaCy-free.
        if hasattr(tts, "frontend") and hasattr(tts.frontend, "_g2p") and "en" not in tts.frontend._g2p:
            tts.frontend._g2p["en"] = EspeakEnShim(tts.frontend.vocab)

    @staticmethod
    def _is_mini_onnx_model(tts, logical_id: str) -> bool:
        cfg = getattr(tts, "config", None)
        if isinstance(cfg, dict):
            fam = str(cfg.get("family") or "").strip().lower()
            if fam:
                return fam == "mini"
            name = str(cfg.get("name") or "").strip().lower()
            if name:
                return "mini" in name.split()
        # Fallback only on basename / repo name — never on parent directories (e.g. /tmp/Mini Projekt/nano).
        base = os.path.basename((logical_id or "").strip().rstrip("/")).lower()
        return "mini" in base

    @staticmethod
    def _onnx_quality_candidates(lang_cfg: dict, req_q: str) -> list[tuple[str, str]]:
        mfiles = lang_cfg.get("model_files") or {}
        default_path = lang_cfg.get("model_file")

        def _quality_label(fname: str) -> str:
            for qname in ("int8", "int4"):
                if mfiles.get(qname) == fname:
                    return qname
            low = fname.lower()
            if "int4" in low or "q4" in low:
                return "int4"
            if "int8" in low or "q8" in low:
                return "int8"
            return "standard"

        cands: list[tuple[str, str]] = []
        seen: set[str] = set()
        if req_q in ("int4", "int8") and req_q in mfiles:
            f = mfiles[req_q]
            if f and f not in seen:
                cands.append((f, req_q))
                seen.add(f)
        if default_path and default_path not in seen:
            cands.append((default_path, _quality_label(default_path)))
            seen.add(default_path)
        for alt_q in ("int8", "int4"):
            f = mfiles.get(alt_q)
            if f and f not in seen:
                cands.append((f, alt_q))
                seen.add(f)
        return cands

    @classmethod
    def _resolve_local_onnx_quality(cls, tts, lang: str, req_q: str, target_dir: str) -> str:
        if not target_dir or not os.path.isdir(target_dir):
            return req_q
        cfg = getattr(tts, "config", None)
        langs = cfg.get("languages") if isinstance(cfg, dict) else None
        if not isinstance(langs, dict) or not langs:
            return req_q
        lang_cfg = langs.get(lang) or langs.get("en") or next(iter(langs.values()))
        if not isinstance(lang_cfg, dict):
            return req_q
        for fname, qlabel in cls._onnx_quality_candidates(lang_cfg, req_q):
            if os.path.isfile(os.path.join(target_dir, fname)):
                return qlabel
        return req_q

    def _configure_onnx_session(self, tts, logical_id: str) -> None:
        """Apply Apple Silicon model-aware thread/QoS policy + ORT arena shrinkage (reclaims ~220 MB phys_footprint)."""
        if not hasattr(tts, "_session") or not hasattr(tts, "_sessions"):
            return
        is_mini = self._is_mini_onnx_model(tts, logical_id)
        threads = int(self.hw["miniThreads"] if is_mini else self.hw["nanoThreads"])
        use_utility_qos = bool((not is_mini) and self.hw["nanoUseECores"])
        _apply_macos_qos(utility=use_utility_qos)

        resolved_by_req: dict[tuple[str, str], tuple[str, str]] = {}

        def _lean_session(lang):
            import onnxruntime as ort

            lang_cfg = tts.config["languages"][lang]
            req_q = getattr(tts, "_active_quality", "standard")
            cache_key = (lang, req_q)
            cached = resolved_by_req.get(cache_key)
            if cached is not None:
                path, actual_q = cached
                if path in tts._sessions:
                    tts._active_quality = actual_q
                    tts._loaded_quality = actual_q
                    self.loaded_quality = actual_q
                    return tts._sessions[path]

            candidates = self._onnx_quality_candidates(lang_cfg, req_q)
            path, actual_q = candidates[0]
            resolved_p: str | None = None
            last_exc: Exception | None = None
            for cand_path, cand_q in candidates:
                try:
                    fp = tts._fetch(cand_path)
                    if fp and os.path.isfile(fp):
                        path, actual_q = cand_path, cand_q
                        resolved_p = fp
                        break
                except Exception as exc:
                    if last_exc is None:
                        last_exc = exc
                    continue

            if resolved_p is None:
                if last_exc is not None:
                    raise last_exc
                resolved_p = tts._fetch(path)

            if path not in tts._sessions:
                # Keep one quantization session resident per worker to avoid holding int8 + int4 simultaneously.
                tts._sessions.clear()
                so = ort.SessionOptions()
                # Keep BFCArena + mem_pattern enabled for optimal graph buffer reuse, then
                # shrink the CPU arena back to macOS after each chunk via RunOptions below.
                so.enable_cpu_mem_arena = True
                so.enable_mem_pattern = True
                so.intra_op_num_threads = threads
                so.inter_op_num_threads = 1
                tts._sessions[path] = ort.InferenceSession(
                    resolved_p, so, providers=["CPUExecutionProvider"]
                )
            resolved_by_req[cache_key] = (path, actual_q)
            resolved_by_req[(lang, actual_q)] = (path, actual_q)
            tts._active_quality = actual_q
            tts._loaded_quality = actual_q
            self.loaded_quality = actual_q
            return tts._sessions[path]

        tts.threads = threads
        tts._session = _lean_session

        if hasattr(tts, "_run") and getattr(tts, "runtime", "onnx") == "onnx":
            import numpy as np
            import onnxruntime as ort

            ro = ort.RunOptions()
            ro.add_run_config_entry("memory.enable_memory_arena_shrinkage", "cpu:0")

            def _lean_run(lang, tokens, style, speed):
                return tts._session(lang).run(
                    None,
                    {
                        "input_ids": np.array([tokens], dtype=np.int64),
                        "style": style.astype(np.float32),
                        "speed": np.array([speed], dtype=np.float32),
                    },
                    run_options=ro,
                )

            tts._run = _lean_run

    def _load_pure_mlx(self, target: str, quality: str = "standard"):
        if not IS_APPLE_SILICON:
            raise RuntimeError("Ternary / Voice Cloning erfordert Apple Silicon (Pure-MLX).")
        _apply_macos_qos(utility=False)
        import mlx.core as mx
        ram_gb = int(self.hw["ramGB"])
        cache_mb = int(self.hw["mlxCacheLimitMB"])
        mx.set_cache_limit(cache_mb * 1024 * 1024)
        here = os.path.dirname(os.path.abspath(__file__))
        if here not in sys.path:
            sys.path.insert(0, here)
        from mlx_kitten2 import PureMLXKitten2
        prefix_slots = 1 if ram_gb <= 10 else 2
        # Bound single S3Gen decode length on <=10 GB Macs at natural sentence/clause boundaries
        # to prevent >2.5 GB HiFi-GAN peak spikes without mid-word vocoder splices.
        max_chunk_chars = 240 if ram_gb <= 10 else None
        q = (quality or "standard").strip().lower()
        if q == "compact":
            flow_bf16, hifi_fp16 = True, True
        elif q == "high":
            flow_bf16, hifi_fp16 = False, False
        elif q == "standard":
            flow_bf16, hifi_fp16 = True, False
        else:
            flow_bf16, hifi_fp16 = True, bool(self.hw.get("hifiFp16", ram_gb <= 16))
        return PureMLXKitten2(
            target,
            refcache_dir=REFCACHE_DIR,
            transcript_cache_dir=TRANSCRIPT_CACHE_DIR,
            max_prefix_cache=prefix_slots,
            flow_bf16=flow_bf16,
            hifi_fp16=hifi_fp16,
            max_chunk_chars=max_chunk_chars,
        )

    @staticmethod
    def _supertonic_steps_for_quality(quality: str) -> int:
        q = (quality or "standard").strip().lower()
        if q == "fast":
            return 5
        if q == "high":
            return 10
        return 6

    def _load_supertonic3(self, target: str, quality: str = "standard"):
        _apply_macos_qos(utility=False)
        here = os.path.dirname(os.path.abspath(__file__))
        if here not in sys.path:
            sys.path.insert(0, here)
        from supertonic3 import Supertonic3TTS

        threads = int(self.hw["miniThreads"])
        return Supertonic3TTS(
            target,
            threads=threads,
            local_files_only=self._offline,
            total_step=self._supertonic_steps_for_quality(quality),
        )

    def _load_tts(self, target: str, logical_id: str = "", quality: str = "standard"):
        here = os.path.dirname(os.path.abspath(__file__))
        if here not in sys.path:
            sys.path.insert(0, here)
        from supertonic3 import is_supertonic_target

        if is_supertonic_target(target, logical_id):
            return self._load_supertonic3(target, quality=quality)

        # Bundled Zero-PyTorch Pure-MLX path on Apple Silicon for KittenTTS 2 (Ternary + Voice Cloning).
        is_ternary_target = (
            (logical_id or target).strip().rstrip("/").endswith("kitten-tts-2")
            or target.strip().rstrip("/").endswith("kitten-tts-2")
        )
        if is_ternary_target:
            return self._load_pure_mlx(target, quality=quality)

        from kittenml import KittenTTS
        from kittenml.repo import KITTEN2_TINY_TYPE, KITTEN2_TYPE, ONNX_TYPES, resolve_repo

        _, _, cfg = resolve_repo(target, None)
        mtype = cfg.get("type")
        if mtype == KITTEN2_TYPE:
            return self._load_pure_mlx(target, quality=quality)
        if mtype not in (KITTEN2_TINY_TYPE, *ONNX_TYPES):
            raise ValueError(
                f"Nicht unterstütztes Modellformat ({mtype!r}). "
                "Unterstützt werden KittenTTS-Modelle (KITTEN2_TINY, KITTEN2, ONNX1, ONNX2) sowie Supertonic ONNX."
            )
        tts = KittenTTS(target)
        tts._active_quality = (quality or "standard").strip().lower() or "standard"
        self._configure_onnx_session(tts, logical_id or target)
        return tts

    def get(self, model_id: str, allow_online: bool = True, lang: str = "en", quality: str = "standard"):
        logical_id = model_id.strip() or DEFAULT_MODEL
        resolved = self._resolve_target(logical_id, lang)
        req_q = (quality or "standard").strip().lower() or "standard"
        if self.tts is not None and self.loaded_target == resolved:
            if hasattr(self.tts, "total_step"):
                # Supertonic 3: switch Flow-Matching steps live in-place (0 ms reload).
                self.tts.total_step = self._supertonic_steps_for_quality(req_q)
                self.loaded_quality = req_q
                return self.tts
            if hasattr(self.tts, "_sessions"):
                # ONNX Tiny: switch int4 / int8 session cleanly in-place with honest local quality tracking.
                eff_q = self._resolve_local_onnx_quality(self.tts, lang, req_q, resolved)
                self.tts._active_quality = eff_q
                self.loaded_quality = eff_q
                return self.tts
            if self.loaded_quality == req_q:
                return self.tts

        # Unload previous model cleanly to keep RAM and GPU memory low.
        if self.tts is not None:
            self.tts = None
            self.model_id = None
            self.loaded_target = None
            self.loaded_quality = "standard"
            self._free_memory()

        # Local bundled Nano needs zero Hub calls; remote models try local cache first.
        is_local_dir = os.path.isdir(resolved)
        allow_remote_retry = allow_online and (not is_local_dir) and (not self._env_offline_enabled())
        with self._offline_scope(True):
            try:
                tts = self._load_tts(resolved, logical_id=logical_id, quality=req_q)
            except (ImportError, SyntaxError):
                raise
            except Exception:
                if not allow_remote_retry:
                    raise
                with self._offline_scope(False):
                    tts = self._load_tts(resolved, logical_id=logical_id, quality=req_q)

        eff_q = self._resolve_local_onnx_quality(tts, lang, req_q, resolved) if hasattr(tts, "_sessions") else req_q
        if hasattr(tts, "_sessions"):
            tts._active_quality = eff_q
        self.tts = tts
        self.model_id = logical_id
        self.loaded_target = resolved
        self.loaded_quality = eff_q
        return tts

    def unload(self, model_id: str) -> None:
        target = model_id.strip()
        if self.tts is not None and (not target or self.model_id == target or self.loaded_target == target):
            self.tts = None
            self.model_id = None
            self.loaded_target = None
            self._free_memory()

    def list_voices(self, model_id: str) -> dict:
        tts = self.get(model_id)
        sig = inspect.signature(tts.generate).parameters
        supports_cloning = "reference" in sig
        avail = getattr(tts, "available_voices", None)
        voices_by_lang: dict[str, list[str]] = {}
        if isinstance(avail, dict):
            for lang_code, vlist in avail.items():
                voices_by_lang[str(lang_code)] = [str(v) for v in vlist]
        elif isinstance(avail, (list, tuple)):
            voices_by_lang["all"] = [str(v) for v in avail]
        return {
            "model": self.model_id,
            "supports_cloning": supports_cloning,
            "voices": voices_by_lang,
        }


_WORD_VOWEL_RE = re.compile(r"[aeiouyäöüàáâãåæèéêëìíîïòóôõøùúûœаеёиоуыэюя]+", re.IGNORECASE)
_WORD_DIGRAPH_RE = re.compile(r"(sch|ch|ck|tz|ng|ph|th|qu|ss|ß)", re.IGNORECASE)
_WORD_SPECIAL_RE = re.compile(r"([\d%€$°/+*=@#&–—\-]|[a-zäöüß][A-ZÄÖÜ])")
_WORD_ALPHA_RE = re.compile(r"[A-Za-zÀ-ÿ]")


def _smart_bos_lead(w, dur_arr, spf: int, sr: int, keep_start: bool) -> int:
    """Trim Mini's bloated BOS token (700-950 ms phantom breath + dead silence) while preserving word-0 onset."""
    import numpy as np

    bos_f = int(dur_arr[0]) if len(dur_arr) > 0 else 0
    if not keep_start:
        return max(0, bos_f - 1) * spf
    if bos_f <= 16:
        return 0
    bos_end = min(len(w), bos_f * spf)
    hop = max(1, sr // 100)  # 10 ms frames
    win_start = max(0, bos_end - int(sr * 0.55))
    seg = w[win_start:bos_end]
    nf = len(seg) // hop
    if nf < 6:
        return max(0, bos_end - int(sr * 0.14))
    rms = np.sqrt(np.mean(seg[: nf * hop].reshape(nf, hop) ** 2, axis=1) + 1e-12)
    low = rms < 0.008
    # Find the LAST sustained quiet valley (>= 60 ms = 6 frames) before real word-0 speech.
    # Requiring >= 60 ms ensures we NEVER cut inside a 10-40 ms plosive stop-closure (t/p/k) after an initial fricative (ʃ/s/f).
    last_valley_end = -1
    i = 0
    while i < nf:
        if low[i]:
            j = i
            while j < nf and low[j]:
                j += 1
            if (j - i) >= 6:
                last_valley_end = j
            i = j
        else:
            i += 1
    if last_valley_end > 0:
        # Leave 10 ms pre-roll inside the valley right before the real consonant onset.
        return min(bos_end, win_start + max(0, last_valley_end - 1) * hop)
    return max(0, bos_end - int(sr * 0.14))


def _trim_silence_array_with_bounds(audio, sr: int, trim_start: bool = True, trim_end: bool = True):
    try:
        import numpy as np
        arr = np.asarray(audio, dtype=np.float32)
        if arr.ndim == 1 and arr.size > int(sr * 0.06):
            # 10 ms frame-RMS adaptive threshold relative to the chunk's own speech level:
            # trims dead leading breath/noise on Ternary/Cloning without clipping quiet models' consonants.
            hop = max(1, int(sr // 100))
            nf = arr.size // hop
            if nf >= 4:
                frames = arr[: nf * hop].reshape(nf, hop)
                rms = np.sqrt(np.mean(frames.astype(np.float64) ** 2, axis=1) + 1e-12)
                p95 = float(np.percentile(rms, 95))
                thr = min(0.008, max(0.0012, 0.035 * p95))
                act = np.flatnonzero(rms >= thr)
                if act.size > 0:
                    pad_start = int(sr * 0.025)
                    pad_end = int(sr * 0.040)
                    start_i = max(0, int(act[0]) * hop - pad_start) if trim_start else 0
                    end_i = min(arr.size, (int(act[-1]) + 1) * hop + pad_end) if trim_end else arr.size
                    out = arr[start_i:end_i].copy()
                    # Smooth 6 ms edge fades prevent clicks or abrupt consonant cuts after trimming.
                    fade = min(int(sr * 0.006), out.size // 8)
                    if fade > 1:
                        if trim_start:
                            out[:fade] *= np.linspace(0.0, 1.0, fade, dtype=np.float32)
                        if trim_end:
                            out[-fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
                    return out, start_i, end_i
        return arr, 0, int(arr.size)
    except Exception:
        n = len(audio) if hasattr(audio, "__len__") else 0
        return audio, 0, n


def _trim_silence_array(audio, sr: int, trim_start: bool = True, trim_end: bool = True):
    trimmed, _, _ = _trim_silence_array_with_bounds(audio, sr, trim_start=trim_start, trim_end=trim_end)
    return trimmed


def _spoken_symbol_weight(word: str) -> float:
    w = 0.0
    for ch in word:
        if ch == "%":
            w += 4.6
        elif ch in ("€", "$", "£", "¥"):
            w += 4.4
        elif ch == "°":
            w += 2.5
        elif ch in ("&", "+"):
            w += 2.4
    return w


def _word_prosody_weight(word: str, is_last: bool) -> float:
    """Syllable-, symbol-, and number-aware speech duration weight for a single word token."""
    core = re.sub(r"[^\w]", "", word, flags=re.UNICODE)
    sym_w = _spoken_symbol_weight(word)
    stripped = word.rstrip("\"'»”)]")
    is_ordinal = bool(re.fullmatch(r"\d{1,2}\.", stripped))
    if not core:
        w = sym_w if sym_w > 0.0 else (0.6 if is_last else 1.8)
        if sym_w > 0.0 and not is_last:
            if stripped.endswith((".", "!", "?", "…")):
                w += 4.2
            elif stripped.endswith((",", ";", ":")):
                w += 2.6
        return float(w)

    digits = sum(1 for c in core if c.isdigit())
    letters = "".join(c for c in core if c.isalpha())
    dec_bonus = 2.6 if re.search(r"\d[.,:]\d", word) else 0.0

    if digits > 0 and not letters:
        # Numbers expand strongly in speech while tapering slightly past 4 digits (e.g. "149,90").
        base = (3.0 + min(digits, 4) * 3.1 + max(0, digits - 4) * 1.8) if digits >= 3 else (2.4 + digits * 2.5)
        w = base + dec_bonus + sym_w
    elif len(letters) >= 2 and letters.isupper() and len(letters) <= 5:
        # Spelled-out acronyms (e.g. "RAM", "GPU", "MB", "CPU").
        w = len(letters) * 2.3 + digits * 2.5 + dec_bonus + sym_w + 1.0
    else:
        syllables = len(_WORD_VOWEL_RE.findall(letters))
        if syllables == 0 and letters:
            # Non-Latin scripts (CJK, Hindi, Arabic, etc.) without Latin/Cyrillic vowels.
            syllables = max(1, (len(letters) + 1) // 2)
        phon_len = len(_WORD_DIGRAPH_RE.sub("x", letters))
        w = max(1.6, syllables * 1.95 + phon_len * 0.42 + digits * 3.1 + dec_bonus + sym_w + 0.9)

    if is_ordinal:
        w += 1.8

    if not is_last:
        # Only non-final words carry real intra-chunk pause weight; final silence is trimmed away.
        if stripped.endswith((".", "!", "?", "…")) and not is_ordinal:
            w += 4.2
        elif stripped.endswith((",", ";", ":")):
            w += 2.6
        elif stripped.endswith(("-", "–", "—")):
            w += 1.4
    return float(w)


def _align_words_to_audio_envelope(text: str, audio, sr: int) -> list[int]:
    """Compute speech-envelope-aligned millisecond word end times for non-ONNX (Ternary/Cloning) audio."""
    import numpy as np

    words = (text or "").split()
    if not words:
        return []
    arr = np.asarray(audio, dtype=np.float32).reshape(-1)
    total_ms = max(1, int(round((arr.size / float(sr)) * 1000.0)))
    if len(words) == 1 or arr.size < int(sr * 0.08):
        return [total_ms]

    weights = [_word_prosody_weight(w, i == len(words) - 1) for i, w in enumerate(words)]
    total_w = sum(weights) or 1.0

    # 10 ms RMS energy envelope
    hop = max(1, int(sr // 100))
    n_frames = arr.size // hop
    if n_frames < 8:
        acc = 0.0
        out = []
        for i, wt in enumerate(weights):
            acc += wt
            out.append(total_ms if i == len(words) - 1 else max(1, int(round((acc / total_w) * total_ms))))
        return out

    frames = arr[: n_frames * hop].reshape(n_frames, hop)
    rms = np.sqrt(np.mean(frames * frames, axis=1) + 1e-12)
    p95 = float(np.percentile(rms, 95))
    # Scale-invariant relative thresholds so quiet (-26 LUFS) and loud (-16 LUFS) models align identically.
    speech_thr = max(0.0012, 0.06 * p95)
    active = np.flatnonzero(rms >= speech_thr)
    t_start = float(active[0] * 10.0) if active.size > 0 else 0.0
    t_end = float(min(total_ms, (active[-1] + 1) * 10.0)) if active.size > 0 else float(total_ms)
    if t_end - t_start < max(80.0, total_ms * 0.35):
        t_start, t_end = 0.0, float(total_ms)

    # Detect internal pause valleys (>= 60 ms low-energy dips) to anchor punctuation boundaries cleanly.
    valley_thr = max(0.0016, 0.085 * p95)
    low = rms < valley_thr
    valleys: list[tuple[float, float]] = []  # (end_of_pause_ms, pause_dur_ms)
    i = 0
    while i < n_frames:
        if low[i]:
            j = i
            while j < n_frames and low[j]:
                j += 1
            dur_v = (j - i) * 10.0
            mid_ms = ((i + j) * 0.5) * 10.0
            if dur_v >= 60.0 and (t_start + 90.0) < mid_ms < (t_end - 90.0):
                # Anchor right at the end of the pause valley (just before the next word starts).
                valleys.append((min(t_end - 40.0, j * 10.0), dur_v))
            i = j
        else:
            i += 1

    # Find candidate clause/sentence boundaries (word index inclusive where pause follows).
    anchors: list[tuple[int, float]] = [(-1, t_start)]
    cum_w = []
    acc = 0.0
    for wt in weights:
        acc += wt
        cum_w.append(acc / total_w)

    used_valley_ms = t_start
    span_ms = max(1.0, t_end - t_start)
    for idx in range(len(words) - 1):
        stripped = words[idx].rstrip("\"'»”)]")
        is_ordinal = bool(re.fullmatch(r"\d{1,2}\.", stripped))
        is_pause = stripped.endswith((",", ";", ":", ".", "!", "?", "…", "–", "—")) and not is_ordinal
        if not is_pause or not valleys:
            continue
        est_ms = t_start + cum_w[idx] * span_ms
        window = max(240.0, span_ms * 0.24)
        best = None
        best_score = 1e9
        for v_ms, v_dur in valleys:
            if v_ms <= used_valley_ms + 70.0:
                continue
            dist = abs(v_ms - est_ms)
            if dist <= window:
                # Prefer close and clearly articulated valleys.
                score = dist - min(80.0, v_dur * 0.25)
                if score < best_score:
                    best_score = score
                    best = v_ms
        if best is not None:
            anchors.append((idx, best))
            used_valley_ms = best

    anchors.append((len(words) - 1, t_end))

    # Interpolate word end times smoothly inside each anchored span.
    word_ends: list[int] = [0] * len(words)
    prev_ms = 0
    for a_i in range(len(anchors) - 1):
        w_lo, t_lo = anchors[a_i]
        w_hi, t_hi = anchors[a_i + 1]
        seg_start = w_lo + 1
        seg_end = w_hi
        if seg_end < seg_start:
            continue
        seg_weights = weights[seg_start : seg_end + 1]
        seg_sum = sum(seg_weights) or 1.0
        seg_acc = 0.0
        seg_dur = max(1.0, t_hi - t_lo)
        for k, wi in enumerate(range(seg_start, seg_end + 1)):
            seg_acc += seg_weights[k]
            ms = int(round(t_lo + (seg_acc / seg_sum) * seg_dur))
            ms = max(prev_ms + 1, min(total_ms, ms))
            word_ends[wi] = ms
            prev_ms = ms

    word_ends[-1] = total_ms
    return word_ends


def _map_phoneme_groups_to_words(
    words: list[str],
    group_end_samples: list[int],
    tts,
    lang: str,
    total_samples: int,
    sr: int,
) -> list[int]:
    """Map exact ONNX phoneme-group end samples to text words (`words`), handling numbers & symbols."""
    n_words = len(words)
    n_groups = len(group_end_samples)
    total_ms = max(1, int(round((total_samples / float(sr)) * 1000.0)))
    if n_words == 0:
        return []
    if n_words == 1 or n_groups == 0:
        return [total_ms] * n_words

    def _samp_to_ms(s: int) -> int:
        return max(1, min(total_ms, int(round((max(0, s) / float(sr)) * 1000.0))))

    if n_groups == n_words:
        out = []
        prev = 0
        for i, s in enumerate(group_end_samples):
            ms = total_ms if i == n_words - 1 else max(prev + 1, _samp_to_ms(s))
            out.append(ms)
            prev = ms
        return out

    # Selective G2P expansion ONLY for words containing digits/special symbols or non-alpha tokens
    # (e.g. "2026" -> 4 groups, "1,6x" -> 4 groups, "–" -> 0 groups). Typically 0-3 calls (<0.6 ms).
    try:
        g2p = tts.frontend.g2p(lang)
        counts: list[int] = []
        for w in words:
            if _WORD_SPECIAL_RE.search(w) or not _WORD_ALPHA_RE.search(w):
                res = g2p(w)
                ps = (getattr(res, "phonemes", "") or "").strip()
                counts.append(len(ps.split()) if ps else 0)
            else:
                counts.append(1)
        if sum(counts) == n_groups:
            out = []
            cursor = 0
            prev = 0
            for i, cnt in enumerate(counts):
                if i == n_words - 1:
                    ms = total_ms
                elif cnt <= 0:
                    ms = max(prev + 1, min(total_ms, prev + 10))
                else:
                    cursor += cnt
                    g_idx = min(n_groups - 1, cursor - 1)
                    ms = max(prev + 1, _samp_to_ms(group_end_samples[g_idx]))
                out.append(ms)
                prev = ms
            return out
    except Exception:
        pass

    # Monotonic cumulative-weight fallback anchored on real ONNX group end samples.
    weights = [_word_prosody_weight(w, i == n_words - 1) for i, w in enumerate(words)]
    total_w = sum(weights) or 1.0
    out = []
    acc = 0.0
    prev = 0
    for i, wt in enumerate(weights):
        acc += wt
        if i == n_words - 1:
            ms = total_ms
        else:
            frac = acc / total_w
            pos = frac * n_groups - 1.0
            lo = max(0, min(n_groups - 1, int(pos)))
            hi = max(0, min(n_groups - 1, lo + 1))
            alpha = max(0.0, min(1.0, pos - lo))
            s = int(round(group_end_samples[lo] * (1.0 - alpha) + group_end_samples[hi] * alpha))
            ms = max(prev + 1, _samp_to_ms(s))
        out.append(ms)
        prev = ms
    return out


def _synthesize_tiny_with_timings(
    tts, text: str, voice: str, lang: str, speed: float
) -> tuple["np.ndarray", int, list[int]]:
    """Run KittenTTS2Tiny ONNX synthesis while extracting exact per-word ms timestamps from model `dur`."""
    import numpy as np

    sr = int(getattr(tts, "sample_rate", 24000))
    resolved_lang, key = tts.resolve_voice(voice, lang)
    phon_chunks = tts.frontend(text, resolved_lang)[0]
    if not phon_chunks:
        return np.zeros(0, dtype=np.float32), sr, []

    space_id = tts.vocab.get(" ")
    gap_samples = int(0.15 * sr)
    gap = np.zeros(gap_samples, dtype=np.float32)

    wav_parts: list[np.ndarray] = []
    group_end_samples: list[int] = []
    sample_offset = 0

    for c_idx, ps in enumerate(phon_chunks):
        tok = tts._tokens(ps)
        pack = tts._pack(resolved_lang, key)
        style = pack[min(len(tok) - 1, pack.shape[0] - 1)][None]
        wav, dur = tts._run(resolved_lang, tok, style, float(speed))
        w = np.clip(np.asarray(wav, dtype=np.float32).reshape(-1), -1.0, 1.0)
        dur_arr = np.asarray(dur).reshape(-1)
        total_frames = int(dur_arr.sum())
        spf = max(1, round(len(w) / max(total_frames, 1)))
        keep_start = (c_idx == 0)
        lead = _smart_bos_lead(w, dur_arr, spf, sr, keep_start=keep_start)
        trail = max(0, int(dur_arr[-1]) - 1) * spf
        if lead + trail + spf < len(w):
            w_sliced = w[lead : len(w) - trail] if trail else w[lead:]
        else:
            lead = 0
            w_sliced = w
        w_sliced = np.ascontiguousarray(w_sliced)
        f = min(120, len(w_sliced) // 8)
        if f:
            w_sliced[:f] *= np.linspace(0, 1, f, dtype=np.float32)
            w_sliced[-f:] *= np.linspace(1, 0, f, dtype=np.float32)

        # Extract cumulative sample end of every space-delimited phoneme group in `tok` (`[0] + ids + [10, 0]`).
        if len(dur_arr) == len(tok) and space_id is not None:
            cum_frames = np.cumsum(dur_arr, dtype=np.int64)
            # Token indices 1 .. len(tok) - 3 correspond to the phoneme characters.
            end_phon_idx = len(tok) - 3
            for t_idx in range(1, end_phon_idx + 1):
                if tok[t_idx] == space_id and t_idx > 1 and tok[t_idx - 1] != space_id and t_idx < end_phon_idx:
                    # Place boundary right at the end of the space token (= onset of next word).
                    raw_samp = int(cum_frames[t_idx]) * spf - lead
                    clamped = max(0, min(len(w_sliced), raw_samp))
                    group_end_samples.append(sample_offset + clamped)
            # Final phoneme group in this sub-chunk ends at end of last phoneme token (before END_TOKEN).
            if end_phon_idx >= 1:
                raw_end = int(cum_frames[end_phon_idx]) * spf - lead
                group_end_samples.append(sample_offset + max(0, min(len(w_sliced), raw_end)))

        if c_idx > 0:
            wav_parts.append(gap)
        wav_parts.append(w_sliced)
        sample_offset += len(w_sliced) + gap_samples

    full_audio = np.concatenate(wav_parts) if wav_parts else np.zeros(0, dtype=np.float32)
    trimmed, trim_start, _ = _trim_silence_array_with_bounds(full_audio, sr, trim_start=True, trim_end=True)
    shifted = [max(0, min(len(trimmed), s - trim_start)) for s in group_end_samples]
    words = (text or "").split()
    word_ends_ms = _map_phoneme_groups_to_words(words, shifted, tts, resolved_lang, len(trimmed), sr)
    return trimmed, sr, word_ends_ms


def _should_retry_online(exc: Exception, is_local_dir: bool) -> bool:
    """Retry online only for remote HF cache-miss errors, never for local or corrupt-weight errors."""
    if is_local_dir:
        return False
    mro_names = {cls.__name__ for cls in type(exc).__mro__}
    return bool(
        mro_names
        & {
            "LocalEntryNotFoundError",
            "OfflineModeIsEnabled",
            "CacheNotFound",
            "CachedRepoTreeNotFoundError",
        }
    )


def _run_non_streaming_tts(
    mgr: ModelManager,
    tts,
    params,
    text: str,
    voice: str,
    lang: str,
    speed: float,
    ref_audio: str = "",
    ref_text: str = "",
    normalize_model: bool = False,
):
    """Shared execution path for WAV export and non-streaming PCM (eliminates WAV/PCM drift)."""
    sr = int(getattr(tts, "sample_rate", 24000))
    word_ends_ms: list[int] = []
    already_trimmed = False

    def _invoke():
        nonlocal sr, word_ends_ms, already_trimmed
        if "reference" in params:
            # Flagship KittenTTS 2 (supports zero-shot voice cloning).
            if hasattr(tts, "transcriber") and hasattr(tts.transcriber, "set_language"):
                tts.transcriber.set_language(lang)
            kwargs = {"normalize": (lang == "en")}
            if "normalize_ref" in params:
                kwargs["normalize_ref"] = bool(normalize_model)
            if ref_audio:
                if not os.path.isfile(ref_audio):
                    raise FileNotFoundError(f"Referenz-Audio nicht gefunden: {ref_audio}")
                kwargs["reference"] = ref_audio
                if ref_text:
                    kwargs["reference_text"] = ref_text
            elif voice:
                avail = getattr(tts, "available_voices", [])
                if voice in avail:
                    kwargs["voice"] = voice
            return tts.generate(text, **kwargs)

        if "language" in params:
            # KittenTTS 2 Tiny family (pico / nano / mini) via pure ONNX with exact duration timings.
            avail = getattr(tts, "available_voices", {})
            chosen_lang = lang if lang in avail else ("en" if "en" in avail else next(iter(avail), "de"))
            if chosen_lang == "en":
                mgr._attach_lightweight_en_g2p(tts)
            lang_voices = avail.get(chosen_lang, [])
            chosen_voice = voice if voice in lang_voices else (lang_voices[0] if lang_voices else voice)
            if hasattr(tts, "frontend") and hasattr(tts, "_tokens") and hasattr(tts, "_run"):
                audio_t, sr_t, w_ends = _synthesize_tiny_with_timings(tts, text, chosen_voice, chosen_lang, speed)
                sr = sr_t
                word_ends_ms = w_ends
                already_trimmed = True
                return audio_t
            return tts.generate(text, voice=chosen_voice, language=chosen_lang, speed=speed)

        # Legacy ONNX KittenTTS or custom models without explicit language/reference params.
        kwargs = {"speed": speed} if "speed" in params else {}
        if voice and "voice" in params:
            kwargs["voice"] = voice
        return tts.generate(text, **kwargs)

    is_local_dir = os.path.isdir(mgr.loaded_target or "")
    env_offline = mgr._env_offline_enabled()
    with mgr._offline_scope(True):
        try:
            audio = _invoke()
        except Exception as exc:
            if env_offline or not _should_retry_online(exc, is_local_dir):
                raise
            # Remote language weights might not be cached locally yet; retry online once.
            with mgr._offline_scope(False):
                audio = _invoke()
    return audio, sr, word_ends_ms, already_trimmed


def _evict_mlx_ref_caches(mgr: ModelManager, tts) -> None:
    """Keep in-memory MLX reference caches bounded to `maxRefCache` across both WAV export and streaming."""
    max_ref = max(0, int(mgr.hw["maxRefCache"]))
    for cache_obj in (getattr(tts, "_reference_cache", None), getattr(getattr(tts, "codec", None), "_ref_cache", None)):
        if isinstance(cache_obj, dict) and len(cache_obj) > max_ref:
            while len(cache_obj) > max_ref:
                cache_obj.pop(next(iter(cache_obj)))


def synthesize_to_wav(
    mgr: ModelManager,
    model_id: str,
    text: str,
    voice: str,
    lang: str,
    speed: float,
    ref_audio: str,
    ref_text: str,
    normalize_model: bool = False,
    quality: str = "standard",
) -> tuple[str, int, list[int]]:
    tts = mgr.get(model_id, lang=lang, quality=quality)
    params = inspect.signature(tts.generate).parameters
    audio, sr, word_ends_ms, already_trimmed = _run_non_streaming_tts(
        mgr,
        tts,
        params,
        text,
        voice,
        lang,
        speed,
        ref_audio=ref_audio,
        ref_text=ref_text,
        normalize_model=normalize_model,
    )

    if "reference" in params:
        # Keep in-memory reference caches bounded and release Metal scratch buffers on <=16 GB Macs.
        _evict_mlx_ref_caches(mgr, tts)
        if mgr.hw["ramGB"] <= 16:
            mgr._free_memory()

    import soundfile as sf

    if not already_trimmed:
        audio = _trim_silence_array(audio, sr, trim_start=True, trim_end=True)
    if normalize_model:
        audio, _ = _normalize_live_audio(audio)
    if not word_ends_ms:
        try:
            word_ends_ms = _align_words_to_audio_envelope(text, audio, sr)
        except Exception:
            word_ends_ms = []
    n_samples = int(audio.shape[0]) if hasattr(audio, "shape") else len(audio)
    duration_ms = max(1, int(round((n_samples / float(sr)) * 1000.0)))
    fd, wav_path = tempfile.mkstemp(prefix="kitten_", suffix=".wav")
    os.close(fd)
    try:
        sf.write(wav_path, audio, sr)
    except Exception:
        try:
            os.unlink(wav_path)
        except OSError:
            pass
        raise
    return wav_path, duration_ms, word_ends_ms


def synthesize_stream_pcm(
    mgr: ModelManager,
    model_id: str,
    text: str,
    voice: str,
    lang: str,
    speed: float,
    ref_audio: str,
    ref_text: str,
    first_emit_tokens: int = 40,
    normalize_model: bool = False,
    quality: str = "standard",
):
    """Yield `(pcm_int16_bytes, sr, duration_ms, is_final, word_ends_ms)` chunks for AVAudioEngine streaming."""
    import numpy as np

    tts = mgr.get(model_id, lang=lang, quality=quality)
    sr = int(getattr(tts, "sample_rate", 24000))

    if hasattr(tts, "generate_pcm_stream"):
        if hasattr(tts, "transcriber") and hasattr(tts.transcriber, "set_language"):
            tts.transcriber.set_language(lang)
        stream_params = inspect.signature(tts.generate_pcm_stream).parameters
        kwargs = {
            "normalize": (lang == "en"),
            "first_emit_tokens": int(first_emit_tokens),
        }
        if "normalize_ref" in stream_params:
            kwargs["normalize_ref"] = bool(normalize_model)
        if ref_audio:
            if not os.path.isfile(ref_audio):
                raise FileNotFoundError(f"Referenz-Audio nicht gefunden: {ref_audio}")
            kwargs["reference"] = ref_audio
            if ref_text:
                kwargs["reference_text"] = ref_text
        elif voice:
            avail = getattr(tts, "available_voices", [])
            if voice in avail:
                kwargs["voice"] = voice

        emitted = False

        def _gen():
            nonlocal emitted
            idx = 0
            stream_gain: float | None = None
            acc_parts: list[np.ndarray] = []
            for wav_sub, is_fin in tts.generate_pcm_stream(text, **kwargs):
                trimmed = _trim_silence_array(wav_sub, sr, trim_start=(idx == 0), trim_end=bool(is_fin))
                if normalize_model:
                    leveled, used_gain = _normalize_live_audio(trimmed, fixed_gain=stream_gain)
                    if idx == 0:
                        stream_gain = used_gain
                else:
                    leveled = np.clip(np.asarray(trimmed, dtype=np.float32), -1.0, 1.0)
                idx += 1
                acc_parts.append(leveled)
                pcm_i16 = (leveled * 32767.0).astype("<i2")
                dur_ms = max(1, int(round((pcm_i16.size / float(sr)) * 1000.0)))
                w_ends: list[int] = []
                if is_fin:
                    try:
                        full_wav = acc_parts[0] if len(acc_parts) == 1 else np.concatenate(acc_parts)
                        w_ends = _align_words_to_audio_envelope(text, full_wav, sr)
                    except Exception:
                        w_ends = []
                emitted = True
                yield pcm_i16.tobytes(), sr, dur_ms, bool(is_fin), w_ends

        is_local_dir = os.path.isdir(mgr.loaded_target or "")
        env_offline = mgr._env_offline_enabled()
        try:
            with mgr._offline_scope(True):
                try:
                    yield from _gen()
                except Exception as exc:
                    if emitted or env_offline or not _should_retry_online(exc, is_local_dir):
                        raise
                    with mgr._offline_scope(False):
                        yield from _gen()
        finally:
            _evict_mlx_ref_caches(mgr, tts)
            if mgr.hw["ramGB"] <= 16:
                mgr._free_memory()
        return

    # ONNX Nano/Mini or non-streaming models: single PCM frame + exact neural duration word timings!
    params = inspect.signature(tts.generate).parameters
    audio, sr, word_ends_ms, already_trimmed = _run_non_streaming_tts(
        mgr,
        tts,
        params,
        text,
        voice,
        lang,
        speed,
        ref_audio=ref_audio,
        ref_text=ref_text,
        normalize_model=normalize_model,
    )

    trimmed = audio if already_trimmed else _trim_silence_array(audio, sr, trim_start=True, trim_end=True)
    if normalize_model:
        leveled, _ = _normalize_live_audio(trimmed)
    else:
        leveled = np.clip(np.asarray(trimmed, dtype=np.float32), -1.0, 1.0)
    if not word_ends_ms:
        try:
            word_ends_ms = _align_words_to_audio_envelope(text, leveled, sr)
        except Exception:
            word_ends_ms = []
    pcm_i16 = (leveled * 32767.0).astype("<i2")
    dur_ms = max(1, int(round((pcm_i16.size / float(sr)) * 1000.0)))
    yield pcm_i16.tobytes(), sr, dur_ms, True, word_ends_ms


def _read_voices_disk_cache() -> dict:
    try:
        with open(VOICES_CACHE_PATH, encoding="utf-8") as f:
            data = json.load(f)
            if isinstance(data, dict):
                return data
    except Exception:
        pass
    return {}


def _write_voices_disk_cache(cache: dict) -> None:
    try:
        os.makedirs(os.path.dirname(VOICES_CACHE_PATH), mode=0o700, exist_ok=True)
        tmp = f"{VOICES_CACHE_PATH}.{os.getpid()}.tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(cache, f, ensure_ascii=False)
        os.replace(tmp, VOICES_CACHE_PATH)
    except Exception:
        pass


class _WorkerAppError(RuntimeError):
    """Application-level error returned cleanly by a healthy inference worker."""


class _ClientDisconnected(Exception):
    """Raised when a streaming client closes its Unix socket mid-synthesis."""


def _peer_closed(sock: socket.socket) -> bool:
    """Return True if the remote Unix-socket peer closed its read end (survives SHUT_WR half-close)."""
    try:
        if hasattr(select, "kqueue"):
            kq = select.kqueue()
            try:
                evs = kq.control(
                    [select.kevent(sock.fileno(), filter=select.KQ_FILTER_WRITE, flags=select.KQ_EV_ADD | select.KQ_EV_ONESHOT)],
                    1,
                    0,
                )
                return any(bool(ev.flags & select.KQ_EV_EOF) for ev in evs)
            finally:
                kq.close()
        po = select.poll()
        po.register(sock.fileno(), select.POLLERR | select.POLLHUP)
        return any(bool(fl & (select.POLLERR | select.POLLHUP)) for _, fl in po.poll(0))
    except OSError:
        return True


class WorkerController:
    """Manages an isolated inference subprocess so model switches and idle TTL return 100% RAM to macOS."""

    def __init__(self, idle_ttl_s: int) -> None:
        self.idle_ttl_s = max(0, int(idle_ttl_s))
        self.proc: subprocess.Popen | None = None
        self.active_model: str | None = None
        self.last_active: float = 0.0
        self._stdout_buf = bytearray()

    def is_alive(self) -> bool:
        return self.proc is not None and self.proc.poll() is None

    def stop(self, immediate: bool = False) -> None:
        proc = self.proc
        self.proc = None
        self.active_model = None
        self._stdout_buf.clear()
        if proc is None:
            return
        if not immediate:
            try:
                if proc.poll() is None and proc.stdin is not None:
                    proc.stdin.write((json.dumps({"cmd": "QUIT"}) + "\n").encode("utf-8"))
                    proc.stdin.flush()
                    proc.stdin.close()
            except Exception:
                pass
            try:
                proc.wait(timeout=1.5)
            except Exception:
                immediate = True
        if immediate and proc.poll() is None:
            try:
                proc.terminate()
                proc.wait(timeout=0.35)
            except Exception:
                try:
                    proc.kill()
                    proc.wait(timeout=0.5)
                except Exception:
                    pass
        for stream in (proc.stdin, proc.stdout):
            if stream is not None:
                try:
                    stream.close()
                except Exception:
                    pass

    def check_idle(self) -> None:
        if self.idle_ttl_s <= 0 or not self.is_alive():
            return
        if (time.monotonic() - self.last_active) >= self.idle_ttl_s:
            self.stop()

    def _ensure_started(self, target_model: str | None) -> None:
        # Switching model families/weights restarts the worker so previous ORT/PyTorch arenas drop to 0 MB.
        if self.is_alive() and target_model and self.active_model and self.active_model != target_model:
            self.stop()
        if self.is_alive():
            return
        self.stop()
        self.proc = subprocess.Popen(
            [sys.executable, "-B", os.path.abspath(__file__), "--worker"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            bufsize=0,
            env=os.environ.copy(),
        )
        self.active_model = None
        self._stdout_buf.clear()
        self.last_active = time.monotonic()

    def _readline(self, cancel_sock: socket.socket | None = None) -> str:
        assert self.proc is not None and self.proc.stdout is not None
        fd = self.proc.stdout.fileno()
        watch_sock = cancel_sock
        poll_half_closed = False
        while True:
            nl = self._stdout_buf.find(b"\n")
            if nl != -1:
                line = bytes(self._stdout_buf[: nl + 1])
                del self._stdout_buf[: nl + 1]
                return line.decode("utf-8")
            if watch_sock is not None:
                try:
                    ready, _, _ = select.select([fd, watch_sock], [], [])
                except InterruptedError:
                    continue
                if watch_sock in ready and fd not in ready:
                    if _peer_closed(watch_sock):
                        raise _ClientDisconnected()
                    # Peer either half-closed (SHUT_WR) or sent extra bytes; stop waking on readability
                    # and fall back to periodic EOF check so valid half-close clients still receive audio.
                    watch_sock = None
                    poll_half_closed = True
                    continue
            elif poll_half_closed and cancel_sock is not None:
                try:
                    ready, _, _ = select.select([fd], [], [], 0.05)
                except InterruptedError:
                    continue
                if not ready:
                    if _peer_closed(cancel_sock):
                        raise _ClientDisconnected()
                    continue
            chunk = os.read(fd, 65536)
            if not chunk:
                if self._stdout_buf:
                    line = bytes(self._stdout_buf)
                    self._stdout_buf.clear()
                    return line.decode("utf-8")
                return ""
            self._stdout_buf.extend(chunk)

    def call(self, payload: dict, target_model: str | None = None) -> dict:
        self._ensure_started(target_model)
        assert self.proc is not None and self.proc.stdin is not None and self.proc.stdout is not None
        try:
            self.proc.stdin.write((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
            self.proc.stdin.flush()
            raw = self._readline()
            if not raw:
                raise RuntimeError("Inference-Worker unerwartet beendet")
            resp = json.loads(raw)
        except Exception:
            self.stop(immediate=True)
            raise
        if target_model and resp.get("ok"):
            self.active_model = target_model
        self.last_active = time.monotonic()
        return resp

    def call_stream(
        self,
        payload: dict,
        target_model: str | None = None,
        cancel_sock: socket.socket | None = None,
    ):
        """Stream multi-line JSON responses (`chunk`...`end`) from the isolated worker."""
        self._ensure_started(target_model)
        assert self.proc is not None and self.proc.stdin is not None and self.proc.stdout is not None
        finished = False
        try:
            self.proc.stdin.write((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
            self.proc.stdin.flush()
            while True:
                raw = self._readline(cancel_sock=cancel_sock)
                if not raw:
                    raise RuntimeError("Inference-Worker unerwartet beendet")
                msg = json.loads(raw)
                if not msg.get("ok", True):
                    finished = True
                    self.last_active = time.monotonic()
                    raise _WorkerAppError(msg.get("error") or "stream synthesis failed")
                mtype = msg.get("type")
                if mtype == "chunk":
                    if target_model:
                        self.active_model = target_model
                    self.last_active = time.monotonic()
                    yield msg
                elif mtype == "end":
                    finished = True
                    if target_model:
                        self.active_model = target_model
                    self.last_active = time.monotonic()
                    break
                else:
                    raise RuntimeError(f"Unerwartete Stream-Nachricht: {mtype}")
        except _WorkerAppError:
            raise
        finally:
            if not finished:
                self.stop(immediate=True)


def run_worker() -> None:
    """Isolated inference subprocess: reads JSON requests from stdin, writes JSON replies to protected FD."""
    # Protect JSON-line IPC channel from accidental stdout prints by C/Python ML libraries.
    ipc_fd = os.dup(1)
    os.dup2(2, 1)
    ipc_out = os.fdopen(ipc_fd, "w", encoding="utf-8", buffering=1)

    mgr = ModelManager()

    def _on_term(_signum, _frame):
        sys.exit(0)

    signal.signal(signal.SIGTERM, _on_term)
    signal.signal(signal.SIGINT, _on_term)

    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
            cmd = req.get("cmd")
            if cmd == "QUIT":
                break
            if cmd == "SYNTH":
                wav_path, duration_ms, word_ends_ms = synthesize_to_wav(
                    mgr,
                    req.get("model") or DEFAULT_MODEL,
                    req.get("text") or "",
                    req.get("voice") or DEFAULT_VOICE,
                    req.get("lang") or DEFAULT_LANG,
                    _clamp_speed(req.get("speed") or 1.1),
                    req.get("ref_audio") or "",
                    req.get("ref_text") or "",
                    normalize_model=bool(req.get("normalize_model", False)),
                    quality=str(req.get("quality") or "standard"),
                )
                ipc_out.write(
                    json.dumps(
                        {"ok": True, "wav_path": wav_path, "duration_ms": duration_ms, "word_ends_ms": word_ends_ms}
                    )
                    + "\n"
                )
            elif cmd == "SYNTH_STREAM":
                for pcm_bytes, sr, dur_ms, is_fin, w_ends in synthesize_stream_pcm(
                    mgr,
                    req.get("model") or DEFAULT_MODEL,
                    req.get("text") or "",
                    req.get("voice") or DEFAULT_VOICE,
                    req.get("lang") or DEFAULT_LANG,
                    _clamp_speed(req.get("speed") or 1.1),
                    req.get("ref_audio") or "",
                    req.get("ref_text") or "",
                    first_emit_tokens=int(req.get("first_emit_tokens") or 0),
                    normalize_model=bool(req.get("normalize_model", False)),
                    quality=str(req.get("quality") or "standard"),
                ):
                    b64 = base64.b64encode(pcm_bytes).decode("ascii")
                    ipc_out.write(
                        json.dumps(
                            {
                                "ok": True,
                                "type": "chunk",
                                "sr": sr,
                                "duration_ms": dur_ms,
                                "is_final": is_fin,
                                "word_ends_ms": w_ends,
                                "pcm_b64": b64,
                            }
                        )
                        + "\n"
                    )
                    ipc_out.flush()
                ipc_out.write(json.dumps({"ok": True, "type": "end"}) + "\n")
            elif cmd == "VOICES":
                info = mgr.list_voices(req.get("model") or DEFAULT_MODEL)
                ipc_out.write(json.dumps({"ok": True, "data": info}, ensure_ascii=False) + "\n")
            else:
                ipc_out.write(json.dumps({"ok": False, "error": f"unknown worker cmd: {cmd}"}) + "\n")
        except Exception as exc:
            ipc_out.write(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False) + "\n")
        ipc_out.flush()


def _hf_cache_blobs_bytes(repo_id: str) -> int:
    parts = (repo_id or "").strip().split("/")
    if len(parts) != 2:
        return 0
    blobs_dir = os.path.expanduser(f"~/.cache/huggingface/hub/models--{parts[0]}--{parts[1]}/blobs")
    if not os.path.isdir(blobs_dir):
        return 0
    total = 0
    seen: set[str] = set()
    try:
        for entry in os.scandir(blobs_dir):
            try:
                real = os.path.realpath(entry.path)
                if real in seen:
                    continue
                st = os.stat(real)
                if os.path.isfile(real):
                    seen.add(real)
                    total += st.st_size
            except OSError:
                continue
    except OSError:
        pass
    return total


def _download_plan_from_config(
    cfg: dict | None,
    lang: str,
    siblings: list[str] | None = None,
) -> tuple[list[str] | None, list[tuple[str, list[str] | None, str | None]]]:
    """Derive minimal HF allow_patterns and extra dependency repos from a model's config.json."""
    if isinstance(cfg, dict):
        mtype = str(cfg.get("type") or "").strip().upper()
        if mtype == "KITTEN2_TINY":
            langs_cfg = cfg.get("languages")
            if isinstance(langs_cfg, dict) and langs_cfg:
                wanted = [l for l in sorted({lang or "en", "en"}) if l in langs_cfg]
                if not wanted:
                    dlang = cfg.get("default_language")
                    wanted = [dlang] if (isinstance(dlang, str) and dlang in langs_cfg) else [next(iter(langs_cfg))]
                pats: list[str] = ["config.json", str(cfg.get("vocab") or "vocab.json")]
                for l in wanted:
                    entry = langs_cfg.get(l) or {}
                    for key in ("model_file", "voices"):
                        val = entry.get(key)
                        if isinstance(val, str) and val.strip():
                            pats.append(val.strip())
                return list(dict.fromkeys(pats)), []
        elif mtype == "KITTEN2":
            lm_dir = str(cfg.get("lm_dir") or "lm").strip("/") or "lm"
            spk = str(cfg.get("speaker_embedding") or "speaker/model.safetensors").strip("/")
            spk_pat = f"{spk.split('/')[0]}/*" if "/" in spk else spk
            voices = str(cfg.get("voices") or "voices/voices.json").strip("/")
            voices_pat = f"{voices.split('/')[0]}/*" if "/" in voices else voices
            pats = list(dict.fromkeys(["config.json", f"{lm_dir}/*", spk_pat, voices_pat]))
            extra = [("ResembleAI/chatterbox-turbo", ["s3gen_meanflow.safetensors"], None)]
            return pats, extra
        elif mtype in ("ONNX1", "ONNX2"):
            mf = cfg.get("model_file")
            vf = cfg.get("voices")
            if isinstance(mf, str) and mf.strip() and isinstance(vf, str) and vf.strip():
                return list(dict.fromkeys(["config.json", mf.strip(), vf.strip()])), []
    if siblings:
        sib_set = set(siblings)
        if "onnx/vocoder.onnx" in sib_set and "onnx/tts.json" in sib_set:
            here = os.path.dirname(os.path.abspath(__file__))
            if here not in sys.path:
                sys.path.insert(0, here)
            from supertonic3 import _SUPERTONIC_ALLOW_PATTERNS
            return list(_SUPERTONIC_ALLOW_PATTERNS), []
    return None, []


def _download_plan(
    repo_id: str,
    lang: str,
    siblings: list[str] | None = None,
) -> tuple[list[str] | None, str | None, list[tuple[str, list[str] | None, str | None]]]:
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    from supertonic3 import SUPERTONIC3_REPO_ID, SUPERTONIC3_REVISION, _SUPERTONIC_ALLOW_PATTERNS, is_supertonic_target

    if is_supertonic_target(repo_id):
        rev = SUPERTONIC3_REVISION if repo_id.strip().lower() == SUPERTONIC3_REPO_ID.lower() else None
        return list(_SUPERTONIC_ALLOW_PATTERNS), rev, []

    cfg: dict | None = None
    if not siblings or "config.json" in siblings:
        try:
            from huggingface_hub import hf_hub_download

            cfg_path = hf_hub_download(repo_id=repo_id, filename="config.json")
            with open(cfg_path, encoding="utf-8") as f:
                parsed = json.load(f)
            if isinstance(parsed, dict):
                cfg = parsed
        except Exception:
            cfg = None

    pats, extra = _download_plan_from_config(cfg, lang, siblings=siblings)
    return pats, None, extra


def run_download_stream(repo_id: str, lang: str) -> None:
    """Download a HF model while streaming `PROG\\tdone\\ttotal\\tbps\\tpct` lines for native UI progress & cancel."""
    import fnmatch
    import signal
    import threading
    from huggingface_hub import HfApi, snapshot_download

    # Exit immediately on SIGTERM (Cancel button) so background HTTP worker threads never write files after cleanup.
    signal.signal(signal.SIGTERM, lambda _sig, _frame: os._exit(143))

    repo = (repo_id or "").strip()
    if not repo or "/" not in repo:
        print(f"ERR\tUngültiges Modell-Repo: {repo}", flush=True)
        sys.exit(1)

    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    from supertonic3 import SUPERTONIC3_REPO_ID, SUPERTONIC3_REVISION, is_supertonic_target

    initial_rev = (
        SUPERTONIC3_REVISION
        if is_supertonic_target(repo) and repo.lower() == SUPERTONIC3_REPO_ID.lower()
        else None
    )
    info = None
    sibling_names: list[str] = []
    try:
        info = HfApi().model_info(repo_id=repo, revision=initial_rev, files_metadata=True)
        sibling_names = [getattr(sib, "rfilename", "") or "" for sib in (info.siblings or [])]
    except Exception:
        info = None

    patterns, rev, extra_repos = _download_plan(repo, lang or DEFAULT_LANG, siblings=sibling_names)
    total_bytes = 0
    if info is not None:
        for sib in (info.siblings or []):
            rf = getattr(sib, "rfilename", "") or ""
            sz = int(getattr(sib, "size", 0) or 0)
            if not patterns or any(fnmatch.fnmatch(rf, pat) for pat in patterns):
                total_bytes += sz

    for er, epats, erev in extra_repos:
        try:
            einfo = HfApi().model_info(repo_id=er, revision=erev, files_metadata=True)
            for sib in (einfo.siblings or []):
                rf = getattr(sib, "rfilename", "") or ""
                sz = int(getattr(sib, "size", 0) or 0)
                if not epats or any(fnmatch.fnmatch(rf, pat) for pat in epats):
                    total_bytes += sz
        except Exception:
            total_bytes += 1_060_000_000

    base_bytes = _hf_cache_blobs_bytes(repo) + sum(_hf_cache_blobs_bytes(r) for r, _, _ in extra_repos)
    stop_ev = threading.Event()
    t_start = time.monotonic()

    def _poll_progress():
        prev_b = base_bytes
        prev_t = t_start
        while not stop_ev.is_set():
            cur_b = _hf_cache_blobs_bytes(repo) + sum(_hf_cache_blobs_bytes(r) for r, _, _ in extra_repos)
            now = time.monotonic()
            dt = max(0.05, now - prev_t)
            bps = max(0, int((cur_b - prev_b) / dt))
            eff_total = max(total_bytes, cur_b) if total_bytes > 0 else 0
            pct = min(99, int(round((cur_b / eff_total) * 100.0))) if eff_total > 0 else 0
            print(f"PROG\t{cur_b}\t{eff_total}\t{bps}\t{pct}", flush=True)
            prev_b, prev_t = cur_b, now
            stop_ev.wait(0.25)

    poller = threading.Thread(target=_poll_progress, daemon=True)
    poller.start()
    try:
        if patterns is not None:
            snapshot_download(repo_id=repo, revision=rev, allow_patterns=patterns)
        else:
            snapshot_download(repo_id=repo, revision=rev)
        for er, epats, erev in extra_repos:
            snapshot_download(repo_id=er, revision=erev, allow_patterns=epats)
        # Validate loadability + required language weights strictly offline on the local snapshot.
        mgr = ModelManager()
        tts = mgr.get(repo, allow_online=False, lang=lang or DEFAULT_LANG)
        if hasattr(tts, "_fetch") and hasattr(tts, "config") and isinstance(tts.config, dict):
            langs_cfg = tts.config.get("languages")
            if isinstance(langs_cfg, dict) and langs_cfg:
                req_lang = lang or DEFAULT_LANG
                check_lang = req_lang if req_lang in langs_cfg else ("en" if "en" in langs_cfg else next(iter(langs_cfg)))
                entry = langs_cfg.get(check_lang) or {}
                with mgr._offline_scope(True):
                    for key in ("model_file", "voices"):
                        fname = entry.get(key)
                        if isinstance(fname, str) and fname.strip():
                            tts._fetch(fname.strip())
        mgr.unload(repo)
    except Exception as exc:
        stop_ev.set()
        poller.join(timeout=0.5)
        msg = str(exc).replace("\t", " ").replace("\n", " ")
        print(f"ERR\t{msg}", flush=True)
        sys.exit(1)
    finally:
        stop_ev.set()
        poller.join(timeout=0.5)

    final_b = _hf_cache_blobs_bytes(repo) + sum(_hf_cache_blobs_bytes(r) for r, _, _ in extra_repos)
    print(f"PROG\t{final_b}\t{max(total_bytes, final_b)}\t0\t100", flush=True)
    print("DONE", flush=True)


def main() -> None:
    if len(sys.argv) > 2 and sys.argv[1] == "--download-stream":
        run_download_stream(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else DEFAULT_LANG)
        return
    if len(sys.argv) > 1 and sys.argv[1] == "--worker":
        run_worker()
        return

    os.makedirs(SOCK_DIR, mode=0o700, exist_ok=True)
    # OS-level exclusive singleton lock: guarantees at most ONE broker daemon process can ever exist.
    lock_fd = os.open(INSTANCE_LOCK_PATH, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(lock_fd)
        return
    os.ftruncate(lock_fd, 0)
    os.write(lock_fd, f"{os.getpid()}\n".encode("ascii"))

    if os.path.exists(SOCK_PATH):
        os.unlink(SOCK_PATH)

    with open(PID_PATH, "w", encoding="utf-8") as f:
        f.write(str(os.getpid()))

    bundled_nano_dir = _find_bundled_nano_dir()
    worker = WorkerController(idle_ttl_s=int(HW_PROFILE["idleTtlS"]))
    voices_cache = _read_voices_disk_cache()

    old_umask = os.umask(0o077)
    try:
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(SOCK_PATH)
    finally:
        os.umask(old_umask)
    srv.listen(8)

    def cleanup(_signum, _frame):
        worker.stop()
        try:
            srv.close()
        except OSError:
            pass
        for p in (SOCK_PATH, PID_PATH):
            if os.path.exists(p):
                os.unlink(p)
        sys.exit(0)

    signal.signal(signal.SIGTERM, cleanup)
    signal.signal(signal.SIGINT, cleanup)

    while True:
        try:
            ready, _, _ = select.select([srv], [], [], 2.0)
        except InterruptedError:
            continue
        if not ready:
            worker.check_idle()
            continue

        conn, _ = srv.accept()
        try:
            with conn.makefile("r", encoding="utf-8", errors="replace") as reader:
                line = reader.readline().rstrip("\r\n")
            if not line:
                conn.sendall(b"ERR\tempty request\n")
                continue

            parts = line.split("\t")
            cmd = parts[0]

            if cmd == "ENGINE_STATUS":
                info = get_engine_status(bundled_nano_dir)
                info["workerActive"] = worker.is_alive()
                info["workerModel"] = worker.active_model
                info["idleTtlS"] = worker.idle_ttl_s
                conn.sendall(f"OK\t{json.dumps(info, ensure_ascii=False)}\n".encode("utf-8"))
                continue

            if cmd == "SET_IDLE_TTL" and len(parts) >= 2:
                try:
                    val = int(parts[1].strip())
                except ValueError:
                    val = -1
                worker.idle_ttl_s = int(HW_PROFILE["idleTtlS"]) if val < 0 else max(0, min(3600, val))
                worker.check_idle()
                conn.sendall(f"OK\t{worker.idle_ttl_s}\n".encode("utf-8"))
                continue

            if cmd == "UNLOAD":
                target = parts[1].strip() if len(parts) >= 2 else ""
                if not target or not worker.active_model or worker.active_model == target:
                    worker.stop()
                conn.sendall(b"OK\tunloaded\n")
                continue

            if cmd == "VOICES" and len(parts) >= 2:
                target = parts[1].strip() or DEFAULT_MODEL
                cached = voices_cache.get(target)
                if isinstance(cached, dict) and cached.get("voices"):
                    conn.sendall(f"OK\t{json.dumps(cached, ensure_ascii=False)}\n".encode("utf-8"))
                    continue
                resp = worker.call({"cmd": "VOICES", "model": target}, target_model=target)
                if not resp.get("ok"):
                    raise RuntimeError(resp.get("error") or "voices failed")
                info = resp["data"]
                voices_cache[target] = info
                _write_voices_disk_cache(voices_cache)
                conn.sendall(f"OK\t{json.dumps(info, ensure_ascii=False)}\n".encode("utf-8"))
                continue

            if cmd == "SYNTH" and len(parts) >= 10:
                model_id = parts[1].strip() or DEFAULT_MODEL
                voice = parts[2] or DEFAULT_VOICE
                lang = parts[3] or DEFAULT_LANG
                speed = _clamp_speed(parts[4] if parts[4] else 1.1)
                ref_audio = parts[5]
                ref_text = parts[6]
                normalize_model = (parts[7].strip() == "1")
                quality = parts[8].strip().lower() or "standard"
                text = "\t".join(parts[9:]).strip()
                if not text:
                    conn.sendall(b"ERR\tempty text\n")
                    continue
                resp = worker.call(
                    {
                        "cmd": "SYNTH",
                        "model": model_id,
                        "voice": voice,
                        "lang": lang,
                        "speed": speed,
                        "ref_audio": ref_audio,
                        "ref_text": ref_text,
                        "normalize_model": normalize_model,
                        "quality": quality,
                        "text": text,
                    },
                    target_model=model_id,
                )
                if not resp.get("ok"):
                    raise RuntimeError(resp.get("error") or "synthesis failed")
                wav_path = resp["wav_path"]
                duration_ms = int(resp["duration_ms"])
                w_ends = resp.get("word_ends_ms") or []
                w_csv = ",".join(str(int(x)) for x in w_ends) if w_ends else ""
                try:
                    conn.sendall(f"OK\t{wav_path}\t{duration_ms}\t{w_csv}\n".encode("utf-8"))
                except OSError:
                    # Reader was stopped while prefetching; remove orphaned WAV immediately.
                    try:
                        os.unlink(wav_path)
                    except OSError:
                        pass
                continue

            if cmd == "SYNTH_STREAM" and len(parts) >= 11:
                model_id = parts[1].strip() or DEFAULT_MODEL
                voice = parts[2] or DEFAULT_VOICE
                lang = parts[3] or DEFAULT_LANG
                speed = _clamp_speed(parts[4] if parts[4] else 1.1)
                ref_audio = parts[5]
                ref_text = parts[6]
                first_emit = int(parts[7]) if parts[7].isdigit() else 0
                normalize_model = (parts[8].strip() == "1")
                quality = parts[9].strip().lower() or "standard"
                text = "\t".join(parts[10:]).strip()
                if not text:
                    conn.sendall(b"ERR\tempty text\n")
                    continue
                header_sent = False
                client_dead = False
                stream_gen = worker.call_stream(
                    {
                        "cmd": "SYNTH_STREAM",
                        "model": model_id,
                        "voice": voice,
                        "lang": lang,
                        "speed": speed,
                        "ref_audio": ref_audio,
                        "ref_text": ref_text,
                        "first_emit_tokens": first_emit,
                        "normalize_model": normalize_model,
                        "quality": quality,
                        "text": text,
                    },
                    target_model=model_id,
                    cancel_sock=conn,
                )
                try:
                    for msg in stream_gen:
                        if client_dead:
                            continue
                        pcm_raw = base64.b64decode(msg["pcm_b64"])
                        sr = int(msg.get("sr") or 24000)
                        dur_ms = int(msg.get("duration_ms") or 1)
                        is_fin = 1 if msg.get("is_final") else 0
                        w_ends = msg.get("word_ends_ms") or []
                        w_csv = ",".join(str(int(x)) for x in w_ends) if w_ends else ""
                        try:
                            if not header_sent:
                                conn.sendall(f"STREAM\t{sr}\t1\n".encode("utf-8"))
                                header_sent = True
                            conn.sendall(f"CHUNK\t{len(pcm_raw)}\t{dur_ms}\t{is_fin}\t{w_csv}\n".encode("utf-8"))
                            conn.sendall(pcm_raw)
                        except OSError:
                            client_dead = True
                            if not is_fin:
                                break
                except _ClientDisconnected:
                    client_dead = True
                finally:
                    stream_gen.close()
                if not client_dead:
                    try:
                        if not header_sent:
                            conn.sendall(b"STREAM\t24000\t1\n")
                        conn.sendall(b"END\n")
                    except OSError:
                        pass
                continue

            conn.sendall(b"ERR\tinvalid command\n")
        except Exception as exc:
            msg = str(exc).replace("\t", " ").replace("\n", " ")
            try:
                conn.sendall(f"ERR\t{msg}\n".encode("utf-8"))
            except OSError:
                pass
        finally:
            conn.close()
            worker.check_idle()


if __name__ == "__main__":
    main()
