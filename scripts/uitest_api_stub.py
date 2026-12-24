from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse
import argparse
import json
import os
import re
import struct
import sys
import zlib
import signal
import subprocess

TRANSITION_RECORDING = None
TRANSITION_MOVIE = "player-cover-transition.mov"


def _start_transition_recorder():
    global TRANSITION_RECORDING
    try:
        os.remove(TRANSITION_MOVIE)
    except OSError:
        pass
    # simctl recordVideo 只认真实终端里的 Ctrl-C：直接 kill -INT 会被忽略，
    # SIGTERM 又会留下 0 字节文件。用 script(1) 包一层 PTY，停止时写入 ^C。
    process = subprocess.Popen(
        ["script", "-q", "/dev/null", "xcrun", "simctl", "io", "booted", "recordVideo",
         "--codec=h264", "--force", TRANSITION_MOVIE],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    TRANSITION_RECORDING = process
    return process


def _stop_transition_recorder(process):
    global TRANSITION_RECORDING
    try:
        if process.stdin is not None:
            process.stdin.write(b"\x03")
            process.stdin.flush()
    except OSError:
        pass
    try:
        code = process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        process.terminate()
        try:
            code = process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.kill()
            code = process.wait(timeout=2)
    output = b""
    try:
        if process.stdout is not None:
            output = process.stdout.read() or b""
    except OSError:
        pass
    try:
        if process.stdin is not None:
            process.stdin.close()
    except OSError:
        pass
    TRANSITION_RECORDING = None
    size = os.path.getsize(TRANSITION_MOVIE) if os.path.exists(TRANSITION_MOVIE) else 0
    tail = output.decode(errors="replace").strip().splitlines()[-6:]
    print(f"transition stop code={code} movie_bytes={size} log={tail}", file=sys.stderr, flush=True)
    return code, size


ART_BASE = "http://127.0.0.1:18765/api/v1/art"


def _cover_png(colors):
    width = height = 64
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        for x in range(width):
            index = (0 if x < width // 2 else 1) + (0 if y < height // 2 else 2)
            raw.extend(colors[index])
    def chunk(kind, payload):
        return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload) & 0xffffffff)
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw)))
            + chunk(b"IEND", b""))


COVERS = {
    "cover-hello.png": _cover_png([(232, 56, 48), (248, 170, 38), (118, 42, 190), (24, 166, 156)]),
    "cover-2.png": _cover_png([(28, 108, 228), (46, 204, 113), (230, 70, 160), (250, 210, 80)]),
    "cover-3.png": _cover_png([(255, 92, 66), (255, 196, 70), (64, 88, 220), (150, 64, 200)]),
}


def _lyric_cube(start_ms, end_ms, text):
    step = (end_ms - start_ms) // len(text)
    return [[start_ms + i * step, start_ms + (i + 1) * step, ch] for i, ch in enumerate(text)]


LYRIC_LINES = [
    {"start": 0, "end": 100000, "words": _lyric_cube(0, 100000, "逐字填充示例真清楚啊")},
    {"start": 100000, "end": 200000, "words": _lyric_cube(100000, 200000, "第二行也看得到歌词")},
    {"start": 200000, "end": 300000, "words": _lyric_cube(200000, 300000, "最后一行覆盖整首歌")},
]

TRACKS = [
    {"id": "2138", "platform": "tencent", "song": "Hello", "singer": "Adele",
     "album": "Hello", "duration": 295, "cover": f"{ART_BASE}/cover-hello.png", "source_id": "002Il7Ya1tZ6UZ",
     "playable": True},
    {"id": "artist-hello", "platform": "netease", "song": "Hello", "singer": "Adele",
     "album": "Test Album", "duration": 240, "cover": f"{ART_BASE}/cover-2.png", "source_id": "artist-hello",
     "playable": True},
    {"id": "35847388", "platform": "netease", "song": "Hello", "singer": "Adele",
     "album": "Hello", "duration": 295, "cover": f"{ART_BASE}/cover-3.png", "source_id": "35847388",
     "playable": True},
    {"id": "unavailable", "platform": "", "song": "Unavailable", "singer": "Unknown",
     "status": "missing", "playable": False},
]
PLAYLIST = {
    "id": "spotify-liked", "name": "Spotify 喜欢的歌曲", "cover": f"{ART_BASE}/cover-2.png",
    "track_count": 2, "matched": 2, "unmatched": 0, "updatedAt": 0,
}
PLAYLIST_DETAIL = {
    "id": "spotify-liked", "name": "Spotify 喜欢的歌曲", "cover": f"{ART_BASE}/cover-2.png",
    "items": [{**track, "status": "matched"} for track in TRACKS[:2]],
}
def _fm_pool_track(i):
    group = i % 3
    if group == 0:
        mood, tempo, lang = "安静", "慢", "国"
    elif group == 1:
        mood, tempo, lang = "燃", "中", "英"
    else:
        mood, tempo, lang = "欢快", "快", "粤"
    return {"spotify_id": f"fm-spotify-{i}", "title": f"FM Song {i:02d}", "artist": "FM Tester",
            "album": "FM", "duration": 30, "cover": f"{ART_BASE}/cover-{('hello', '2', '3')[i % 3]}.png", "platform": "tencent", "liked_at": 1740844800000,
            "source_id": f"fm-src-{i}", "tier": "A", "mood": mood, "tempo": tempo, "lang": lang}


