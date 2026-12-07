#!/usr/bin/env python3
"""Offline smoke test for DE/EN Nano, streaming PCM, MLX helpers, Supertonic normalization, and doc import."""

import argparse
import os
from pathlib import Path
import socket
import struct
import sys
import tempfile
import wave

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--resources", type=Path, help="Test a built app's Contents/Resources directory")
args = parser.parse_args()
root = Path(__file__).resolve().parent.parent
resources = args.resources.resolve() if args.resources else root
sys.path.insert(0, str(resources / "daemon"))


def reject_connection(*_args, **_kwargs):
    raise AssertionError("Unexpected network connection")


# This is a standalone test process. Avoid unittest: release runtimes omit it.
socket.socket.connect = reject_connection
os.environ["HF_HUB_OFFLINE"] = "1"

import numpy as np
import soundfile as sf
import doc_import
import mlx_kitten2  # Verify the optional MLX engine imports without PyTorch.
import supertonic3
from tts_server import (
    HW_PROFILE,
    ModelManager,
    NANO_REPO_ID,
    get_engine_status,
    synthesize_stream_pcm,
    synthesize_to_wav,
)

# 1. Hardware topology & engine status consistency
model_dir = resources / ("models/nano" if args.resources else "assets/models/nano")
status = get_engine_status(str(model_dir))
assert status["mlxAvailable"] == (status["mode"] == "ready")
assert status["engineType"] == ("pure-mlx" if status["mlxAvailable"] else "onnx")
assert HW_PROFILE["nanoThreads"] >= 1 and HW_PROFILE["miniThreads"] >= 2
if HW_PROFILE["appleSilicon"]:
    assert HW_PROFILE.get("pCluster") and HW_PROFILE.get("eCluster")
    if HW_PROFILE["ramGB"] <= 16:
        assert HW_PROFILE["mlxCacheLimitMB"] == 64

# 2. Offline DE/EN Nano WAV + streaming PCM + honest INT4 fallback + zero redundant _fetch
manager = ModelManager(str(model_dir))
for language, text in [("de", "Hallo Welt. Dies ist ein kurzer Test."), ("en", "Hello world. This is a short test.")]:
    wav, duration, word_ends = synthesize_to_wav(manager, NANO_REPO_ID, text, "Paul", language, 1.1, "", "")
    try:
        audio, sample_rate = sf.read(wav)
        assert sample_rate == 24000 and duration > 0
        assert len(audio) > 100 and np.isfinite(audio).all() and np.max(np.abs(audio)) > 0
        assert word_ends and all(a < b for a, b in zip(word_ends, word_ends[1:]))
        print(f"{language} WAV: {duration} ms, {sample_rate} Hz, valid audio and word timings; offline.")
    finally:
        Path(wav).unlink(missing_ok=True)

    frames = list(synthesize_stream_pcm(manager, NANO_REPO_ID, text, "Paul", language, 1.1, "", ""))
    assert len(frames) == 1 and frames[0][3] is True and frames[0][2] > 0 and frames[0][4]
    print(f"{language} PCM: {frames[0][2]} ms, {frames[0][1]} Hz, final=True; offline.")

assert os.environ.get("HF_HUB_OFFLINE") == "1", "HF_HUB_OFFLINE=1 was unexpectedly cleared"

# Honest INT4 fallback on INT8-only bundled Nano + 0 _fetch calls on warm cached session
tts_obj = manager.get(str(model_dir), allow_online=False, lang="en", quality="int4")
assert manager.loaded_quality == "int8"
_ = tts_obj._session("en")
fetch_hits = []
orig_fetch = tts_obj._fetch
tts_obj._fetch = lambda name: (fetch_hits.append(name), orig_fetch(name))[1]
_ = tts_obj._session("en")
tts_obj._fetch = orig_fetch
assert len(fetch_hits) == 0, f"Expected 0 cached _fetch calls, got {fetch_hits}"

# 3. MLX splitting, lookahead parity (280 ms == 280 ms + empty last block) & reference cache invalidation
long_de = ("Dies ist ein langer deutscher Absatz ohne jedes Satzzeichen der die Wortgrenzen prueft " * 12)[:959].strip()
mlx_chunks = mlx_kitten2._split_for_synthesis(long_de, max_chars=240, min_chars=80)
assert len(mlx_chunks) > 3 and all(len(c) <= 240 for c in mlx_chunks)

