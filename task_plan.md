# 阿噗音乐 iOS — 阶段计划

## 当前：build14 三项返修（Ken 2026-11-30 12:20）
- 13:52收口：固定审核ab99eab9通过d9f08fd三处诊断类型引用修正；已独立核实际diff/类型声明。仅设备打包run46361779309 success（首次46361474358编译失败后改代码再跑，未原样重跑），IPA 3,046,659字节，0.1.0/build14，SHA256 4782f319e7114bc9c9a9b92d57314003d878a925a81477245504fdce819caaff，CRC/身份及artifact digest通过，未签名。Worker f5754b46部署版本46bdc7ff已成功；App搜索→详情五人13:44线上均10/10，shortfall0/incomplete=false，原始10响应及请求SHA独立核通过。首次网易入口三份502保留。当前只交付已审源码/部署/诊断包/证据，队列根因尚缺真实stall，三项真机NOT RUN，Hark不可达由Lead安排；不冒称整体验收。未执行XCTest/模拟器/云测/手机/D1写入。
- 唯一范围：words毫秒解码；热门新署名/未知可入/华语QQ优先/同曲录音室优先及5→10；队列准备失败诊断。基线iOS c629bc7、Worker ae579443，原fix分支续办，保留既有dirty文档及_work。
- 设计：只在LyricLine/LyricWord网络解码除1000，plain LRC及内存构造秒不改；取上游木乃伊真实words为XCTest固定样本，保留不执行。艺人未知标记不再拒绝，显式cover/伴奏/纯音乐/DJ/钢琴/Beat拒绝，按同曲键优先非Live但无studio保留最高热度Live；中文名先关联精确QQ歌手MID再用QQ热门，网易补数；shortfall与incomplete一致，UI初显5展开10，不动歌词交互。
- 调试：目前提供的stall片段不足以判定具体失败源；源码可见App create timeout12秒、Worker总budget12秒、单档上游poll7秒、AVPlayer启动30秒。先在API/状态/预取/安装及后端解析阶段增加无敏感URL诊断，用隔离夹具定位阶段，不先改超时；完整失败任务状态/音频错误原始证据缺失时如实留待Hark采日志。固定审核指出Worker的verifyAudio detail原文可能带私有音频地址，且poll status未区分任务状态。本轮测试先红3/3，最小修复后定向3/3、全量133/133（skip0），日志位于`C:/Users/kenzh/hark_tasks/mhub-cloud/implementation-evidence/build14-diagnostics-review-{red,green}.log`与`build14-node-full-review.log`；错误日志仅白名单类别/错误码/可解析HTTP码，任务状态单独task_status。固定复审007ba881发现resolver-start/截止state另有未归一化上游status，两处已统一diagnosticTaskStatus(current.playback)。新增恶意URL字符串/对象状态测试旧实现2/2失败；修后定向5/5、Node全量135/135、skip0，截止音频场景也验证未知state不泄漏。证据build14-status-review-{red,green}.log与build14-node-full-status-review.log。原线程262b6fb6固定增量cecd299f已通过两处白名单化；54cfa343的歌词/艺人/版本静态范围通过，007ba881的两项修复已核。本轮独立核源码两处均调用diagnosticTaskStatus、已保存135/135日志exit0、无歌词交互额外diff；未重跑未改代码的Node。未改任何超时，进入授权部署/线上查询/仅打包；队列原场景根因仍未确定，不得称修复。
- 顺序：先写XCTest不运行、Node新增测试并红→最小实现→本机Node全量/源码核查→固定审核开发二三项逐条复审→只部署Worker不写D1→线上五艺人完整JSON→build14仅设备build→IPA/哈希/三项对照交接。禁XCTest执行/模拟器/云测/手机/Android/Mika/自动化。Hark不可达，待包后Lead转交，不假称真机验收。

