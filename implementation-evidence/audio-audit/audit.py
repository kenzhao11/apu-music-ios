#!/usr/bin/env python3
"""Quality audit: for 5 tracks x 3 tiers, create playback via the worker
(same request the web player and the app send), download the delivered
audio, and probe format/bitrate/sample-rate/size with ffprobe.
Read-only against production (playback creates are ephemeral tasks)."""
import json
import os
import statistics
import subprocess
import sys
import time
import urllib.parse

BASE = "https://kenmusic.kdns.fr"
HERE = os.path.dirname(os.path.abspath(__file__))
TMP = os.path.join(HERE, "samples")
os.makedirs(TMP, exist_ok=True)


def curl(args, timeout=60):
    return subprocess.run(["curl", "-s", "--max-time", str(timeout), "-A", "Mozilla/5.0"] + args,
                          capture_output=True)


def get_pool():
    r = curl([f"{BASE}/api/v1/fm/pool"], timeout=30)
    return json.loads(r.stdout.decode("utf-8"))["tracks"]


def pick(tracks):
    chosen = []
    # 《淘汰》 陈奕迅 netease 65528
    chosen.append(next(t for t in tracks if t["platform"] == "netease" and t["source_id"] == "65528"))
    # first track of each other platform (deterministic: pool order)
    for plat in ["tencent", "kugou", "youtubemusic", "applemusic"]:
        chosen.append(next(t for t in tracks if t["platform"] == plat))
    return chosen


def create_playback(track, quality):
    sel = "tmp--" + track["platform"] + "--" + urllib.parse.quote(str(track["source_id"]), safe="-_.!~*'()")
    body = {"platform": track["platform"], "selected_id": sel,
            "query": (track["title"] + " " + track["artist"]).strip(),
            "title": track["title"], "artist": track["artist"],
            "album": track.get("album") or "", "duration": track.get("duration") or 0,
            "quality": quality}
    path = os.path.join(TMP, "body.json")
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(body, fh, ensure_ascii=False)
    t0 = time.time()
    r = curl(["-H", "content-type: application/json", "-X", "POST", "--data-binary", f"@{path}",
              f"{BASE}/api/v1/playbacks"], timeout=40)
    elapsed = round(time.time() - t0, 2)
    j = json.loads(r.stdout.decode("utf-8", "replace"))
    return (j.get("playback") or j), elapsed


def download(url, dest):
    if url.startswith("/"):
        url = BASE + url
    r = curl(["-L", "-o", dest, url], timeout=180)
    return r.returncode == 0 and os.path.getsize(dest) > 0


def probe(dest):
    r = subprocess.run(["ffprobe", "-v", "quiet", "-print_format", "json", "-show_streams", "-show_format", dest],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    try:
        d = json.loads(r.stdout)
    except Exception:
        return {}
    fmt = d.get("format") or {}
    stream = (d.get("streams") or [{}])[0]
    return {
        "format_name": fmt.get("format_name"),
        "codec": stream.get("codec_name"),
        "bit_rate": int(stream.get("bit_rate") or fmt.get("bit_rate") or 0) or None,
        "sample_rate": int(stream.get("sample_rate") or 0) or None,
        "channels": stream.get("channels"),
        "duration_s": round(float(fmt.get("duration") or 0), 1) or None,
        "size_bytes": int(fmt.get("size") or os.path.getsize(dest)),
    }


def main():
    tracks = pick(get_pool())
    results = []
    for t in tracks:
        for quality in ["standard", "high", "lossless"]:
            pb, elapsed = create_playback(t, quality)
            audio = pb.get("audio_url") or ""
            row = {
                "title": t["title"], "artist": t["artist"], "platform": t["platform"],
                "source_id": t["source_id"], "requested_quality": quality,
                "create_seconds": elapsed, "status": pb.get("status"),
                "resp_format": pb.get("format"), "resp_bitrate": pb.get("bitrate"),
                "resp_quality": pb.get("quality"),
                "audio_url_host": ("music.zr.wiki" if "zr.wiki" in audio else
                                   "kenmusic.kdns.fr" if audio.startswith("/") else
                                   urllib.parse.urlparse(audio).hostname if audio else None),
            }
            if audio and pb.get("status") == "completed":
                dest = os.path.join(TMP, f"{t['platform']}-{quality}.bin")
                if download(audio, dest):
                    row.update(probe(dest))
                    os.remove(dest)
            results.append(row)
            print(json.dumps(row, ensure_ascii=False))
    out = os.path.join(HERE, "results.json")
    with open(out, "w", encoding="utf-8") as fh:
        json.dump(results, fh, ensure_ascii=False, indent=2)
    print("wrote", out, file=sys.stderr)


if __name__ == "__main__":
    main()
