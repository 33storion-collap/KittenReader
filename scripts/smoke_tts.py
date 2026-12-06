#!/usr/bin/env python3
"""Synthesize DE/EN Nano speech with network connections blocked; no playback."""

import argparse
from pathlib import Path
import socket
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--resources", type=Path, help="Test a built app's Contents/Resources directory")
args = parser.parse_args()
root = Path(__file__).resolve().parent.parent
resources = args.resources.resolve() if args.resources else root
sys.path.insert(0, str(resources / "daemon"))

def reject_connection(*args, **kwargs):
    raise AssertionError("Unexpected network connection")


# This is a standalone test process. Avoid unittest: release runtimes omit it.
socket.socket.connect = reject_connection
import numpy as np
import soundfile as sf
import mlx_kitten2  # Verify the optional MLX engine imports without PyTorch.
from tts_server import ModelManager, NANO_REPO_ID, synthesize_to_wav

model_dir = resources / ("models/nano" if args.resources else "assets/models/nano")
manager = ModelManager(str(model_dir))
for language, text in [("de", "Hallo Welt. Dies ist ein kurzer Test."), ("en", "Hello world. This is a short test.")]:
    wav, duration, word_ends = synthesize_to_wav(manager, NANO_REPO_ID, text, "Paul", language, 1.1, "", "")
    try:
        audio, sample_rate = sf.read(wav)
        assert sample_rate == 24000 and duration > 0
        assert len(audio) > 100 and np.isfinite(audio).all() and np.max(np.abs(audio)) > 0
        assert word_ends and all(a < b for a, b in zip(word_ends, word_ends[1:]))
        print(f"{language}: {duration} ms, {sample_rate} Hz, valid audio and word timings; offline.")
    finally:
        Path(wav).unlink(missing_ok=True)