## 历史：build13 真机返修（Ken 2026-11-30 09:35）
- 2026-11-30 11:43续办：run46347872122 completed/success，HEAD c629bc7355f47b1103a3d39409ee2c6e28a290b7；Build Release for device、Package unsigned IPA、Upload artifact均成功。已下载并核IPA ZIP CRC PASS、fr.kdns.kenmusic.apu / 0.1.0 / build13，3,035,296字节，SHA256 f31fe97d468fdccd5e9beddc2de6480591345453507ea78fdda75e8c3c267f6b，未签名。共享工作区副本哈希一致；验证记录build13-evidence/package-verification-46347872122.json，交付副本C:/Users/kenzh/.openmausbot/workspaces/abd6e1bd-2804-4a07-85c7-a442c6580055/ApuMusic-0.1.0-build13-unsigned.ipa。未跑XCTest/模拟器/云测。周杰伦1/10真实缺口、Hark/Pinky设备验收阻塞未变；四项NOT RUN。
- 2026-11-30 11:25续办d7347ed1：仅查一次run46346543018最新状态为failure，失败日志明确Player.swift:34 Logger插值lines.count缺self；设计仅补self.lines.count，固定审核增量通过后才新package-only（不是原样重跑）。upstream定向补证限已用网易/QQ热门及QQ详情，不搜索歌曲凑数。incomplete契约核查：仅表示上游请求异常，shortfall独立表达不足；iOS ArtistDetail.needsHotListRetry只影响重试分支，ArtistDetailScreen在topTracks.count<10显示真实N，因此false/warnings空不会冒充10首完整，无需改此行为。四项设备仍NOT RUN。
- 2026-11-30 11:19 本轮已成功部署Worker `6b72eb4a-f76a-445a-b4cb-fd675007b97e`（后端ae579443，assets无更新，无D1迁移/操作）。实查艺人调用链无隐含DB或缓存写入；五个GET `https://kenmusic.kdns.fr/api/v1/artists/netease/{id}?limit=10`均200：6452周杰伦1首缺9；44266/2116/7763/3684各10。周杰伦只《稻香》，100候选39署名不匹配/58原版未知/2非原版；不凑数，缺口保留。完整五份raw和summary位于本线程build13-evidence/production/。下一步仅设备编译打包并交接，不将包成功当艺人达标或真机通过。
- 2026-11-30 11:16 固定审核开发二返修派单`2de645a2-8987-4849-b98e-28a6c899a9ce`通过（入口`262b6fb6-2701-454c-b3e4-0bf7ec5d952c`），覆盖iOS `084a0df`及后端`39b952a/ae579443`；旧82bbf3b7不通过已由此最小返修闭环，不重复送审。执行层恢复原计划：核对无源码dirty和艺人GET调用链无D1/缓存写入 → 只部署Worker（不迁移、不改D1）→ 生产5位完整JSON与数量缺口 → package-only build13（即使数量有缺口也交包供Hark验，但不称达标）→ 原Hark四项反馈逐条对照并向Lead交接真实设备阻塞。最新明确裁定覆盖下方旧“必须5人10首才打包”的顺序；QQ原版未知保守拒绝，不再为已裁定口径阻断部署。已恢复本线程原始Hark反馈消息`752cddd5-4ab0-4714-a87a-c6a297f0beb7`，四项为全屏尺寸/歌词、心墙23→62秒跟随、首页搜索入口和排序、艺人热门误归属/数量。未跑Swift测试/模拟器/云测/手机，不改自动化、Android、Mika。
- 2026-11-30 本轮收到固定复审82bbf3b7不通过：QQ `version=0`/`vid`缺定义证据，不能证明原版；标题含裸词Live误杀《Long Live》。已复核根因并按Ken口径最小修正：Node先红提交`39b952a`（两用例均失败），实现提交`ae579443`；QQ `is_original=null`保守拒绝，无字段定义不冒充标记；NetEase `originCoverType=0未知/1原曲/2翻唱`保持，首署名合唱纳入、后续署名排除。Live仅按版本元数据或括号/分隔版本标记过滤，新增《Long Live》《Live Forever》正例及Live版负例。受影响断言只把不可信QQ旧预期调整为unknown拒绝，其他断言保留。定向13/13、Node全量127/127，红绿及全量日志`implementation-evidence/build13/review-original-{red,green}.log`、`node-full-review-original.log`。当前HEAD`ae579443442ae74dc4fbcf848287d68b363aa6b6`。依据原派单ID`82bbf3b7-4342-46dd-93ac-662f7411b3f4`在实际固定审核线程`262b6fb6-2701-454c-b3e4-0bf7ec5d952c`尝试串行rework；系统返回queued，增量派单`2de645a2-8987-4849-b98e-28a6c899a9ce`。不新开审单。审核通过前不部署/生产请求/打包，禁跑Swift测试/模拟器/云测/手机。现存五份原始响应在先前流程的旧内容未按本轮过滤重新取得；不得据先前各10摘要冒称本轮生产达标。
- 2026-11-30 10:48-10:55 按Lead转达Ken裁定实施后端增量提交`55dfe109bcfabd41e4218c7d13c4e0dc26b5633b`：唯一/第一署名可入，第二及以后排除；网易元数据证实`originCoverType` 0未知/1原曲/2翻唱，纠正线上过滤方向；未知标记拒绝。布拉格广场次位归属仍排除。新增/修订Node回归验证首署名合唱可入、次位/未知/翻唱标记拒绝、QQ次位及version/vid标记行为；本地定向11/11通过，全量125/125通过，第一次全量受历史fixture旧枚举影响曾有2失败，更新fixture后全量重跑为零失败（保存`implementation-evidence/build13/node-full-ken-rule.log`）。QQ `version===0 && !vid` 仍需审核确认其为可靠平台原版标记，不能以测试夹具证明真实性。固定审核开发二新增派单82bbf3b7，审核线程262b6fb6，当前queued，未经通过不部署、不生产查、不打包。iOS保持084a0df；后端分支HEAD55dfe10。代码审核/包/真机四项尚未通过。Hark不在可达名单，之后需交Lead安排Pinky。
- 2026-11-30 10:48 Ken经Lead续办04abe2dd明确裁定：唯一或第一署名（合唱可计）且有平台原唱/原版标记才计入；仅feat/第二以后、翻唱/伴奏/纯音乐/DJ/重复Live不计。不再要求无平台字段支持的实际主唱证明，旧solo-only门废止；只审规则正确执行。设计最小增量：恢复首位署名、保留次位排除，核对真实original字段及回归；发现网易originCoverType现有映射错误，文档为0未知/1原曲/2翻唱，必须纠正（证据本线程.firecrawl/origin-type.json）。对应夹具调整是平台枚举纠错，不弱化未知/翻唱排除断言。Node先红后绿后自行固定审核，仅审必要增量及iOS084a0df；通过后Worker部署无D1、生产五人10首原始返回、build13 package-only。Hark不在可达名单，完成包后交Lead转Hark/Pinky；未验不称完成。
- 2026-11-30 10:31 回收固定增量复审53c54d8b：不通过。独立只读核iOS HEAD084a0df、后端HEAD52d2468及2289001；五份上游保存响应的本地候选均10首，但不是生产响应，也没有足够主唱角色证据。审核接受《泡沫 Bubble》显式译名去重依据；未接受单一艺人署名等于本人实际演唱。已核保存全量日志125/125、fail0、EXIT_CODE=0，未重跑。旧审核915838a1/旧部署五人摘要不得覆盖本轮阻断。同一身份判据两轮未闭环，停止重复送审，报Ken裁决可接受的演唱证明口径；在此之前不部署新过滤、不打包、不写D1、不跑XCTest/模拟器/云测、不操作手机。iOS前三项仅源码已审，不等于真机通过。
- 唯一任务是按本轮真机反馈修复 iOS 四项：全屏歌词尺寸/呈现、LRC timed lyric 跟随+日志+0.2秒进度+多行滚动、首页搜索统一入口及原唱优先、艺人页仅本人歌曲并补足10首。分支 iOS `fix/build12-lyrics-top10`，当前HEAD 9353edd；后端 `fix/build12-artist-top10`，HEAD 6e46190。两仓已有脏文件与未跟踪内容全部保留，不碰无关文件。
- 新增授权：build13；用户批准只部署本轮艺人热门 Worker，不写 D1。必须把生产变更限制在 Worker 路由且验证接口不触发任何 DB 写路径；上线后逐人调用5位歌手艺人接口，保存脱敏的原始 JSON 响应及核验清单（本人演唱、10首，排除《布拉格广场》类误归属）。若任一人不足10首或身份不纯，不交付 build13。
- iOS 四项需逐条针对实机观察解释和复核；固定审核必须逐项回应真机现象，不可将审核通过等同于Pink y实机通过。Hark/Pinky安装 build13 后验四项，全过才交Ken。仅编译打包，不跑模拟器/XCTest/云端测试。
- 歌词修复方案：删除歌词卡片与全屏页 matchedGeometry 配对和透明隐藏；改为 `.fullScreenCover(isPresented:)`；全屏布局填满可用空间；卡片保留可见。定位并修复同一PlaybackLyrics的进度驱动路径，LRC `plain`可解析且words为空时也显示定时行；将周期观察从0.5改为0.2秒；加不含敏感曲目内容的position/line-count/index日志及load日志；歌词卡改全量多行滚动、当前句平滑跟随，并保留手动滚动停手3秒恢复。新增基于《心墙》时间戳的XCTest但不运行。
- 搜索统一：首页右上角入口切换至底部搜索tab，复用同一个SearchScreen状态/艺人查询；歌曲原唱结果排序前置在原版策略，不因纯标题优先级覆盖歌手匹配。
- 流程：先复现路径/补XCTest保留（不运行）→修最小实现→本机只读/静态检查；后端新增本人艺人匹配过滤测试并隔离跑定向/全量Node；通过后限定Worker部署，验5位原始线上返回→三项/四项增量固定审核→唯一package-only生成build13→审核回应对照每个真机观察→仅待Hark/Pinky真机全过。
- 2026-11-30 09:35 接 Ken 真机反馈，build12审核结论作废，执行 build13。iOS HEAD `084a0df`，后端实现 `4361a42`、追加 QQ 侧主唱回归测试 `78fc4fe`。iOS回归新增《心墙》LRC于23秒定位22.60秒歌词、精确原唱排序测试（XCTest保留未运行）；修复matched geometry/固定overlay、0.2秒播放采样、歌词卡多行滚动、首页放大镜统一搜索tab。后端原规则只认第一署名ID，定向8/8、全量122/122（旧日志）；仅Worker部署版本`12f7aaf5-a74e-4cbf-aabf-cbddde01077c`，未调用D1写路径。独立复核原始返回发现周杰伦《刀马旦》虽歌手串首位为周杰伦却不能据此确认其主唱，旧五艺人“10首合格”摘要失效。追加多艺人署名不等于主唱测试，旧实现失败（`build13/solo-credit-red.log`）；暂以只接纳单一署名艺人的保守过滤本地定向与全量均通过（`solo-credit-green.log`、`node-full-solo-credit.log`），但该策略不足十首：现有原始响应中周杰伦8/10、林俊杰8/10、Taylor Swift 9/10，且源元数据未给vocal-role字段。build13暂缓固定复审和打包，当前请Lead裁决下一步；不部署未审核改动、不宣称五人十首达标。XCTest/模拟器/云测试未运行。

