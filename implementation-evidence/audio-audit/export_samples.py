#!/usr/bin/env python3
"""Offline renders of the iOS effect presets for listening A/B.

Mirrors ApuMusic/ApuAudioTap.c math (RBJ biquads, virtual-bass harmonic,
M/S widen, linked compressor, soft limiter at the preset ceiling) with the
same parameter table as ApuMusic/AudioEffectPresets.swift (speaker variants).
One song (《淘汰》陈奕迅， netease 65528), 15 s segment, 16-bit WAV out.
Also renders the EQ-only frequency-response curves (PNG/SVG data in summary).
"""
import json
import math
import os
import subprocess
import time
import urllib.parse

import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from scipy.io import wavfile
from scipy.signal import sos2tf, tf2zpk  # noqa: F401  (kept for environment parity checks)

BASE = "https://kenmusic.kdns.fr"
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "exports")
os.makedirs(OUT, exist_ok=True)

# (kind, freq, gainDB, q)  kind: 0 lowShelf, 1 peaking, 2 highShelf — speaker variants.
PRESETS = {
    "studio": dict(bands=[(0, 105, 4.0, 0.8), (1, 300, -0.5, 0.9), (1, 1000, 0.5, 0.9),
                          (1, 3000, 2.5, 1.1), (2, 10000, -2.5, 0.7)],
                   thr=-18, ratio=2.0, atk=10, rel=180, makeup=2.5, widen=0.0, cross=0.0, vb=0.0, ceil=-1.2),
    "warm": dict(bands=[(0, 200, 2.5, 0.8), (1, 400, 1.8, 0.8), (1, 3000, -0.5, 0.9),
                        (1, 6000, -2.0, 1.0), (2, 8000, -1.5, 0.7)],
                 thr=-20, ratio=1.8, atk=15, rel=220, makeup=1.5, widen=0.0, cross=0.0, vb=0.0, ceil=-1.2),
    "panorama": dict(bands=[(0, 100, 3.5, 0.8), (1, 250, 1.5, 0.9), (1, 3000, 2.0, 1.0),
                            (2, 12000, 0.5, 0.7)],
                     thr=-20, ratio=3.0, atk=15, rel=250, makeup=4.0, widen=0.35, cross=0.0, vb=0.1, ceil=-1.2),
    "speakerBoost": dict(bands=[(0, 150, 4.0, 0.8), (1, 250, 2.5, 0.9), (1, 3000, 3.0, 1.0),
                                (1, 6000, 1.0, 1.0)],
                         thr=-16, ratio=3.0, atk=12, rel=200, makeup=5.0, widen=0.0, cross=0.0, vb=0.5, ceil=-1.2),
    "bass": dict(bands=[(0, 80, 3.5, 0.8), (1, 150, 3.0, 0.9)],
                 thr=-18, ratio=2.5, atk=12, rel=200, makeup=3.0, widen=0.0, cross=0.0, vb=0.6, ceil=-1.2),
    "vocal": dict(bands=[(1, 250, -2.0, 1.1), (1, 1000, 1.5, 1.0), (1, 3000, 3.0, 1.1),
                         (2, 8000, 1.0, 0.7)],
                  thr=-20, ratio=2.0, atk=12, rel=200, makeup=2.0, widen=0.0, cross=0.0, vb=0.0, ceil=-1.2),
    "off": dict(bands=[], thr=0, ratio=1.0, atk=10, rel=200, makeup=0.0, widen=0.0, cross=0.0, vb=0.0, ceil=-1.2),
}


def biquad_coeffs(kind, freq, gain_db, q, sr):
    A = 10 ** (gain_db / 40.0)
    w = 2 * math.pi * freq / sr
    cosw, sinw = math.cos(w), math.sin(w)
    if kind == 1:
        alpha = sinw / (2 * q)
        b0, b1, b2 = 1 + alpha * A, -2 * cosw, 1 - alpha * A
        a0, a1, a2 = 1 + alpha / A, -2 * cosw, 1 - alpha / A
    elif kind == 0:
        alpha = sinw / 2 * math.sqrt((A + 1 / A) * 2 - 2)
        sq = math.sqrt(A)
        b0 = A * ((A + 1) - (A - 1) * cosw + 2 * sq * alpha)
        b1 = 2 * A * ((A - 1) - (A + 1) * cosw)
        b2 = A * ((A + 1) - (A - 1) * cosw - 2 * sq * alpha)
        a0 = (A + 1) + (A - 1) * cosw + 2 * sq * alpha
        a1 = -2 * ((A - 1) + (A + 1) * cosw)
        a2 = (A + 1) + (A - 1) * cosw - 2 * sq * alpha
    else:
        alpha = sinw / 2 * math.sqrt((A + 1 / A) * 2 - 2)
        sq = math.sqrt(A)
        b0 = A * ((A + 1) + (A - 1) * cosw + 2 * sq * alpha)
        b1 = -2 * A * ((A - 1) + (A + 1) * cosw)
        b2 = A * ((A + 1) + (A - 1) * cosw - 2 * sq * alpha)
        a0 = (A + 1) - (A - 1) * cosw + 2 * sq * alpha
        a1 = 2 * ((A - 1) - (A + 1) * cosw)
        a2 = (A + 1) - (A - 1) * cosw - 2 * sq * alpha
    return np.array([b0 / a0, b1 / a0, b2 / a0]), np.array([1.0, a1 / a0, a2 / a0])


def apply_biquad(x, b, a):
    from scipy.signal import lfilter
    return lfilter(b, a, x)


