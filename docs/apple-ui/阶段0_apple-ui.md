# 阶段 0 · 阿噗音乐 Apple Music 风全量改版（三端共用设计规范）

> 定稿：2026-12-23。以 Ken 的 3 张效果图（网页版首页、网页版播放页、移动端四屏）为准。
> 原则：一个 App 只认 Apple Music 一家；底色跟随当前播放歌曲封面流动；宁可少不要乱。
> 后端接口不改，只换前端外壳。版权：Coda / AMLL 为 AGPL，只参考做法与参数，不复制代码、注释、shader；Aura Music 为 MIT，借用代码须保留许可声明。

## 1. Design tokens（三端唯一来源）

Web 的机器可读版本：`frontend/src/styles/apple-tokens.css`
iOS 的机器可读版本：`ApuMusic/AppleDesignTokens.swift`
Android 直接对齐 `AppleDesignTokens.swift` 的命名与数值（开发二）。

### 1.1 背景（Ambient cover background）

| Token | 值 | 说明 |
| --- | --- | --- |
| `--ap-bg-cover-size` | `320px` | 当前歌封面缩到长边 320px |
| `--ap-bg-blur` | `14px`（源图）/ Web CSS 等效 `70px` | 先在小图上模糊，再放大铺满 |
| `--ap-bg-saturate` | `1.6` | 饱和度 ×1.6 |
| `--ap-bg-brightness` | `0.72` | 亮度 ×0.72 |
| `--ap-bg-crossfade` | `0.8s` | 切歌时整套背景 0.8s 流过去（spring/缓动，非线性） |
| `--ap-bg-rotate-slow` | `90s` / 圈 | 底层放大慢转 |
| `--ap-bg-layers` | 2–3 层 | 反向慢转 + 偏移 + 边缘羽化（mask radial-gradient） |
| `--ap-bg-list-scrim` | `rgba(0,0,0,0.12)`–`rgba(0,0,0,0.20)` | 列表页压一层 12%–20% 黑；播放页不压 |
| 暂停 | 冻结 | 背景旋转/渲染停在当前角度，不重播 |
| 标签页隐藏 | 停止渲染 | `visibilitychange` 时暂停 rAF |
| `prefers-reduced-motion: reduce` | 静止 | 只显示静止模糊封面，不旋转不流动 |
| 无封面/无播放 | 最近一首 | 用最近播放的封面；完全没有时用 `#1c1c1e` 深灰 |

实现要求：Web 首选 WebGL2，失败退 Canvas/CSS 静态模糊；FM 与主站共用同一份背景实现与 tokens。

### 1.2 毛玻璃（Glass）

| Token | 值 |
| --- | --- |
| `--ap-glass-bg` | `rgba(34, 34, 38, 0.74)` |
| `--ap-glass-blur` | `30px` |
| `--ap-glass-saturate` | `180%` |
| `--ap-glass-border` | `0.5px solid rgba(255, 255, 255, 0.14)` |
| `--ap-glass-highlight` | `inset 0 1px 0 rgba(255, 255, 255, 0.18)`（顶边 18% 白高光） |
| `--ap-glass-shadow` | `0 8px 30px rgba(0, 0, 0, 0.35)` |
| `--ap-glass-chip-bg` | `rgba(255, 255, 255, 0.14)`（小按钮浅玻璃） |
| 降级 | `@supports not (backdrop-filter: blur(1px))` 时退成不透明深灰 `rgba(34,34,38,0.96)` |

### 1.3 文字与字体

| Token | 值 |
| --- | --- |
| `--ap-text-primary` | `#F5F5F7` |
| `--ap-text-secondary` | `rgba(255, 255, 255, 0.62)` |
| `--ap-text-tertiary` | `rgba(255, 255, 255, 0.34)` |
| iOS 字体 | 系统 SF Pro（`-apple-system`）+ 苹方 `PingFang SC` |
| Web/Android 字体 | Inter + 思源黑体 `Noto Sans SC`（Web 子集化自托管，`font-display: swap`） |
| 页面大标题 | `34px` / `700`，左对齐 |
| 分组标题 | `22px` / `700`，带 `>` |
| 歌名 | `15–16px` / `600`，副标题 `13px` / `400` |

### 1.4 强调色、圆角、描边

| Token | 值 |
| --- | --- |
| `--ap-accent` | `#FF375F`（唯一强调色） |
| 使用范围 | 仅当前 Tab、当前播放那一行、红心（收藏）；其它按钮一律白色 |
| `--ap-radius-cover` | `8px–12px`（小封面 8，大封面 12） |
| `--ap-radius-card` | `16px` |
| `--ap-radius-pill` | `999px`（胶囊按钮全圆角） |
| 封面描边 | `0.5px solid rgba(255, 255, 255, 0.08)`（防糊边） |

### 1.5 动效