- 2026-11-30 本轮恢复：固定审核915838a1只覆盖旧122条/首位署名规则，不能据其结论放行本地单一署名新规则或五人终验。主导执行层，调试/计划/验证门继续生效。已用当前生产函数对两平台各完整50首候选做只读直连（白名单music.163.com/c.y.qq.com/u.y.qq.com；仅GET、不走Worker/D1），原始响应在本线程`build13-upstream/`。单一署名规则可由后续候选补足五人各10，前次8/9首只是旧截断列表重滤，不代表完整候选穷尽。上游未见明确主唱角色字段，因此不放宽多署名过滤；发现邓紫棋《泡沫 Bubble》与《泡沫》跨平台重复，需先新增失败用例，再用NetEase显式tns译名后缀规范化歌曲去重名，不能任意删除英文或按署名顺序猜主唱。修复后本机隔离定向/全量验证，固定审核同时核新规则及原始五人证据，通过再限定Worker部署及生产5人复查，仍不打包/云测/模拟器/操作手机。

## 历史：build12 实施（Ken 2026-11-29 23:51 已确认对照表）
- 当前执行线程按 Ken 指定保留，不另开开发线程。分支：iOS `fix/build12-lyrics-top10`（基线 a244052），后端 `fix/build12-artist-top10`（基线 c9dc193）。保留既有脏文件，不改 Android。
- 新授权：编码、本机 Node 先红后绿、使用既有 Actions **仅打包**；仍禁模拟器/云测试、后端部署、远端 D1 写入。测试及包编译不冒充真机通过。 build12已完成并被本轮反馈取代。
- Ken 2026-11-30 01:36新裁决：歌词不再要求运行复现用例，改为代码定位+最小修复+点击日志；保留XCUITest不运行，真机Ken验收。三项返修一起送固定审核，通过后立即仅设备编译打包build12；不部署后端、不写D1。
- 歌词代码根因（静态定位，非运行复现）：`ApuMusic/ApuMusicApp.swift` 的 `LyricsCard.body` 原有 `.disabled(!lyrics.hasLyrics)`；播放歌词为空或尚未加载时，SwiftUI直接禁用外层Button，点击闭包不会执行，因此无法打开全屏页。最小修复移除此禁用，让空状态卡也可打开全屏页并保留“暂无歌词”内容；点击闭包用OSLog记一行，不记录曲名。祖先 `simultaneousGesture(DragGesture(minimumDistance:10))` 不是已证实根因，不改手势；matchedGeometryEffect也保持不变。保留XCUITest不运行，真机待Ken验证。数字source_id碰撞独立于入口。
- 艺人设计增补：优先平台热门候选按原热序过滤原版/精确艺人身份/去重，少于10才读另一平台同艺人热门并同样过滤、跨平台去重补足；两平台不足才显示真实N。不得歌曲搜索凑数；平台分数不可跨平台混排。5位抽查：周杰伦/Taylor Swift/陈奕迅/邓紫棋/林俊杰。
- 当前实现范围：后端艺人榜单仅查两个平台专用热门列表，主榜过滤/去重后不足10再查同名另一平台热门榜；严格精确艺人、原版元数据和歌曲标题去重，无搜索歌曲填充；次平台失败保留主榜并标记 incomplete。iOS 页面直接展示最多10首，真实不足10时提示数量，详情异常不回退通用歌曲搜索。
- 返修设计：版本号三处（project/target CURRENT_PROJECT_VERSION、XcodeGen CFBundleVersion）统一12；ArtistDetail兼容解码incomplete/warnings，统一notice/retry策略。非完整结果保留已取歌曲、显示暂未加载及重试按钮；0首也可重试，不把平台失败当穷尽。新增3条XCTest，不运行；旧测试不改断言。
- 证据：后端测试先红日志`C:/Users/kenzh/hark_tasks/mhub-cloud/implementation-evidence/build12/hot-resilience-red.log`；定向11/11、全量120/120日志位于`.../implementation-evidence/build12/node-targeted.log`、`node-full.log`。5位歌手实际热门榜原始排名/过滤结果在`.../five-artists-hot-audit.md`及JSON。未连接生产/未写D1。
- 已提交iOS 1bd84a2/75754b9、后端6e46190；固定复审7be0a6d0不通过：新增Logger时误删Namespace声明、XcodeGen CFBundleVersion漏改。两处已独立核实；恢复原@Namespace并将CFBundleVersion改12，无其他行为变更。离线源码契约对75754b9为6/8（精确命中两缺陷），当前8/8；这不是Swift编译或XCTest。证据reports/build12/review-contract-red.log/green.log。复现XCUITest及新增3条XCTest保留未运行，禁止云测试；下一步固定增量复审通过后立即手动package-only并核最终IPA身份。未合并/部署、未写D1。

