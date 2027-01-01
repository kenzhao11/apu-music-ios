import AVFoundation
import MediaPlayer
import Network
import OSLog
import SwiftUI
import UIKit

@MainActor
final class PlaybackProgress: ObservableObject {
    struct Timing: Equatable {
        var position: Double = 0
        var duration: Double = 0
    }

    @Published private(set) var timing = Timing()

    func update(position: Double, duration: Double) {
        let next = Timing(position: position, duration: duration)
        if next != timing { timing = next }
    }
}

@MainActor
final class PlaybackLyrics: ObservableObject {
    @Published var text = ""
    @Published var lines: [LyricLine] = []
    @Published var translations: [String?] = []
    @Published var currentIndex = 0
    @Published private(set) var position: Double = 0
    var hasLyrics: Bool { !lines.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private static let lyricsLogger = Logger(subsystem: "ApuMusic", category: "lyrics")

    func resetForTrack() {
        text = ""
        lines = []
        translations = []
        currentIndex = 0
        position = 0
    }

    func follow(position: Double) {
        let safePosition = position.isFinite ? max(0, position) : 0
        self.position = safePosition
        let index = LyricTimeline.index(at: safePosition, in: lines)
        let starts = lines.prefix(3).map { String(format: "%.2f", $0.start) }.joined(separator: ",")
        Self.lyricsLogger.debug("follow position=\(safePosition, privacy: .public) lines=\(self.lines.count, privacy: .public) starts=\(starts, privacy: .public) index=\(index, privacy: .public)")
        guard index != currentIndex else { return }
        currentIndex = index
    }
}

/// FM 播放健壮性策略（与网页 fm.js 对齐）：
/// - 没声看门狗 15 秒，从 AVPlayerItem 创建/安装后起算（解析时间不算）；
///   loadedTimeRanges 增长就重置，不跳。
/// - 预取结果与已建 item 有效期 10 分钟（歌大多 4 分钟以上，120 秒会白丢）。
/// - preferredForwardBufferDuration 归零、automaticallyWaitsToMinimizeStalling
///   交给系统自动缓冲。
/// - fm/fail 只报真失败（解析报错、audio error、HTTP 4xx/5xx）；慢/缓冲/超时不报。
enum FmPlaybackPolicy {
    enum FailureKind {
        case resolveError
        case audioError
        case httpStatus(Int)
        case timeout
        case bufferStall
        case noSoundWatchdog
    }

    static let soundWatchdogSeconds: TimeInterval = 15
    static let watchdogDuration: Duration = .seconds(15)
    static let startupTimeoutDuration: Duration = .seconds(30)
    static let prefetchTTL: Duration = .seconds(600)
    static let preferredForwardBufferDuration: TimeInterval = 0
    static let automaticallyWaitsToMinimizeStalling = true
    /// build38: 后台预取预算——上游冷歌首次准备常需 8–20 秒，8 秒预算会让
    /// 预取几乎全部超时作废，切歌时才现场冷解析。
    static let prefetchCreateTimeoutInterval: TimeInterval = 25
    static let prefetchReadyDeadlineSeconds: Int64 = 30
    /// 前台 FM 当前曲 Worker 解析预算（覆盖服务端 5 秒主源窗口 + 冷任务轮询）。
    static let foregroundCreateTimeoutInterval: TimeInterval = 15
    static let foregroundReadyDeadlineSeconds: Int64 = 20

    static func loadedSeconds(from ranges: [NSValue]) -> TimeInterval {
        var total: TimeInterval = 0
        for value in ranges {
            let duration = value.timeRangeValue.duration.seconds
            if duration.isFinite, duration > 0 { total += duration }
        }
        return total
    }

    static func shouldResetWatchdog(previousLoadedSeconds: Double, currentLoadedSeconds: Double) -> Bool {
        currentLoadedSeconds > previousLoadedSeconds + 0.01
    }

    /// 上游任务被更新/淘汰后旧 `rev` 地址会返回 409/404/410：这是地址过期
    /// （可重新解析恢复），不是坏歌，不应立刻上报 fm/fail。
    static func isStaleTaskAudioStatus(_ status: Int?) -> Bool {
        guard let status else { return false }
        return status == 404 || status == 409 || status == 410
    }

    static func httpStatusCode(from error: Error?) -> Int? {
        guard let error else { return nil }
        var ns = error as NSError
        for _ in 0..<4 {
            if let code = (ns.userInfo["HTTPStatusCode"] as? NSNumber)?.intValue ?? (ns.userInfo["HTTPStatusCode"] as? Int) {
                return code
            }
            if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error {
                ns = underlying as NSError
            } else {
                break
            }
        }
        return nil
    }

    static func shouldReportFmFailure(_ kind: FailureKind) -> Bool {
        switch kind {
        case .resolveError, .audioError: return true
        case .httpStatus(let code): return (400...599).contains(code)
        case .timeout, .bufferStall, .noSoundWatchdog: return false
        }
    }

    /// AVPlayerItem 的错误：超时/断网/连不上不算真失败；HTTP 4xx/5xx、URL 解码
    /// 错误或明确不可播放的媒体错误（含 AVFoundation 解码/格式错误）才算 audio error 上报。
    static func shouldReportItemFailure(_ error: Error) -> Bool {
        if let playback = error as? PlaybackError {
            if playback.isIncompletePreview { return false }
            if playback.errorDescription?.contains("超时") == true { return false }
            return playback.isUnplayable
        }
        let ns = error as NSError
        if let status = ns.userInfo["HTTPStatusCode"] as? Int {
            return (400...599).contains(status)
        }
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost,
                 NSURLErrorNotConnectedToInternet, NSURLErrorDNSLookupFailed, NSURLErrorCannotFindHost,
                 NSURLErrorDataNotAllowed, NSURLErrorCancelled:
                return false
            case NSURLErrorBadServerResponse, NSURLErrorCannotDecodeContentData, NSURLErrorCannotDecodeRawData:
                return true
            default:
                return false
            }
        }
        if ns.domain == AVFoundationErrorDomain {
            switch ns.code {
            case AVError.Code.decodeFailed.rawValue,
                 AVError.Code.decoderNotFound.rawValue,
                 AVError.Code.decoderTemporarilyUnavailable.rawValue,
                 AVError.Code.failedToLoadMediaData.rawValue,
                 AVError.Code.fileFormatNotRecognized.rawValue,
                 AVError.Code.fileFailedToParse.rawValue:
                return true
            default:
                return false
            }
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error {
            return shouldReportItemFailure(underlying)
        }
        return false
    }

    /// 解析错误：超时、连不上、临时未响应不算真失败（不报 fm/fail）；明确的
    /// 解析失败/不可播放/HTTP 4xx/5xx 才报。
    static func shouldReportResolveFailure(_ error: Error) -> Bool {
        if let playback = error as? PlaybackError {
            if playback.isUnplayable || playback.isIncompletePreview { return true }
            let message = playback.errorDescription ?? ""
            if message.contains("超时") || message.contains("暂时未响应") ||
               message.contains("网络连接不稳定") { return false }
            return true
        }
        let ns = error as NSError
        if let status = ns.userInfo["HTTPStatusCode"] as? Int {
            return (400...599).contains(status)
        }
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost,
                 NSURLErrorNotConnectedToInternet, NSURLErrorDNSLookupFailed, NSURLErrorCannotFindHost,
                 NSURLErrorDataNotAllowed, NSURLErrorCancelled:
                return false
            case NSURLErrorBadServerResponse:
                return true
            default:
                return false
            }
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error {
            return shouldReportResolveFailure(underlying)
        }
        return true
    }
}

/// 看门狗计时：起点是 item 安装时刻；loadedTimeRanges 增长时把 lastActivity
/// 推到当前时刻（重新计 15 秒），不增长则继续倒计时。
struct FmWatchdogTracker {
    private(set) var lastActivity: ContinuousClock.Instant
    private(set) var lastLoadedSeconds: Double
    let timeout: Duration

    init(now: ContinuousClock.Instant, loadedSeconds: Double, timeout: Duration = .seconds(15)) {
        self.lastActivity = now
        self.lastLoadedSeconds = loadedSeconds
        self.timeout = timeout
    }

    @discardableResult
    mutating func recordLoaded(_ seconds: Double, at now: ContinuousClock.Instant) -> Bool {
        let grew = FmPlaybackPolicy.shouldResetWatchdog(previousLoadedSeconds: lastLoadedSeconds, currentLoadedSeconds: seconds)
        lastLoadedSeconds = seconds
        if grew { lastActivity = now }
        return grew
    }

    func isExpired(at now: ContinuousClock.Instant) -> Bool {
        lastActivity.duration(to: now) >= timeout
    }
}

/// FM 无声看门狗的布防状态（与 Player.selection 对齐）：pause 会取消布防，
/// play 只在「还没出声且本次选曲未布防」时重新布防——安装播放器时
/// installPlayer 内部调 play 不得重置 item 安装时起算的 15 秒期限。
struct FmSoundWatchdogState: Equatable {
    private(set) var armedSelection: UUID?
    mutating func arm(_ selection: UUID) { armedSelection = selection }
    mutating func cancel() { armedSelection = nil }
    mutating func consume(_ selection: UUID) { if armedSelection == selection { armedSelection = nil } }
    func isArmed(for selection: UUID) -> Bool { armedSelection == selection }
    func shouldRearmOnPlay(selection: UUID, startedPlaying: Bool) -> Bool {
        !startedPlaying && armedSelection != selection
    }
}

/// 历史两段式状态机（build16–20）：build21 起 FM 看门狗 5 秒没声直接跳歌
/// （见 Player.armFmSoundWatchdog，build25 起改为 15 秒并只在真失败时上报）。
/// 本状态机保留钉住计数语义，不再驱动播放路径。
struct FmDowngradeState: Equatable {
    enum TimeoutAction: Equatable { case downgrade, skip }
    private(set) var downgradedTrackID: String?
    mutating func timeoutAction(forTrackID trackID: String) -> TimeoutAction {
        if downgradedTrackID == trackID {
            downgradedTrackID = nil
            return .skip
        }
        downgradedTrackID = trackID
        return .downgrade
    }
    mutating func clear() { downgradedTrackID = nil }
}

