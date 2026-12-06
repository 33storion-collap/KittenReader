"""Zero-PyTorch Pure-MLX loader for ResembleAI/chatterbox-turbo `s3gen_meanflow.safetensors`.

Loads `S3Token2Wav(meanflow=True)` (flow + HiFi-GAN + CAMPPlus) and lazily loads
`S3TokenizerV2` (only when encoding/conditioning an uncached reference clip, saving ~495 MB
of resident memory during everyday synthesis).
"""

from __future__ import annotations

import gc
import os
import re

import mlx.core as mx
import numpy as np
from mlx.utils import tree_flatten

from .s3gen.hifigan import Conv1dPT, ConvTranspose1dPT
from .s3gen.s3gen import S3GEN_SIL, S3GEN_SR, S3_SR, SPEECH_VOCAB_SIZE, S3Token2Wav
from .s3gen.xvector import CAMPPlus
from .s3tokenizer.model_v2 import S3TokenizerV2

CHATTERBOX_REPO = "ResembleAI/chatterbox-turbo"
S3GEN_WEIGHTS = "s3gen_meanflow.safetensors"
DECODER_COND_SECONDS = 10
DECODER_MIN_SECONDS = 6.0
CFM_TIMESTEPS = 2


def _remap_s3gen_key(key: str) -> str:
    """Map raw PyTorch ResembleAI `s3gen_meanflow.safetensors` keys to Pure-MLX `S3Token2Wav`."""
    k = key[5:] if key.startswith("flow.") else key

    if k.startswith("decoder.estimator."):
        k = re.sub(r"(down|mid|up)_blocks\.(\d+)\.0\.", r"\1_blocks.\2.resnet.", k)
        k = re.sub(r"(down|mid|up)_blocks\.(\d+)\.1\.(\d+)\.", r"\1_blocks.\2.transformer_blocks.\3.", k)
        k = re.sub(r"down_blocks\.(\d+)\.2\.", r"down_blocks.\1.downsample.conv.conv.", k)
        k = re.sub(r"up_blocks\.(\d+)\.2\.", r"up_blocks.\1.upsample.conv.conv.", k)
        k = re.sub(r"(block1|block2|final_block)\.block\.0\.", r"\1.block.0.conv.conv.", k)
        k = re.sub(r"(block1|block2|final_block)\.block\.2\.", r"\1.block.1.", k)
        k = k.replace(".mlp.1.", ".mlp.0.")
        k = k.replace(".ff.net.2.", ".ff.net.1.")
        k = re.sub(r"\.res_conv\.(weight|bias)$", r".res_conv.conv.\1", k)
        k = re.sub(r"\.final_proj\.(weight|bias)$", r".final_proj.conv.\1", k)
        return k

    if k.startswith("encoder.embed.out.") or k.startswith("encoder.up_embed.out."):
        k = k.replace(".out.0.", ".linear.").replace(".out.1.", ".norm.")
        return k

    if k.startswith("mel2wav.f0_predictor.condnet."):
        m = re.match(r"mel2wav\.f0_predictor\.condnet\.(\d+)\.(weight|bias)$", k)
        if m:
            idx = int(m.group(1)) // 2
            return f"mel2wav.f0_predictor.condnet.{idx}.conv.{m.group(2)}"
        return k

    if k.startswith("mel2wav."):
        k = re.sub(
            r"^(mel2wav\.(?:conv_pre|conv_post|ups\.\d+|source_downs\.\d+|"
            r"resblocks\.\d+\.convs[12]\.\d+|source_resblocks\.\d+\.convs[12]\.\d+))\.(weight|bias)$",
            r"\1.conv.\2",
            k,
        )
        return k

    return k


def _fold_weight_norm(g_arr: mx.array, v_arr: mx.array) -> mx.array:
    """Fold PyTorch parametrized weight_norm (dim=0): w = g * v / ||v||."""
    g = g_arr.astype(mx.float32)
    v = v_arr.astype(mx.float32)
    axes = tuple(range(1, v.ndim))
    norm = mx.sqrt(mx.sum(v * v, axis=axes, keepdims=True) + 1e-12)
    return g * (v / norm)