def compress(x_stereo, thr_db, ratio, atk_ms, rel_ms, makeup_db, sr):
    if ratio <= 1.0:
        return x_stereo * (10 ** (makeup_db / 20))
    level = np.max(np.abs(x_stereo), axis=1)
    atk = math.exp(-1.0 / (atk_ms * 0.001 * sr))
    rel = math.exp(-1.0 / (rel_ms * 0.001 * sr))
    env = np.zeros_like(level)
    cur = 0.0
    # envelope loop in blocks is fine at this size via accumulated recursion in numba-less python:
    # use simple one-pole with per-sample coeff chosen by direction (vectorised approx:
    # run attack/release as two one-pole passes on level, take max)
    from scipy.signal import lfilter
    env_atk = lfilter([1 - atk], [1, -atk], level)
    env_rel = lfilter([1 - rel], [1, -rel], level)
    env = np.where(level >= env_rel, env_atk, env_rel)
    env_db = 20 * np.log10(np.maximum(env, 1e-12))
    gain_db = np.where(env_db > thr_db, (thr_db + (env_db - thr_db) / ratio) - env_db, 0.0) + makeup_db
    return x_stereo * (10 ** (gain_db / 20))[:, None]


def limit(x, ceil_db):
    c = 10 ** (ceil_db / 20)
    ax = np.abs(x)
    over = ax > c
    y = x.copy()
    y[over] = np.sign(x[over]) * (c + (ax[over] - c) * 0.05)
    return np.clip(y, -c, c)


def process(x, p, sr):
    y = x.astype(np.float64).copy()
    if p["vb"] > 0.001:
        mid = y.mean(axis=1)
        alpha = 1 - math.exp(-2 * math.pi * 250 / sr)
        lp = np.zeros_like(mid)
        cur = 0.0
        # one-pole lowpass via lfilter
        from scipy.signal import lfilter
        lp = lfilter([alpha], [1, -(1 - alpha)], mid)
        vb = p["vb"] * 0.55 * np.tanh(lp * 2.4)
        y[:, 0] += vb
        y[:, 1] += vb
    for kind, freq, gain, q in p["bands"]:
        b, a = biquad_coeffs(kind, freq, gain, q, sr)
        y[:, 0] = apply_biquad(y[:, 0], b, a)
        y[:, 1] = apply_biquad(y[:, 1], b, a)
    if p["widen"] > 0.001:
        m = (y[:, 0] + y[:, 1]) * 0.5
        s = (y[:, 0] - y[:, 1]) * 0.5 * (1 + p["widen"])
        y[:, 0] = m + s
        y[:, 1] = m - s
    y = compress(y, p["thr"], p["ratio"], p["atk"], p["rel"], p["makeup"], sr)
    y = limit(y, p["ceil"])
    return y


def response_curve(p, sr):
    freqs = np.logspace(math.log10(20), math.log10(20000), 240)
    mag = np.ones_like(freqs)
    z = np.exp(1j * 2 * np.pi * freqs / sr)
    for kind, f0, gain, q in p["bands"]:
        b, a = biquad_coeffs(kind, f0, gain, q, sr)
        H = (b[0] + b[1] / z + b[2] / z**2) / (a[0] + a[1] / z + a[2] / z**2)
        mag *= np.abs(H)
    return freqs, 20 * np.log10(np.maximum(mag, 1e-9))


def fetch_segment():
    # Direct ephemeral audio URL (same path the app/FM uses after create):
    # /api/v1/playbacks/tmp--netease--65528/audio — avoids a numeric-id
    # library-row read on the /audio hop while today's D1 quota is drained.
    url = f"{BASE}/api/v1/playbacks/{urllib.parse.quote('tmp--netease--65528', safe='')}/audio"
    src = os.path.join(OUT, "source.mp3")
    for attempt in range(6):
        subprocess.run(["curl", "-sL", "--max-time", "120", "-A", "Mozilla/5.0", "-o", src, url], check=True)
        if os.path.getsize(src) > 100_000:
            break
        time.sleep(2)
    else:
        raise RuntimeError("audio download kept failing (quota?)")
    wav = os.path.join(OUT, "segment.wav")
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-ss", "30", "-t", "15", "-i", src,
                    "-ac", "2", "-ar", "44100", "-c:a", "pcm_f32le", wav], check=True)
    os.remove(src)
    sr, data = wavfile.read(wav)
    os.remove(wav)
    return sr, data.astype(np.float64)


def main():
    sr, x = fetch_segment()
    print(f"source segment {len(x)/sr:.1f}s sr={sr} peak={np.max(np.abs(x)):.4f} rms={np.sqrt(np.mean(x**2)):.4f}")
    summary = {}
    fig, ax = plt.subplots(figsize=(9, 4.5))
    for name, p in PRESETS.items():
        y = process(x, p, sr) if name != "off" else limit(x * (10 ** (p["makeup"] / 20)), p["ceil"])
        peak = float(np.max(np.abs(y)))
        peak_db = 20 * math.log10(peak) if peak > 0 else -999
        out = os.path.join(OUT, f"taotai_{name}_speaker.wav")
        wavfile.write(out, sr, (np.clip(y, -1, 1) * 32767).astype(np.int16))
        freqs, db = response_curve(p, sr)
        ax.semilogx(freqs, db, label=name)
        summary[name] = {"peak_dbfs": round(peak_db, 2), "rms": round(float(np.sqrt(np.mean(y**2))), 4),
                         "file": f"taotai_{name}_speaker.wav"}
        print(name, summary[name])
    ax.set_xlabel("Hz"); ax.set_ylabel("EQ gain (dB)"); ax.set_title("EQ cascade response (speaker variants)")
    ax.grid(True, which="both", alpha=0.3); ax.legend()
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "response-curves.png"), dpi=150)
    with open(os.path.join(OUT, "summary.json"), "w", encoding="utf-8") as fh:
        json.dump(summary, fh, ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main()