FM_POOL = [_fm_pool_track(i) for i in range(1, 26)]

# build30: 本周黑胶桩。heard_count=5 而 progress_index=25，用来钉住 UI「已听」
# 优先 heard_count；cover_url 故意用相对路径，验证 App 从 API base 解析。
WEEKLY_WEEK = "2026-12-14"
WEEKLY_TRACKS = [
    {"spotify_id": f"weekly-{i}", "title": f"周唱片歌曲 {i:02d}", "artist": "周唱片歌手",
     "album": "本周黑胶", "platform": "tencent", "source_id": f"weekly-src-{i}",
     "cover": f"{ART_BASE}/cover-2.png", "duration": 200 + i, "mood": "伤感", "tempo": "慢", "lang": "国"}
    for i in range(1, 31)
]
WEEKLY_HEARD_FLAGS = [i < 5 for i in range(30)]
WEEKLY_ENTRY = {
    "week": WEEKLY_WEEK, "title": "深夜·伤感的国语", "title_source": "template",
    "track_ids": [t["spotify_id"] for t in WEEKLY_TRACKS],
    "covers": [f"/api/v1/art/cover-2.png"],
    "cover_url": "/api/v1/art/cover-2.png",
    "progress_index": 25, "heard_count": 5, "heard_flags": WEEKLY_HEARD_FLAGS,
    "completed": False, "completed_at": 0, "total": 30, "is_current": True,
    "tracks": WEEKLY_TRACKS,
}
WEEKLY_RESPONSE = {"week": WEEKLY_WEEK, "current": WEEKLY_ENTRY, "weeks": [WEEKLY_ENTRY]}


def silent_wav():
    sample_rate = 8000
    frame_count = sample_rate * 300  # 300 秒整曲：桩音频不能比歌曲时长短，否则被试听检测拒绝
    data = bytes(frame_count * 2)
    return b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVEfmt " + struct.pack(
        "<IHHIIHH", 16, 1, 1, sample_rate, sample_rate * 2, 2, 16
    ) + b"data" + struct.pack("<I", len(data)) + data