/// AVAudioSession: category is configured once; activation may happen again
/// after interruptions / media-services resets. All session calls stay off the
/// main thread (sync setActive on main caused a Hang Risk before).
struct AudioSessionGate: Equatable {
    private(set) var started = false
    private(set) var activations = 0

    mutating func beginConfigure() -> Bool {
        guard !started else { return false }
        started = true
        return true
    }

    /// Active may be re-entered every time the session was lost.
    mutating func beginActivate() -> Bool {
        activations += 1
        return true
    }

    mutating func endActivate() {
        activations = max(0, activations - 1)
    }

    mutating func resetCategoryForMediaServicesReset() {
        started = false
    }
}

@MainActor
final class Player: ObservableObject {
    @Published private(set) var current: Track?
    @Published private(set) var queue: [Track] = []
    @Published private(set) var currentIndex = 0
    @Published private(set) var isPlaying = false
    var volume: Float = ProcessInfo.processInfo.arguments.contains("-ui-testing") ? 0 : 1 {
        didSet { engine?.volume = volume }
    }
    @Published private(set) var playbackMessage = ""
    @Published private(set) var playbackFailed = false
    @Published private(set) var availabilityNotice = ""
    @Published private(set) var unavailableTrackIDs = Set<String>()
    private var noticeTask: Task<Void, Never>?
    @Published var repeatMode = 0
    @Published var shuffled = false
    let progress = PlaybackProgress()
    let lyrics = PlaybackLyrics()

    private static let logger = Logger(subsystem: "ApuMusic", category: "playback")
    private static let effectLogger = Logger(subsystem: "ApuMusic", category: "effect")
    private var playbackQueue = PlaybackQueue()
    private var downloadedPlaybackMode = DownloadedPlaybackMode()
    private var engine: AVPlayer?
    private var itemStatusObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?
    private var itemNotifications: [NSObjectProtocol] = []
    private var tick: Any?
    private var preparation: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var startupTimeout: Task<Void, Never>?
    private var lyricRequest: Task<Void, Never>?
    private var artworkRequest: Task<Void, Never>?
    private var selection = UUID()
    private var wantsPlayback = false
    private var startedPlaying = false
    /// Set once a playing item's real length was compared with the song's.
    private var completenessVerified = false
    private var prefetched: (key: String, playback: PreparedPlayback, time: ContinuousClock.Instant)?
    private var selectedAt = ContinuousClock.now
    private var loggedStart = false
    private var prefetchTrackID: String?
    private var attemptedFailureIDs = Set<String>()
    private var consecutiveFailures = 0
    private var networkPlaybackRetries = 0
    private var activePlaybackTaskID = ""
    private var station = ""
    private var lockScreenArtwork: MPMediaItemArtwork?

    // MARK: - FM mode (shared single player, exactly like the website)
    /// True while the queue is the FM shuffle queue. Any library pick via
    /// `setQueue` relinquishes FM, so only one owner ever sounds.
    @Published private(set) var fmActive = false
    @Published private(set) var fmPoolCount = 0
    /// build30: 发现页频道选择（UserDefaults 持久化）与组合提示。
    @Published private(set) var fmScene: FmScene = FmChannelStore.load().scene
    @Published private(set) var fmLang: FmLang = FmChannelStore.load().lang
    @Published private(set) var fmChannelNotice = ""
    /// build30: /fm/pool 原样（含 mood/tempo/lang），供本地过滤与封面。
    @Published private(set) var fmPoolRaw: [FmPoolTrack] = []
    /// build30: 本周黑胶模式状态（顺序播放、不自动接普通 FM）。
    @Published private(set) var weeklyActive = false
    @Published private(set) var weeklyWeek = ""
    @Published private(set) var weeklyCompleted = false
    private var weeklyTracks: [Track] = []
    private var fmChannelNoticeTask: Task<Void, Never>?
    private var fmEventStarted = FmStartedTracker()
    private let fmEventQueue: FmEventQueue
    @Published private(set) var effectPreset: AudioEffectPreset = AudioPreferences.effectPreset
    @Published private(set) var qualityTier: PlaybackQuality = AudioPreferences.qualityTier
    /// build22: 移动网络音质偏好（默认 cap320：流量下封顶 320k）。
    @Published private(set) var cellularQualityPreference: CellularQualityPreference = AudioPreferences.cellularQuality
    /// build22: 当前是否为贵连接（流量/热点）。NWPathMonitor 更新，解析时评估。
    private var expensiveNetwork = false
    /// Network hint posted on each fresh playback resolve: cellular only on
    /// mobile data (expensive path), nil on Wi-Fi/unknown (= uncapped).
    private var networkHint: String? { expensiveNetwork ? "cellular" : nil }
    private let pathMonitor = NWPathMonitor()
    @Published private(set) var currentQualityLabel: String = "无损"
    @Published private(set) var currentBitDepth: Int?
    @Published private(set) var currentSampleRate: Double?
    private var routeChangeObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var mediaServicesResetObserver: NSObjectProtocol?
    private var interruptionPolicy = AudioInterruptionPolicy()
    private var audioSessionActive = false
    private var pendingRebuildPosition: Double?
    /// 异步加载到的 item 时长（绝不在主线程同步读 item.duration——远程
    /// 资产的同步时长加载会堵住主线程，真机上就是「就绪后十几秒卡顿」）。
    private var loadedItemDuration: Double = 0
    private var fmPool: [Track] = []
    /// FM 洗牌轮次计数（每次 beginFmRound +1），仅供 fm shuffle 日志。
    private var fmRound = 0
    private var fmDisabledIDs = Set<String>()
    private var fmPrefetched: [String: (playback: PreparedPlayback, time: ContinuousClock.Instant)] = [:]
    private var fmPrefetchInFlight = Set<String>()
    private var fmSoundWatchdog: Task<Void, Never>?
    private var fmWatchdogState = FmSoundWatchdogState()
    private var fmDowngradeState = FmDowngradeState()
    private var staleAudioRetried = false
    private var audioSessionGate = AudioSessionGate()
    private var fmLastReportedFailureID: String?
    /// build21: 预取时提前建好的 AVPlayerItem（在当前歌播放期间加载轨道并挂
    /// tap），切歌只换 item，不再点下一首才建 item。key = cacheKey(track)。
    private var primedItems: [String: (item: AVPlayerItem, time: ContinuousClock.Instant)] = [:]
    /// build21: 冷启动自动开播只做一次（MusicShell 的 .task），且已有当前曲时
    /// 绝不打断；coldStartAt 记冷启动请求时刻，首次出声时打 launch-to-first-audio。
    private var didColdStartFm = false
    private var coldStartAt: ContinuousClock.Instant?
    private var fmStartInFlight = false