## 历史：歌词与艺人热门10首阶段0（Ken 2026-11-29 22:27）
- 唯一交付：本线程`ios-lyrics-top10-phase0/COMPARISON.md`逐项Spotify指定规格/当前源码/最小改法对照，固定审核开发二仅文档审查，通过后交Lead呈Ken；Ken明确确认本轮表前不改产品或测试代码。旧build11交付不重做，旧15:16许可不覆盖此确认门。
- 基线：iOS main `a24405277f8bcbbe2214fb234599d4a7e6f4090a`，已有task_plan/REGRESSIONS文档差异及未跟踪材料保留；后端fix/build10-artists-preview `c9dc193f525504eedfc63b2249db1829da04499d`，已有_work及测试/证据未跟踪文件保留。
- 只读发现：歌词入口源码存在但真机失败未复现根因；500ms进度、三行窗口非滚动、居中小号歌词/同色非活动行、缺点句seek、前奏默认索引0、全屏下滑与内滚动手势竞争；艺人详情失败回落search、前5/10截取、无版本身份过滤/排序来源证据、无专辑及长按下载。不得把源码候选原因当真机根因已证。
- 最小设计待确认：单一≤250ms进度和规范化时间轴，前奏无当前行、暂停seek/切歌一致；卡片可滚动+单击/展开，同一行状态源，全屏左对齐大粗体、当前句中间偏上、过去/未来分色、停手3秒恢复、点句seek并播放；划动滚词与下滑退出隔离，不添加控制。艺人专用热门候选保留平台顺序、身份/版本保守过滤去重取10，不搜索补数，证据不足/少于10明确提示；外部源ID与D1 ID分离。
- 后续测试计划（确认前不执行/不写测试）：真实Worker default.fetch路由+拒绝任何DB/缓存写/非白名单网络的隔离Node，固定热门夹具先红后绿；包含真实映射/排序/过滤/少于10及播放/封面间接写入风险。Swift UI验收仅Ken真机；不把Node冒充Swift测试。五艺人原始排名/ID/版本证据抽查在后续实施阶段，不伪造本轮结果。
- 验证命令列入对照表：Node定向/全量均须完全隔离后才执行；本轮仅git diff --check、HEAD/工作树/源码哈希不变核查。Windows无swift/xcodebuild，唯一现成IPA方式是GitHub Actions；与本次禁CI冲突，提交Ken最小裁决前不启动任何打包。无生产部署/合并新增许可，不写D1、不操作手机、不改Android。
- 当前阶段：阶段0文档已通过固定审核开发二复审 cf785046-1851-457e-a870-e0f9ac412e34，实际入口 #iOS歌词热门10首阶段0文档复审（附完整材料），线程2d2f6045-0b57-46f8-90da-9e1bfd9e8b1f。初审db038cd4仅材料不可见、未审内容；旧d4539283已closed未重开，不重审build11。本轮独立重核原ZIP CRC、22份manifest哈希、11份源码基线均通过exit0，两仓HEAD未变；这仅是材料完整性，不是产品测试。现交Lead呈Ken明确确认并停止在确认门前；未写产品/测试、未执行测试/CI/模拟器/打包/部署/生产请求/D1或设备操作。文档通过不等于Ken批准实现。

## build11 三项返工（Ken 2026-11-29 15:16 最新裁决）
- 唯一交付：按Ken明示规格完成搜索、艺人、歌词，固定审核开发二同线程审代码是否符合规格/有无额外交互；不再以Spotify证据阻塞。仅编译打包0.1.0/build11，Ken真机验收，Swift XCTest仍豁免运行，禁止云模拟器。
- 基线 main ffbb921；独立分支 fix/build11-search-artist-lyrics。保留既有untracked文件；后端c9dc193及生产9b73761f不改不部署，不操作手机。
- 搜索设计：顶置自定义输入框/@FocusState，首页入口自动聚焦，取消dismiss/Tab内清空，输入清空控件，300ms取消安全debounce。命中规范化精确艺人姓名时最顶部最佳结果卡，大圆头像/姓名/艺人，下接歌曲。艺人分组仅真实接口实体，无歌曲封面代替头像，不新增专辑交互。
- 艺人设计：独立肖像组件仅接artist.cover，URL输出300/640尺寸、灰底person占位；大头图/姓名左下叠加，滚动偏移驱动渐隐/导航标题；大圆播放，热门5→查看更多10，序号/封面/歌名行，无额外下载/菜单/专辑按钮。
- 歌词设计：始终展开的同步卡片与全屏在同一ZStack用matchedGeometryEffect从卡片放大；无词禁点，无折叠/放大键。封面取样色共享两态；当前行白粗居中，前后暗；手动滚动在停手3秒后恢复，恢复任务取消安全。全屏下箭头/曲名歌手、进度/播放暂停；无上下曲；下滑退出不劫持正常向上歌词滚动。
- 导入必要增量：Spotify截断明确提示“已导入前 50 首”（实际不足50时如实显示数量/匹配跳过）；汽水不列入口（现有是通用链接输入，无平台列表）。不改后端。
- 顺序：先写回归XCTest（不运行）→最小实施→diff/静态约束→固定审核同线程→修复复审→合并main/仅打包→IPA核版本大小哈希/桌面交付。之后另做只读真实统计，先确认搜索/播放调用链确实不写D1；现有生产接口有写入，不冒充只读或用mock当匹配率。
- 状态（2026-11-29 返修）：Ken已明确解除本线程暂停。测试3379ae6的旧模拟器run46240401811实际completed/failure；本轮禁止重跑云测，Swift XCTest运行仍豁免。本机无swift/xcodebuild。实现d79bad2已推送，固定审核开发二f43dbe29不通过，尚未打包。
- 本轮三个阻断已对照源码确认并修复：新增统一itemsForMatching，Spotify实际match前缀最多50首、其他源仍60；汽水平台解析结果在match/本地歌单创建前抛错；Douyin URL先解析scheme/host/path，仅拦汽水域名及抖音分享playlist/album，不拦video、外站路径或query字符串。测试已补但不运行（XCTest豁免）。静态契约脚本旧源码5/5失败，改后5/5通过，保存reports/build11/import-review-red.txt与import-review-green.txt（仅静态源码检查，不是Swift测试）。
- 最小设计：新增纯函数itemsForMatching统一在match前拒绝汽水平台、Spotify仅取50/其他仍60；所有buildPlaylist调用都经过该函数，UI删除导入后汽水提示分支。链接预检按URL host/path识别，抖音仅share/playlist与share/album，不挡share/video、不匹配外站query字符串；保留显式qishui/playlist命名路径的既有回归。
- 顺序：先补XCTest边界（不运行、不云测），静态契约红灯证据（仅源码检查，非Swift测试）→实现→静态绿灯→原审核线程0ee226ec复审→通过后合并main与仅打包→核验IPA身份/大小/哈希并交付。无后端/D1/Android/手机变更。
- 2026-11-29 18:02复审返回：固定审核开发二 e882dbd7-0858-4586-b537-89c795f08737 对测试b86e73e/修复61bb758确认三项阻断消除，通过逐行源码复审；未编译/未执行XCTest。开发本轮独立核对代码与远端同为61bb758，main仍ffbb921。下一步只允许合并main并手动ios-package-only，禁止触发或重跑ios-unsigned模拟器工作流；IPA编译和Ken真机验收仍分别待完成。

## build11 安装包交付核验（2026-11-29 18:09北京时间）
- main及fix/build11-search-artist-lyrics远端均为`a24405277f8bcbbe2214fb234599d4a7e6f4090a`。仅打包run`46250563998`实际completed/success，18:07:00北京时间结束；Release iphoneos编译及IPA上传成功。未重跑任何CI，未执行XCTest/模拟器。
- artifact`15306176436`，归档3,016,631字节；SHA256 `52cd0b493bd145c8f0c7ab900bbf80faa72b23cc7b3b77aaee105bfc86ed66d1`与GitHub digest相同，外层ZIP与IPA CRC均通过。
- IPA：`fr.kdns.kenmusic.apu` / `0.1.0` / `11`，3,023,727字节，SHA256 `c30969fd8ae838878524f12f4430dff445c05bcf96554e79331d54501c915069`。已实际复制到`C:/Users/kenzh/Desktop/ApuMusic-0.1.0-build11-unsigned.ipa`，目标大小/哈希/包内身份一致；未签名，安装前需签名。
- 本线程交付与证据：`C:/Users/kenzh/.openmausbot/task-workspaces/abd6e1bd-2804-4a07-85c7-a442c6580055/16c14d85-c76f-43e0-a436-5d6dc83d4773/build11-package/`。验证日志exit0。静态源码契约旧0/5→新5/5不代表Swift运行结果。
- 后续统计安全核对：后端c9dc193未改；search→ensureRows包含INSERT、cover修复包含UPDATE；POST playbacks→resolveWithFallback可经ensureRow写D1。未调用这些路由，不冒充只读统计。1022首修后完整播放/下载率仍未测，真机UI/音频由Ken验收。当前仅完成build11源码复审、编译打包与桌面交付，不宣称整体验收通过。