def load_mlx_s3gen(
    weights_path: str,
    flow_bf16: bool = True,
    hifi_fp16: bool = False,
    load_speaker_encoder: bool = False,
) -> S3Token2Wav:
    """Load `S3Token2Wav(meanflow=True)` cleanly into MLX (skips 495 MB `tokenizer.*` & 26.4 MB `speaker_encoder.*`!).

    Casting `encoder` + `decoder` (445 MB fp32) to `bfloat16` drops GPU active RAM sharply.
    When `hifi_fp16=True` (auto-enabled on <=16 GB Macs), HiFi-GAN Conv1d/ConvTranspose1d weights run
    in `float16` (-620 MB GPU peak, -52 MB steady) while Snake, SineGen, F0Predictor, conv_post & ISTFT
    stay strictly in `float32`.
    """
    raw = mx.load(str(weights_path))
    model = S3Token2Wav(meanflow=True, load_speaker_encoder=load_speaker_encoder)
    expected = {k: v.shape for k, v in tree_flatten(model.parameters())}

    wn_groups: dict[str, dict[str, mx.array]] = {}
    mapped: dict[str, mx.array] = {}

    for k, v in raw.items():
        if k.startswith("tokenizer.") or "num_batches_tracked" in k:
            continue
        if k.startswith("speaker_encoder."):
            if not load_speaker_encoder or model.speaker_encoder is None:
                continue
            sub_k = k[len("speaker_encoder."):]
            spk_san = model.speaker_encoder.sanitize({sub_k: v})
            for sk, sv in spk_san.items():
                mapped[f"speaker_encoder.{sk}"] = sv
            continue

        if ".parametrizations.weight.original0" in k:
            base = k.replace(".parametrizations.weight.original0", "")
            wn_groups.setdefault(base, {})["g"] = v
            continue
        if ".parametrizations.weight.original1" in k:
            base = k.replace(".parametrizations.weight.original1", "")
            wn_groups.setdefault(base, {})["v"] = v
            continue

        nk = _remap_s3gen_key(k)
        mapped[nk] = v

    for base, parts in wn_groups.items():
        w = _fold_weight_norm(parts["g"], parts["v"])
        nk = _remap_s3gen_key(f"{base}.weight")
        mapped[nk] = w

    del raw, wn_groups

    # Transpose PyTorch Conv1d (O,I,K)->(O,K,I), ConvTranspose1d (I,O,K)->(O,K,I), Conv2d (O,I,H,W)->(O,H,W,I)
    # verified strictly against `expected[key]`.
    final_weights: dict[str, mx.array] = {}
    for k, v in mapped.items():
        if k not in expected:
            continue
        exp_shape = expected[k]
        if v.shape != exp_shape:
            if v.ndim == 3:
                if ".ups." in k and k.startswith("mel2wav."):
                    cand = mx.transpose(v, (1, 2, 0))
                else:
                    cand = mx.transpose(v, (0, 2, 1))
                if cand.shape != exp_shape:
                    # Try alternate 3D permutation only if needed
                    alt = mx.transpose(v, (1, 2, 0)) if ".ups." not in k else mx.transpose(v, (0, 2, 1))
                    if alt.shape == exp_shape:
                        cand = alt
                v = cand
            elif v.ndim == 4:
                v = mx.transpose(v, (0, 2, 3, 1))
        if v.shape != exp_shape:
            raise ValueError(f"[mlx_s3] Shape mismatch for {k}: got {v.shape}, expected {exp_shape}")
        final_weights[k] = v

    missing = sorted(set(expected) - set(final_weights) - {
        "encoder.embed.pos_enc.pe",
        "encoder.up_embed.pos_enc.pe",
        "mel2wav.stft_window",
        "trim_fade",
    })
    if missing:
        raise ValueError(f"[mlx_s3] Missing {len(missing)} s3gen weights: {missing[:8]}")

    model.load_weights(list(final_weights.items()), strict=False)
    if flow_bf16:
        model.decoder.set_dtype(mx.bfloat16)
        model.encoder.set_dtype(mx.bfloat16)
    if hifi_fp16:
        for name, mod in model.mel2wav.named_modules():
            if isinstance(mod, (Conv1dPT, ConvTranspose1dPT)) and not (
                name.startswith("f0_predictor") or name == "conv_post"
            ):
                mod.conv.weight = mod.conv.weight.astype(mx.float16)
                if getattr(mod.conv, "bias", None) is not None:
                    mod.conv.bias = mod.conv.bias.astype(mx.float16)
    model.eval()
    mx.eval(model.parameters())
    del mapped, final_weights
    gc.collect()
    return model