inst = mlx_kitten2.PureMLXKitten2.__new__(mlx_kitten2.PureMLXKitten2)
inst._reference_cache = {}
inst.voices = {}
inst.config = {}
inst.use_reference_prompt = False
inst.emotion_control = None
inst.decode_presets = {"default": {}}
inst.default_preset = "default"
inst.repetition_window = 50
inst.chunk_chars = 240
inst.chunk_min_chars = 80
inst.token_map = None
inst.tokenizer = type("Tok", (), {"encode": lambda self, s, add_special_tokens=False: [1, 2]})()
inst.transcriber = type("Tr", (), {"current_lang": "en", "__call__": lambda self, p: f"tr_{self.current_lang}"})()
inst._cached_speaker_embedding = lambda p: np.zeros(8, dtype=np.float32)
inst.codec = type(
    "Codec",
    (),
    {
        "sample_rate": 24000,
        "_ref_cache": {},
        "encode_reference": lambda self, p: [1],
        "reference_conditioning": lambda self, p, normalize_ref=False: {"size": os.path.getsize(p)},
        "decode": lambda self, cond, ids: ids,
    },
)()
inst.model = type("Model", (), {"speaker_embedding": lambda self, e: e})()
orig_brp, orig_bgp = mlx_kitten2.build_reference_prefix, mlx_kitten2.build_generation_prompt
mlx_kitten2.build_reference_prefix = lambda *a, **kw: [0]
mlx_kitten2.build_generation_prompt = lambda *a, **kw: [0]
try:
    with tempfile.TemporaryDirectory() as tmp:
        wp = os.path.join(tmp, "ref.wav")
        for n_samp in (2000, 4000):
            with wave.open(wp, "wb") as wf:
                wf.setnchannels(1)
                wf.setsampwidth(2)
                wf.setframerate(24000)
                wf.writeframes(struct.pack("<" + "h" * n_samp, *([500] * n_samp)))
            ref = inst._speaker(reference=wp)
            assert ref["conditioning"]["size"] == os.path.getsize(wp)
        inst.transcriber.current_lang = "de"
        assert inst._speaker(reference=wp)["transcript"] == "tr_de"

    blk = np.ones(2400, dtype=np.float32) * 0.2  # 100 ms @ 24 kHz
    inst._prepare_chunks = lambda text, normalize, options: (["a.", "b."], None)
    inst._speaker = lambda **kw: {"prefix": [], "embedding": None, "conditioning": {}}
    inst.model.generate_tokens = lambda *a, **kw: blk.copy()
    exp_len = len(inst.generate("a. b."))
    stm_chunks = list(inst.generate_pcm_stream("a. b."))
    assert exp_len == sum(len(c[0]) for c in stm_chunks) == 6720  # 280 ms (100 + 80 + 100)
    assert stm_chunks[-1][1] is True

    seq = iter([blk.copy(), None])
    inst.model.generate_tokens = lambda *a, **kw: next(seq)
    empty_last = list(inst.generate_pcm_stream("a. b."))
    assert len(empty_last) == 1 and empty_last[0][1] is True
finally:
    mlx_kitten2.build_reference_prefix, mlx_kitten2.build_generation_prompt = orig_brp, orig_bgp

# 4. Supertonic normalization (with real num2words) & splitting
st_chunks = supertonic3._split_long_chunk(long_de, max_len=260)
assert len(st_chunks) > 3 and all(len(c) <= 260 for c in st_chunks)
assert "one thousand dollars fifty" in supertonic3._normalize_text("$1,000.50", "en")
assert "eintausend Euro" in supertonic3._normalize_text("1.000,50 €", "de")

# 5. Lossless TXT UTF-16 BOM & standalone numbers
with tempfile.TemporaryDirectory() as tmp:
    p = Path(tmp) / "u16.txt"
    p.write_bytes("Bericht\n\n2026\n\n12345\n".encode("utf-16"))
    imp = doc_import.import_file(str(p))["chapters"][0]["text"]
    assert "2026" in imp and "12345" in imp and "\x00" not in imp

print("All offline smoke assertions passed (Nano WAV/PCM, MLX parity/cache, Supertonic, doc_import, topology).")
