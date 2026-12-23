import json
import re
from pathlib import Path
import sys


directory = Path(sys.argv[1])
result_bundle = Path(sys.argv[2])
if not result_bundle.is_dir():
    raise SystemExit(f"XCTest 结果包不存在: {result_bundle}")
pngs = list(directory.rglob("*.png"))
# build21: 首页标签已移除（冷启动默认 FM），必填截图随之换成 FM播放中。
required_screens = [
    "FM播放中", "搜索", "全屏播放", "迷你播放条", "我的收藏", "歌单详情",
    "build24播放页背景-1", "build24播放页背景-2", "build24全屏歌词",
    "build24横屏资料库封面流", "build24设置版本号",
    "build25歌词卡居中", "build25全屏歌词背景-1", "build25全屏歌词背景-2", "build25横屏资料库封面流",
    "build30发现页", "build30周唱片详情",
    "apple-ui-首页", "apple-ui-首页-2s", "apple-ui-发现", "apple-ui-资料库",
    "apple-ui-专辑页", "apple-ui-播放页", "apple-ui-全屏歌词", "apple-ui-FM",
    "apple-ui-FM-2s", "apple-ui-切换前", "apple-ui-切换后",
]
manifest_path = directory / "manifest.json"
if not manifest_path.is_file():
    raise SystemExit(f"XCTest 截图附件清单不存在: {manifest_path}")
manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
records = manifest if isinstance(manifest, list) else manifest.get("attachments", [])
# 新版 xcresulttool 清单是按测试用例分组的：顶层记录里嵌着 attachments 子列表，
# 直接读顶层 suggestedHumanReadableName 永远为空（全部页面误报缺失）。
flat_records = []
for record in records:
    nested = record.get("attachments") if isinstance(record, dict) else None
    if isinstance(nested, list):
        flat_records.extend(nested)
    else:
        flat_records.append(record)
names = [str(record.get("suggestedHumanReadableName") or record.get("name") or "") for record in flat_records]
# 导出文件名形如 ApuMusic-首页_0_<UUID>.png，按 “-<页面名>” 后跟 _ 或 . 来匹配。
missing = [
    screen for screen in required_screens
    if not any(re.search(rf"-{re.escape(screen)}(_|\.|$)", name) for name in names)
]
if missing:
    print(f"缺少页面截图: {', '.join(missing)}")
    raise SystemExit(1)
if len(pngs) < len(required_screens):
    print(f"需要至少 {len(required_screens)} 张 PNG，当前为 {len(pngs)} 张")
    raise SystemExit(1)

for image in pngs:
    if image.stat().st_size < 10_000:
        raise SystemExit(f"截图文件大小异常: {image}")

print(json.dumps({"screenshots": len(pngs), "required_pages": required_screens}, ensure_ascii=False))