def load_mlx_campplus(weights_path: str) -> CAMPPlus:
    """Lazily load `CAMPPlus` (26.4 MB) from `s3gen_meanflow.safetensors` (`speaker_encoder.*` keys only)."""
    raw = mx.load(str(weights_path))
    cam = CAMPPlus(feat_dim=80, embedding_size=192, growth_rate=32, bn_size=4, init_channels=128)
    spk_raw = {k[len("speaker_encoder."):]: v for k, v in raw.items() if k.startswith("speaker_encoder.") and "num_batches_tracked" not in k}
    del raw
    spk_san = cam.sanitize(spk_raw)
    cam.load_weights(list(spk_san.items()), strict=False)
    cam.eval()
    mx.eval(cam.parameters())
    del spk_raw, spk_san
    gc.collect()
    return cam


def load_mlx_s3tokenizer(weights_path: str) -> S3TokenizerV2:
    """Lazily load `S3TokenizerV2` from `s3gen_meanflow.safetensors` (`tokenizer.*` keys only)."""
    raw = mx.load(str(weights_path))
    tok = S3TokenizerV2("speech_tokenizer_v2_25hz")
    tok_raw = {k[len("tokenizer."):]: v for k, v in raw.items() if k.startswith("tokenizer.")}
    del raw
    tok_san = tok.sanitize(tok_raw)
    tok_san.pop("window", None)
    tok.load_weights(list(tok_san.items()), strict=False)
    tok.eval()
    mx.eval(tok.parameters())
    del tok_raw, tok_san
    gc.collect()
    return tok


def tokenize_audio_16k(tok: S3TokenizerV2, wav_16k: np.ndarray) -> list[int]:
    """Encode a 16 kHz mono float32 waveform into 25 Hz S3 speech tokens (matching PyTorch s3tokenizer)."""
    from .dsp import mel_filters, stft

    wav = np.asarray(wav_16k, dtype=np.float32)
    if wav.ndim > 1:
        wav = wav.mean(axis=-1)
    # Match s3tokenizer.log_mel_spectrogram (n_fft=400, hop_length=160, n_mels=128)
    wav_mx = mx.array(wav)
    spec = stft(wav_mx, n_fft=400, hop_length=160, window="hann", pad_mode="reflect")
    # stft returns (T_frames, n_fft//2 + 1) -> match torch.stft[:-1] (drop last frame)
    magnitudes = mx.abs(spec[:-1, :]).T ** 2  # (201, T)
    filters = tok._mel_filters if hasattr(tok, "_mel_filters") and tok._mel_filters is not None else mel_filters(
        sample_rate=S3_SR, n_fft=400, n_mels=128, norm="slaney", mel_scale="slaney"
    )
    if filters.shape[0] != 128 and filters.shape[1] == 128:
        filters = filters.T
    mel_spec = filters @ magnitudes
    log_spec = mx.log10(mx.maximum(mel_spec, 1e-10))
    log_spec = mx.maximum(log_spec, mx.max(log_spec) - 8.0)
    log_spec = (log_spec + 4.0) / 4.0  # (128, T)

    mels = log_spec[None, :, :]  # (1, 128, T)
    mel_lens = mx.array([mels.shape[2]], dtype=mx.int32)
    codes, code_lens = tok(mels, mel_lens)
    mx.eval(codes, code_lens)
    n = int(code_lens[0].item())
    return [int(x) for x in np.asarray(codes[0, :n]).tolist()]
