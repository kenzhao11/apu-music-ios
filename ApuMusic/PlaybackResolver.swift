import Foundation
import OSLog

/// One song's playback request, built from the website's own source:
/// `App.vue` `createPlayback()` → `apis/music.js` `POST /api/v1/playbacks`.
///
/// The row id the API returned is posted as `selected_id` (see
/// `utils/track.js` `trackFromSearch`), the matched platform as `platform`,
/// the song title as `query`, and the website's chosen tier as `quality`.
/// One song is one request: no re-search, no other platform row, no version
/// switch. `include_cover` is always false, exactly like the web client.
struct PlaybackTarget: Equatable {
    var platform: String
    var query: String
    var selectedId: String
    var quality: PlaybackQuality
    var streamingMode: String?
    var net: String?
    var title: String? = nil
    var artist: String? = nil
    var album: String? = nil
    var duration: Double? = nil

    /// `ephemeralSelection` (build20): post the tmp-- ephemeral selected_id
    /// (from the track's platform source id) instead of its numeric row id,
    /// so the returned task stays D1-free at status/audio time even if the
    /// D1 row-read quota dies between prefetch and playback.
    /// `forFm` (build38): mirror web fm.js — `query` carries artist as well as
    /// title and body includes title/artist/album/duration metadata.
    init(track: Track, quality: PlaybackQuality = .siteQuality, ephemeralSelection: Bool = false, net: String? = nil, forFm: Bool = false) {
        self.platform = track.platform
        self.query = forFm ? "\(track.song) \(track.singer)".trimmingCharacters(in: .whitespaces) : track.song
        if ephemeralSelection, let sourceId = track.sourceId, !sourceId.isEmpty, !track.platform.isEmpty {
            self.selectedId = FmPoolTrack.ephemeralSelectedID(platform: track.platform, sourceID: sourceId)
        } else {
            self.selectedId = track.playbackSelectionID
        }
        self.quality = quality
        self.net = net
        if forFm {
            self.title = track.song
            self.artist = track.singer
            self.album = track.album
            self.duration = track.duration
        }
        // The app always uses the backend's native `audio_url` and never the
        // website's WebAssembly packet transport, so it asks for the default
        // transport. This is the same native request the website makes when
        // its own player cannot use the ALAC packet stream (App.vue:339-348).
        self.streamingMode = nil
    }

    var request: PlaybackRequest {
        var body = PlaybackRequest(platform: platform, query: query, selectedId: selectedId,
                                   quality: quality.rawValue, streamingMode: streamingMode, net: net)
        body.title = title
        body.artist = artist
        body.album = album
        body.duration = duration
        return body
    }
}

/// The task and the exact audio URL the website would open for it.
struct PreparedPlayback {
    var task: PlaybackTask
    var audioURL: URL
    var cellular: Bool = false
}

enum PlaybackResolver {
    private static let logger = Logger(subsystem: "ApuMusic", category: "playback")

    /// `overallDeadlineSeconds`, when set, bounds the WHOLE preparation
    /// (create request + readiness wait) from entry: at expiry the
    /// in-flight work is cancelled and URLError.timedOut is thrown, so a
    /// slow create can never stretch a short budget (e.g. the lossless
    /// 3-second start window falling back to high quality). When nil the
    /// historical behaviour is kept: `readyDeadlineSeconds` bounds only
    /// the wait stage after creation.
    static func prepare(track: Track, quality: PlaybackQuality = .siteQuality, forDownload: Bool = false,
                        createTimeoutInterval: TimeInterval = 30, statusTimeoutInterval: TimeInterval = 20,
                        readyDeadlineSeconds: Int64 = 240, overallDeadlineSeconds: TimeInterval? = nil,
                        ephemeralSelection: Bool = false, net: String? = nil, forFm: Bool = false) async throws -> PreparedPlayback {
        if let overallDeadlineSeconds {
            let deadline = ContinuousClock.now + .seconds(overallDeadlineSeconds)
            return try await withOverallDeadline(deadline) {
                try await prepare(track: track, quality: quality, forDownload: forDownload,
                                  createTimeoutInterval: min(createTimeoutInterval, overallDeadlineSeconds), statusTimeoutInterval: statusTimeoutInterval,
                                  readyDeadlineSeconds: readyDeadlineSeconds, overallDeadlineSeconds: nil,
                                  ephemeralSelection: ephemeralSelection, net: net, forFm: forFm)
            }
        }
        let started = Date()
        let target = PlaybackTarget(track: track, quality: quality, ephemeralSelection: ephemeralSelection, net: net, forFm: forFm)
        let created = try await MusicAPI.createPlayback(target.request, timeoutInterval: createTimeoutInterval, isFm: forFm).task
        logger.info("playback prepare stage=create task=\(created.id, privacy: .private) state=\(created.status, privacy: .public) ms=\(Int(Date().timeIntervalSince(started) * 1000), privacy: .public)")
        let waitStarted = Date()
        let ready = try await waitUntilReady(created, forDownload: forDownload, statusTimeoutInterval: statusTimeoutInterval, readyDeadlineSeconds: readyDeadlineSeconds)
        // `audio_url` only: `alac_source_url` is the web player's packet
        // transport, and no transcoding or substitute URL is used here.
        logger.info("playback prepare stage=ready task=\(ready.id, privacy: .private) state=\(ready.status, privacy: .public) wait_ms=\(Int(Date().timeIntervalSince(waitStarted) * 1000), privacy: .public)")
        guard let baseURL = ready.nativeAudioURL(relativeTo: MusicAPI.base) else {
            throw PlaybackError.unavailable(ready.error ?? "服务器没有返回可播放的音频地址。")
        }
        let url = Self.appendingNetHint(baseURL, net: net)
        // One line per prepared playback, for on-device diagnosis.
        logger.info("selected_id=\(target.selectedId, privacy: .private) task=\(ready.id, privacy: .private) 音频已就绪")
        return PreparedPlayback(task: ready, audioURL: url, cellular: net == "cellular")
    }