# 历史：阿噗音乐 iOS build 9 — 阶段计划（2026-11-28）

## 最新续接裁决与返修设计（2026-11-28 第五轮审核返修）
- 核对唯一brief及审核派单050f6bda：仅余Swift三项阻断，本轮不重跑无变更的Worker、不部署、不写线上D1、不打包。固定审核仍在原线程9a662953-27fc-4542-98eb-dc527c5c262e，不开新审。
- 根因：XCTest调用外部标签错误；previous重建后未同步数组/游标；普通advance不排除运行时标记不可播项。
- 最小设计：保持失败后队列长度与游标稳定；普通/随机/循环advance与retreat统一以canPlay为选择条件，扫描最多tracks.count次；Player只从PlaybackQueue同步queue/index后准备；预取用值类型副本沿同一路径选择；续曲在原队列尾部安全追加，排除共享不可播且去重，不重建丢失游标。
- 已先补6个XCTest场景（普通下一首、循环/全不可播、随机、上一首、预取副本、续曲游标），修正两处标签为excluding，旧断言未改。按最新裁决不运行Swift/XCTest、不安装工具链；本轮仅本地源码一致性检查与diff检查，不声称Swift编译/运行通过。
- 非阻断预览缓存索引容量建议本轮不扩大修改；保留后续优化项。
- 下一步：提交限定文件与本地静态证据，原审单rework复审通过前不打包；仅打包时再将版本号和产物名调整为build9，一并供审核核对。不合并main，不触发旧push测试workflow。
- 下方历史阶段条款与最新brief冲突时，以brief开头为准：92首限定补空cover已获准，不需重新批准；部署前只等待Lead完成实际接口/写路径转告。Swift红绿与云测试已明确豁免/禁止。

## 上轮续接裁决与返修设计（2026-11-28 12:43）
- 唯一主需求仍为 Lead 指定 brief 开头最新裁决。92行先备份仅补空 cover 已授权；部署前须先由 Lead 转告接口/写库条件，不是重新申请功能授权。本轮不部署、不执行线上补图。
- 已提交基线：iOS f8bd801、MHub d4d6fc6；原审核线程「审查：阿噗音乐 build9 本地实现」完整ID `9a662953-27fc-4542-98eb-dc527c5c262e`，只在此续审。
- 最新审核四项根因已核实：签名用例把插值写成字面量；缓存精确尺寸查询仅补126不能覆盖@2x；失败后缩队列再用长度作门限会提前停止；新队列未排除共享不可播集合。
- 最小修法：修正用例插值（不删/弱化断言）；缓存按URL索引实际已缓存尺寸，预览不发网络且仍保留精确高清键；队列失败按未尝试ID单向推进、不重建缩队列、不按固定5次截断；所有新建队列排除共享不可播ID，并在点击/预取/续曲入口守卫。
- 先补 XCTest 覆盖连续8首失败后仍到可播尾曲、全失败有界结束、共享集合不重新入队、84/126及其他列表尺寸缓存复用。依本次豁免不运行Swift/XCTest、不装Swift、不跑云测试；固定审核逐行检查，审核通过后才仅打包。
- Node已有最终定向17/17、全量96/96日志（`build9-review-green-targeted-final.log` / `build9-review-green-final.log`），不把旧95/95或人工样本日志作为最终证据。后端本轮无变化，不重跑已完成测试。

## 当前任务唯一主交付
基于build8，仅修封面缺失、播放失败、清晰度，交付build9。2026-11-28 07:50续派已允许本地实施：Node直接测试真实生产Worker/D1逻辑先红后绿；Swift豁免红绿但须审核逐行走查，禁止安装Swift、云端任何测试、模拟器/手机操作。允许新增封面provider详情补查、两源备用匹配、D1空cover安全回写与92首一次性补图脚本（先备份/干跑）。**后端部署与线上补图执行仍待Ken单独批准，不得提前执行。** 所有原始证据保留，不重采搜索混样本。历史build8计划保留于后半。

## 阶段1设计与实施门（本次新授权覆盖下文历史阻塞）
1. 建独立fix/build9分支；保留两仓已有脏文件，限定源码/测试/脚本文件。
2. 先定位真实provider歌曲/专辑详情路径与返回schema，用source_id实测，URL档位下载解码验证，严禁猜接口。缺cover：同源详情 -> 名称/歌手精确匹配其他两源一次 -> 无图负缓存/统一占位。
3. 对生产Worker逻辑加Node用例并先跑红，记录原输出；实现后同用例及旧测试全部绿，不改旧断言。
4. D1写入只限`cover`，按id+source/source_id身份与cover仍为空限制；不覆盖非空/不碰Spotify artwork。92首脚本需固定ID白名单、执行前导出备份、干跑统计及WHERE验证；此轮只准备不执行。
5. 输出层64/300/640（不支持640选已实测最近更大）与fallback源URL，不批量改D1。iOS按场景、分档缓存、小图先显/高清替换，详情一次补查，统一占位；错误类别/精确提示/队列有界跳过，取消防串状态。
6. 播放聚焦原22个API失败：重试 -> 降音质 -> 同歌两备用源；暂态和确定不可播分开，本地注入测试，不能冒充AVPlayer验证。
7. 同原360行快照/92首回放与各源像素报告；本地API回放与实际线上/真机分开。
8. 完成本地实施/红绿后先报Lead接口/写路径/部署范围，并暂停等部署授权；开发自行直送审核开发在固定审核线程逐条审（Swift逐行）。未经审结/后续授权不打包、不合并。

## 范围与固定采样口径
- 允许按上文07:50新授权修改相关后端源码，线上部署/写入另等授权；其余线上D1只读，不改整体布局/无关页面，不操作Ken手机。
- 禁止云端模拟器、XCTest、真机；Windows 无 Xcode；CI 仅可在后续授权时作编译打包，不代表真机验收。
- 每词独立调用一次 `GET https://kenmusic.kdns.fr/api/v1/search?q=<关键词>&limit=50`，保留原数组顺序和每个逐词完整原始 JSON，不跨词去重；缺封面指 cover 缺失/null/空串；明确不可播仅严格 `playable == false`；null 不推断。响应/HTTP 错误单独计数。
- 初始阶段另对本机 MHub SQLite mirror 抽样10图，结果保留但明确非正式D1。后续补证已只读查询线上 D1 (mhub-db)：对原344 unique search catalog IDs、92 distinct empty-cover IDs 执行 SELECT；读回 metadata `changed_db=false`、`rows_written=0`。另固定抽 Spotify-liked playlist positions 0–9 的真实D1封面。
- API可取音频/HTTP206、图片下载、静态代码检查均不能冒充 iOS AVPlayer/SwiftUI/Spotify iOS真机表现；完整签名音频URL不落盘/不共享。