| Token | 值 |
| --- | --- |
| `--ap-spring` | `cubic-bezier(0.34, 1.56, 0.64, 1)`（UI 弹簧；iOS 用 `.spring(response: 0.42, dampingFraction: 0.78)`） |
| `--ap-ease-flow` | `cubic-bezier(0.22, 1, 0.36, 1)`（背景/颜色流动 0.8s） |
| 迷你播放条 → 播放页 | 封面从迷你条位置「飞」到播放页大封面并放大（匹配几何 / matched geometry） |
| 播放页封面 | 暂停缩放 `0.85`，播放弹回 `1.0`，弹簧 |
| 全屏歌词 | 当前行白 `0.76` 不透明，其它 `0.25` 且按距离模糊；第 6 行外到顶；逐字擦亮带柔光；弹簧滚动；各行错开 `0.025–0.05s`；手动滚动后 `3s` 回跟随 |
| 禁止线性 | 所有交互与过渡使用弹簧/缓动，不用 `linear`（进度条与唱片旋转除外） |

## 2. 页面结构对照（效果图）

| 页面 | Web（≥1024） | Web（<1024）/ 手机 | iOS / Android |
| --- | --- | --- | --- |
| 导航 | 左侧毛玻璃侧栏：Logo、搜索框、首页/发现/阿噗FM、资料库分组（最近添加/歌手/专辑/歌曲/已下载）、歌单分组；选中项浅玻璃胶囊 + 白色 | 底部浮动毛玻璃胶囊：首页、发现、资料库（当前 Tab `#FF375F`）；右侧独立圆形玻璃搜索；上方悬浮迷你播放条（封面、歌名歌手、暂停、下一首），不贴底栏 | 同手机 |
| 顶部播放条 | 毛玻璃条：随机/上一首/暂停/下一首 + 居中当前歌胶囊（封面+歌名歌手）+ 右侧歌词/队列/音量 | 迷你播放条 | 迷你播放条 |
| 首页 | 大标题「首页」+ 右上头像；「为你推荐」横滑大卡（阿噗FM 卡、本周黑胶卡，卡内有自己封面的流动色）；「最近播放」横滑封面货架；其它模块统一货架 | 同左单列横滑 | 同手机 |
| 发现 | Apple Music「浏览」：顶部大卡轮播 + 分类货架；删除 Spotify 色块网格 | 同左 | 同手机 |
| 资料库 | 顶部入口列表：歌单、歌手、专辑、歌曲、已下载（图标+文字+右箭头，玻璃分隔线）；下方「最近添加」两列封面墙 | 同左 | 同手机 |
| 专辑/歌单详情 | 整页封面流动色；居中大封面 + 阴影；标题、歌手、类型·年份·无损标；「播放」「随机播放」两个玻璃按钮并排；简介两行；曲目列表序号+歌名+「…」，当前播放行 `#FF375F` + 跳动音柱；左上返回、右上下载和「…」圆形玻璃钮 | 同左 | 同手机 |
| 播放页 | 左：大封面 + 歌名歌手 + 收藏/「…」玻璃圆钮 + 进度条（中间「无损 · 24-bit」）+ 上一首/暂停/下一首 + 音量条；右：歌词；底部歌词/投放/队列 | 大封面（暂停 0.85/播放 1）+ 标题 + 进度 + 控制 + 音量 + 底部 歌词/投放/队列 | 同手机 |
| 全屏歌词 | 同一流动背景；居中；当前行 0.76 + 逐字擦亮柔光，其它 0.25 按距离模糊；第 6 行外到顶；弹簧滚动、错开、3s 回跟随 | 同左 | 同手机 |
| 阿噗FM | 播放器外壳同播放页；顶部「APU FM / 深夜电台」+ 频道胶囊（全部、深夜、写代码、通勤、语种，时段高亮）；封面下一行小字「XXXX 年 X 月你喜欢过它」；控制键 不想听 · 暂停 · 下一首 · 红心；底部三颗玻璃胶囊 频道 / 本周黑胶 / 歌词；删除黑胶唱片机页 | 同左（底部三胶囊） | 同手机 |
| 横屏封面流 | 网页不做 | 网页不做 | iOS 已有，Android 照 iOS（收藏、歌单、已下载/喜欢、播放页、FM） |

## 3. 组件共用方式

### Web（`mhub-local/frontend` → 构建产物同步到 `mhub-cloud/public`）
- `src/styles/apple-tokens.css`：唯一 token 源（CSS 变量），被 `apple.css` 引用。
- `src/styles/apple.css`：全局外壳覆盖层（毛玻璃、文字、圆角、强调色、导航、卡片、移动端底栏/迷你条、<1024 布局），不改旧 light/dark token 文件。
- `src/components/shell/AmbientBackground.vue`：全局固定背景层，WebGL2 主路径 + Canvas/CSS 回退；读取 `media.track` 封面（无则最近播放）；0.8s 交叉淡化；暂停冻结；隐藏停渲染；减少动态效果静止。
- `src/components/shell/MiniPlayer.vue`：手机悬浮迷你播放条（封面、歌名歌手、暂停、下一首）。
- `src/components/shell/MobileTabBar.vue`：手机浮动玻璃底栏（首页/发现/资料库 + 独立搜索圆钮）。
- 播放页 / 全屏歌词 / 阿噗FM 共用 `AmbientBackground` 与同一套 glass/token；FM 的 `public/fm/fm.js`（mhub-cloud）通过 `window.__apuAmbient` 共享主站背景与颜色，不复制实现。
- 字体：`scripts/build-fonts.mjs` 下载 Inter/Noto Sans SC 子集（wght 400/600/700，只含常用汉字 + 拉丁），输出到 `public/fonts/` 并在 `apple.css` 用 `@font-face` 自托管；无网络时构建脚本跳过，页面回退系统字体。

