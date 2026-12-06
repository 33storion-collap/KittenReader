"""Pure-MLX implementation of KittenTTS 2's XVectorSincNet speaker encoder (Zero PyTorch).

Direct 1:1 port of `kittenml/kittentts2/speaker_embedding.py` (pyannote/embedding MIT,
SincNet + 5-layer TDNN + statistics pooling -> 512-dim speaker embedding).
Loads `speaker/model.safetensors` straight into MLX with zero PyTorch dependency.
"""

from __future__ import annotations

import math
import os
import subprocess
import tempfile

import mlx.core as mx
import mlx.nn as nn
import numpy as np

SAMPLE_RATE = 16000


def load_audio_mono(wav_path: str, target_sr: int) -> np.ndarray:
    """Zero-PyTorch, zero-librosa audio loader supporting WAV/FLAC/OGG and M4A/MP3 (via macOS afconvert)."""
    import soundfile as sf

    path = str(wav_path)
    tmp_wav = None
    try:
        try:
            audio, sr = sf.read(path, dtype="float32", always_2d=False)
        except Exception:
            # Fallback for compressed formats (.m4a, .mp3, .aac, .mp4) using native macOS afconvert.
            fd, tmp_wav = tempfile.mkstemp(prefix="kr_ref_", suffix=".wav")
            os.close(fd)
            res = subprocess.run(
                [
                    "/usr/bin/afconvert",
                    "-f", "WAVE",
                    "-d", f"LEI16@{int(target_sr)}",
                    "-c", "1",
                    path,
                    tmp_wav,
                ],
                capture_output=True,
                text=True,
            )
            if res.returncode != 0:
                raise RuntimeError(f"afconvert failed for {path}: {res.stderr.strip()}")
            audio, sr = sf.read(tmp_wav, dtype="float32", always_2d=False)
    finally:
        if tmp_wav and os.path.exists(tmp_wav):
            try:
                os.unlink(tmp_wav)
            except OSError:
                pass

    audio = np.asarray(audio, dtype=np.float32)
    if audio.ndim == 2:
        audio = audio.mean(axis=1)
    if sr != target_sr:
        from mlx_s3.resample import resample_audio_array
        audio = resample_audio_array(audio, int(sr), int(target_sr))
    return np.ascontiguousarray(audio, dtype=np.float32)


def _conv1d_ncl(x: mx.array, weight_oik: mx.array, bias: mx.array | None, stride: int = 1, dilation: int = 1) -> mx.array:
    """PyTorch-layout (N, C, L) Conv1d via MLX (N, L, C) conv1d with OIK -> OKI transpose."""
    # x: (N, C_in, L) -> (N, L, C_in)
    x_nlc = mx.transpose(x, (0, 2, 1))
    w_oki = mx.transpose(weight_oik, (0, 2, 1))
    y_nlc = mx.conv1d(x_nlc, w_oki, stride=stride, padding=0, dilation=dilation)
    if bias is not None:
        y_nlc = y_nlc + bias[None, None, :]
    return mx.transpose(y_nlc, (0, 2, 1))


def _maxpool1d_ncl(x: mx.array, kernel_size: int = 3, stride: int = 3) -> mx.array:
    """Exact non-overlapping MaxPool1d for (N, C, L) matching PyTorch nn.MaxPool1d(3, stride=3)."""
    n, c, length = x.shape
    out_len = (length - kernel_size) // stride + 1
    if out_len <= 0:
        raise ValueError(f"Input length {length} too short for MaxPool1d({kernel_size}, stride={stride})")
    if kernel_size == stride:
        trimmed = x[:, :, : out_len * stride].reshape(n, c, out_len, kernel_size)
        return mx.max(trimmed, axis=-1)
    idx = mx.arange(out_len)[:, None] * stride + mx.arange(kernel_size)[None, :]
    return mx.max(x[:, :, idx], axis=-1)


def _instance_norm1d_ncl(x: mx.array, weight: mx.array, bias: mx.array, eps: float = 1e-5) -> mx.array:
    """Exact PyTorch nn.InstanceNorm1d(C, affine=True, eps=1e-5) on (N, C, L)."""
    mean = mx.mean(x, axis=-1, keepdims=True)
    var = mx.mean((x - mean) ** 2, axis=-1, keepdims=True)
    normed = (x - mean) / mx.sqrt(var + eps)
    return normed * weight[None, :, None] + bias[None, :, None]


def _batch_norm1d_eval_ncl(
    x: mx.array,
    weight: mx.array,
    bias: mx.array,
    running_mean: mx.array,
    running_var: mx.array,
    eps: float = 1e-5,
) -> mx.array:
    """Exact PyTorch nn.BatchNorm1d eval forward on (N, C, L)."""
    inv_std = mx.rsqrt(running_var + eps)
    return (x - running_mean[None, :, None]) * (weight * inv_std)[None, :, None] + bias[None, :, None]