## 阶段门
1. [x] 读 `ios/REGRESSIONS.md`、项目任务/交付记录、相关生产代码；保留 build8 原计划和工作树既有脏文件。
2. [x] 确认基线：仓库 `D:/Projects/apu-music-ios`，`main` HEAD/origin/main = `6700764bf20af1445080083716a83d60b27200bb`；build8 package run `44891936200`、artifact `14702596685` 均对应 SHA `420e5bb3e7ba02ee60b06d835185bfb434a27f1d`，success。
3. [x] 对10个关键词实际 GET；按原数组次序逐词计数。原API空封面100行、明确`playable=false` 0行、同词重复(platform,id)0；100行CSV和逐词脱敏JSON保存。
4. [x] 对原快照344 unique ID只读join线上D1：360行全匹配且platform/source_id一致；origin=search 331、rematch 13。92 unique空封面行来源全部 origin=search，netease74/tencent16/kugou2。对92行逐一查现有D1 detail endpoint，92次HTTP200但cover仍空。
5. [x] 对真正线上Spotify曲库固定前10个D1行下载并解码：`supplement/d1-library-artwork-private.json`，全部300x300。旧本机mirror十图保留为分开样本。
6. [x] 对92 unique空封面行按build8请求参数实时查播放API，低并发2；61完成且Range 206、31后端failed（23 deadline timeout、4 QQ cookie风险、4无audio_url）；此非AVPlayer验证。基线/来源/层级/失败明细及平台能力见 `supplement/PHASE0-SUPPLEMENT.md`。
7. [x] 确认真实生产Swift XCTest本地执行阻塞：Windows及WSL无Swift/Xcode、云XCTest被禁。须Ken批准在本地Mac/Xcode跑，或授权本机安装standalone Swift toolchain测可移植生产逻辑；默认不安装、不跑CI，不改业务实现。
8. [ ] 等Lead转报并等待获准Swift测试环境/续派后，先直接执行生产Swift逻辑测试真红，再修复真绿；不得以脚本替代、删旧测试/跳测试/改断言。
9. [ ] 审核开发只读审核通过后按授权发布流程打包；精确记录CI SHA/IPA/来源与逐项对照。Ken真机验收与AVPlayer行为分开标注。

## build9 阶段进展（2026-11-28 07:50续派）
- Ken选项：无Mac/不安装Swift/不跑云端测试；Swift红绿豁免，审核开发逐行走查；允许Worker相关实现，以Node真实Worker/D1逻辑先红后绿。本机只跑该Worker Node测试；后端部署与线上补92空封面操作仍单独等Ken批准。
- 新分支 `fix/build9-artwork-playback` 已在两仓创建，开始新增Worker provider cover查找、D1空cover guarded update、尺寸URL helper与质量low retry。后端detail路径由live API与本地 provider源码证实：Netease `/api/v3/song/detail`、QQ `/cgi-bin/musicu.fcg` 的 `get_song_detail_yqq`、Kugou已用`getSongInfo.php?cmd=playInfo&hash`（该样本image字段仍空）。provider尺寸像素实测证据保存在MHub仓`implementation-evidence/provider-reference/`。尚未核实完整三来源640的可取像素，不能让helper把不可用url误报640。
- 新测试 `tests/build9-artwork.test.mjs`：先在真实Worker逻辑运行，provider详情/限定SQL/low-quality/retry-fallback用例原始失败，修复后更新响应schema与夹具。当前7/7新增测试通过；生产逻辑及既有测试 `npm test` 84/84全绿（完整日志见`C:/Users/kenzh/hark_tasks/mhub-cloud/implementation-evidence/build9-npm-test-final.log`）。此仅为MHub Worker Node测试；Swift改动因Ken豁免红绿，等审核逐行走查；无Xcode/IPA。
- 线上D1 `origin='search' AND cover空` 92行已READ-ONLY导出：`implementation-evidence/build9-original-92-backup.json` 92 unique ID，SHA256 `f078642fe769976598e5063a0ea8565d064ebc2c06d98d53c4c7654160890ea6`，wrangler meta `rows_written=0`。执行过本地provider detail只读，候选清单`build9-92-provider-cover-candidates.json`，92行中75实际有图(网易74/Kugou1)、17空(酷狗1/QQ16)。像素实际检查75张结果`build9-92-candidate-pixels.json`。脚本`build9-backfill-covers.mjs`强制匹配备份hash，拒绝任何备份外/非search/Spotify/nonempty row，产物`build9-backfill-dryrun-final.json`仅SQL计划、75 distinct updates only cover、source/id/source_id/origin/Spotify/cover-empty guard；`d1_write_performed=false`。计划尚不保证Ken批量补图批准，绝不执行。
- 已有两仓本地分支：`fix/build9-artwork-playback`；MHub仅改`src/index.js`,`src/search.js`,`src/sources.js`,`src/library.js`及`tests/build9-artwork.test.mjs`,`scripts/build9-backfill-covers.mjs`；未碰已脏`_work/`。iOS只改Models/ArtworkCache/ApuMusicApp/Player，共4源文件；构建号仍8，未编译。
- 2026-11-28 10:04续接最终本地阶段：Worker回归89/89通过（日志`C:/Users/kenzh/hark_tasks/mhub-cloud/implementation-evidence/build9-npm-test-final.log`），其中固定原始snapshot的同生产helper回放安全测试5/5通过（safety log），新封面/quality/source/fallback定向测试7/7通过。红灯原始历史`build9-feature-tests-red.log`需确认存在；未以当前红日志覆盖。测试验证包括signed URL原样保留、拒绝Kugou placeholder与javascript URL、row identity/非cover不变、并发cover更新空值guard。92行备份与执行SQL计划已双向sha/WHERE校验，计划75写仅改cover、17跳过，绝无执行。
- Pixel实际样本：网易source picture请求param64/300/640解码均分别64/300/640；QQ path120/300/800解码分别一致，640格式未图；Kugou单源模板变更目录参数仍解码480。Spotify CDN图片token替换同id实测300默认与0000b273=640/00004851=64。不能将URL请求Tier误报为每首供应源都达标。IPA受限于hosting、尚未build。
- Swift本次豁免测试，无Swift compiler；文件`Models.swift/ArtworkCache.swift/ApuMusicApp.swift/Player.swift/PlaybackResolver.swift`只纳入审核逐行走查/获准package-only编译，未声称iOS通过。build号仍8。
- **部署闸：**目前Worker候选源码包括`src/search.js`（网易/QQ/Kugou详情reader、负缓存、strict title/artist两源封面匹配、搜索层输出、固定快照helper与仅cover受guard回写）、`src/index.js`（`GET /api/v1/tracks/{platform}/{id}?refresh_cover=1&artwork_size=<small|medium|large>`、playback URL错误分类），`src/sources.js`（上游高->低质量重试）、`src/library.js`（非playable状态标志）；新增`tests/build9-artwork.test.mjs`,`tests/build9-safety.test.mjs`,`scripts/build9-backfill-covers.mjs`。D1唯一预期写路径是SQL `UPDATE tracks SET cover=? WHERE id=? AND source=? AND source_id=? AND origin='search' AND spotify_id='' AND (cover IS NULL OR cover='')`；搜索页与GET detail会在请求内通过这个守卫惰性回填cover。一次性92备份计划75行同guard，仍未运行。以上部署会带入实时外部provider详情/搜索读及D1空cover写入，即使不一次性刷库也会写少量空封面行；需Lead先请Ken就上述部署及惰性写路径明确许可。未授权前不部署/更新Workers，未授权的一次性92回填也不执行。
- 代码审阅必须针对最终变更/branch；审核开发线程尚未创建，开发须到获部署许可并review-ready时按原审核ID直送。本地package-only与IPA还未请求/运行。
- 下一步：已具备本地Node生产Worker绿灯及全套回归、D1写计划干跑及实像素候选；阶段阶段实现未commit。现在将精确接口和写路径回报Lead等部署审批；另复核90?（当前92ID唯一）覆盖数据固定样本输出同快照比较。获准后完成部署分支本地审查清理、只执行用户授权的D1脚本、对同快照验收，最终再送审核，package-only构建build9。严格不要启动测试CI。

