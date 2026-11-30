# iOS 已修复问题

## build13 当前验收状态（2026-11-30）
- 11:25续核：package-only run46346543018已failure，仅拉失败日志，Player.swift:34日志autoclosure内lines.count缺显式self导致编译失败；仅修self.lines.count，待固定审核增量通过再新打包，未原样重跑。无IPA、无设备验证。
- 周杰伦缺口定向补证：NetEase正确artist6452，/api/artist/6452返回50、more=true，带limit=100仍50；v3详情50条originCoverType为0×42/1×3/2×5。QQ正确歌手名称/ID已由热门响应确认，50候选全拒是未能证明原版（或署名顺位不符），前10热门逐一get_song_detail_yqq返回只有version字段，无显式原版/翻唱标记；version=0没有可靠定义不得当原版。现有指定热门链路无法补齐9首，非全平台穷尽。原始证据本线程build13-evidence/jay-gap/。
- incomplete=false只表上游请求未中断，shortfall=9独立表不足；iOS topTracks.count<10分支明确提示真实N，不会冒称完整。保存线上原始响应隔离回放7项契约/源码检查通过（非Swift运行），无需改状态字段。
- 固定审核开发二派单`2de645a2-8987-4849-b98e-28a6c899a9ce`通过，入口`262b6fb6-2701-454c-b3e4-0bf7ec5d952c`；iOS实现`084a0df`、后端测试`39b952a`/实现`ae579443`。QQ无可靠原版字段语义，保守拒绝；唯一/第一署名+可信原版才计，不再要求额外主唱证明。Live标题版本标签过滤，不误杀Long Live/Live Forever。
- Node增量先红2/2失败，修后定向13/13、全量127/127，旧测试零跳过（保存日志，非Swift测试）。
- 本轮仅Worker部署`6b72eb4a-f76a-445a-b4cb-fd675007b97e`成功；无资产更新、无迁移、无D1操作。已核`default.fetch→handleV1→artistTopSongs`及所有子函数不访问D1/写缓存，生产仅GET艺人详情`?limit=10`。
- 2026-11-30 11:19北京时间生产五人实拉：周杰伦6452仅1首《稻香》、缺9；Taylor Swift44266/陈奕迅2116/邓紫棋7763/林俊杰3684均10首；均HTTP200。周杰伦100候选审计：39署名不匹配、58原版未知、2非原版、1纳入；未用搜索凑数。故艺人10首要求未全过，不以打包或规则审核冒称验收。
- 新执行顺序继续仅设备编译打包build13（不跑XCTest/模拟器/云测试），保留包供Hark/Pinky安装后验四项；最终交Ken仍需四项真机通过。Hark当前不可达，只能交Lead安排，不代装/不操作手机。完整证据位于开发二当前线程`build13-evidence/`。下方较早“10首才能打包”等历史门由本轮明确执行顺序取代。


| IOS-031 | build12真机回报：歌词全屏仍卡片大小且无歌词；《心墙》有LRC但播放时高亮不动；首页搜索入口缺艺人；艺人热门误收合作歌曲且不能补齐 | Hark/Pinky安装build13后逐条复验：全屏歌词覆盖屏幕并显示LRC；播放《心墙》在23秒高亮“好时光都该被宝贝”，继续到62秒更新；首页放大镜应复用搜索标签并出现艺人结果，原唱在翻唱/Beat前；五位艺人各显示10首且不含《布拉格广场》归属错误 | build12以ZStack overlay + matchedGeometryEffect 将全屏视图锁在卡片几何尺寸，且opacity隐藏源卡；进度观察间隔0.5秒，需确认播放器进度确实刷新后歌词follow同一对象；歌词预览仅取三行切片；首页另push独立SearchScreen；后端artist_match检查任一署名艺人，主唱非目标也误纳 | 本轮新增 XCTest `testHeartWallLRCAtTwentyThreeSecondsSelectsLineAt2260`、`testSearchRankingPutsExactOriginalCreditAheadOfCovers`（保留不运行）；全屏改fullScreenCover移除matchedGeometry/源卡透明隐藏，全屏及lyrics区frame填满；预览改复用全量Scrollable PlayingLyrics；周期观察0.2秒并在follow/load记录position、timed line count、前3起始时间和index；首页放大镜切换到底部搜索Tab并聚焦，按完全匹配艺人credit优先排序。后端原主唱过滤Node定向8/8、全量122/122通过，Worker部署版本12f7aaf5-a74e-4cbf-aabf-cbddde01077c；但复核原始返回后发现周杰伦《刀马旦》多艺人署名仍被纳入，说明把第一署名当作主唱的判据不足，原五人10首摘要不再作为合格证据。按Ken裁定新增首位署名合唱可计、后续署名不计回归，并纠正网易originCoverType：0未知、1原曲、2翻唱；未知标记继续拒绝；QQ原版标记待真实字段核验。原“多艺人署名不证明主唱”隔离测试：旧实现失败（build13/solo-credit-red.log），按保守规则只接受单一署名艺人后定向与全量Node测试通过（solo-credit-green.log、node-full-solo-credit.log）；仅本地源码/夹具证据，尚未部署或重查线上五人，且可能导致返回少于10首。按新裁定待增量复审，仍未部署/查线上/打包；之后部署仅Worker不写D1，生产五人接口各10首并核署名顺位、原版字段、版本过滤和去重后才交付build13。当前追加固定审核前不打包；通过后部署授权范围内仅Worker，不写D1，再重查5人原始接口返回，必须各10首且身份确证才继续build13。XCTest、模拟器、云测试未运行；即使审核和打包通过，仍需Hark/Pinky安装后按四条真机现象逐项验收，全过才交Ken | build13（审核/打包/真机验收待完成） |

