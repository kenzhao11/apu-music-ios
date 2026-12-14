"""build20: per-preset EQ frequency-response charts.

Mirrors the RBJ biquad coefficients used by ApuAudioTap.mm (peaking +
low/high shelf with S=1) at 48kHz. Linear EQ response only — compressor,
makeup gain, widen/crossfeed/virtual-bass are not frequency responses and
are listed as parameters in the summary instead of plotted.
Run: python generate.py
"""
import csv
import math
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

SR = 48000.0
# (freqHz, gainDB, q, kind) — transcribed from AudioEffectPresets.swift build20.
PRESETS = {
    "studio": {
        "speaker": [(200, 3.0, 0.8, "low"), (300, -1.0, 1.0, "p"), (1000, 1.0, 1.0, "p"),
                    (3000, 4.0, 1.1, "p"), (6000, 2.0, 1.0, "p"), (10000, -2.5, 0.7, "high")],
        "headphone": [(105, 5.0, 0.8, "low"), (300, -0.5, 0.9, "p"), (1000, 0.5, 0.9, "p"),
                      (3000, 2.5, 1.1, "p"), (10000, -1.5, 0.7, "high")],
    },
    "warm": {
        "speaker": [(250, 2.5, 0.8, "low"), (500, 3.5, 0.9, "p"), (1000, 0.5, 1.0, "p"),
                    (3000, -1.5, 1.0, "p"), (6000, -3.0, 1.0, "p"), (8000, -2.0, 0.7, "high")],
        "headphone": [(200, 2.0, 0.8, "low"), (400, 1.5, 0.8, "p"), (3000, -0.5, 0.9, "p"),
                      (6000, -2.0, 1.0, "p"), (8000, -1.5, 0.7, "high")],
    },
    "panorama": {
        "speaker": [(200, 2.5, 0.8, "low"), (1000, 2.0, 0.9, "p"), (3000, 3.5, 1.0, "p"),
                    (6000, 1.5, 1.0, "p"), (12000, 0.5, 0.7, "high")],
        "headphone": [(100, 3.0, 0.8, "low"), (250, 1.0, 0.9, "p"), (3000, 2.0, 1.0, "p"),
                      (12000, 0.5, 0.7, "high")],
    },
    "speakerBoost": {
        "speaker": [(200, 3.0, 0.9, "p"), (500, 3.0, 0.9, "p"), (2000, 3.0, 1.0, "p"),
                    (4000, 2.5, 1.0, "p"), (8000, 1.0, 0.7, "high")],
        "headphone": [(120, 2.5, 0.8, "low"), (3000, 2.0, 1.0, "p")],
    },
    "bass": {
        "speaker": [(200, 3.5, 0.9, "p"), (400, 2.0, 0.9, "p"), (3000, 1.0, 1.0, "p")],
        "headphone": [(70, 6.0, 0.8, "low"), (150, 2.5, 0.9, "p")],
    },
    "vocal": {
        "speaker": [(300, -2.0, 1.1, "p"), (1000, 3.0, 1.0, "p"), (3000, 5.0, 1.1, "p"),
                    (5000, 2.0, 1.0, "p"), (8000, 1.0, 0.7, "high")],
        "headphone": [(250, -2.0, 1.1, "p"), (1000, 1.5, 1.0, "p"), (3000, 3.0, 1.1, "p"),
                      (8000, 1.0, 0.7, "high")],
    },
    "debugPhone": {
        "speaker": [(180, -12, 0.9, "p"), (350, -12, 0.9, "p"), (600, -12, 0.9, "p"),
                    (850, -12, 0.9, "p"), (3000, 6, 1.0, "p"), (4000, 4, 1.0, "p")],
        "headphone": [(180, -12, 0.9, "p"), (350, -12, 0.9, "p"), (600, -12, 0.9, "p"),
                      (850, -12, 0.9, "p"), (3000, 6, 1.0, "p"), (4000, 4, 1.0, "p")],
    },
}

# Non-EQ parameters (for the summary; not plotted): makeup dB / widen /
# crossfeed / virtualBass per route, from AudioEffectPresets.swift.
EXTRA = {
    ("studio", "speaker"): "makeup +3dB", ("studio", "headphone"): "makeup +2.5dB",
    ("warm", "speaker"): "makeup +2dB", ("warm", "headphone"): "makeup +1.5dB",
    ("panorama", "speaker"): "makeup +4.5dB, widen 0.40, virtualBass 0.25",
    ("panorama", "headphone"): "makeup +4dB, widen 0.18, crossfeed 0.12",
    ("speakerBoost", "speaker"): "makeup +5dB, virtualBass 0.5, ratio 3",
    ("speakerBoost", "headphone"): "makeup +3dB, virtualBass 0.15",
    ("bass", "speaker"): "makeup +3.5dB, virtualBass 0.7",
    ("bass", "headphone"): "makeup +3dB",
    ("vocal", "speaker"): "makeup +2.5dB", ("vocal", "headphone"): "makeup +2dB",
    ("debugPhone", "speaker"): "debug only", ("debugPhone", "headphone"): "debug only",
}