---

# 阿噗音乐 下载/播放修复 任务计划（任务 owner：开发一）

## 目标（唯一主交付物）
1. `reports/search_download_report.csv`：约 30 首逐首真实取证（App 真实参数 POST /playbacks，quality=high），记录状态流转、耗时、失败原因、302 链、content-type、总大小、streaming/completed 实际下载字节对比，并定位 DownloadManager / CompatibleAudio.localFile / PlaybackResolver.waitUntilReady 卡点。
2. 代码修复：
   - 下载必须 `completed` 后取完整文件；下载与播放就绪标准分开。
   - 后台 URLSession downloadTask 直接落盘，放宽大 FLAC 超时，断点续传 + 失败自动重试 1 次。
   - FLAC/MP3/AAC 原样保存不转码；扩展名依据 content-type 与文件头（含 Ogg 等真实返回）。
   - 完整大小校验：Content-Length / Content-Range 语义，302/206 处理，缺长度显式处理；不符删除半成品并失败。
   - 失败提示人话，不展示音源名/音质。
   - 播放：网络类/超时同请求同参数重试 1 次；后端 failed 按不可播自动下一首，跳曲/重试有界。
   - AVPlayerItem 失败写 selected_id/taskID/错误码到 os_log category `ApuMusic.playback`。
3. `DONE.md`：后端问题、真实失败统计、修法、限制。
4. build8 提交推送 main，仅 `ios-package-only` 打包，IPA 落桌面并校验包内版本。

## 约束
- 只读参考线上后端，不改后端/Worker/D1/网站。
- 不做任何测试、不跑模拟器、不截图、不跑云测试。
- 所有脚本/构建套 `python C:\Users\kenzh\hark_tasks\memcap.py 2048 <命令>`；限并发、流式落盘、不把大音频读入内存。
- 签名 URL / 凭据脱敏，不提交私密曲库数据。

## 阶段
- [x] 阶段 0：仓库与线上接口现状核对（HEAD 25ad1ff，403 偶发需退避）
- [x] 阶段 1：30 首真实取证已落盘 → reports/search_download_report.csv（全部首次观察 completed，streaming 未观察）
- [x] 阶段 2：修复 CompatibleAudio / DownloadManager / PlaybackResolver / Player；审核意见已完成代码修正并经固定审核开发复审通过
- [x] 阶段 3：DONE.md 汇总真实失败统计与修法（含本轮审核修正与未验证边界）
- [x] 阶段 4：审核通过后合并 main；ios-package-only run 44891936200 completed/success，IPA 已于 2026-11-21 18:04 北京时间落桌面并完成来源、版本、大小及 SHA256 核验
- [x] 阶段 5：初审四项阻塞已在 de3a811 修正；复审临时音频遗留已在 fe4c67e 修正，审核开发静态复审通过，无新增阻塞项

## 当前续接状态
- 本轮增量分支 fix/music-build8-log-capture 已审核并合入 main；交付版本 0.1.0/build8。
- 仅修恢复下载的临时文件生命周期，未触碰另一开发分支及未跟踪探查文件。
- 审核结论：fe4c67e 已通过固定审核开发只读复审。
- 已合并并推送 main：b908a0e79a686754e27c002be01a499b15581144（[skip ci]，未启动旧 push 测试工作流）。
- 旧仅打包 run：44887781118 已于 2026-11-21 17:04:46 北京时间 completed/failure，不能再当作正在打包。已读取失败日志：Player.swift:244 的 Logger.error 插值自动闭包访问 current 与 activePlaybackTaskID 缺少显式 self。
- 本轮最小修复：仅对这两个实例属性补 self.；同文件其余 Logger 调用为局部变量/参数，无同类实例属性捕获。未改变下载、播放或重试行为，未运行测试。
- 本轮修复提交：db9e5dc；固定审核开发只读复核原文：「通过。`b908a0e..db9e5dc` 增量无阻塞问题，可合入 main。」本地已核对源码仅两个 self.、测试/工作流/版本对象无变化，git diff --check 通过。
- 已快进合入并推送 main：420e5bb3e7ba02ee60b06d835185bfb434a27f1d，含修复 db9e5dc。仅打包 run 44891936200 已 completed/success，结束时间 2026-11-21 17:57:24 北京时间；run headSha 与 artifact workflow_run.head_sha 均精确匹配该提交。本轮未重跑构建、未改业务代码。
- 桌面交付：C:/Users/kenzh/Desktop/ApuMusic-0.1.0-build8-unsigned.ipa；实际 2,815,445 字节；包内 CFBundleShortVersionString=0.1.0、CFBundleVersion=8、CFBundleIdentifier=fr.kdns.kenmusic.apu；IPA ZIP 完整性核验通过。目标原先不存在，未覆盖旧包。
- IPA SHA256：afaf32774af1fe73d37d7cca688d43bbba2cae8bacb5b3fb320cd2338f2424da。
- 来源 artifact：14702596685，ApuMusic-0.1.0-build8-unsigned-package-only，归档 2,810,859 字节；归档 SHA256=b6bbf3cf4badc82f0bc1aee22c421e8d9b3ab96d37f0a38f25d47bea6dc74690，与 GitHub artifact digest 一致。桌面副本与提取的 IPA 大小、SHA256、包内版本一致。
- 交付证据：C:/Users/kenzh/.openmausbot/task-workspaces/aa861c3b-a7cc-430a-bf1c-38249cd022bd/8f7e3f9a-cb17-453a-b958-f7d00ef6bf94/build8-delivery/delivery-evidence.json。
- 临时等待/监控：已读回确认本对话无未结束等待，本 bot 无自动化；未改常设任务。
- 已完成安装包交付；未跑测试、模拟器、截图或手机测试。真机行为仍未验证，须 Ken 安装并确认新 build8 后方可安排。

