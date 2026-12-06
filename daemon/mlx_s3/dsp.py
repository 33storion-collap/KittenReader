"""Minimal Pure-MLX DSP utilities used by S3Gen & S3TokenizerV2 (hanning, stft, mel_filters)."""

import math
from functools import lru_cache
from typing import Optional

import mlx.core as mx

__all__ = ["hanning", "STR_TO_WINDOW_FN", "stft", "mel_filters"]


@lru_cache(maxsize=None)
def hanning(size, periodic=False):
    """Hanning (Hann) window."""
    denom = size if periodic else size - 1
    return mx.array(
        [0.5 * (1 - math.cos(2 * math.pi * n / denom)) for n in range(size)]
    )


STR_TO_WINDOW_FN = {
    "hann": hanning,
    "hanning": hanning,
}


def stft(
    x,
    n_fft=800,
    hop_length=None,
    win_length=None,
    window: mx.array | str = "hann",
    center=True,
    pad_mode="reflect",
):
    if hop_length is None:
        hop_length = n_fft // 4
    if win_length is None:
        win_length = n_fft

    if isinstance(window, str):
        window_fn = STR_TO_WINDOW_FN.get(window.lower())
        if window_fn is None:
            raise ValueError(f"Unknown window function: {window}")
        w = window_fn(win_length)
    else:
        w = window

    if w.shape[0] < n_fft:
        padding = n_fft - w.shape[0]
        w = mx.pad(w, [(padding // 2, padding - padding // 2)])

    def _pad(x, padding, pad_mode="reflect"):
        if pad_mode == "constant":
            return mx.pad(x, [(padding, padding)])
        elif pad_mode == "reflect":
            prefix = x[1 : padding + 1][::-1]
            suffix = x[-(padding + 1) : -1][::-1]
            return mx.concatenate([prefix, x, suffix])
        else:
            raise ValueError(f"Invalid pad_mode {pad_mode}")

    if center:
        x = _pad(x, n_fft // 2, pad_mode)

    num_frames = 1 + (x.shape[0] - n_fft) // hop_length
    if num_frames <= 0:
        raise ValueError(
            f"Input is too short (length={x.shape[0]}) for n_fft={n_fft} with hop_length={hop_length} and center={center}."
        )

    shape = (num_frames, n_fft)
    strides = (hop_length, 1)
    frames = mx.as_strided(x, shape=shape, strides=strides)
    return mx.fft.rfft(frames * w)


@lru_cache(maxsize=None)
def mel_filters(
    sample_rate: int,
    n_fft: int,
    n_mels: int,
    f_min: float = 0,
    f_max: Optional[float] = None,
    norm: Optional[str] = None,
    mel_scale: str = "htk",
    precise: bool = False,
) -> mx.array:
    """Triangular mel filterbank as an mx.array of shape (n_mels, n_fft // 2 + 1)."""

    def hz_to_mel(freq, mel_scale="htk"):
        if mel_scale == "htk":
            return 2595.0 * math.log10(1.0 + freq / 700.0)
        f_min_s, f_sp = 0.0, 200.0 / 3
        mels = (freq - f_min_s) / f_sp
        min_log_hz = 1000.0
        min_log_mel = (min_log_hz - f_min_s) / f_sp
        logstep = math.log(6.4) / 27.0
        if freq >= min_log_hz:
            mels = min_log_mel + math.log(freq / min_log_hz) / logstep
        return mels

    def mel_to_hz(mels, mel_scale="htk"):
        if mel_scale == "htk":
            return 700.0 * (10.0 ** (mels / 2595.0) - 1.0)
        f_min_s, f_sp = 0.0, 200.0 / 3
        freqs = f_min_s + f_sp * mels
        min_log_hz = 1000.0
        min_log_mel = (min_log_hz - f_min_s) / f_sp
        logstep = math.log(6.4) / 27.0
        freqs = mx.where(
            mels >= min_log_mel,
            min_log_hz * mx.exp(logstep * (mels - min_log_mel)),
            freqs,
        )
        return freqs

    f_max = f_max or sample_rate / 2

    def _build(dtype):
        n_freqs = n_fft // 2 + 1
        all_freqs = mx.linspace(0, sample_rate // 2, n_freqs, dtype=dtype)
        m_min = hz_to_mel(f_min, mel_scale)
        m_max = hz_to_mel(f_max, mel_scale)
        m_pts = mx.linspace(m_min, m_max, n_mels + 2, dtype=dtype)
        f_pts = mel_to_hz(m_pts, mel_scale)
        f_diff = f_pts[1:] - f_pts[:-1]
        slopes = mx.expand_dims(f_pts, 0) - mx.expand_dims(all_freqs, 1)
        down_slopes = (-slopes[:, :-2]) / f_diff[:-1]
        up_slopes = slopes[:, 2:] / f_diff[1:]
        filterbank = mx.maximum(
            mx.zeros_like(down_slopes), mx.minimum(down_slopes, up_slopes)
        )
        if norm == "slaney":
            enorm = 2.0 / (f_pts[2 : n_mels + 2] - f_pts[:n_mels])
            filterbank *= mx.expand_dims(enorm, 0)
        return filterbank.moveaxis(0, 1)

    if precise:
        with mx.stream(mx.cpu):
            return _build(mx.float64).astype(mx.float32)
    return _build(mx.float32)