    init(fmEventQueue: FmEventQueue = .shared, monitorNetwork: Bool = true) {
        self.fmEventQueue = fmEventQueue
        configureAudioSessionOnce()
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let reason = raw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            Task { @MainActor in self?.handleRouteChange(reason) }
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            Task { @MainActor in self?.handleAudioInterruption(note) }
        }
        mediaServicesResetObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleMediaServicesReset() }
        }
        if monitorNetwork { startPathMonitor() }
        MPRemoteCommandCenter.shared().playCommand.addTarget { [weak self] _ in Task { await self?.play() }; return .success }
        MPRemoteCommandCenter.shared().pauseCommand.addTarget { [weak self] _ in Task { await self?.pause() }; return .success }
        MPRemoteCommandCenter.shared().nextTrackCommand.addTarget { [weak self] _ in Task { await self?.next() }; return .success }
        MPRemoteCommandCenter.shared().previousTrackCommand.addTarget { [weak self] _ in Task { await self?.previous() }; return .success }
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { await self?.seek(to: position) }
            return .success
        }
    }

    private func handleRouteChange(_ reason: AVAudioSession.RouteChangeReason?) {
        switch AudioRouteChangePolicy.action(for: reason) {
        case .pause:
            Self.logger.info("route change oldDeviceUnavailable -> pause (no speaker fallback)")
            pause()
        case .retuneEffect:
            applyAudioEffectToCurrentItem()
        case .none:
            break
        }
    }

    /// Navigation prompts / short videos / calls take the audio session away.
    /// Policy decides resume; every session call happens off the main thread.
    @MainActor private func handleAudioInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        let reasonRaw = note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt
        if AudioInterruptionPolicy.isAppSuspendedInterruption(reasonRaw: reasonRaw) {
            Self.logger.info("audio interruption ignored reason=appWasSuspended")
            return
        }
        let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
        switch type {
        case .began:
            let wasPlaying = wantsPlayback && isPlaying
            interruptionPolicy.began(wasPlaying: wasPlaying, at: Date())
            audioSessionActive = false
            // Keep wantsPlayback intent; only reflect the paused UI state.
            engine?.pause()
            if isPlaying { isPlaying = false }
            cancelFmSoundWatchdog()
            updateLockScreen()
            Self.logger.info("audio interruption began wasPlaying=\(wasPlaying, privacy: .public)")
        case .ended:
            let shouldResume = interruptionPolicy.ended(at: Date(), options: options)
            Self.logger.info("audio interruption ended resume=\(shouldResume, privacy: .public) shouldResumeOption=\(options.contains(.shouldResume), privacy: .public)")
            guard shouldResume else {
                wantsPlayback = false
                if isPlaying { isPlaying = false }
                updateLockScreen()
                return
            }
            wantsPlayback = true
            activateAudioSession { [weak self] in
                guard let self else { return }
                guard AudioInterruptionPolicy.shouldContinuePlaybackAfterActivation(wantsPlayback: self.wantsPlayback) else {
                    Self.logger.info("audio interruption resume skipped: playback intent cleared during activation")
                    return
                }
                Self.logger.info("audio interruption resumed playback")
                self.play()
            }
        @unknown default:
            break
        }
    }

    @MainActor private func handleMediaServicesReset() {
        let plan = AudioInterruptionPolicy.mediaServicesResetPlan(
            wantsPlayback: wantsPlayback, position: currentPlaybackSeconds())
        Self.logger.info("media services reset; rebuilding current track at \(plan.position, privacy: .public) resume=\(plan.shouldResume, privacy: .public)")
        audioSessionGate.resetCategoryForMediaServicesReset()
        audioSessionActive = false
        clearEngine()
        configureAudioSessionOnce()
        guard current != nil, !queue.isEmpty else { return }
        pendingRebuildPosition = plan.position
        prepareCurrent(resumePlayback: plan.shouldResume)
    }

    /// Run AVAudioSession activation off-main; completion runs on main after.
    private func activateAudioSession(completion: @escaping @MainActor () -> Void) {
        _ = audioSessionGate.beginActivate()
        Task.detached(priority: .userInitiated) { [weak self] in
            var ok = true
            do {
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {
                ok = false
                Self.logger.error("audio session activate failed: \(String(reflecting: error as NSError), privacy: .private)")
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.audioSessionGate.endActivate()
                self.audioSessionActive = ok
                if ok { completion() }
            }
        }
    }

    private func activateAudioSessionAndPlay() {
        activateAudioSession { [weak self] in
            guard let self, self.wantsPlayback, self.engine != nil else { return }
            self.startEngine()
        }
    }

    /// Category is configured once; activation may repeat after interruptions.
    private func configureAudioSessionOnce() {
        guard audioSessionGate.beginConfigure() else { return }
        _ = audioSessionGate.beginActivate()
        Task.detached(priority: .background) { [weak self] in
            var ok = true
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default)
                try session.setActive(true)
                Self.logger.info("audio session configured off-main (once)")
            } catch {
                ok = false
                Self.logger.error("audio session configure failed: \(String(reflecting: error as NSError), privacy: .private)")
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.audioSessionGate.endActivate()
                self.audioSessionActive = ok
            }
        }
    }

    // MARK: - 音质与音效偏好

    static func currentAudioRoute() -> AudioRoute {
        let headphoneTypes: [AVAudioSession.Port] = [.headphones, .headsetMic, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .carAudio]
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return outputs.contains { headphoneTypes.contains($0.portType) } ? .headphone : .speaker
    }

    func setQualityTier(_ tier: PlaybackQuality) {
        qualityTier = tier
        AudioPreferences.qualityTier = tier
        Self.logger.info("\(CellularQualityPolicy.logLineForQualityTierChange(newTier: tier, expensive: self.expensiveNetwork, pref: self.cellularQualityPreference), privacy: .public)")
    }

    func setCellularQualityPreference(_ pref: CellularQualityPreference) {
        cellularQualityPreference = pref
        AudioPreferences.cellularQuality = pref
        Self.logger.info("\(CellularQualityPolicy.logLine(requested: self.qualityTier, expensive: self.expensiveNetwork, pref: pref), privacy: .public)")
        if expensiveNetwork { discardCellularPrefetches() }
    }

    /// build22: 当前网络+偏好下的实际请求档位（每次解析时调用，不锁存）。
    func effectiveQuality(_ requested: PlaybackQuality) -> PlaybackQuality {
        CellularQualityPolicy.effectiveQuality(requested: requested, expensive: expensiveNetwork, pref: cellularQualityPreference)
    }

    private func startPathMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            let expensive = CellularQualityPolicy.isExpensive(
                isExpensive: path.isExpensive, usesCellular: path.usesInterfaceType(.cellular))
            Task { @MainActor in self?.handleNetworkPath(satisfied: satisfied, expensive: expensive) }
        }
        pathMonitor.start(queue: DispatchQueue(label: "apu.pathmonitor"))
    }

    /// 网络路径更新：无论 expensive 是否变化，只要恢复连通就补发本地 FM 事件队列。
    /// Wi‑Fi 断开再恢复时 expensive 始终为 false，不能只依赖它变化来触发补发。
    func handleNetworkPath(satisfied: Bool, expensive: Bool) {
        updateExpensiveNetwork(expensive)
        guard satisfied else { return }
        Task { [weak self] in await self?.fmEventQueue.flush() }
    }

    private func updateExpensiveNetwork(_ expensive: Bool) {
        guard expensive != expensiveNetwork else { return }
        expensiveNetwork = expensive
        Self.logger.info("\(CellularQualityPolicy.logLine(requested: self.qualityTier, expensive: expensive, pref: self.cellularQualityPreference), privacy: .public)")
        if expensive {
            discardCellularPrefetches()
        } else {
            // 切回 Wi-Fi：丢弃流量期按 320k 预取的下一首，按用户档位重预取。
            discardPrefetchesBelowRequestedOnWifiRestore()
        }
    }

    private func shouldDiscardPrefetchedPlayback(_ prepared: PreparedPlayback, requested: PlaybackQuality) -> Bool {
        if prepared.cellular != expensiveNetwork { return true }
        let tier = prepared.task.quality.flatMap(PlaybackQuality.init(rawValue:)) ?? .high
        if expensiveNetwork {
            return CellularQualityPolicy.shouldDiscardPrefetched(
                quality: tier, bitrate: prepared.task.bitrate,
                expensive: true, pref: cellularQualityPreference)
        }
        return CellularQualityPolicy.shouldDiscardPrefetchedOnWifiRestore(
            quality: tier, requested: requested)
    }

    /// 普通队列下一首：按用户档位判断。
    private func shouldDiscardPrefetchedPlayback(_ prepared: PreparedPlayback) -> Bool {
        shouldDiscardPrefetchedPlayback(prepared, requested: qualityTier)
    }

    /// FM 预取固定走 320k（.high），不按用户档位丢弃。
    private func shouldDiscardFmPrefetchedPlayback(_ prepared: PreparedPlayback) -> Bool {
        shouldDiscardPrefetchedPlayback(prepared, requested: .high)
    }

    /// build22: 切到流量时丢弃高于 320k 的预取（含已 prime 的 item），并立即
     /// 按封顶档位重新预取下一首；正在播的歌不受影响。
    private func discardCellularPrefetches() {
        _ = discardPrefetches(matchingFm: shouldDiscardFmPrefetchedPlayback, matchingRegular: shouldDiscardPrefetchedPlayback)
        prefetchNextTrack()
        prefetchFmTracks()
    }

    /// build22 复审：切回 Wi-Fi 时丢弃低于用户请求档位的预取并重预取；
    /// 没有可丢弃的预取时不动缓存，避免多余重解析。
    private func discardPrefetchesBelowRequestedOnWifiRestore() {
        guard discardPrefetches(matchingFm: shouldDiscardFmPrefetchedPlayback, matchingRegular: shouldDiscardPrefetchedPlayback) else { return }
        prefetchNextTrack()
        prefetchFmTracks()
    }

    private func discardPrefetches(matchingFm fmPredicate: (PreparedPlayback) -> Bool, matchingRegular regularPredicate: (PreparedPlayback) -> Bool) -> Bool {
        var discarded = false
        for key in Array(fmPrefetched.keys) where fmPredicate(fmPrefetched[key]!.playback) {
            fmPrefetched.removeValue(forKey: key)
            primedItems.removeValue(forKey: key)
            discarded = true
        }
        if let cached = prefetched, regularPredicate(cached.playback) {
            prefetched = nil
            primedItems.removeValue(forKey: cached.key)
            prefetchTask?.cancel()
            prefetchTrackID = nil
            discarded = true
        }
        return discarded
    }

    func setEffectPreset(_ preset: AudioEffectPreset) {
        effectPreset = preset
        AudioPreferences.effectPreset = preset
        Self.effectLogger.info("effect preset changed preset=\(preset.rawValue, privacy: .public) route=\(String(describing: Self.currentAudioRoute()), privacy: .public)")
        applyAudioEffectToCurrentItem()
    }

    func cycleEffectPreset() {
        setEffectPreset(effectPreset.next())
    }

    func setCustomGain(at index: Int, value: Double) {
        var gains = AudioPreferences.customGainsDB
        guard gains.indices.contains(index) else { return }
        gains[index] = min(12, max(-12, value))
        AudioPreferences.customGainsDB = gains
        if effectPreset == .custom { applyAudioEffectToCurrentItem() }
    }

    func applyAudioEffectToCurrentItem(attempt: Int = 0) {
        let route = Self.currentAudioRoute()
        let preset = effectPreset
        guard let item = engine?.currentItem else {
            Self.effectLogger.error("effect apply skipped reason=noCurrentItem preset=\(preset.rawValue, privacy: .public) route=\(String(describing: route), privacy: .public)")
            return
        }
        let params = AudioPreferences.params(for: route)
        let applied = AudioEffectTapFactory.apply(params: params, to: item)
        Self.effectLogger.info("effect apply result preset=\(preset.rawValue, privacy: .public) route=\(String(describing: route), privacy: .public) applied=\(applied, privacy: .public) attempt=\(attempt, privacy: .public)")
        if !applied, attempt == 0 {
            // 资产轨道还没加载出来时不要静默直通：等轨道加载完且 item 就绪
            // （readyToPlay，最多等 5 秒）再重试一次——build20 真机日志里
            // attempt 0/1 在同一毫秒连着试，等于没等。仍挂不上就在日志里留痕。
            Task { [weak self, weak item] in
                guard let item else { return }
                _ = try? await item.asset.load(.tracks)
                var waitedMs = 0
                while item.status != .readyToPlay, item.status != .failed, waitedMs < 5000 {
                    try? await Task.sleep(for: .milliseconds(200))
                    waitedMs += 200
                }
                await MainActor.run {
                    guard let self, self.engine?.currentItem === item else { return }
                    self.applyAudioEffectToCurrentItem(attempt: 1)
                }
            }
        }
    }

    func isUnavailable(_ track: Track) -> Bool {
        unavailableTrackIDs.contains(track.id)
    }

    func markUnavailable(_ track: Track) {
        // A disabled row must not interrupt the song already playing or open a sheet.
        showNotice("此歌曲暂不可用")
    }

    private func showNotice(_ text: String) {
        availabilityNotice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.availabilityNotice = ""
        }
    }

    func setQueue(_ tracks: [Track], start: Track, downloadedQueue: Bool = false, downloadedShuffle: Bool? = nil) {
        // A library pick takes the player over: FM stops (single instance).
        if fmActive {
            enqueueManualSkipEarlyIfNeeded(switchingFrom: current, to: start.id)
        }
        relinquishFm()
        if downloadedQueue {
            downloadedPlaybackMode.activate(shuffled: downloadedShuffle ?? false)
            prefetchTask?.cancel()
            prefetchTask = nil
            prefetchTrackID = nil
            if let prefetched {
                primedItems.removeValue(forKey: prefetched.key)
                self.prefetched = nil
            }
        } else {
            downloadedPlaybackMode.clear()
        }
        if let downloadedShuffle { shuffled = downloadedShuffle }
        attemptedFailureIDs.removeAll()
        playbackQueue = PlaybackQueue(tracks: tracks, startingAt: start, excluding: unavailableTrackIDs)
        queue = playbackQueue.tracks
        currentIndex = playbackQueue.index
        guard !queue.isEmpty else {
            markUnavailable(start)
            return
        }
        prepareCurrent()
    }

    func playDownloadedQueue(_ tracks: [Track], shuffled shouldShuffle: Bool) {
        let orderedTracks = shouldShuffle ? tracks.shuffled() : tracks
        guard let first = orderedTracks.first else { return }
        shuffled = shouldShuffle
        setQueue(orderedTracks, start: first, downloadedQueue: true, downloadedShuffle: shouldShuffle)
        shuffled = shouldShuffle
    }

    // MARK: - FM

    private func cancelFmSoundWatchdog() {
        fmSoundWatchdog?.cancel()
        fmSoundWatchdog = nil
        fmWatchdogState.cancel()
    }

    private func relinquishFm() {
        fmActive = false
        exitWeeklyMode(manualSwitch: false, nextTrackID: nil)
        cancelFmSoundWatchdog()
    }

    // MARK: - build30: 频道选择与本周黑胶

    /// Backend liked_at (ms epoch) for the given track when it belongs to the FM pool.
    func fmLikedAtMS(for track: Track?) -> Double? {
        guard let track else { return nil }
        return fmPoolRaw.first(where: {
            $0.spotifyID == track.id || ($0.platform == track.platform && $0.sourceID == track.sourceId)
        })?.likedAt
    }

    /// 选择场景/语种频道：组合 < 5 首拒绝并保持原选择；选中后重新洗牌。
    @discardableResult
    func selectFmChannel(scene: FmScene, lang: FmLang) -> Bool {
        let current = FmChannel(scene: fmScene, lang: fmLang)
        let candidate = FmChannel(scene: scene, lang: lang)
        let changed = candidate != current
        let wasWeekly = weeklyActive
        if !changed && !wasWeekly { return true }
        if !fmPoolRaw.isEmpty {
            let decision = FmChannelPolicy.decide(current: current, candidate: candidate, pool: fmPoolRaw)
            guard decision.accepted else {
                showFmChannelNotice(decision.message ?? "这个组合歌太少")
                return false
            }
        }
        fmScene = candidate.scene
        fmLang = candidate.lang
        FmChannelStore.save(candidate)
        fmChannelNoticeTask?.cancel()
        fmChannelNotice = ""
        if wasWeekly {
            exitWeeklyMode(manualSwitch: true, nextTrackID: nil)
        }
        beginFmRound(avoidingFirstID: nil)
        return true
    }

    private func showFmChannelNotice(_ text: String) {
        fmChannelNotice = text
        fmChannelNoticeTask?.cancel()
        fmChannelNoticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            self?.fmChannelNotice = ""
        }
    }

    /// 按周唱片顺序播放：从第一首没听过的歌（或指定行）开始，不接普通 FM 洗牌。
    func playWeekly(week: String, tracks: [Track], startIndex: Int = 0) {
        guard !tracks.isEmpty else { return }
        let clamped = min(max(0, startIndex), tracks.count - 1)
        let target = tracks[clamped]
        enqueueManualSkipEarlyIfNeeded(switchingFrom: current, to: target.id)
        weeklyActive = true
        weeklyWeek = week
        weeklyCompleted = false
        weeklyTracks = tracks
        fmActive = true
        shuffled = false
        repeatMode = 0
        station = ""
        attemptedFailureIDs.removeAll()
        consecutiveFailures = 0
        fmLastReportedFailureID = nil
        playbackQueue = PlaybackQueue(tracks: tracks, startingAt: target, excluding: unavailableTrackIDs)
        queue = playbackQueue.tracks
        currentIndex = playbackQueue.index
        prepareCurrent()
    }

    func replayWeekly() {
        guard !weeklyTracks.isEmpty else { return }
        playWeekly(week: weeklyWeek, tracks: weeklyTracks, startIndex: 0)
    }

    private func exitWeeklyMode(manualSwitch: Bool, nextTrackID: String?) {
        if manualSwitch {
            enqueueManualSkipEarlyIfNeeded(switchingFrom: current, to: nextTrackID)
        }
        weeklyActive = false
        weeklyWeek = ""
        weeklyCompleted = false
        weeklyTracks = []
    }

    private func finishWeekly() {
        weeklyCompleted = true
        wantsPlayback = false
        clearEngine()
        queue = []
        playbackQueue = PlaybackQueue()
        playbackFailed = false
        playbackMessage = "本周唱片听完了"
        updateLockScreen()
    }

    private func enqueueManualSkipEarlyIfNeeded(switchingFrom track: Track?, to targetID: String? = nil) {
        guard fmActive, let track else { return }
        if let targetID, targetID == track.id { return }
        if weeklyActive && weeklyCompleted { return }
        guard progress.timing.position < 30 else { return }
        enqueueFmEvent(FmPlayEvent(spotifyID: track.id, event: .manualSkipEarly))
    }

    private func enqueueFmEvent(_ event: FmPlayEvent) {
        fmEventQueue.enqueue(event)
        Task { [weak self] in await self?.fmEventQueue.flush() }
    }

    /// 进入 FM tab：已是 FM 且有当前曲时只续播/重试当前曲，绝不重开一轮；
    /// 否则加载池子、洗牌开播（替换正在播的普通队列，同一播放实例）。
    func startFmIfNeeded() async {
        if fmActive, current != nil {
            if playbackFailed { prepareCurrent() } else if !isPlaying { play() }
            return
        }
        // build21: 冷启动时壳层与 FM 页会同时请求开播，加载池子只允许一路。
        guard !fmStartInFlight else { return }
        fmStartInFlight = true
        defer { fmStartInFlight = false }
        if fmPool.isEmpty {
            playbackMessage = "正在加载 FM…"
            playbackFailed = false
            do {
                let pool = try await MusicAPI.fmPool()
                fmPoolRaw = pool
                fmPool = pool.map(\.asTrack)
                fmPoolCount = fmPool.count
                FmPoolCache.save(pool)
            } catch {
                if let cached = FmPoolCache.load(), !cached.isEmpty {
                    // 接口挂了先用上次成功的池子播（只存曲目与源 ID）。
                    fmPoolRaw = cached
                    fmPool = cached.map(\.asTrack)
                    fmPoolCount = fmPool.count
                    Self.logger.error("FM pool load failed, using cached pool tracks=\(cached.count, privacy: .public): \(String(reflecting: error as NSError), privacy: .private)")
                    playbackMessage = "网络暂时不可用，已用上次缓存的 FM 池子"
                    beginFmRound(avoidingFirstID: nil)
                    return
                }
                playbackMessage = "FM 池子暂时加载不了"
                playbackFailed = true
                Self.logger.error("FM pool load failed: \(String(reflecting: error as NSError), privacy: .private)")
                return
            }
            guard !fmPool.isEmpty else {
                playbackMessage = "FM 池子是空的"
                return
            }
        }
        beginFmRound(avoidingFirstID: nil)
    }

    /// build21 冷启动：仅冷启动时自动开播 FM 一次。已有当前曲（用户已经在播
    /// 别的内容）时不打断、不换歌；从后台切回来不重跑（壳层 .task 只跑一次），
    /// 手动点 FM 标签走 FmScreen 的 startFmIfNeeded，不经过这里。
    func startFmFromColdStart() async {
        guard !didColdStartFm else { return }
        didColdStartFm = true
        guard current == nil else { return }
        coldStartAt = .now
        await startFmIfNeeded()
    }

    private func beginFmRound(avoidingFirstID: String?) {
        let recentIDs = FmRecentStore.load()
        let channel = FmChannel(scene: fmScene, lang: fmLang)
        let channelPool: [Track]
        if !fmPoolRaw.isEmpty {
            let filtered = fmPoolRaw.filter { FmChannelFilter.matches($0, channel: channel) }.map(\.asTrack)
            channelPool = filtered.isEmpty ? fmPool : filtered
        } else {
            channelPool = fmPool
        }
        var roundTracks = FmQueue.shuffledPool(
            channelPool,
            excluding: fmDisabledIDs.union(unavailableTrackIDs),
            avoidingFirstID: avoidingFirstID,
            recentIDs: recentIDs)
        fmRound += 1
        Self.logger.info("fm shuffle round=\(self.fmRound, privacy: .public) pool=\(roundTracks.count, privacy: .public) recent=\(recentIDs.count, privacy: .public) moved_to_tail=\(FmQueue.movedRecentToTail, privacy: .public) scene=\(channel.scene.rawValue, privacy: .public) lang=\(channel.lang.rawValue, privacy: .public)")
        if roundTracks.count > 1, let avoidingFirstID,
           roundTracks.first?.id == avoidingFirstID,
           let swapIndex = roundTracks.dropFirst().firstIndex(where: { $0.id != avoidingFirstID }) {
            roundTracks.swapAt(0, swapIndex)
        }
        guard let first = roundTracks.first else {
            playbackMessage = "FM 池子是空的"
            playbackFailed = true
            return
        }
        fmActive = true
        shuffled = false
        repeatMode = 0
        station = ""
        attemptedFailureIDs.removeAll()
        playbackQueue = PlaybackQueue(tracks: roundTracks, startingAt: first, excluding: unavailableTrackIDs)
        queue = playbackQueue.tracks
        currentIndex = playbackQueue.index
        prepareCurrent()
    }

    private func advanceFm() {
        if weeklyActive {
            if weeklyCompleted { return }
            if playbackQueue.advance(repeatsPlaylist: false) != nil {
                queue = playbackQueue.tracks
                currentIndex = playbackQueue.index
                prepareCurrent()
                return
            }
            // 周唱片播完：停在「本周唱片听完了」，不自动接普通 FM。
            finishWeekly()
            return
        }
        if playbackQueue.advance(repeatsPlaylist: false) != nil {
            queue = playbackQueue.tracks
            currentIndex = playbackQueue.index
            prepareCurrent()
            return
        }
        // 本轮播完：整池重洗牌，首曲不与刚播完的相同（与网站一致）。
        beginFmRound(avoidingFirstID: current?.id)
    }

    /// 15 秒没声/没新数据才跳过：从 AVPlayerItem 安装（创建）后起算，解析
    /// 时间不算；loadedTimeRanges 有增长就重置计时，不跳。超时不报 fm/fail
    /// （慢/缓冲不是坏歌，避免好歌被服务器踢出池子）。
    private func armFmSoundWatchdog(selection selected: UUID, track: Track) {
        fmSoundWatchdog?.cancel()
        guard fmActive else { fmWatchdogState.cancel(); return }
        fmWatchdogState.arm(selected)
        let item = engine?.currentItem
        let initialLoaded = FmPlaybackPolicy.loadedSeconds(from: item?.loadedTimeRanges ?? [])
        fmSoundWatchdog = Task { [weak self] in
            var tracker = FmWatchdogTracker(now: .now, loadedSeconds: initialLoaded)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self, self.selection == selected,
                      self.fmActive, self.current?.id == track.id,
                      !self.startedPlaying, let item, self.engine?.currentItem === item else { return }
                let now = ContinuousClock.now
                let loaded = FmPlaybackPolicy.loadedSeconds(from: item.loadedTimeRanges)
                tracker.recordLoaded(loaded, at: now)
                if tracker.isExpired(at: now) {
                    self.fmWatchdogState.consume(selected)
                    Self.logger.error("FM watchdog: 15s no sound/data, skipping track=\(track.id, privacy: .private)")
                    self.playbackMessage = "15 秒没出声，已跳过"
                    self.advanceFm()
                    return
                }
            }
        }
    }

    private func reportFmFailure(_ track: Track, reason: String) {
        guard fmLastReportedFailureID != track.id else { return }
        fmLastReportedFailureID = track.id
        let spotifyID = track.id
        Task { [weak self] in
            let enabled = await MusicAPI.reportFmFailure(spotifyID: spotifyID, reason: reason)
            guard let self, enabled == false else { return }
            self.fmDisabledIDs.insert(spotifyID)
        }
    }

    /// FM 预取后 2 首：保持解析就绪，切歌即可出声。
    private func prefetchFmTracks() {
        guard fmActive else { return }
        for offset in 1...2 {
            let candidateIndex = currentIndex + offset
            guard playbackQueue.tracks.indices.contains(candidateIndex) else { continue }
            let track = playbackQueue.tracks[candidateIndex]
            guard track.canPlay, !isUnavailable(track) else { continue }
            let key = Self.cacheKey(track: track)
            if let cached = fmPrefetched[key], cached.time.duration(to: .now) < FmPlaybackPolicy.prefetchTTL, !shouldDiscardFmPrefetchedPlayback(cached.playback) { continue }
            if let cached = prefetched, cached.key == key { continue }
            guard !fmPrefetchInFlight.contains(key) else { continue }
            fmPrefetchInFlight.insert(key)
            Task { [weak self] in
                guard let self else { return }
                // build38: 预取在后台跑，8 秒预算会把大量需要 8–20 秒冷解析的上游
                // 任务全部取消，导致切歌时完全没有预取可用。放宽到 30 秒并带
                // forFm（x-mhub-client: fm + 完整标题歌手参数）。
                let prepared = try? await PlaybackResolver.prepare(
                    track: track, quality: .high, createTimeoutInterval: FmPlaybackPolicy.prefetchCreateTimeoutInterval,
                    statusTimeoutInterval: 15, readyDeadlineSeconds: FmPlaybackPolicy.prefetchReadyDeadlineSeconds,
                    ephemeralSelection: PrefetchRecovery.prefetchUsesEphemeral(track: track), net: self.networkHint, forFm: true)
                self.fmPrefetchInFlight.remove(key)
                guard let prepared, self.fmActive else { return }
                self.fmPrefetched[key] = (prepared, .now)
                self.primeItem(prepared, key: key)
            }
        }
    }

    private func prepareCurrent(resumePlayback: Bool = true) {
        guard queue.indices.contains(currentIndex) else { return }
        let track = queue[currentIndex]
        guard track.canPlay, !isUnavailable(track) else {
            pause()
            markUnavailable(track)
            return
        }
        preparation?.cancel()
        prefetchTask?.cancel()
        prefetchTrackID = nil
        lyricRequest?.cancel()
        artworkRequest?.cancel()
        selection = UUID()
        let selected = selection
        selectedAt = .now
        loggedStart = false
        // 本次选曲的出声状态从零起算：上一首播过不能让本首的看门狗失效
        // （解析超过 5 秒或暂态失败时仍须按时跳歌并上报）。
        startedPlaying = false
        networkPlaybackRetries = 0
        staleAudioRetried = false
        activePlaybackTaskID = ""
        clearEngine()
        current = track
        // FM 最近播放记忆：一首歌开始播就记（去重后放最前），不等播完。
        if fmActive { FmRecentStore.record(track.id) }
        playbackMessage = "正在准备音频…"
        playbackFailed = false
        wantsPlayback = resumePlayback
        lyrics.resetForTrack()
        progress.update(position: 0, duration: 0)
        lockScreenArtwork = nil
        updateLockScreen()
        loadLyrics(track, selection: selected)
        artworkRequest = Task { [weak self] in await self?.loadLockScreenArtwork(for: track, selection: selected) }
        if let local = DownloadStore.localURL(for: track) {
            installPlayer(source: local)
        } else {
            resolveAudio(for: track, selection: selected)
        }
        prefetchNextTrack()
        prefetchFmTracks()
    }

    /// One request for the matched row, exactly like the website. No second
    /// platform, no re-search, no other version of the song.
    /// `forceEphemeral` (build20): 死掉的数字预取任务不复用，直接以 tmp--
    /// 选源新建一个 D1-free 任务（prefetch 任务死于额度 503 时走这里）。
    private func resolveAudio(for track: Track, selection selected: UUID, forceEphemeral: Bool = false, ignorePrefetchCache: Bool = false) {
        let key = Self.cacheKey(track: track)
        preparation = Task { [weak self] in
            guard let self else { return }
            let switchHint = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self, self.selection == selected,
                      self.playbackMessage == "正在准备音频…" else { return }
                self.playbackMessage = "正在换音源…"
            }
            defer { switchHint.cancel() }
            // build22: 高于 320k 的预取在流量封顶下不复用，直接重新解析。
            if let cached = self.fmPrefetched[key], self.shouldDiscardFmPrefetchedPlayback(cached.playback) {
                self.fmPrefetched.removeValue(forKey: key)
                self.primedItems.removeValue(forKey: key)
            }
            if let cached = prefetched, self.shouldDiscardPrefetchedPlayback(cached.playback) {
                prefetched = nil
                self.primedItems.removeValue(forKey: cached.key)
            }
            if ignorePrefetchCache {
                self.fmPrefetched.removeValue(forKey: key)
                self.primedItems.removeValue(forKey: key)
                if self.prefetched?.key == key { self.prefetched = nil }
            }
            Self.logger.info("\(CellularQualityPolicy.logLine(requested: self.fmActive ? PlaybackQuality.high : self.qualityTier, expensive: self.expensiveNetwork, pref: self.cellularQualityPreference), privacy: .public)")
            do {
                let prepared: PreparedPlayback
                if self.fmActive, forceEphemeral {
                    do {
                        prepared = try await PlaybackResolver.prepare(
                            track: track, quality: .high, createTimeoutInterval: FmPlaybackPolicy.foregroundCreateTimeoutInterval,
                            statusTimeoutInterval: 10, readyDeadlineSeconds: FmPlaybackPolicy.foregroundReadyDeadlineSeconds,
                            ephemeralSelection: true, net: self.networkHint, forFm: true)
                    } catch {
                        Self.logger.error("FM worker resolve failed, direct op.wiki fallback: \(String(reflecting: error as NSError), privacy: .private)")
                        prepared = try await PlaybackResolver.prepareDirectOpWiki(track: track, net: self.networkHint)
                    }
                } else if self.fmActive, !forceEphemeral, let cached = self.fmPrefetched.removeValue(forKey: key),
                   cached.time.duration(to: .now) < FmPlaybackPolicy.prefetchTTL {
                    prepared = cached.playback
                } else if let cached = prefetched, !forceEphemeral, cached.key == key, cached.time.duration(to: .now) < FmPlaybackPolicy.prefetchTTL {
                    prefetched = nil
                    prepared = cached.playback
                } else if self.fmActive {
                    // FM 主源窗口在服务端需 5 秒，冷解析本身常需 6–15 秒；
                    // 8 秒超时会让一半慢歌白白走第二遍直连兜底。放宽到 15/20 秒。
                    do {
                        prepared = try await PlaybackResolver.prepare(
                            track: track, quality: .high, createTimeoutInterval: FmPlaybackPolicy.foregroundCreateTimeoutInterval,
                            statusTimeoutInterval: 10, readyDeadlineSeconds: FmPlaybackPolicy.foregroundReadyDeadlineSeconds, net: self.networkHint, forFm: true)
                    } catch {
                        Self.logger.error("FM worker resolve failed, direct op.wiki fallback: \(String(reflecting: error as NSError), privacy: .private)")
                        prepared = try await PlaybackResolver.prepareDirectOpWiki(track: track, net: self.networkHint)
                    }
                } else {
                    prepared = try await Self.prepareWithBoundedRetries(track, ephemeralSelection: forceEphemeral, preferredTier: self.effectiveQuality(self.qualityTier), net: self.networkHint)
                }
                guard !Task.isCancelled, self.selection == selected else { return }
                self.activePlaybackTaskID = prepared.task.id
                Self.logger.info("playback queue stage=install task=\(prepared.task.id, privacy: .private) state=\(prepared.task.status, privacy: .public)")
                self.install(prepared)
            } catch {
                guard !Task.isCancelled, self.selection == selected else { return }
                let nsError = error as NSError
                Self.logger.error("Playback preparation failed stage=prepare domain=\(nsError.domain, privacy: .public) code=\(nsError.code, privacy: .public)")
                if self.fmActive, let current = self.current,
                   FmPlaybackPolicy.shouldReportResolveFailure(error) {
                    // 只有解析报错/HTTP 4xx/5xx 才上报；超时/连不上不算坏歌。
                    let status = nsError.userInfo["HTTPStatusCode"] as? Int
                    let reason: String
                    if let status, (400...599).contains(status) { reason = "http_\(status)" } else { reason = "resolve_failed" }
                    self.reportFmFailure(current, reason: reason)
                }
                self.reportPlaybackFailure(error)
            }
        }
    }

    private static func prepareWithBoundedRetries(_ track: Track, ephemeralSelection: Bool = false, preferredTier: PlaybackQuality, net: String? = nil) async throws -> PreparedPlayback {
        let preferred = preferredTier
        // 无损优先：3 秒内起播不了（或直接失败）就降到高品，不拖慢起播。
        if preferred == .lossless || preferred == .hires {
            do {
                return try await PlaybackResolver.prepare(
                    track: track, quality: preferred, createTimeoutInterval: 3, statusTimeoutInterval: 4, readyDeadlineSeconds: 3, overallDeadlineSeconds: 3, ephemeralSelection: ephemeralSelection, net: net)
            } catch {
                if Task.isCancelled { throw CancellationError() }
                if (error as? PlaybackError)?.isUnplayable == true { throw error }
                Self.logger.error("lossless start too slow or failed, falling back to high: \(String(reflecting: error as NSError), privacy: .private)")
            }
        }
        let firstTier: PlaybackQuality = (preferred == .lossless || preferred == .hires) ? .high : preferred
        var lastError: Error = PlaybackError.unavailable("无法播放当前歌曲")
        for attempt in 0..<2 {
            do { return try await PlaybackResolver.prepare(track: track, quality: firstTier, ephemeralSelection: ephemeralSelection, net: net) }
            catch {
                lastError = error
                if Task.isCancelled { throw CancellationError() }
                if (error as? PlaybackError)?.isUnplayable == true { break }
                if attempt == 0 { try await Task.sleep(for: .milliseconds(350)) }
            }
        }
        if (lastError as? PlaybackError)?.isUnplayable == true { throw lastError }
        throw PlaybackError.unavailable("无法播放当前歌曲")
    }

    private func install(_ prepared: PreparedPlayback) {
        // One URL only: the audio_url the backend returned for this task.
        // No probing request, no conversion, no alternate representation.
        let requestedTier = prepared.task.quality.flatMap(PlaybackQuality.init(rawValue:)) ?? effectiveQuality(qualityTier)
        currentQualityLabel = PlaybackQualityBadge.label(
            format: prepared.task.format, bitrate: prepared.task.bitrate, tier: requestedTier)
        // build21: 预取时已提前建好并加载的 item 直接换上，切歌只换 item；
        // 预取超过 10 分钟的老 item（签名 URL 可能已过期）丢弃不用。
        if let current, let primed = primedItems.removeValue(forKey: Self.cacheKey(track: current)),
           primed.time.duration(to: .now) < FmPlaybackPolicy.prefetchTTL {
            installPlayer(item: primed.item)
            return
        }
        installPlayer(source: prepared.audioURL)
    }

    private func installPlayer(source: URL) {
        let item = AVPlayerItem(url: source)
        item.preferredForwardBufferDuration = FmPlaybackPolicy.preferredForwardBufferDuration
        installPlayer(item: item)
    }

    private func installPlayer(item: AVPlayerItem) {
        let engine = AVPlayer(playerItem: item)
        engine.automaticallyWaitsToMinimizeStalling = FmPlaybackPolicy.automaticallyWaitsToMinimizeStalling
        self.engine = engine
        currentBitDepth = nil
        currentSampleRate = nil
        // Read the encoded source format, never the device/output mixer format.
        Task { [weak self, weak item] in
            guard let item,
                  let tracks = try? await item.asset.loadTracks(withMediaType: .audio),
                  let track = tracks.first,
                  let descriptions = try? await track.load(.formatDescriptions) else { return }
            guard let self, self.engine?.currentItem === item else { return }
            if let description = descriptions.first,
               let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
                self.currentBitDepth = format.mBitsPerChannel > 0 ? Int(format.mBitsPerChannel) : nil
                self.currentSampleRate = format.mSampleRate > 0 ? format.mSampleRate : nil
            }
        }
        // 看门狗从 AVPlayerItem 创建/安装后才开始计时（解析时间不算）。
        if fmActive, wantsPlayback, let current {
            armFmSoundWatchdog(selection: selection, track: current)
        }
        engine.volume = volume
        startedPlaying = false
        completenessVerified = false
        loadedItemDuration = 0

                Self.logger.info("playback queue stage=item-created url_host=\((item.asset as? AVURLAsset)?.url.host() ?? "-", privacy: .public) url_path=\((item.asset as? AVURLAsset)?.url.path() ?? "-", privacy: .public)")
        itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, self.engine?.currentItem === item else { return }
                Self.logger.info("playback queue stage=item-status status=\(item.status.rawValue, privacy: .public) error_domain=\(item.error.map { ($0 as NSError).domain } ?? "", privacy: .public) error_code=\(item.error.map { ($0 as NSError).code } ?? 0, privacy: .public)")
                if item.status == .failed {
                    self.handleItemFailure(item, error: item.error)
                } else if item.status == .readyToPlay {
                    self.applyAudioEffectToCurrentItem()
                    self.loadItemDuration(item)
                    self.verifyAudioIsComplete(item)
                }
            }
        }
        rateObservation = engine.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] engine, _ in
            Task { @MainActor in
                guard let self, self.engine === engine else { return }
                let playing = engine.timeControlStatus == .playing
                Self.logger.info("playback queue stage=time-control status=\(engine.timeControlStatus.rawValue, privacy: .public) reason=\(String(describing: engine.reasonForWaitingToPlay), privacy: .public)")
                if playing {
                    self.cancelFmSoundWatchdog()
                    self.fmDowngradeState.clear()
                    // build21 日志口径修正（真机验收 09:07）：launch-to-first-audio
                    // 不再在这里打——timeControlStatus=.playing 时 item 可能尚未
                    // 就绪（真机写 3.79s、实际约 9s 出声）。改为 observeTime 里
                    // 首次播放进度 >0 时再打（见下方 loggedStart 处），只动日志。
                    if !self.startedPlaying {
                        self.consecutiveFailures = 0
                        self.attemptedFailureIDs.removeAll()
                        self.prefetchNextTrack()
                        self.prefetchFmTracks()
                    }
                    self.startedPlaying = true
                    self.startupTimeout?.cancel()
                    if !self.playbackMessage.isEmpty { self.playbackMessage = "" }
                }
                if self.isPlaying != playing { self.isPlaying = playing }
                self.updateLockScreen()
            }
        }
        let notifications = NotificationCenter.default
        itemNotifications = [
            notifications.addObserver(forName: .AVPlayerItemNewErrorLogEntry, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.engine?.currentItem === item else { return }
                    if let event = item.errorLog()?.events.last {
                        Self.logger.error("playback queue stage=item-error-log domain=\(event.errorDomain, privacy: .public) status=\(event.errorStatusCode, privacy: .public)")
                    }
                }
            },
            notifications.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] notification in
                let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                Task { @MainActor in
                    self?.handleItemFailure(item, error: error)
                }
            },
            notifications.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.engine?.currentItem === item else { return }
                    await self.ended()
                }
            }
        ]
        observeTime(on: engine)
        if let position = pendingRebuildPosition {
            pendingRebuildPosition = nil
            engine.seek(to: CMTime(seconds: position, preferredTimescale: 600))
            progress.update(position: position, duration: progress.timing.duration)
            lyrics.follow(position: position)
        }
        if wantsPlayback {
            play()
        } else {
            playbackMessage = ""
        }
        // 30 秒起播截止也遵守加载进度保护：loadedTimeRanges 每次增长都重置，
        // 持续进来的慢流不会被硬截止杀掉。
        startupTimeout = Task { [weak self, weak item] in
            let initialLoaded = FmPlaybackPolicy.loadedSeconds(from: item?.loadedTimeRanges ?? [])
            var tracker = FmWatchdogTracker(now: .now, loadedSeconds: initialLoaded,
                                            timeout: FmPlaybackPolicy.startupTimeoutDuration)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self, let item, self.engine?.currentItem === item,
                      self.wantsPlayback, !self.startedPlaying else { return }
                let now = ContinuousClock.now
                let loaded = FmPlaybackPolicy.loadedSeconds(from: item.loadedTimeRanges)
                tracker.recordLoaded(loaded, at: now)
                guard tracker.isExpired(at: now) else { continue }
                Self.logger.error("playback queue stage=startup-deadline seconds=30")
                self.handleItemFailure(item, error: PlaybackError.unavailable("读取音频超时。"))
                return
            }
        }
    }

    /// 异步加载 item 时长（禁止在主线程同步读 .duration）。
    private func loadItemDuration(_ item: AVPlayerItem) {
        Task { [weak self, weak item] in
            guard let item,
                  let loaded = try? await item.asset.load(.duration),
                  loaded.isValid, loaded.seconds.isFinite, loaded.seconds > 0 else { return }
            await MainActor.run {
                guard let self, self.engine?.currentItem === item else { return }
                self.loadedItemDuration = loaded.seconds
                self.verifyAudioIsComplete(item)
            }
        }
    }

    /// Rejects a trial clip only when both lengths are known: the item must
    /// expose a finite duration and the song must carry one. Anything unknown
    /// is played, so a missing metadata field never blocks a complete song.
    private func verifyAudioIsComplete(_ item: AVPlayerItem) {
        guard !completenessVerified, engine?.currentItem === item, let track = current else { return }
        let expected = track.duration
        guard let expected, expected.isFinite, expected > 0 else {
            completenessVerified = true
            return
        }
        let actual = loadedItemDuration
        guard actual.isFinite, actual > 0 else { return }   // async load pending
        completenessVerified = true
        guard AudioCompleteness.isClearlyShorter(actual: actual, expected: expected) else { return }
        Self.logger.error("Preview-only audio selected_id=\(track.playbackSelectionID, privacy: .private) actual=\(actual) expected=\(expected)")
        showNotice("这首只有试听片段，已跳过")
        reportPlaybackFailure(PlaybackError.incomplete("这首只有试听片段，已跳过"), skipToNext: true)
    }

    /// A failed AVPlayer item is reported as-is: the website stops on a
    /// failed task and skips the song instead of retrying with converted
    /// bytes or a different source.
    private func handleItemFailure(_ item: AVPlayerItem, error: Error?) {
        guard engine?.currentItem === item else { return }
        let failure = item.error ?? error ?? engine?.error ?? URLError(.cannotDecodeContentData)
        let errorCode = (failure as NSError).code
        Self.logger.error("AVPlayerItem failed selected_id=\((self.current?.playbackSelectionID ?? ""), privacy: .private) taskID=\(self.activePlaybackTaskID, privacy: .private) domain=\((failure as NSError).domain, privacy: .public) code=\(errorCode)")
        clearEngine()
        // build38: 旧任务 rev 链接过期（HTTP 409 音频版本已更新 / 404 任务不存在）
        // 先丢掉本地预取与已建 item 重解析一次，不上报 fm/fail、不直接跳歌。
        if fmActive, let current, current.canPlay, !staleAudioRetried {
            let logStatus = item.errorLog()?.events.last.map { Int($0.errorStatusCode) }
            let status = FmPlaybackPolicy.isStaleTaskAudioStatus(logStatus)
                ? logStatus
                : FmPlaybackPolicy.httpStatusCode(from: failure)
            if FmPlaybackPolicy.isStaleTaskAudioStatus(status) {
                staleAudioRetried = true
                Self.logger.info("FM stale audio URL (http \(status ?? -1)) discarded cached prefetch, re-resolving fresh")
                playbackMessage = "音源已刷新，正在重新加载…"
                resolveAudio(for: current, selection: selection, forceEphemeral: true, ignorePrefetchCache: true)
                return
            }
        }
        let startupTimedOut = (failure as? PlaybackError)?.localizedDescription.contains("超时") == true
        if (PlaybackFailure.isNetwork(failure) || startupTimedOut), networkPlaybackRetries == 0,
           let current, current.canPlay {
            networkPlaybackRetries += 1
            playbackMessage = "网络连接不稳定，正在重试…"
            // build20: 数字任务死于服务端额度（-1008/503）时立刻丢弃预取缓存，
            // 直接以 tmp-- 选源新建任务，不先把死任务再试一遍。
            let forceEphemeral = PrefetchRecovery.shouldRecreateEphemeral(error: failure, track: current)
            if forceEphemeral {
                Self.logger.error("discarding dead numeric playback task, recreating ephemeral track=\(current.id, privacy: .private)")
                let key = Self.cacheKey(track: current)
                fmPrefetched.removeValue(forKey: key)
                if prefetched?.key == key { prefetched = nil }
                prefetchTrackID = nil
            }
            resolveAudio(for: current, selection: selection, forceEphemeral: forceEphemeral)
            return
        }
        if fmActive, let current, FmPlaybackPolicy.shouldReportItemFailure(failure) {
            reportFmFailure(current, reason: "audio_error")
        }
        reportPlaybackFailure(failure, skipToNext: true)
    }

    private func clearEngine() {
        currentBitDepth = nil
        currentSampleRate = nil
        startupTimeout?.cancel()
        startupTimeout = nil
        itemStatusObservation = nil
        rateObservation = nil
        for notification in itemNotifications { NotificationCenter.default.removeObserver(notification) }
        itemNotifications.removeAll()
        if let tick { engine?.removeTimeObserver(tick) }
        tick = nil
        engine?.pause()
        engine = nil
        if isPlaying { isPlaying = false }
    }

    private func reportPlaybackFailure(_ error: Error, skipToNext: Bool = false) {
        let playbackError = error as? PlaybackError
        // A backend refusal and a proven trial clip both step over the song;
        // only a transient error stays on screen waiting for a user retry.
        let definitive = playbackError?.isUnplayable == true || playbackError?.isIncompletePreview == true
        playbackFailed = true
        wantsPlayback = false
        if playbackError?.isIncompletePreview == true {
            playbackMessage = playbackError?.errorDescription ?? "这首只有试听片段，已跳过"
        } else if playbackError?.isUnplayable == true {
            playbackMessage = "此歌曲暂不可用"
        } else if let urlError = error as? URLError, [.notConnectedToInternet, .networkConnectionLost, .timedOut].contains(urlError.code) {
            playbackMessage = "无法播放当前歌曲"
        } else {
            playbackMessage = "无法播放当前歌曲"
        }
        Self.logger.error("Playback failed: \(String(reflecting: error as NSError), privacy: .private)")
        // 慢/缓冲/超时不在这里上报 fm/fail；真失败已在解析失败或
        // audio error 分支按 FmPlaybackPolicy 上报。
        updateLockScreen()
        if definitive {
            if let current {
                unavailableTrackIDs.insert(current.id)
                playbackQueue.markUnavailable(current)
                queue = playbackQueue.tracks
            }
        }
        else if !skipToNext { wantsPlayback = false; return }
        guard !queue.isEmpty else { wantsPlayback = false; return }
        if let current { attemptedFailureIDs.insert(current.id) }
        consecutiveFailures += 1
        wantsPlayback = true
        // Explicit unavailable tasks and mid-play AVPlayer failures advance;
        // transient preparation errors stay visible and require a user retry.
        let selected = selection
        let failureCount = consecutiveFailures
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.continueAfterFailure(selected: selected, failureCount: failureCount)
        }
    }

    /// 失败后延迟跳歌的续段（单测直接注入同一分支）：只有正常播完最后一首才算
    /// 周唱片听完；失败导致无歌可跳时停住并提示，不 finishWeekly、不接普通 FM。
    func continueAfterFailure(selected: UUID, failureCount: Int) {
        guard self.selection == selected, self.consecutiveFailures == failureCount else { return }
        guard playbackQueue.advanceAfterFailure(attemptedIDs: attemptedFailureIDs) != nil else {
            if fmActive {
                if weeklyActive { stopWeeklyAfterFailure() }
                else { beginFmRound(avoidingFirstID: current?.id) }
                return
            }
            wantsPlayback = false
            playbackMessage = "无法播放当前歌曲"
            return
        }
        currentIndex = playbackQueue.index
        queue = playbackQueue.tracks
        prepareCurrent()
    }

    /// 周唱片失败后无下一首可跳：保持未听完状态，停播并提示暂时放不了。
    private func stopWeeklyAfterFailure() {
        let failedCount = max(1, weeklyTracks.filter { attemptedFailureIDs.contains($0.id) }.count)
        wantsPlayback = false
        clearEngine()
        queue = []
        playbackQueue = PlaybackQueue()
        playbackFailed = true
        playbackMessage = "\(failedCount) 首暂时放不了"
        updateLockScreen()
    }

    private func observeTime(on engine: AVPlayer) {
        tick = engine.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self, weak engine] time in
            Task { @MainActor in
                guard let self, let engine, self.engine === engine else { return }
                let duration = self.loadedItemDuration > 0 ? self.loadedItemDuration : self.progress.timing.duration
                let position = time.seconds.isFinite ? max(time.seconds, 0) : 0
                if position > 0, !self.loggedStart {
                    self.cancelFmSoundWatchdog()
                    self.loggedStart = true
                    let elapsed = self.selectedAt.duration(to: .now)
                    Self.logger.info("Selection to first playback progress: \(String(describing: elapsed), privacy: .public)")
                    if let coldStartAt = self.coldStartAt {
                        // 首次播放进度 >0 = 真正出声后才打冷启动耗时（口径修正）。
                        self.coldStartAt = nil
                        let coldElapsed = coldStartAt.duration(to: .now)
                        Self.logger.info("launch-to-first-audio elapsed=\(String(describing: coldElapsed), privacy: .public)")
                    }
                    if self.fmActive, let track = self.current,
                       self.fmEventStarted.shouldSendStarted(selection: self.selection, position: position) {
                        self.enqueueFmEvent(FmPlayEvent(spotifyID: track.id, event: .started))
                    }
                }
                self.progress.update(position: position, duration: duration.isFinite ? max(duration, 0) : 0)
                self.lyrics.follow(position: position)
                if let item = engine.currentItem { self.verifyAudioIsComplete(item) }
            }
        }
    }

    private func startEngine() {
        // 会话已在启动时后台配置过；这里只 play，绝不在主线程同步碰 AVAudioSession。
        engine?.play()
    }

    func play() {
        if playbackFailed { prepareCurrent(); return }
        wantsPlayback = true
        // 首次出声前暂停后恢复：看门狗已在 pause 取消，按这次恢复重新计时；
        // 已出声过的歌曲恢复不布防，主动暂停期间也不计失败。
        if fmActive, let current,
           fmWatchdogState.shouldRearmOnPlay(selection: selection, startedPlaying: startedPlaying) {
            armFmSoundWatchdog(selection: selection, track: current)
        }
        guard engine != nil else { return }
        if audioSessionActive {
            startEngine()
        } else {
            activateAudioSessionAndPlay()
        }
    }
    func pause() {
        wantsPlayback = false
        interruptionPolicy.userPaused()
        cancelFmSoundWatchdog()  // 用户主动暂停不算“没出声失败”，不跳歌
        engine?.pause()
        if isPlaying { isPlaying = false }
        updateLockScreen()
    }
    func toggle() { isPlaying ? pause() : play() }
    func seek(to seconds: Double) {
        guard let engine, seconds.isFinite else { return }
        engine.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        progress.update(position: seconds, duration: progress.timing.duration)
        lyrics.follow(position: seconds)
        updateLockScreen()
    }

    /// Smooth playback position for CADisplayLink-driven karaoke lyrics.
    func currentPlaybackSeconds() -> Double {
        let fallback = max(0, progress.timing.position)
        if let seconds = engine?.currentTime().seconds, seconds.isFinite {
            let smooth = max(0, seconds)
            // Just after a seek AVPlayer can still report the old time for a
            // few frames; use the committed seek position until it catches up.
            return abs(smooth - fallback) > 1 ? fallback : smooth
        }
        return fallback
    }
    func next() async {
        guard !queue.isEmpty else { return }
        if fmActive {
            if weeklyActive && weeklyCompleted { return }
            enqueueManualSkipEarlyIfNeeded(switchingFrom: current)
            advanceFm()
            return
        }
        if downloadedPlaybackMode.usesFixedShuffleRound {
            let next = currentIndex + 1 < queue.count
                ? playbackQueue.advanceInFixedShuffleRound()
                : (repeatMode == 1 ? playbackQueue.advanceIntoNewShuffleRound() : nil)
            guard next != nil else { pause(); return }
        } else if downloadedPlaybackMode.isActive && !shuffled {
            guard playbackQueue.advance(repeatsPlaylist: repeatMode == 1) != nil else { pause(); return }
        } else if shuffled {
            guard let randomIndex = playbackQueue.tracks.indices.filter({ playbackQueue.tracks[$0].canPlay }).randomElement(),
                  playbackQueue.advance(shuffledIndex: randomIndex) != nil else { pause(); return }
        } else {
            if playbackQueue.advance(repeatsPlaylist: repeatMode == 1) == nil {
                let selected = selection
                await appendContinuation(selection: selected)
                guard selection == selected else { return }
                guard playbackQueue.advance() != nil else { pause(); return }
            }
        }
        queue = playbackQueue.tracks
        currentIndex = playbackQueue.index
        prepareCurrent()
    }
    func previous(prepare: Bool = true) async {
        _ = stepBackward(prepare: prepare)
    }

    /// 上一首：>3 秒先回到本首开头；否则退到队列上一首。
    /// 返回是否真的切到了另一首（restart / 无队列时为 false）。
    /// `prepare` 仅测试用 false，避免单测触发真实解析与网络。
    @discardableResult
    func stepBackward(prepare: Bool = true) -> Bool {
        if progress.timing.position > 3 { seek(to: 0); return false }
        guard !queue.isEmpty else { return false }
        guard playbackQueue.retreat() != nil else { pause(); return false }
        // 前 30 秒内按上一首也是手动切歌：和 next/选歌一致上报 manual_skip_early。
        if fmActive {
            enqueueManualSkipEarlyIfNeeded(switchingFrom: current)
        }
        queue = playbackQueue.tracks
        currentIndex = playbackQueue.index
        if prepare { prepareCurrent() }
        return true
    }

    #if DEBUG
    /// 单测注入 FM 播放状态：不触发解析/播放，只验证切歌与事件上报。
    func seedFmStateForTesting(tracks: [Track], currentIndex: Int, position: Double) {
        precondition(tracks.indices.contains(currentIndex))
        queue = tracks
        playbackQueue = PlaybackQueue(tracks: tracks, startingAt: tracks[currentIndex], excluding: [])
        self.currentIndex = playbackQueue.index
        current = tracks[currentIndex]
        fmActive = true
        weeklyCompleted = false
        progress.update(position: position, duration: 200)
    }

    /// 单测注入周唱片最后一首状态：不触发真实解析。
    func seedWeeklyStateForTesting(tracks: [Track], currentIndex: Int, week: String) {
        precondition(tracks.indices.contains(currentIndex))
        queue = tracks
        playbackQueue = PlaybackQueue(tracks: tracks, startingAt: tracks[currentIndex], excluding: [])
        self.currentIndex = playbackQueue.index
        current = tracks[currentIndex]
        fmActive = true
        weeklyActive = true
        weeklyWeek = week
        weeklyCompleted = false
        weeklyTracks = tracks
        attemptedFailureIDs.removeAll()
        consecutiveFailures = 0
        wantsPlayback = true
        playbackFailed = false
        playbackMessage = ""
        progress.update(position: 10, duration: 200)
    }

    /// 模拟最后一首解析失败后无歌可跳的真实续段分支。
    func simulateWeeklyPlaybackExhaustedFailureForTesting() {
        if let current { attemptedFailureIDs.insert(current.id) }
        consecutiveFailures += 1
        continueAfterFailure(selected: selection, failureCount: consecutiveFailures)
    }
    #endif

    /// First-track swipe down: restart the current song instead of wrapping
    /// around to the last queue item.
    func restartCurrent() {
        seek(to: 0)
        if !isPlaying { play() }
    }

    private func appendContinuation(selection selected: UUID) async {
        guard let current else { return }
        let request = ContinueRequest(
            platform: current.platform,
            seedId: current.id,
            seedIds: Array(queue.suffix(4).map(\.id)),
            station: station.isEmpty ? nil : station,
            exclude: queue.map(\.id)
        )
        guard let response: ContinueResponse = try? await MusicAPI.post("recommendations/continue", body: request),
              selection == selected else { return }
        station = response.station ?? station
        playbackQueue.append(response.tracks, excluding: unavailableTrackIDs)
        queue = playbackQueue.tracks
        currentIndex = playbackQueue.index
    }
    func move(from source: IndexSet, to destination: Int) {
        playbackQueue.move(from: source, to: destination)
        queue = playbackQueue.tracks
        currentIndex = playbackQueue.index
    }

    private func ended() async {
        if fmActive {
            if let current, !(weeklyActive && weeklyCompleted) {
                enqueueFmEvent(FmPlayEvent(spotifyID: current.id, event: .completed))
            }
            advanceFm()
            return
        }
        if repeatMode == 2 { seek(to: 0); play() }
        else if currentIndex + 1 < queue.count || repeatMode == 1 { await next() }
        else { pause() }
    }

    private func loadLyrics(_ track: Track, selection selected: UUID) {
        let source = track.sourceId ?? track.playbackSelectionID
        guard var url = URLComponents(url: MusicAPI.base.appending(path: "lyrics"), resolvingAgainstBaseURL: false) else { return }
        url.queryItems = [.init(name: "platform", value: track.platform), .init(name: "track_id", value: source),
                          .init(name: "title", value: track.song), .init(name: "artist", value: track.singer)]
        lyricRequest = Task { [weak self] in
            guard let endpoint = url.url,
                  let (data, _) = try? await URLSession.shared.data(from: endpoint),
                  let decoded = try? JSONDecoder().decode(Lyrics.self, from: data), decoded.available,
                  let self, self.selection == selected else { return }
            let timedLines = decoded.timedLines
            self.lyrics.lines = timedLines
            self.lyrics.translations = CodaLyricTranslation.translations(original: timedLines, raw: decoded.translation)
            self.lyrics.text = decoded.plain.flatMap { $0.isEmpty ? nil : $0 } ?? decoded.translation ?? ""
            let starts = timedLines.prefix(3).map { String(format: "%.2f", $0.start) }.joined(separator: ",")
            Self.logger.debug("Lyrics loaded timedLines=\(decoded.timedLines.count, privacy: .public) starts=\(starts, privacy: .public)")
            self.lyrics.follow(position: self.progress.timing.position)
        }
    }

    private func prefetchNextTrack() {
        guard downloadedPlaybackMode.shouldPrefetchNextTrack(fmActive: fmActive, shuffled: shuffled, repeatMode: repeatMode) else { return }
        var previewQueue = playbackQueue
        guard let next = previewQueue.advance(repeatsPlaylist: repeatMode == 1),
              next.id != current?.id, !isUnavailable(next) else { return }
        guard prefetchTrackID != next.id else { return }
        let key = Self.cacheKey(track: next)
        if let cached = prefetched, cached.key == key, cached.time.duration(to: .now) < FmPlaybackPolicy.prefetchTTL, !shouldDiscardPrefetchedPlayback(cached.playback) { return }
        prefetchTask?.cancel()
        prefetchTrackID = next.id
        prefetchTask = Task { [weak self] in
            guard let self else { return }
            guard let prepared = try? await PlaybackResolver.prepare(
                    track: next, quality: effectiveQuality(qualityTier),
                    ephemeralSelection: PrefetchRecovery.prefetchUsesEphemeral(track: next), net: self.networkHint),
                  !Task.isCancelled else { return }
            self.prefetched = (key, prepared, .now)
            self.primeItem(prepared, key: key)
        }
    }

    /// build21: 预取到播放地址后立刻提前建 AVPlayerItem 并在后台加载轨道、
    /// 挂当前音效——下一首切歌时只换 item（install 里优先取 primedItems），
    /// 不等到用户点下一首才建 item（YouTube 等慢源最受益）。
    private func primeItem(_ prepared: PreparedPlayback, key: String) {
        if let existing = primedItems[key], existing.time.duration(to: .now) < FmPlaybackPolicy.prefetchTTL { return }
        let item = AVPlayerItem(url: prepared.audioURL)
        item.preferredForwardBufferDuration = FmPlaybackPolicy.preferredForwardBufferDuration
        primedItems[key] = (item, .now)
        Task { [weak item] in
            guard let item else { return }
            _ = try? await item.asset.load(.tracks)
            await MainActor.run {
                guard item.asset.tracks(withMediaType: .audio).first != nil else { return }
                AudioEffectTapFactory.apply(params: AudioPreferences.params(for: Player.currentAudioRoute()), to: item)
            }
        }
    }

    private static func cacheKey(track: Track) -> String {
        "\(track.platform)|\(track.playbackSelectionID)|\(PlaybackQuality.siteQuality.rawValue)"
    }

    private func updateLockScreen() {
        guard let current else { return }
        var information: [String: Any] = [
            MPMediaItemPropertyTitle: current.song,
            MPMediaItemPropertyArtist: current.singer,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: engine?.currentTime().seconds.finiteNonnegative ?? progress.timing.position,
            MPMediaItemPropertyPlaybackDuration: loadedItemDuration > 0 ? loadedItemDuration : progress.timing.duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1 : 0
        ]
        if let lockScreenArtwork { information[MPMediaItemPropertyArtwork] = lockScreenArtwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = information
    }

    private func loadLockScreenArtwork(for track: Track, selection selected: UUID) async {
        guard let artworkURL = track.artworkURL(tier: "large"),
              let image = await ArtworkCache.shared.image(for: artworkURL, pixelSize: 512),
              !Task.isCancelled, selection == selected else { return }
        lockScreenArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        updateLockScreen()
    }
}
private extension Double {
    var finiteNonnegative: Double? { isFinite && self >= 0 ? self : nil }
}
private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