## 已确认的真实接口事实（2026-11-21）
- `POST /api/v1/playbacks` 参数：`platform, query=歌名, selected_id=行id, quality=high, streaming_mode=null, include_cover=false`；403 为偶发，需退避重试。
- `audio_url` = `/api/v1/playbacks/{id}/audio` → 302 到 `music.zr.wiki` / `music.op.wiki`；不带 Range 时 200 + `Content-Length` + `Accept-Ranges: bytes`；带 Range 时 206 + `Content-Range: bytes a-b/total`。
- 真实容器不止 flac/mp3/m4a：tencent Style(2582) 返回 **audio/ogg + `OggS`**，当前 `transcodeIfNeeded` 会直接抛“音频格式不受支持”，下载必失败（本次修复点）。
- 任务对象 `format`/`content_type`/`byte_size` 常为空字符串/null，不能依赖，需从下载响应头+文件头判定。

---

# 阿噗音乐 iOS build10 — 搜索/歌词/试听片段/卡顿（2026-11-29）

## 唯一主交付
在 build9 源码基线上修 Ken 提的五项：搜索入口与音乐人结果、歌词全屏与跟随、30 秒试听片段、歌单播放/下载卡顿；导入只出方案。分支 `fix/build10-search-lyrics-clip`，未改版本号（build9 尚未打包，避免抢版本）。

## 范围与裁决
- 只改 6 个 Swift 文件与 XCTest/回归文档；不碰后端、不改线上、不部署、不构建、不操作手机。
- 搜索：首页右上角入口从“push 一个自带 NavigationStack 的 SearchScreen”改为 sheet（消除嵌套栈）；“歌手”标签改名“音乐人”并可点进艺人页，艺人页复用现有 `GET /api/v1/search` 再按歌手过滤，不新增后端接口。
- 歌词：播放页默认显示三行歌词预览，点开全屏歌词（大字、当前行高亮、自动滚动、控制条、关闭按钮、下滑关闭由 sheet 语义提供）；`follow` 改为“最后一个 start ≤ 位置”，消除行间空隙不更新。
- 试听：只在能证明时判定——`AVPlayerItem`/下载文件时长与歌单时长都已知且 < 85% 才判为片段；未知时长一律照播；片段不落盘、记入不可播集合并跳到下一首；不自动删除任何已下载文件，不做替换式“重新下载”。
- 卡顿：进度发布经 `DownloadProgressGate`（≥1% 或 ≥200ms）；下载状态改内存索引 `downloadedIDs`（`DownloadStore.changeNotification` 驱动），行 body 不再读文件系统；下载并发上限 3；壳视图不再订阅 `DownloadManager`（下载提示拆到 `DownloadAlerts`）。
- 导入：只做方案。线上 `/collections/resolve|match` 是 404 只读镜像，iOS 无导入入口；dev 版只有 Spotify 解析。需后端实现并部署后才能接，未写死代码。

## 验证边界
- 本机无 Xcode/Swift 工具链；按仓库既有裁决 **不跑 Swift/XCTest、不跑模拟器、不跑云 CI/云测试**，由固定审核逐行走查 + Ken 真机验收。
- 新增 4 个 XCTest（艺人分组与过滤、歌词时间轴、片段判定、进度节流）只作为回归文档，不声称运行通过。
- 真机待验：首页入口搜索框、艺人页、全屏歌词与跟随、片段跳过提示、500 行歌单下载滚动。

## build10 第二轮（2026-11-29 13:0x）Ken 裁决后的范围
- 艺人：后端 `GET /api/v1/artists/search`（网易艺人搜索）与 `GET /api/v1/artists/{platform}/{id}`（上游 top_songs）；iOS 音乐人标签改用该接口，艺人页优先用真实榜单，取不到再退回按名字搜索。
- 试听片段：后端 `verifyAudio` 支持 `expectedDuration`，规则＝已知 30 秒字节集或低于 48kbps 下限（双时长已知才判）；命中不缓存、走已有换源（joox 已排最后）；全部只有片段时返回 `error_code=unplayable`。媒体域 text/html/不完整仍由既有 magic+MIME 校验拒绝。iOS 侧已按 85% 判定并跳过、不落盘。
- 下载：按曲目 `TrackDownload` 观察（只有那一行重绘）；每 1% 或 350ms 发布一次；并发 3；启动时清理被证明是片段/损坏的下载并写 `Documents/download-repair.log`，随后自动重下；`…` 菜单新增“重新下载”（成功后才替换旧文件，不删正常文件）。
- 导入：后端 resolve+match 已实现并测试；iOS 导入界面本轮补完（见下）。平台能力见 README/报告。
- 版本号仍为 9，未构建、未部署、未跑 CI。

## build10 第四轮（2026-11-29）审核开发二复审修正
- 审核开发二对三提交（iOS `c1b19bb`、`8387a28`、`1777d17` + 后端 `7cb19da`）静态审核不通过，指出四项：音源解析器丢失试听标志、200响应未读Content-Length、重新下载可能覆盖健康文件、搜索命中歌曲缓存未恢复对应音乐人。
- 后端新增 `tests/build10-review-fixes.test.mjs` 先红：Content-Length及Kugou/Joox/upstream preview传播相关用例失败；修正 `src/sources.js` 后该文件7/7绿，全量 `npm test` 114/114绿。仅本机Node测试，未部署。
- iOS修正：搜索缓存增加独立 `cachedArtists` 并命中时一起恢复；`DownloadStore.add` 增加默认拒绝替换现存曲目的护栏，唯有明确菜单动作传 `replaceExisting:true` 才替换；普通首次下载与系统后台恢复路径不替换。新增 `testDownloadStoreReplacesOnlyWhenExplicitlyAllowed`。复审 `4229cd01-bad3-4832-8741-0dc99cfa38e3` 四项通过；审核实际重跑后端定向7/7。本轮独立重跑全量Node：114/114、0失败、0跳过（日志工作区 `build10-node-final.log`）。Swift/XCTest未执行。
- 下一阶段：提交已审修正；版本升至0.1.0/build10；仅调整package-only产物名。合并main的提交使用 `[skip ci]`，避免触发带模拟器测试的 `ios-unsigned`，然后在main手动运行 `ios-package-only`（仅编译打包，不删改/禁用测试工作流）。后端仍未部署，未写D1；1022首修后真实统计和五平台匹配率尚缺，不宣称整体验收通过。

## build10 第三轮（2026-11-29）iOS 导入界面补完
- 新增 `ApuMusic/PlaylistImport.swift`：`ImportedCollection`/`ImportedItem`/`ImportedCandidate`/`MatchedImportItem` 解码（id 兼容字符串与数字）、`PlaylistImporter.resolve`（GET `collections/resolve`，30s 超时，400 时把后端 detail 原样提示）、`PlaylistImporter.match`（POST `collections/match`，最多 60 首）、纯函数 `tracks(from:fallbackCover:)`（只取 `status=matched` 的第一候选、按 platform+id 去重、跳过无候选行）。
- 音乐库 `+` 改为菜单：「新建歌单」保持原 alert，「导入歌单」打开 `PlaylistImportSheet`（粘贴链接 → 导入 → 显示“已导入 N 首，匹配 M/T 首 / K 首跳过 / 截断说明”，界面不显示任何来源平台）。
- 新增 2 个 XCTest：`testImportResolveDecodesCollectionAndItsRows`、`testImportMatchUsesOnlyTheFirstCandidateAndSkipsMissingRows`。仍未编译、未跑 XCTest（本机无 Swift），由审核逐行走查后打包。