### iOS（`apu-music-ios`）
- `ApuMusic/AppleDesignTokens.swift`：与上表一一对应的静态 token（颜色、玻璃、字号、圆角、动效、背景参数）。
- `ApuMusic/GlobalAmbientBackground.swift`：包在根视图后的全局背景层，复用 `CodaAmbientBackground` / `CodaMetalBackground` 的流动做法，跟当前歌封面；iOS 26+ `.glassEffect`/Liquid Glass，iOS 16–25 `.ultraThinMaterial` + 上述参数模拟。
- `ApuMusic/AppleGlass.swift`：`appleGlass()` ViewModifier 与 `ApplePillButtonStyle` / `AppleCircularGlassButtonStyle`。
- 修改 `ApuMusicApp.swift`（外壳、首页、发现、资料库、专辑/歌单、播放页、全屏歌词）、`DiscoverScreen.swift`（Apple Music「浏览」）、`FmScreen.swift`（Apple Music 播放器外壳，删除黑胶唱片机页，逻辑不动）、`CodaLyrics.swift`（居中、0.76/0.25 模糊、错开、3s 回跟随）。

## 4. 要改的文件清单

### Web（mhub-local/frontend）
- 新增：`src/styles/apple-tokens.css`、`src/styles/apple.css`、`src/components/shell/AmbientBackground.vue`、`src/components/shell/MiniPlayer.vue`、`src/components/shell/MobileTabBar.vue`、`src/utils/apple-ambient.js`、`scripts/build-fonts.mjs`、`tests/apple-ui.test.mjs`
- 修改：`index.html`（Apple Music 主题色 / 字体 / 版本号）、`src/main.js`（引入 tokens/背景）、`src/App.vue`（挂 AmbientBackground/MobileTabBar/MiniPlayer、发现页、资料库入口、首页标题）、`src/components/layout/Sidebar.vue`（新侧栏结构）、`src/components/player/PlayerBar.vue`（顶部玻璃条/手机迷你条）、`src/components/player/FullPlayer.vue`（左封面右歌词、暂停缩放、飞入）、`src/components/player/LyricsView.vue`（居中/模糊/擦亮）、`src/components/discovery/RecommendationFeed.vue`（货架 + 大卡）、`src/components/list/PlaylistDetail.vue`（详情页新结构）、`src/components/list/SongList.vue`（当前行强调色+音柱）、`src/apis/music.js`（cellular net，保留云端既有能力）、`src/stores/status.js`（新增 `browse` 发现视图）
- 新增视图：`src/components/browse/BrowseView.vue`（发现/浏览）

### Web（mhub-cloud）
- 同步 `public/` 构建产物（index.html 注入 `/fm/fm.css` 与 `/fm/fm.js?v=hash`），`public/fm/fm.js`、`public/fm/fm.css`（FM 新外壳、删黑胶唱片机，逻辑不动），`tests/apple-ui-web.test.mjs`（红→绿），`ios/REGRESSIONS.md` 不涉及；更新 `REGRESSIONS.md`。
- `scripts/version-fm-asset.mjs` 更新资源哈希。

### iOS（apu-music-ios）
- 新增：`ApuMusic/AppleDesignTokens.swift`、`ApuMusic/GlobalAmbientBackground.swift`、`ApuMusic/AppleGlass.swift`、`ApuMusicTests/AppleUITests.swift`
- 修改：`ApuMusic/ApuMusicApp.swift`、`DiscoverScreen.swift`、`FmScreen.swift`、`CodaLyrics.swift`、`project.yml`（build 31→32 三处）、`ios/REGRESSIONS.md`
- 测试：先推红测到 `feat/apple-ui-ios`，CI 红后再推实现，CI 绿。

## 5. 验收清单

1. 网页 1440 / 390 各一套截图：首页、发现、资料库、专辑页、播放页、全屏歌词（擦到一半）、FM；与效果图并排对照。
2. iOS 模拟器同 7 页截图；背景隔 2 秒两张证明流动；切歌前后两张证明全 App 换色。
3. 网页 `curl` 线上新版本号；实测连播 3 首切歌换色、暂停冻结、下载和歌单在资料库可见、FM 不想听/红心/频道/本周黑胶正常。
4. 现有测试全绿；新增回归测试覆盖 tokens、背景参数、玻璃降级、移动端布局、FM 外壳。
