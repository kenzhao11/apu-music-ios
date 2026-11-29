"""Offline source-contract checks only; not Swift compilation or XCTest.

Use --revision <commit> to inspect an existing Git tree without changing it.
"""
import argparse
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--revision")
args = parser.parse_args()


def source(path):
    if args.revision:
        return subprocess.check_output(
            ["git", "show", f"{args.revision}:{path}"], cwd=ROOT
        ).decode("utf-8")
    return (ROOT / path).read_text(encoding="utf-8")


app = source("ApuMusic/ApuMusicApp.swift")
project = source("project.yml")
workflow = source(".github/workflows/ios-package-only.yml")
now_playing = app.split("struct NowPlayingScreen: View {", 1)[1].split("struct LyricsCard: View {", 1)[0]
card = app.split("struct LyricsCard: View {", 1)[1].split("struct LyricsPreview: View {", 1)[0]
checks = {
    "namespace declared alongside logger": "@Namespace private var lyricsTransition" in now_playing
        and 'Logger(subsystem: "ApuMusic", category: "lyrics")' in now_playing,
    "both transition references retained": 'in: lyricsTransition, isSource: true' in now_playing
        and 'transition: lyricsTransition, backgroundColor:' in now_playing,
    "generated bundle version is 12": re.findall(r'CFBundleVersion:\s*"(\d+)"', project) == ["12"],
    "project and target versions are 12": re.findall(r'CURRENT_PROJECT_VERSION:\s*"(\d+)"', project) == ["12", "12"],
    "lyric card not disabled on missing lyrics": ".disabled(!lyrics.hasLyrics)" not in card,
    "one lyric tap log retained": now_playing.count('logger.debug("Lyrics preview tapped; opening full-screen lyrics")') == 1,
    "manual device-build-only workflow": "workflow_dispatch:" in workflow and "-sdk iphoneos" in workflow
        and "generic/platform=iOS" in workflow and not re.search(r"xcodebuild.*(?:test|simctl)|simctl|xcresulttool", "\n".join(line for line in workflow.splitlines() if "grep" not in line)),
    "build12 artifact identity": "ApuMusic-0.1.0-build12-unsigned.ipa" in workflow
        and "ApuMusic-0.1.0-build12-unsigned-package-only" in workflow,
}
print("SOURCE CONTRACT ONLY - no Swift/XCTest execution")
print("revision:", args.revision or "working tree")
for label, passed in checks.items():
    print(f"{'PASS' if passed else 'FAIL'}: {label}")
print(f"{sum(checks.values())}/{len(checks)} checks passed")
raise SystemExit(0 if all(checks.values()) else 1)