class MLXXVectorSincNet:
    """Zero-PyTorch Pure-MLX forward pass of pyannote's XVectorSincNet (512-dim speaker embedding)."""

    def __init__(self, weights_path: str) -> None:
        self.weights_path = str(weights_path)
        self._state: dict[str, mx.array] | None = None
        half_k = 251 // 2
        self._window = mx.array(np.hamming(251)[:half_k].astype(np.float32))
        self._n = mx.array(
            (2.0 * math.pi * (np.arange(-half_k, 0.0, dtype=np.float32).reshape(1, -1) / float(SAMPLE_RATE)))
        )

    def _load(self) -> dict[str, mx.array]:
        if self._state is None:
            raw = mx.load(self.weights_path)
            self._state = {
                k: v.astype(mx.float32)
                for k, v in raw.items()
                if not k.startswith("loss_func.") and not k.endswith("num_batches_tracked")
            }
            mx.eval(self._state)
        return self._state

    def unload(self) -> None:
        self._state = None

    def _band_pass(self, low: mx.array, high: mx.array, kind: str) -> mx.array:
        band = (high - low)[:, 0]
        ft_low = low @ self._n
        ft_high = high @ self._n
        half_n = self._n / 2.0
        if kind == "cos":
            left = ((mx.sin(ft_high) - mx.sin(ft_low)) / half_n) * self._window
            center = 2.0 * band[:, None]
            right = left[:, ::-1]
        else:
            left = ((mx.cos(ft_low) - mx.cos(ft_high)) / half_n) * self._window
            center = mx.zeros_like(band[:, None])
            right = -left[:, ::-1]
        bp = mx.concatenate([left, center, right], axis=1) / (2.0 * band[:, None])
        return bp.reshape(40, 1, 251)

    def _sinc_filters(self, st: dict[str, mx.array]) -> mx.array:
        low_hz = st["sincnet.conv1d.0.filterbank.low_hz_"]
        band_hz = st["sincnet.conv1d.0.filterbank.band_hz_"]
        low = 50.0 + mx.abs(low_hz)
        high = mx.clip(low + 50.0 + mx.abs(band_hz), 50.0, SAMPLE_RATE / 2.0)
        return mx.concatenate([self._band_pass(low, high, "cos"), self._band_pass(low, high, "sin")], axis=0)

    def embed_waveform(self, wav_16k: np.ndarray) -> np.ndarray:
        st = self._load()
        x = mx.array(np.asarray(wav_16k, dtype=np.float32))[None, None, :]  # (1, 1, L)

        # SincNet stage 0: wav_norm -> ParamSincFilterbank -> abs -> maxpool -> instancenorm -> leaky_relu
        x = _instance_norm1d_ncl(x, st["sincnet.wav_norm1d.weight"], st["sincnet.wav_norm1d.bias"])
        x = _conv1d_ncl(x, self._sinc_filters(st), None, stride=10, dilation=1)
        x = mx.abs(x)
        x = _maxpool1d_ncl(x, 3, 3)
        x = _instance_norm1d_ncl(x, st["sincnet.norm1d.0.weight"], st["sincnet.norm1d.0.bias"])
        x = nn.leaky_relu(x, negative_slope=0.01)

        # SincNet stages 1 & 2
        for i in (1, 2):
            x = _conv1d_ncl(x, st[f"sincnet.conv1d.{i}.weight"], st[f"sincnet.conv1d.{i}.bias"], stride=1, dilation=1)
            x = _maxpool1d_ncl(x, 3, 3)
            x = _instance_norm1d_ncl(x, st[f"sincnet.norm1d.{i}.weight"], st[f"sincnet.norm1d.{i}.bias"])
            x = nn.leaky_relu(x, negative_slope=0.01)

        # 5 TDNN blocks: (Conv1d, LeakyReLU, BatchNorm1d) at indices (0,2), (3,5), (6,8), (9,11), (12,14)
        dilations = (1, 2, 3, 1, 1)
        for blk_idx, dil in enumerate(dilations):
            c_idx = blk_idx * 3
            bn_idx = c_idx + 2
            x = _conv1d_ncl(x, st[f"tdnns.{c_idx}.weight"], st[f"tdnns.{c_idx}.bias"], stride=1, dilation=dil)
            x = nn.leaky_relu(x, negative_slope=0.01)
            x = _batch_norm1d_eval_ncl(
                x,
                st[f"tdnns.{bn_idx}.weight"],
                st[f"tdnns.{bn_idx}.bias"],
                st[f"tdnns.{bn_idx}.running_mean"],
                st[f"tdnns.{bn_idx}.running_var"],
            )

        # Statistics pooling: mean + unbiased std (ddof=1) over time
        mean = mx.mean(x, axis=-1)
        t_len = x.shape[-1]
        var = mx.sum((x - mean[:, :, None]) ** 2, axis=-1) / max(1, t_len - 1)
        std = mx.sqrt(mx.maximum(var, 0.0))
        pooled = mx.concatenate([mean, std], axis=-1)  # (1, 3000)

        out = pooled @ st["embedding.weight"].T + st["embedding.bias"]
        mx.eval(out)
        return np.asarray(out[0], dtype=np.float32)

    def __call__(self, wav_path: str) -> np.ndarray:
        wav16 = load_audio_mono(str(wav_path), SAMPLE_RATE)
        emb = self.embed_waveform(wav16)
        # Release one-shot speaker encoder weights right after extraction.
        self.unload()
        return emb