def biquad_db(freq, gain_db, q, kind, eval_freqs):
    A = 10 ** (gain_db / 40.0)
    w = 2 * math.pi * freq / SR
    cosw, sinw = math.cos(w), math.sin(w)
    if kind == "p":
        alpha = sinw / (2 * q)
        b = [1 + alpha * A, -2 * cosw, 1 - alpha * A]
        a = [1 + alpha / A, -2 * cosw, 1 - alpha / A]
    elif kind == "low":
        alpha = sinw / 2 * math.sqrt((A + 1 / A) * 2 - 2)
        sq = math.sqrt(A)
        b = [A * ((A + 1) - (A - 1) * cosw + 2 * sq * alpha),
             2 * A * ((A - 1) - (A + 1) * cosw),
             A * ((A + 1) - (A - 1) * cosw - 2 * sq * alpha)]
        a = [(A + 1) + (A - 1) * cosw + 2 * sq * alpha,
             -2 * ((A - 1) + (A + 1) * cosw),
             (A + 1) + (A - 1) * cosw - 2 * sq * alpha]
    else:
        alpha = sinw / 2 * math.sqrt((A + 1 / A) * 2 - 2)
        sq = math.sqrt(A)
        b = [A * ((A + 1) + (A - 1) * cosw + 2 * sq * alpha),
             -2 * A * ((A - 1) + (A + 1) * cosw),
             A * ((A + 1) + (A - 1) * cosw - 2 * sq * alpha)]
        a = [(A + 1) + (A - 1) * cosw + 2 * sq * alpha,
             2 * ((A - 1) - (A + 1) * cosw),
             (A + 1) + (A - 1) * cosw - 2 * sq * alpha]
    b = np.array(b) / a[0]
    a = np.array(a) / a[0]
    w_eval = 2 * np.pi * eval_freqs / SR
    z1 = np.exp(-1j * w_eval)
    z2 = z1 ** 2
    h = (b[0] + b[1] * z1 + b[2] * z2) / (1 + a[1] * z1 + a[2] * z2)
    return 20 * np.log10(np.maximum(np.abs(h), 1e-12))


def main():
    out_dir = os.path.dirname(os.path.abspath(__file__))
    freqs = np.logspace(math.log10(20), math.log10(20000), 800)
    probes = [100, 200, 500, 1000, 3000, 6000, 10000]
    rows = []
    for preset, routes in PRESETS.items():
        for route, bands in routes.items():
            total = np.zeros_like(freqs)
            for f0, g, q, kind in bands:
                total += biquad_db(f0, g, q, kind, freqs)
            fig, ax = plt.subplots(figsize=(8, 3.6))
            ax.plot(freqs, total, lw=1.6)
            ax.axhline(0, color="gray", lw=0.8)
            ax.axvspan(200, 6000, color="green", alpha=0.07)
            ax.set_xscale("log")
            ax.set_xlim(20, 20000)
            ax.set_ylim(min(-25, float(total.min()) - 2), max(12, float(total.max()) + 2))
            ax.set_xlabel("Frequency (Hz)")
            ax.set_ylabel("EQ gain (dB)")
            ax.set_title(f"{preset} / {route}  (shaded: 200Hz-6kHz speaker-audible band)")
            ax.grid(True, which="both", alpha=0.25)
            fig.tight_layout()
            path = os.path.join(out_dir, f"{preset}-{route}.png")
            fig.savefig(path, dpi=130)
            plt.close(fig)
            at = {}
            for p in probes:
                v = np.zeros(1)
                for f0, g, q, kind in bands:
                    v += biquad_db(f0, g, q, kind, np.array([float(p)]))
                at[p] = round(float(v[0]), 1)
            rows.append({"preset": preset, "route": route, **{f"{p}Hz": at[p] for p in probes},
                         "extra": EXTRA.get((preset, route), "")})
            print(f"{preset}/{route}: " + " ".join(f"{p}Hz={at[p]}" for p in probes))
    with open(os.path.join(out_dir, "summary.csv"), "w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)
    print("wrote", len(rows), "charts + summary.csv to", out_dir)


if __name__ == "__main__":
    main()
