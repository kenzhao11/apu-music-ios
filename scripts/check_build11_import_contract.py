"""Offline source-contract checks only; NOT Swift compilation or XCTest execution."""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
source = (root / "ApuMusic/PlaylistImport.swift").read_text(encoding="utf-8")
policy = (root / "ApuMusic/Build11Policy.swift").read_text(encoding="utf-8")
checks = []
def check(name, passed):
    checks.append(bool(passed))
    print(f"{'PASS' if passed else 'FAIL'} {name}")

helper = re.search(r"static func itemsForMatching\(.*?\n    }", source, re.S)
build = source.split("static func buildPlaylist", 1)[1].split("/// Pure mapping", 1)[0]
check("Spotify collection uses a platform-specific 50-item cap", helper and '== "spotify" ? 50 : matchLimit' in helper[0])
check("Qishui collection is rejected by the shared pre-match helper", helper and 'guard !Build11Policy.isQishuiPlatform(collection.platform)' in helper[0])
check("buildPlaylist validates collection before any match request", "try itemsForMatching(collection: collection)" in build and build.index("try itemsForMatching(collection: collection)") < build.index("try await match("))
check("UI no longer attempts Qishui rejection after onImported", "isQishuiPlatform(outcome.platform)" not in source)
check("URL precheck parses host and narrows Douyin to music collection paths", "URLComponents(string: value" in policy and 'host == "douyin.com"' in policy and 'path[1] == "playlist" || path[1] == "album"' in policy and 'qishui|douyin' not in policy)
print(f"SOURCE_CHECKS={sum(checks)}/{len(checks)} (not runtime tests)")
sys.exit(0 if all(checks) else 1)