class Handler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        print(format % args, file=sys.stderr)

    def send_audio(self, send_body=True):
        data = silent_wav()
        start, end = 0, len(data) - 1
        byte_range = self.headers.get("Range")
        if byte_range:
            match = re.fullmatch(r"bytes=(\d+)-(\d*)", byte_range)
            if match:
                start = int(match[1])
                end = min(end, int(match[2])) if match[2] else end
            if not match or start >= len(data) or end < start:
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{len(data)}")
                self.end_headers()
                return
        self.send_response(206 if byte_range else 200)
        self.send_header("Content-Type", "audio/wav")
        self.send_header("Accept-Ranges", "bytes")
        if byte_range:
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(data)}")
        self.send_header("Content-Length", str(end - start + 1))
        self.end_headers()
        if send_body:
            try:
                self.wfile.write(data[start:end + 1])
            except (BrokenPipeError, ConnectionResetError):
                pass

    def do_HEAD(self):
        route = urlparse(self.path).path
        if route.startswith("/api/v1/playbacks/") and route.endswith("/audio"):
            return self.send_audio(send_body=False)
        self.send_error(404)

    def send_json(self, payload, status=200):
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.end_headers()
        self.wfile.write(data)

    def do_OPTIONS(self):
        self.send_json({})

    def do_GET(self):
        url = urlparse(self.path)
        route = url.path
        if route == "/test-only/transition/start":
            if TRANSITION_RECORDING is not None:
                return self.send_json({"error": "recording already active"}, status=409)
            _start_transition_recorder()
            return self.send_json({"ok": True})
        if route == "/test-only/transition/stop":
            if TRANSITION_RECORDING is None:
                return self.send_json({"error": "recording not started"}, status=409)
            code, size = _stop_transition_recorder(TRANSITION_RECORDING)
            # simctl recordVideo 被 Ctrl-C 停止时的退出码随 Xcode/平台不同，
            # 只要视频文件已写出且非空就算录制成功。
            if size > 0:
                return self.send_json({"ok": True, "code": code, "bytes": size}, status=200)
            # 托管 macos-15 arm64 runner 的虚拟化 VideoToolbox 没有可用的
            # paravirt 编码器，recordVideo 启动后不产帧（0 字节）。返回 503
            # 让测试区分「当前环境不能录 simctl 视频」，而不是谎报录制成功。
            return self.send_json({"ok": False, "code": code, "bytes": size,
                                   "reason": "simulator_video_unavailable"}, status=503)
        if route == "/health" or route == "/api/v1/health":
            return self.send_json({"ok": True})
        if route.startswith("/api/v1/art/"):
            data = COVERS.get(route.rsplit("/", 1)[-1])
            if data is None:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "public, max-age=3600")
            self.end_headers()
            self.wfile.write(data)
            return
        if route == "/api/v1/auth/config":
            return self.send_json({"enabled": False})
        if route == "/api/v1/platforms":
            return self.send_json([
                {"id": "applemusic", "label": "全部曲库"},
                {"id": "tencent", "label": "QQ 音乐"},
                {"id": "netease", "label": "网易云音乐"},
                {"id": "kugou", "label": "酷狗音乐"},
                {"id": "joox", "label": "JOOX"},
                {"id": "youtubemusic", "label": "YouTube Music"},
            ])
        if route == "/api/v1/search/mode":
            return self.send_json({"mode": "multi"})
        if route == "/api/v1/search":
            term = parse_qs(url.query).get("q", [""])[0].lower()
            if term in {"adele", "adele ", "adele test"}:
                return self.send_json([track for track in TRACKS if track["id"] == "artist-hello"])
            return self.send_json([track for track in TRACKS if term in track["song"].lower()])
        if route == "/api/v1/artists/search":
            term = parse_qs(url.query).get("q", [""])[0].lower()
            artists = [{"platform": "netease", "id": "artist-1", "name": "Adele", "cover": ""}]
            if term in {"adele", "adele ", "adele test"}:
                return self.send_json({"artists": [artists[0]]})
            return self.send_json({"artists": [artist for artist in artists if term in artist["name"].lower()]})
        if route.startswith("/api/v1/artists/"):
            return self.send_json({"platform": "netease", "id": "artist-1", "name": "Adele", "cover": "", "tracks": TRACKS[:2]})
        if route.startswith("/api/v1/recommendations/home"):
            return self.send_json({"tracks": TRACKS, "mood": "精选", "playlists": []})
        if route == "/api/v1/local/imported-playlists":
            return self.send_json({"playlists": [PLAYLIST]})
        if route.startswith("/api/v1/local/imported-playlists/"):
            return self.send_json(PLAYLIST_DETAIL)
        if route.startswith("/api/v1/tracks/"):
            return self.send_json(TRACKS[0])
        if route.endswith("/loudness"):
            return self.send_json({"available": False})
        if route.startswith("/api/v1/lyrics"):
            # Matches the live /api/v1/lyrics shape for ordinary songs:
            # plain timed LRC is present while per-word words are empty.
            plain = "\n".join([
                "[00:00.00]逐字填充示例真清楚啊",
                "[01:40.00]第二行也看得到歌词",
                "[03:20.00]最后一行覆盖整首歌",
            ])
            return self.send_json({"available": True, "plain": plain, "words": []})
        if route == "/api/v1/fm/pool":
            return self.send_json({"tracks": FM_POOL})
        if route == "/api/v1/fm/weekly":
            return self.send_json(WEEKLY_RESPONSE)
        if route.startswith("/api/v1/playbacks/") and route.endswith("/audio"):
            return self.send_audio()
        if route.startswith("/api/v1/playbacks/") and route.endswith("/lyrics"):
            return self.send_json({"available": True, "plain": "Hello", "words": []})
        if route.startswith("/api/v1/playbacks/"):
            task_id = route.rsplit("/", 1)[-1]
            return self.send_json({"id": task_id, "status": "completed", "audio_url": f"/api/v1/playbacks/{task_id}/audio"})
        return self.send_json({"detail": f"unknown route {route}"}, 404)

    def do_POST(self):
        route = urlparse(self.path).path
        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length) or b"{}")
        if route == "/api/v1/playbacks":
            track = next((item for item in TRACKS if item["id"] == str(body.get("selected_id"))), TRACKS[0])
            return self.send_json({
                "id": f"test-playback-{track['id']}", "status": "completed", "audio_url":
                f"/api/v1/playbacks/test-playback-{track['id']}/audio",
                "platform": track["platform"], "selected_id": track["id"],
                "track_id": track["source_id"], "query": track["song"], "artist": track["singer"],
            })
        if route == "/api/v1/fm/fail":
            if self.headers.get("Origin") != f"http://{self.headers.get('Host')}":
                return self.send_json({"detail": "forbidden origin"}, 403)
            return self.send_json({"ok": True, "enabled": True})
        if route == "/api/v1/fm/events":
            if self.headers.get("Origin") != f"http://{self.headers.get('Host')}":
                return self.send_json({"detail": "forbidden origin"}, 403)
            return self.send_json({"ok": True, "accepted": len(body.get("events", []))})
        if route == "/api/v1/recommendations/continue":
            return self.send_json({"tracks": [], "station": "test-station"})
        if route == "/api/v1/collections/match":
            return self.send_json({"items": [], "matched_count": 0})
        return self.send_json({"detail": "unknown route"}, 404)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=18765)
    server = ThreadingHTTPServer(("127.0.0.1", parser.parse_args().port), Handler)
    server.serve_forever()
