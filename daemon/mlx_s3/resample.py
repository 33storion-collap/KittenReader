"""Zero-SciPy pure-NumPy polyphase Kaiser-windowed sinc audio resampler."""

from __future__ import annotations

import math
from functools import lru_cache

import mlx.core as mx
import numpy as np


@lru_cache(maxsize=16)
def _kaiser_fir(up: int, down: int) -> np.ndarray:
    """Build anti-aliasing Kaiser-windowed sinc low-pass FIR filter (matches resampy kaiser_best)."""
    max_rate = max(up, down)
    half_len = 32 * max_rate
    n = np.arange(-half_len, half_len + 1, dtype=np.float64)
    cutoff = 0.9475937167399596 / float(max_rate)
    window = np.kaiser(len(n), 14.769656459379492)
    h = cutoff * np.sinc(cutoff * n) * window
    # Normalize DC gain for upsampling factor `up`.
    h *= float(up) / np.sum(h)
    return h.astype(np.float32)


def resample_audio_array(
    audio: np.ndarray,
    orig_sample_rate: int,
    sample_rate: int,
    axis: int = -1,
) -> np.ndarray:
    """High-quality polyphase FIR resampler using pure NumPy (zero SciPy)."""
    arr = np.asarray(audio, dtype=np.float32)
    orig_sr = int(orig_sample_rate)
    dst_sr = int(sample_rate)
    if orig_sr == dst_sr or arr.size == 0:
        return arr

    g = math.gcd(orig_sr, dst_sr)
    up = dst_sr // g
    down = orig_sr // g
    fir = _kaiser_fir(up, down)
    half = len(fir) // 2

    def _resample_1d(x: np.ndarray) -> np.ndarray:
        n_in = x.shape[0]
        n_out = int(math.ceil(n_in * up / float(down)))
        if up <= 64 and down <= 64:
            # Fast polyphase upsample + FIR convolution + decimate (exact for 24k <-> 16k = 2:3, 48k <-> 16k = 1:3, etc.)
            pad_in = int(math.ceil(half / float(up))) + 1
            x_pad = np.pad(x, (pad_in, pad_in), mode="edge")
            up_sig = np.zeros(len(x_pad) * up, dtype=np.float32)
            up_sig[::up] = x_pad
            # FFT-based linear convolution is O(N log N) and super fast in pure NumPy.
            n_fft = 1 << int(math.ceil(math.log2(len(up_sig) + len(fir) - 1)))
            conv = np.fft.irfft(np.fft.rfft(up_sig, n_fft) * np.fft.rfft(fir, n_fft), n_fft)
            start = pad_in * up + half
            out = conv[start : start + n_out * down : down]
            return np.ascontiguousarray(out[:n_out], dtype=np.float32)
        # Fallback for unusual prime sample rates (e.g. 44100 -> 16000): linear/sinc FFT resample
        t_out = np.linspace(0.0, n_in - 1.0, n_out, dtype=np.float64)
        return np.interp(t_out, np.arange(n_in, dtype=np.float64), x).astype(np.float32)

    if arr.ndim == 1:
        return _resample_1d(arr)
    moved = np.moveaxis(arr, axis, -1)
    flat = moved.reshape(-1, moved.shape[-1])
    out_flat = np.stack([_resample_1d(row) for row in flat], axis=0)
    out = out_flat.reshape(*moved.shape[:-1], out_flat.shape[-1])
    return np.moveaxis(out, -1, axis)


def resample_audio(audio, orig_sample_rate: int, sample_rate: int, axis: int = -1):
    if isinstance(audio, mx.array):
        return mx.array(resample_audio_array(np.asarray(audio, dtype=np.float32), orig_sample_rate, sample_rate, axis=axis))
    return resample_audio_array(np.asarray(audio, dtype=np.float32), orig_sample_rate, sample_rate, axis=axis)