    /// Append the network hint to the Worker audio endpoint (never to a direct
    /// upstream URL). The Worker caps at CD lossless only on cellular.
    private static func appendingNetHint(_ url: URL, net: String?) -> URL {
        guard let net, !net.isEmpty,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let path = components.path
        guard path.hasSuffix("/audio") || path.hasSuffix("/audio/source") || path.hasSuffix("/audio/stream") else { return url }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "net" }
        items.append(URLQueryItem(name: "net", value: net))
        components.queryItems = items
        return components.url ?? url
    }

    /// Races `operation` against `deadline`: whichever finishes first
    /// wins, the loser is cancelled. The timeout branch throws
    /// URLError.timedOut, which callers treat like any other slow-start
    /// failure (e.g. lossless falling back to high quality).
    private static func withOverallDeadline<T>(_ deadline: ContinuousClock.Instant,
                                               operation: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                let remaining = ContinuousClock.now.duration(to: deadline)
                if remaining > .zero { try await Task.sleep(for: remaining) }
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw URLError(.timedOut) }
            group.cancelAll()
            return result
        }
    }

    /// 直连 op.wiki 兜底：上游任务自带 timeout/temporary 语义时保留为可重试
    /// 超时错误，绝不降级成普通 `PlaybackError.unavailable("无法播放当前歌曲")`
    /// （否则会被 fm/fail 当成坏歌上报）。
    static func directFallbackFailure(for task: PlaybackTask) -> Error? {
        guard task.isRetryableFailure else { return nil }
        return URLError(.timedOut)
    }

    /// 网页 fm.js 的直连兜底：我们 Worker 的解析失败时，直接请求上游
    /// music.op.wiki 建任务并轮询（selected_id 用源站 song id，不带 tmp--）。
    /// 8 秒预算，和 FM 的 Worker 路径一致。
    static func prepareDirectOpWiki(track: Track, quality: PlaybackQuality = .high, net: String? = nil) async throws -> PreparedPlayback {
        guard let base = URL(string: "https://music.op.wiki") else {
            throw PlaybackError.unavailable("无法播放当前歌曲")
        }
        let requestBody = PlaybackRequest(
            platform: track.platform,
            query: "\(track.song) \(track.singer)".trimmingCharacters(in: .whitespaces),
            selectedId: track.sourceId ?? track.id,
            quality: quality.rawValue,
            streamingMode: nil,
            net: net)
        var request = URLRequest(url: base.appendingPathComponent("api/v1/playbacks"), timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(requestBody)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            logger.error("direct op.wiki create failed status=\(status, privacy: .public) code=\(MusicAPI.fmErrorCode(from: data) ?? "-", privacy: .public)")
            throw MusicAPI.httpPlaybackError(statusCode: status, data: data)
        }
        var task = try JSONDecoder().decode(PlaybackStatusResponse.self, from: data).task
        let deadline = ContinuousClock.now + .seconds(8)
        while ContinuousClock.now < deadline {
            if task.isReadyForNativePlayback,
               let url = task.nativeAudioURL(relativeTo: base) {
                logger.info("direct op.wiki ready task=\(task.id, privacy: .private) url_host=\(url.host() ?? "-", privacy: .public) url_path=\(url.path(), privacy: .public)")
                return PreparedPlayback(task: task, audioURL: url, cellular: net == "cellular")
            }
            if let retryable = Self.directFallbackFailure(for: task) {
                logger.error("direct op.wiki retryable task=\(task.id, privacy: .private) state=\(task.status, privacy: .public) timeout=\(task.timeout ?? false, privacy: .public)")
                throw retryable
            }
            if task.status == "failed" {
                logger.error("direct op.wiki task failed task=\(task.id, privacy: .private)")
                throw PlaybackError.unavailable("无法播放当前歌曲")
            }
            try await Task.sleep(for: .milliseconds(350))
            let (pollData, pollResponse) = try await URLSession.shared.data(
                for: URLRequest(url: base.appendingPathComponent("api/v1/playbacks/\(task.id)"), timeoutInterval: 8))
            let pollStatus = (pollResponse as? HTTPURLResponse)?.statusCode ?? -1
            guard pollStatus == 200 else {
                throw MusicAPI.httpPlaybackError(statusCode: pollStatus, data: pollData)
            }
            task = try JSONDecoder().decode(PlaybackStatusResponse.self, from: pollData).task
        }
        logger.error("direct op.wiki timeout task=\(task.id, privacy: .private) state=\(task.status, privacy: .public)")
        throw URLError(.timedOut)
    }

    /// App.vue:330-380 `waitForReady`: `failed` is final; otherwise long-poll
    /// the same task until the task is completed or its stream is natively
    /// decodable by the website's own rule. The website gives up after 240s.
    static func waitUntilReady(_ initial: PlaybackTask, forDownload: Bool = false, statusTimeoutInterval: TimeInterval = 20, readyDeadlineSeconds: Int64 = 240) async throws -> PlaybackTask {
        var task = initial
        let deadline = ContinuousClock.now + .seconds(readyDeadlineSeconds)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if task.isRetryableFailure { logger.error("playback prepare stage=failed task=\(task.id, privacy: .private) state=\(task.status, privacy: .public) reason=retryable timeout=\(task.timeout ?? false, privacy: .public)"); throw PlaybackError.unavailable("当前音源暂时未响应") }
            if task.isDefinitivelyUnplayable { logger.error("playback prepare stage=failed task=\(task.id, privacy: .private) state=\(task.status, privacy: .public) reason=unplayable"); throw PlaybackError.unplayable("这首歌暂时无法播放。") }
            if task.status == "failed" { logger.error("playback prepare stage=failed task=\(task.id, privacy: .private) state=failed error_code=\(task.errorCode ?? "", privacy: .public) availability=\(task.unavailableStatus ?? "", privacy: .public)"); throw PlaybackError.unavailable("无法播放当前歌曲") }
            if forDownload ? task.status == "completed" : task.isReadyForNativePlayback { return task }
            let next = try await MusicAPI.playbackStatus(id: task.id, since: task.status, timeoutInterval: statusTimeoutInterval).task
            logger.info("playback prepare stage=poll task=\(next.id, privacy: .private) state=\(next.status, privacy: .public) availability=\(next.unavailableStatus ?? "", privacy: .public) timeout=\(next.timeout ?? false, privacy: .public)")
            if next.status == task.status { try await Task.sleep(for: .milliseconds(350)) }
            task = next
        }
        logger.error("playback prepare stage=deadline task=\(task.id, privacy: .private) state=\(task.status, privacy: .public) seconds=\(readyDeadlineSeconds)")
        throw URLError(.timedOut)
    }
}

/// build20 切歌提速：预取的数字任务在播放时死于 D1 额度 503（AVPlayer -1008）
/// 时立刻丢弃它、改用 ephemeral（tmp--）选源新建任务——tmp 任务的
/// 状态/音频路径不读 D1，额度耗尽时照样可播，不再先试一次再失败。
enum PrefetchRecovery {
    static func shouldRecreateEphemeral(error: Error, track: Track) -> Bool {
        let startupTimedOut = (error as? PlaybackError)?.localizedDescription.contains("超时") == true
        guard PlaybackFailure.isNetwork(error) || startupTimedOut else { return false }
        guard let sourceId = track.sourceId, !sourceId.isEmpty, !track.platform.isEmpty else { return false }
        // 已经是 tmp-- 选源就没必要换：普通重试新建任务即可。
        return !track.playbackSelectionID.hasPrefix("tmp--")
    }

    /// 预取时优先 ephemeral 选源（有源站 song id 才行；没有就走数字行）。
    static func prefetchUsesEphemeral(track: Track) -> Bool {
        guard let sourceId = track.sourceId, !sourceId.isEmpty, !track.platform.isEmpty else { return false }
        return true
    }
}