| IOS-022 | 搜索结果补封面可能被串行上游请求拖住；暂态播放网络/5xx错误可能被误判为永久不可播 | 固定360行搜索回放并触发慢上游；注入网络错误与5xx后检查availability状态 | 封面补查未共享整体deadline；暂态错误分类漏掉网络异常和重试耗尽的5xx | Worker Node固定生产逻辑：定向17/17、全量96/96；固定回放缺图100→20、92唯一查询、74本地空cover更新、远端D1写入0。Swift队列修复由固定审核逐行通过；未运行Swift/XCTest | build9（源码审核通过，IPA待打包） |

本版本为 0.1.0 (9)。保留 XCTest/XCUITest 工作流；这次交付只走打包流程，不跑模拟器、不跑云测试，真机由 Ken 自测。

> **IOS-007 目标变更（0.1.0 (4)）**：按 Ken 的规则，本版固定使用歌单里已匹配的那一行音源，**不再跨来源换源**。启动慢由直连流式播放 + 下一首预解析解决；某个来源失败时按网站语义标记不可播并跳过，而不是静默换到另一个平台。所以 IOS-007 中「没有跨来源静默重试」不再是缺陷。

| 编号 | 现象 | 复现步骤 | 根因 | 测试名 | 修复版本 |
| --- | --- | --- | --- | --- | --- |
| IOS-001 | 点歌后没有声音 | 搜索一首腾讯歌曲并开始播放 | selected_id 错传 source_id；播放器忽略真实 API 返回包装；FLAC 没有等待完成和格式转换，失败时不报告 | `testPlaybackSelectionKeepsThePlatformTrackIDInsteadOfSourceID`, `testCompletedPlaybackAudioURLsAllowBackendRedirectSources`, `testStreamingLosslessWithoutNativeCodecWaitsForCompletedAudio`；真机声音验收 | 0.1.0 (2) |
| IOS-002 | 列表封面加载影响滑动顺畅度 | 首页、搜索结果和歌单列表快速滚动 | 同步反复取整图且没有共用解码与网络缓存 | `ArtworkCache` 源码检查；真机列表滚动验收 | 0.1.0 (2) |
| IOS-003 | 播放进度更新会刷新整个界面 | 播放音乐并观察播放页和列表 | 0.5 秒进度与播放器状态在同一个 ObservableObject 发布 | `PlaybackProgressControls` 源码检查；真机播放时滚动验收 | 0.1.0 (2) |
| IOS-004 | 播放器下滑难以收起 | 打开全屏播放器后从顶部向下划 | 滚动视图覆盖整个播放器并抢掉系统 sheet 手势 | 全屏拖动收起回归尚未验证；真机向下滑动验收 | 0.1.0 (2) |
| IOS-005 | App 图标与品牌显示不一致 | 安装后查看桌面、启动页和首页 | 原图标未统一替换 | App Icon 与启动页资源配置检查；真机查看验收 | 0.1.0 (2) |
| IOS-006 | 搜索暴露来源且重复歌曲多次出现 | 搜索跨平台热门歌曲 | 搜索行按平台歌曲 id 区分，且结果直接逐条展示 | `testSearchResultsMergeSourcesButKeepDistinctSongsDistinct`；真机搜索验收 | 0.1.0 (3) |
| IOS-007 | 启动后播放慢或某个来源失败就不能继续播放 | 搜索歌曲并立即播放，或选择失效来源 | 播放等待时间过长且没有跨来源静默重试 | `testSearchResultsMergeSourcesButKeepDistinctSongsDistinct`（来源候选）；真机网络/播放验收 | 0.1.0 (3) |
| IOS-008 | iPhone 画面被按旧小屏设备缩放 | 全新安装后查看首页和底栏 | App plist 缺启动屏，且 target 声明了 iPad | 打包后 plist 检查与静音模拟器首页截图；真机显示验收 | 0.1.0 (3) |
| IOS-009 | 桌面图标仍是旧图或资源未编入包 | 安装 IPA 查看主屏图标 | XcodeGen 未把 Assets.xcassets 作为资源编译 | 包内 AppIcon、Assets.car 和图标清单检查；真机查看验收 | 0.1.0 (3) |
| IOS-010 | 点歌后很久才出声 | 搜索一首腾讯歌曲并立即播放 | 后端 `format` 恒为空，旧代码据此每首都先整段下载再转码 | `PlaybackResolver.prepare` 源码检查；对齐脚本实测首字节；真机出声验收 | 0.1.0 (4) |
| IOS-011 | 播放页显示的“音质”其实是请求档位 | 播放任意歌曲看播放页音质行 | 界面直接显示请求的档位，后端又没有 bitrate 元数据 | `AudioProbe.facts` 源码检查（206 + Content-Range）；真机查看 | 0.1.0 (4) |
| IOS-012 | 某平台失败时 App 自己换到另一个平台 | 播放一个失效的已匹配音源 | 旧代码按 `candidates` 跨平台重试，与网站只认已匹配音源不一致 | `scripts/align_report.py`（1022 首两侧请求/音源/歌曲ID/实际音质比对） | 0.1.0 (4) |
| IOS-013 | 点爱心没有即时反馈、失败也不提示 | 在列表或播放页点爱心 | 先写存储再刷新，写失败静默 | `FavoriteLibrary.commit` 源码检查；真机点按验收 | 0.1.0 (4) |
| IOS-014 | 下载失败没有任何提示 | 断网或失败音源点下载 | 只有进度没有错误出口 | `DownloadManager` 源码检查（alertMessage/errors）；真机断网下载验收 | 0.1.0 (4) |
| IOS-015 | 下载过早开始读取、FLAC 转码且 Ogg 不可下载 | 搜索不同平台音源，选择下载并观察原文件与下载状态 | 下载复用了允许 streaming 的播放就绪条件，URLSession data 聚合读取，FLAC 被转码，Ogg 魔数未识别，缺少完成长度校验 | 源码检查 + `reports/search_download_report.csv` 30 首真实 API；背景下载恢复和完整/断点验收待真机 | 0.1.0 (8) |
| IOS-018 | build8 Release 编译失败 | 运行 ios-package-only 的 Build Release for device | Player.swift:244 的 Logger.error 插值自动闭包访问 current、activePlaybackTaskID 缺少显式 self | 原 run 44887781118 编译器报错；仅补 self，不改播放/下载行为；按要求不跑测试，待新 package-only 验证 | 0.1.0 (8) |
| IOS-017 | 系统恢复下载成功后遗留整份临时音频 | 下载中结束 App，等待 iOS 恢复后台下载并保存 | DownloadStore.add 复制临时文件到 Documents，恢复分支只在失败时清理临时文件 | 静态路径核查：恢复分支 defer 在成功及失败时均清理临时文件；依 Ken 要求不跑测试，待真机 | 0.1.0 (8) |
| IOS-016 | 打包检查自我命中、并发下载可能丢失记录、后台恢复校验失败不重试、启动超时不重试 | 静态检查打包 workflow；并行下载与普通保存/删除；在后台下载完成前结束进程并制造校验错误；启动播放器后不返回数据 | workflow grep 把检查命令本身当违规命令；DownloadStore records 读改写未串行；恢复任务校验错误没有 job 时被丢弃且完成回调无重试；启动超时包装成 unavailable 未纳入网络重试条件 | 静态 diff 与流程检查；依 Ken 要求不跑测试/模拟器，后台恢复及播放器行为待真机 | 0.1.0 (8) |
| IOS-019 | 播放时发现确定不可播后，搜索列表仍显示可播且可再次请求 | 在列表点播一首后端明确标为不可播的歌，返回搜索结果查看该行 | 不可播状态只留在播放队列副本，没有跨视图共享 | Swift 固定审核逐行检查；未编译/XCTest，待 build9 真机验收 | build9（未打包） |
| IOS-020 | 连续多首不可播会提前停止、已知不可播歌曲再次入队，列表缓存小图无法供播放页先显 | 固定队列前8首连续失败、第9首可播；重建队列时传入已知不可播ID；验证@2x/@3x列表实际缓存像素均可被同URL播放页预览读取；签名URL测试逐项生成四种真实query键 | 失败时反复重建过滤队列导致长度门限收缩；共享不可播集合未用于队列创建；缓存只按126像素盲查；签名回归字符串插值写错 | 新增 `testQueueSkipsEightConsecutiveFailuresWithoutLosingPlayableTail`、`testAllUnavailableQueueTerminatesWithoutWrappingOrReattempting`、`testSharedUnavailableIDsAreExcludedWhenRebuildingQueue`、`testTransientFailuresAdvanceWithoutPermanentlyDisablingTracks`、`testArtworkPreviewReusesActualCachedListPixelsAtEveryScale`；签名插值已纠正。按本次裁决未运行Swift/XCTest，固定审核逐行检查与build9真机验收待完成 | build9（未打包） |
| IOS-021 | 运行时标为不可播的歌曲可能在下一首、随机、循环、上一首或预取时再次播放请求；上一首重建队列时队列数组和索引不一致 | 将队列中间项标为不可播，再分别推进普通下一首、随机/列表循环、上一首及预取；当前曲失败后追加续曲并确认仍能选到尾部可播项 | 队列推进不统一过滤运行时`canPlay=false`；上一首重建过滤队列后没有同步游标/数组；续曲独立改写展示数组，遗漏稳定队列索引 | 新增 `testNormalAdvanceSkipsRuntimeUnavailableTracksWithoutShrinkingQueue`、`testRepeatAdvanceSkipsUnavailableHeadAndStopsWhenAllUnavailable`、`testShuffleAdvanceSkipsUnavailableTargetAndIsBounded`、`testPreviousSkipsRuntimeUnavailableAndKeepsArrayAndIndexAligned`、`testPrefetchSelectionUsesSameUnavailableSkipWithoutMovingActualQueue`、`testContinuationAfterUnavailableCurrentKeepsCursorBeforeNewTail`；另修复既有 `excluding:` XCTest 参数标签。按本次裁决未运行Swift/XCTest；固定审核逐行检查与build9真机验收待完成 | build9（未打包） |
| IOS-023 | 首页右上角放大镜进搜索后搜不到歌曲/音乐人；搜索页没有音乐人结果，歌手只是不可点的文字 | 首页点右上角放大镜输入“周杰伦”；再切到底部搜索 Tab 输入同一词；在结果里切到“音乐人” | 首页用 `NavigationLink` push 一个自带 `NavigationStack` 的 `SearchScreen`，内层栈不共享外层导航栏，挂在内容上的 `.searchable` 失效；后端只返回歌曲行，客户端把 `singer` 当不可点文本 | `testArtistGroupListsNamesAndFiltersOnlyCreditedSongs`；UI `MusicSmokeTests.testHomeRecommendationsAndSearchResultsAndPlayback`（入口改 sheet）。按本次裁决未运行 Swift/XCTest，待真机 | build10（未打包） |
| IOS-024 | 播放页默认看不到歌词；点“歌词”只有一个 150pt 内联块，没有全屏、控制条和退出；进度落在两句之间的空隙时高亮不跟 | 播放任意有词歌曲；点“歌词”；拖动进度到两句歌词之间 | 歌词被做成播放页里的固定高度内联块且默认关闭；`PlaybackLyrics.follow` 用 `start<=pos<=end` 区间命中，行间隙/首行前/末行后不更新 | `testLyricTimelineKeepsTheLastStartedLineAcrossGaps`；无词走“暂无歌词” | build10（未打包） |
| IOS-025 | Spotify 歌单里部分歌只播 30 秒，下载还会把这个片段保存下来再也换不掉 | 播放/下载 joox 来源的歌（如李志《和你在一起》、周杰伦《亂舞春秋》），或 tencent 的《習慣失戀》 | 后端把“拿到音频 URL”当成功、不识别试听；iOS 只校验字节数不比时长；播放优先用本地文件且下载后禁用重下 | `testPreviewAudioIsRejectedOnlyWhenClearlyShorter`；证据 `reports/align_report.csv`（85 首 481070 字节 = 128kbps×30s） | build10（未打包） |
| IOS-026 | 歌单播放+下载时列表滚动掉帧 | 打开 500 行歌单，连续点 10 首下载并上下滚动 | 下载进度每收到一块就写全局 `@Published`，壳视图与每行 `TrackRow` 都订阅；每行 body 同步调两次 `DownloadStore.localURL`（加锁 + 解 UserDefaults + 逐条 fileExists）；下载无并发上限 | `testDownloadProgressPublishesOnlyOnMeaningfulChange`；真机滚动验收 | build10（未打包） |

> **IOS-027 已由 IOS-029 取代**：收藏歌单导入现已实现（后端 resolve/match + iOS 导入入口）。
| IOS-030 | 再下载普通歌曲会删除旧文件；搜索缓存恢复旧歌曲时保留了另一查询的音乐人；试听解析结果被音源层降成普通错误；忽略 Range 的 CDN 用 `200 + Content-Length` 时无法检测片段 | 对同曲目明确执行“重新下载”并检查旧文件；搜索 A、B 再回到 A；音源只返回 30 秒试听；CDN 忽略 Range 返回带长度的 200 | DownloadStore.add 无条件删除同曲目旧文件；缓存只保存歌曲；Kugou/Joox/upstream 丢弃 `verifyAudio.preview`；总大小只解析 Content-Range | iOS 新增 `testDownloadStoreReplacesOnlyWhenExplicitlyAllowed`；后端新增 `tests/build10-review-fixes.test.mjs`，覆盖 Content-Length、未知长度保守处理、三类解析器 preview 传播与完整音频。后端定向 7/7、全量 114/114 通过。Swift 未编译、XCTest 未执行，待逐行复审与 Ken 真机验收 | build10（未打包） |
| IOS-027 | 搜索页「音乐人」只是歌手字符串，点了没反应；艺人页没有真实热门歌曲 | 搜“周杰伦”，切到音乐人标签；点任一艺人 | 旧实现只把结果里的 singer 当文本列表，没有艺人实体 | 后端新增 `GET /artists/search`、`GET /artists/{platform}/{id}`；`testArtistSearchDecodesStringAndNumericIdentifiers`、`testArtistDetailDecodesTopSongsAsPlayableTracks`；Node 侧 `tests/build10-artists-preview.test.mjs` 5/5 绿 | build10 |
| IOS-028 | 下载进度刷新整张列表；已下载的 30 秒片段无法清理也无法重下 | 500 行歌单下载并滚动；对已下载片段执行“重新下载” | 进度写进全局 @Published 字典被所有行订阅；行 body 查文件系统；无清理/重下入口 | 改为按曲目 `TrackDownload` 只让对应行观察；启动时仅清理“能同时证明音频与歌曲时长且 <85%”的文件并记录日志；`…` 菜单加“重新下载”；`testDownloadProgressPublishesOnlyOnMeaningfulChange` | build10 |
| IOS-029 | 收藏歌单不能导入 | 音乐平台公开歌单链接导入 | 线上 Worker 原先对 `/collections/resolve|match` 返回 404，iOS 无入口 | 后端已实现 resolve（Spotify 公开 embed ≤50 首；网易/QQ/Apple 走上游只读解析；汽水 400 明确不支持）与 match（严格同录音匹配、joox 最后）；Node `tests/build10-collections.test.mjs` 5/5 绿。iOS 端新增 `PlaylistImport.swift`：音乐库 `+` 菜单「导入歌单」→ 粘贴链接 → resolve → match（≤60 首）→ 存为本地歌单，界面不显示来源平台；`testImportResolveDecodesCollectionAndItsRows`、`testImportMatchUsesOnlyTheFirstCandidateAndSkipsMissingRows`。按本次裁决未运行 Swift/XCTest，待审核逐行走查 + build10 真机 | build10（未打包） |
