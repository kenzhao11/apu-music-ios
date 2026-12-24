import Foundation
import OSLog
import SwiftUI

enum MusicAPI {
    private static let logger = Logger(subsystem: "ApuMusic", category: "playbacks")
    static let base: URL = {
        let environment = ProcessInfo.processInfo.environment
        if environment["UITEST_MODE"] == "1" || ProcessInfo.processInfo.arguments.contains("-ui-testing") {
            if let local = environment["APU_API_BASE_URL"], let url = URL(string: local) {
                if url.host == "127.0.0.1" || url.host == "localhost" { return url }
            }
            return URL(string: "http://127.0.0.1:18765/api/v1")!
        }
        return URL(string: "https://kenmusic.kdns.fr/api/v1")!
    }()

    static var playbackSession: URLSession = .shared
    /// build30: FM GET/POST（含测试可注入的 URLProtocol 会话）。
    static var apiSession: URLSession = .shared

    /// 同源 Origin 头：从 API base URL 的 scheme+host（含非默认端口）拼出，
    /// 不写死域名；base 换域名时 Origin 自动跟着换。
    static func originString(forBase base: URL) -> String {
        guard let components = URLComponents(url: base, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty else { return "" }
        if let port = components.port,
           !((scheme == "https" && port == 443) || (scheme == "http" && port == 80)) {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    static var fmOrigin: String { originString(forBase: base) }

    static func applyFmOrigin(_ request: inout URLRequest, path: String) {
        if path.hasPrefix("fm/") || path.hasPrefix("/fm/") {
            request.setValue(fmOrigin, forHTTPHeaderField: "Origin")
        }
    }

    /// 把接口返回的相对资源路径（如 /api/v1/fm/weekly/cover?week=...）
    /// 解析成绝对 URL 字符串，供 Artwork 加载。
    static func resolveResourceURLString(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if let url = URL(string: value), let scheme = url.scheme?.lowercased(),
           ["http", "https"].contains(scheme), url.host != nil { return value }
        let origin = originString(forBase: base)
        guard !origin.isEmpty else { return nil }
        return value.hasPrefix("/") ? origin + value : origin + "/" + value
    }

    static func endpoint(_ path: String) throws -> URL {
        let root = URL(string: base.absoluteString.hasSuffix("/") ? base.absoluteString : base.absoluteString + "/")!
        guard let url = URL(string: path, relativeTo: root)?.absoluteURL,
              url.scheme == base.scheme, url.host == base.host, url.path.hasPrefix(base.path + "/") else {
            throw URLError(.badURL)
        }
        return url
    }

    static func get<T: Decodable>(_ path: String) async throws -> T {
        var request = URLRequest(url: try endpoint(path), timeoutInterval: 10)
        request.httpShouldHandleCookies = true
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func post<T: Decodable, Body: Encodable>(_ path: String, body: Body, timeoutInterval: TimeInterval = 60) async throws -> T {
        var request = URLRequest(url: try endpoint(path), timeoutInterval: timeoutInterval)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyFmOrigin(&request, path: path)
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await apiSession.data(for: request)
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func send<T: Decodable, Body: Encodable>(_ path: String, body: Body) async throws -> T {
        var request = URLRequest(url: try endpoint(path), timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        request.httpShouldHandleCookies = true
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func createPlayback(_ body: PlaybackRequest, timeoutInterval: TimeInterval = 30, isFm: Bool = false) async throws -> PlaybackStatusResponse {
        var request = URLRequest(url: try endpoint("playbacks"), timeoutInterval: timeoutInterval)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // build38: 与网页 fm.js 一致带上 x-mhub-client: fm，服务端主源窗口
        // 用 FM 的 5 秒而不是普通播放的 3 秒，减少慢主源被过早换掉/跳歌。
        if isFm { request.setValue("fm", forHTTPHeaderField: "x-mhub-client") }
        request.httpBody = try JSONEncoder().encode(body)
        request.httpShouldHandleCookies = true
        return try await playbackResponse(for: request, stage: "create", session: playbackSession)
    }

    static func trackDetail(platform: String, id: String) async throws -> Track {
        var components = URLComponents(url: try endpoint("tracks/\(platform)/\(id)"), resolvingAgainstBaseURL: false)!
        components.queryItems = [.init(name: "refresh_cover", value: "1"), .init(name: "artwork_size", value: "large")]
        var request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpShouldHandleCookies = true
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Track.self, from: data)
    }

    static func searchTracks(_ query: String) async throws -> [Track] {
        var components = URLComponents(url: try endpoint("search"), resolvingAgainstBaseURL: false)!
        components.queryItems = [.init(name: "q", value: query), .init(name: "limit", value: "50")]
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let tracks: [Track]
        if let rows = try? JSONDecoder().decode([Track].self, from: data) { tracks = rows }
        else { tracks = try JSONDecoder().decode(SearchResponse.self, from: data).tracks }
        // Match trackFromSearch: the search row id selects playback, while
        // source_id is separate metadata (lyrics/identity), never a fallback.
        return tracks.map { row in
            var track = row
            track.selectedId = row.id
            track.sourceId = row.sourceId.flatMap { $0.isEmpty ? nil : $0 } ?? row.id
            return track
        }
    }

    /// Artists for the search page's artist tab. One read-only call.
    static func searchArtists(_ query: String) async throws -> [ArtistSummary] {
        var components = URLComponents(url: try endpoint("artists/search"), resolvingAgainstBaseURL: false)!
        components.queryItems = [.init(name: "q", value: query), .init(name: "limit", value: "12")]
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpShouldHandleCookies = true
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(ArtistSearchResponse.self, from: data).artists
    }

    /// The artist's songs, in the catalog's own order.
    static func artistDetail(platform: String, id: String) async throws -> ArtistDetail {
        let segmentPlatform = platform.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? platform
        let segmentId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        var request = URLRequest(url: try endpoint("artists/\(segmentPlatform)/\(segmentId)"), timeoutInterval: 12)
        request.httpShouldHandleCookies = true
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(ArtistDetail.self, from: data)
    }

    /// FM 池子（网站版 GET /api/v1/fm/pool）：已验证映射，无播放 URL。
    /// FM 的请求一律短超时 8 秒，不沿用老问题 23 给普通播放放宽的 30 秒。
    /// 失败时把 HTTP 状态码和服务端 code 打进日志（真机事故曾只剩一个
    /// badServerResponse，503 fm_not_ready 的真实原因无从排查）。
    static func fmPool(timeoutInterval: TimeInterval = 8) async throws -> [FmPoolTrack] {
        var request = URLRequest(url: try endpoint("fm/pool"), timeoutInterval: timeoutInterval)
        request.httpShouldHandleCookies = true
        let (data, response) = try await apiSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            let code = fmErrorCode(from: data) ?? "-"
            logger.error("fm pool load failed status=\(status, privacy: .public) code=\(code, privacy: .public)")
            throw URLError(.badServerResponse)
        }
        let tracks = try JSONDecoder().decode(FmPoolResponse.self, from: data).tracks
        logger.info("fm pool loaded tracks=\(tracks.count, privacy: .public)")
        return tracks
    }

    /// 服务端错误 body 里的 code（如 fm_not_ready），供日志与排查用。
    static func fmErrorCode(from data: Data) -> String? {
        struct FmErrorBody: Decodable { var code: String? }
        return (try? JSONDecoder().decode(FmErrorBody.self, from: data))?.code
    }

    /// FM 单首失败上报（网站版 POST /api/v1/fm/fail）：服务端累计 3 次后把该曲
    /// 移出池子。尽力而为：上报失败不影响跳歌本身。返回服务端 enabled（false 时
    /// 该曲已被移出池子，本地重洗牌时也要排除）。
    @discardableResult
    static func reportFmFailure(spotifyID: String, reason: String, timeoutInterval: TimeInterval = 8) async -> Bool? {
        struct Body: Encodable {
            var spotifyID: String
            var reason: String
            enum CodingKeys: String, CodingKey { case spotifyID = "spotify_id", reason }
        }
        do {
            let decoded: FmFailResponse? = try await post("fm/fail", body: Body(spotifyID: spotifyID, reason: reason), timeoutInterval: timeoutInterval)
            return decoded?.enabled
        } catch {
            // 上报失败不影响跳歌本身，但要留下状态码线索（真机曾遇 503）。
            logger.error("fm fail report failed: \(String(reflecting: error as NSError), privacy: .private)")
            return nil
        }
    }

    /// FM 播放事件上报（POST /api/v1/fm/events）：只发送 App 定义且被服务端
    /// 承认的 started / completed / manual_skip_early；必须带同源 Origin。
    static func sendFmEvents(_ events: [FmPlayEvent], timeoutInterval: TimeInterval = 8,
                             session: URLSession? = nil) async throws {
        guard !events.isEmpty else { return }
        struct Body: Encodable { var events: [FmPlayEvent] }
        let batch = Array(events.prefix(FmEventQueue.batchSize))
        var request = URLRequest(url: try endpoint("fm/events"), timeoutInterval: timeoutInterval)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(fmOrigin, forHTTPHeaderField: "Origin")
        request.httpShouldHandleCookies = true
        request.httpBody = try JSONEncoder().encode(Body(events: batch))
        let (data, response) = try await (session ?? apiSession).data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else {
            logger.error("fm events failed status=\(status, privacy: .public) code=\(fmErrorCode(from: data) ?? "-", privacy: .public)")
            throw FmEventsHTTPError(statusCode: status)
        }
    }

    /// 本周黑胶（GET /api/v1/fm/weekly）：current + weeks 图片/已听口径。
    static func fmWeekly(timeoutInterval: TimeInterval = 8) async throws -> FmWeeklyResponse {
        var request = URLRequest(url: try endpoint("fm/weekly"), timeoutInterval: timeoutInterval)
        request.httpShouldHandleCookies = true
        let (data, response) = try await apiSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            logger.error("fm weekly load failed status=\(status, privacy: .public) code=\(fmErrorCode(from: data) ?? "-", privacy: .public)")
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(FmWeeklyResponse.self, from: data)
    }

    static func playbackStatus(id: String, since: String, timeoutInterval: TimeInterval = 20) async throws -> PlaybackStatusResponse {
        guard let segment = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/%"))),
              var components = URLComponents(url: try endpoint("playbacks/\(segment)"), resolvingAgainstBaseURL: false) else {
            throw URLError(.badURL)
        }
        components.queryItems = [.init(name: "since", value: since), .init(name: "wait_ms", value: "8000")]
        guard let url = components.url else { throw URLError(.badURL) }
        return try await playbackResponse(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeoutInterval), stage: "status")
    }

    private static func playbackResponse(for request: URLRequest, stage: String, session: URLSession = .shared) async throws -> PlaybackStatusResponse {
        let started = Date()
        var result: (Data, URLResponse)?
        var lastError: Error?
        for attempt in 0...1 {
            do {
                let response = try await session.data(for: request)
                let status = (response.1 as? HTTPURLResponse)?.statusCode ?? -1
                logger.info("playbacks stage=\(stage, privacy: .public) attempt=\(attempt + 1, privacy: .public) status=\(status, privacy: .public) elapsed_ms=\(Int(Date().timeIntervalSince(started) * 1000), privacy: .public)")
                if let http = response.1 as? HTTPURLResponse,
                   [408, 429, 500, 502, 503, 504].contains(http.statusCode) {
                    throw httpPlaybackError(statusCode: http.statusCode, data: response.0)
                }
                result = response
                break
            } catch {
                let nsError = error as NSError
                lastError = error
                logger.error("playbacks stage=\(stage, privacy: .public) attempt=\(attempt + 1, privacy: .public) error_domain=\(nsError.domain, privacy: .public) error_code=\(nsError.code, privacy: .public)")
                guard attempt == 0, PlaybackFailure.isNetwork(error) else { throw error }
                try await Task.sleep(for: .milliseconds(350))
            }
        }
        guard let (data, response) = result, let http = response as? HTTPURLResponse else {
            throw lastError ?? URLError(.badServerResponse)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw httpPlaybackError(statusCode: http.statusCode, data: data)
        }
        do {
            let decoded = try JSONDecoder().decode(PlaybackStatusResponse.self, from: data)
            let task = decoded.task
            logger.info("playbacks stage=\(stage, privacy: .public) task=\(task.id, privacy: .private) state=\(task.status, privacy: .public) availability=\(task.unavailableStatus ?? "", privacy: .public) timeout=\(task.timeout ?? false, privacy: .public) elapsed_ms=\(Int(Date().timeIntervalSince(started) * 1000), privacy: .public)")
            return decoded
        } catch {
            let nsError = error as NSError
            logger.error("playbacks stage=\(stage, privacy: .public) decode_error_domain=\(nsError.domain, privacy: .public) decode_error_code=\(nsError.code, privacy: .public)")
            throw PlaybackError.unavailable("服务器返回的播放信息无法读取。")
        }
    }

    /// Preserve retryable semantics carried by an HTTP error body. The backend
    /// can return 503 with timeout/temporary even though the transport status
    /// itself is a server error; collapsing it to badServerResponse makes FM
    /// report a healthy slow track as fm/fail.
    static func httpPlaybackError(statusCode: Int, data: Data) -> Error {
        let payload = try? JSONDecoder().decode(PlaybackAPIError.self, from: data)
        if payload?.errorCode == "d1_quota_exceeded" {
            return NSError(domain: PlaybackFailure.quotaDomain, code: statusCode)
        }
        if payload?.timeout == true || payload?.availabilityStatus == "temporary" || payload?.errorCode == "temporary" {
            return URLError(.timedOut)
        }
        if payload?.errorCode == "unplayable" {
            return PlaybackError.unplayable(payload?.detail ?? payload?.error ?? "此歌曲暂不可用")
        }
        return URLError(.badServerResponse)
    }
}

private struct PlaybackAPIError: Decodable {
    var detail: String?
    var error: String?
    var errorCode: String?
    var timeout: Bool?
    var availabilityStatus: String?
    enum CodingKeys: String, CodingKey {
        case detail, error, timeout
        case errorCode = "error_code"
        case availabilityStatus = "availability_status"
    }
}

enum PlaybackError: LocalizedError {
    case unavailable(String)
    /// Reported by the backend when no source can ever play this song. The
    /// website marks such a track and steps over it, so the app does the same.
    case unplayable(String)
    /// The audio is clearly shorter than the song it claims to be (a trial
    /// clip). Only raised when both durations are known.
    case incomplete(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let message): return message
        case .unplayable(let message): return message
        case .incomplete(let message): return message
        }
    }

    var isUnplayable: Bool {
        if case .unplayable = self { return true }
        return false
    }

    var isIncompletePreview: Bool {
        if case .incomplete = self { return true }
        return false
    }
}

/// Some sources answer with a 30-second trial clip while claiming the whole
/// song. The app only rejects audio when it can prove the clip is short: both
/// durations must be known and the audio must be under 85% of the song.
/// An unknown duration is always played, so a missing metadata field can never
/// turn a complete song into “unavailable”.
enum AudioCompleteness {
    static let minimumFraction = 0.85

    static func isClearlyShorter(actual: Double?, expected: Double?) -> Bool {
        guard let actual, let expected,
              actual.isFinite, expected.isFinite,
              expected > 0, actual > 0 else { return false }
        return actual < expected * minimumFraction
    }
}

enum PlaybackFailure {
    /// 服务端 D1 读额度耗尽（503 code=d1_quota_exceeded）专用错误域：
    /// 界面显示「服务繁忙，稍后重试」而不是含糊的网络错误。
    static let quotaDomain = "ApuMusicQuota"

    static func isNetwork(_ error: Error) -> Bool {
        let failure = error as NSError
        if failure.domain == quotaDomain { return true }
        if failure.domain == NSURLErrorDomain {
            return [NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet,
                    NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed,
                    NSURLErrorBadServerResponse, NSURLErrorResourceUnavailable].contains(failure.code)
        }
        if let underlying = failure.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isNetwork(underlying)
        }
        return false
    }

    static func message(_ error: Error) -> String {
        if (error as NSError).domain == quotaDomain { return "服务繁忙，稍后重试。" }
        if let playback = error as? PlaybackError {
            switch playback {
            case .incomplete: return "这首歌只有试听片段，不能保存。"
            case .unplayable: return "这首歌暂时无法播放。"
            case .unavailable: break
            }
        }
        if isNetwork(error) { return "网络连接不稳定，请稍后重试。" }
        return "音频暂时无法获取，请稍后重试。"
    }
}

struct FmPoolResponse: Decodable {
    var tracks: [FmPoolTrack]
}

struct FmFailResponse: Decodable {
    var enabled: Bool?
}

/// 网站版 FM 池子的一行（GET /api/v1/fm/pool）。App 不再做一套匹配：
/// 直接把池中映射转成 Track，播放时走与网站相同的 ephemeral selected_id。
/// 只含曲目与源平台/ID，绝不含播放 URL——这也是它能被整池缓存的原因。
struct FmPoolTrack: Decodable, Encodable, Equatable {
    var spotifyID: String
    var title: String
    var artist: String
    var album: String?
    var duration: Double?
    var cover: String?
    var platform: String
    var sourceID: String
    var tier: String?
    /// 场景/语种过滤字段（/fm/pool 已有；旧缓存可能缺省）。
    var mood: String?
    var tempo: String?
    var lang: String?
    /// Backend `liked_at` (ms epoch) from `/fm/pool`; 0/absent = no reunion line.
    var likedAt: Double? = nil

    enum CodingKeys: String, CodingKey {
        case title, artist, album, duration, cover, platform, tier, mood, tempo, lang
        case spotifyID = "spotify_id"
        case sourceID = "source_id"
        case likedAt = "liked_at"
    }

    /// "2025 年 3 月你喜欢过它" in Beijing time, same as web fm.js beijingYearMonth.
    static func reunionText(likedAtMS: Double?) -> String? {
        guard let ms = likedAtMS, ms > 0 else { return nil }
        let date = Date(timeIntervalSince1970: ms / 1000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600) ?? .current
        let parts = calendar.dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month else { return nil }
        return "\(year) 年 \(month) 月你喜欢过它"
    }

    /// 与网站 fm.js `ephemeral()` 完全一致：tmp--<platform>--<encodeURIComponent(source_id)>。
    static func ephemeralSelectedID(platform: String, sourceID: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        let encoded = sourceID.utf8.map { byte -> String in
            let scalar = UnicodeScalar(byte)
            return unreserved.contains(scalar) ? String(Character(scalar)) : String(format: "%%%02X", byte)
        }.joined()
        return "tmp--\(platform)--\(encoded)"
    }

    var asTrack: Track {
        Track(id: spotifyID, platform: platform, song: title, singer: artist,
              album: album, duration: duration, cover: cover, sourceId: sourceID,
              selectedId: Self.ephemeralSelectedID(platform: platform, sourceID: sourceID))
    }
}

/// 上一次成功加载的 FM 池子缓存（UserDefaults）。接口失败时先用缓存播，
/// 只存 FmPoolTrack 字段（曲目 + 源平台/ID），绝不存播放地址。
enum FmPoolCache {
    static let storageKey = "fmPool.snapshot.v1"

    static func save(_ tracks: [FmPoolTrack], defaults: UserDefaults = .standard) {
        guard !tracks.isEmpty,
              let data = try? JSONEncoder().encode(tracks) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func load(defaults: UserDefaults = .standard) -> [FmPoolTrack]? {
        guard let data = defaults.data(forKey: storageKey),
              let tracks = try? JSONDecoder().decode([FmPoolTrack].self, from: data),
              !tracks.isEmpty else { return nil }
        return tracks
    }
}

// MARK: - build30: 发现页场景频道 / 语种

enum FmScene: String, Codable, CaseIterable, Hashable {
    case all, night, code, commute

    var title: String {
        switch self {
        case .all: return "全部"
        case .night: return "深夜"
        case .code: return "写代码"
        case .commute: return "通勤"
        }
    }

    var subtitle: String {
        switch self {
        case .all: return "全部歌曲"
        case .night: return "安静 · 放松 · 慢"
        case .code: return "中速 · 不伤感"
        case .commute: return "燃 · 欢快 · 快"
        }
    }

    /// 与网站 fm.css 的频道色块一致。
    var hexColor: UInt32 {
        switch self {
        case .all: return 0x1E3264
        case .night: return 0x477D95
        case .code: return 0x8D67AB
        case .commute: return 0xE8115B
        }
    }
}

enum FmLang: String, Codable, CaseIterable, Hashable {
    case all = "all"
    case mandarin = "国"
    case cantonese = "粤"
    case english = "英"
    case korean = "韩"
    case japanese = "日"
    case other = "其他"

    var title: String {
        switch self {
        case .all: return "不限"
        case .mandarin: return "国语"
        case .cantonese: return "粤语"
        case .english: return "英语"
        case .korean: return "韩语"
        case .japanese: return "日语"
        case .other: return "其他"
        }
    }
}

struct FmChannel: Codable, Equatable {
    var scene: FmScene
    var lang: FmLang

    static let `default` = FmChannel(scene: .all, lang: .all)
}

enum FmChannelFilter {
    /// 与网站 fm.js `trackInScene` 完全一致：
    /// 深夜 = mood 安静或放松，或 tempo 慢
    /// 写代码 = tempo 中，且 mood 不是伤感
    /// 通勤 = mood 燃或欢快，或 tempo 快
    static func trackInScene(mood: String?, tempo: String?, scene: FmScene) -> Bool {
        let mood = mood ?? ""
        let tempo = tempo ?? ""
        switch scene {
        case .all: return true
        case .night: return mood == "安静" || mood == "放松" || tempo == "慢"
        case .code: return tempo == "中" && mood != "伤感"
        case .commute: return mood == "燃" || mood == "欢快" || tempo == "快"
        }
    }

    static func matches(_ track: FmPoolTrack, scene: FmScene, lang: FmLang) -> Bool {
        if lang != .all && (track.lang ?? "") != lang.rawValue { return false }
        return trackInScene(mood: track.mood, tempo: track.tempo, scene: scene)
    }

    static func matches(_ track: FmPoolTrack, channel: FmChannel) -> Bool {
        matches(track, scene: channel.scene, lang: channel.lang)
    }
}

enum FmChannelPolicy {
    static let minimumTracks = 5

    struct Decision: Equatable {
        var accepted: Bool
        var channel: FmChannel
        var message: String?
    }

    /// 组合后不到 5 首：拒绝变更并保持原来的选择，提示「这个组合歌太少」。
    static func decide(current: FmChannel, candidate: FmChannel, pool: [FmPoolTrack]) -> Decision {
        let count = pool.filter { FmChannelFilter.matches($0, channel: candidate) }.count
        if count < minimumTracks {
            return Decision(accepted: false, channel: current, message: "这个组合歌太少")
        }
        return Decision(accepted: true, channel: candidate, message: nil)
    }
}

enum FmChannelStore {
    static let storageKey = "fmChannel.v1"

    static func load(defaults: UserDefaults = .standard) -> FmChannel {
        guard let data = defaults.data(forKey: storageKey),
              let channel = try? JSONDecoder().decode(FmChannel.self, from: data) else {
            return .default
        }
        return channel
    }

    static func save(_ channel: FmChannel, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(channel) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

// MARK: - build30: 本周黑胶

struct FmWeeklyTrack: Codable, Equatable {
    var spotifyID: String
    var title: String?
    var artist: String?
    var album: String?
    var platform: String?
    var sourceID: String?
    var cover: String?
    var duration: Double?
    var mood: String?
    var tempo: String?
    var lang: String?

    enum CodingKeys: String, CodingKey {
        case title, artist, album, platform, cover, duration, mood, tempo, lang
        case spotifyID = "spotify_id"
        case sourceID = "source_id"
    }

    init(spotifyID: String, title: String? = nil, artist: String? = nil, album: String? = nil,
         platform: String? = nil, sourceID: String? = nil, cover: String? = nil,
         duration: Double? = nil, mood: String? = nil, tempo: String? = nil, lang: String? = nil) {
        self.spotifyID = spotifyID
        self.title = title
        self.artist = artist
        self.album = album
        self.platform = platform
        self.sourceID = sourceID
        self.cover = cover
        self.duration = duration
        self.mood = mood
        self.tempo = tempo
        self.lang = lang
    }
}

struct FmWeeklyEntry: Codable, Equatable {
    var week: String
    var title: String?
    var trackIDs: [String]?
    var covers: [String]?
    var coverURL: String?
    var progressIndex: Int?
    var heardCount: Int?
    var heardFlags: [Bool]?
    var completed: Bool?
    var completedAt: Double?
    var total: Int?
    var isCurrent: Bool?
    var tracks: [FmWeeklyTrack]

    enum CodingKeys: String, CodingKey {
        case week, title, covers, completed, total, tracks
        case trackIDs = "track_ids"
        case coverURL = "cover_url"
        case progressIndex = "progress_index"
        case heardCount = "heard_count"
        case heardFlags = "heard_flags"
        case completedAt = "completed_at"
        case isCurrent = "is_current"
    }

    init(week: String, title: String? = nil, trackIDs: [String]? = nil, covers: [String]? = nil,
         coverURL: String? = nil, progressIndex: Int? = nil, heardCount: Int? = nil,
         heardFlags: [Bool]? = nil, completed: Bool? = nil, completedAt: Double? = nil,
         total: Int? = nil, isCurrent: Bool? = nil, tracks: [FmWeeklyTrack] = []) {
        self.week = week
        self.title = title
        self.trackIDs = trackIDs
        self.covers = covers
        self.coverURL = coverURL
        self.progressIndex = progressIndex
        self.heardCount = heardCount
        self.heardFlags = heardFlags
        self.completed = completed
        self.completedAt = completedAt
        self.total = total
        self.isCurrent = isCurrent
        self.tracks = tracks
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        week = try values.decodeIfPresent(String.self, forKey: .week) ?? ""
        title = try values.decodeIfPresent(String.self, forKey: .title)
        trackIDs = try values.decodeIfPresent([String].self, forKey: .trackIDs)
        covers = try values.decodeIfPresent([String].self, forKey: .covers)
        coverURL = try values.decodeIfPresent(String.self, forKey: .coverURL)
        progressIndex = try values.decodeIfPresent(Int.self, forKey: .progressIndex)
        heardCount = try values.decodeIfPresent(Int.self, forKey: .heardCount)
        heardFlags = try values.decodeIfPresent([Bool].self, forKey: .heardFlags)
        completed = try values.decodeIfPresent(Bool.self, forKey: .completed)
        completedAt = try values.decodeIfPresent(Double.self, forKey: .completedAt)
        total = try values.decodeIfPresent(Int.self, forKey: .total)
        isCurrent = try values.decodeIfPresent(Bool.self, forKey: .isCurrent)
        tracks = try values.decodeIfPresent([FmWeeklyTrack].self, forKey: .tracks) ?? []
    }
}

struct FmWeeklyResponse: Codable, Equatable {
    var week: String
    var current: FmWeeklyEntry?
    var weeks: [FmWeeklyEntry]

    init(week: String, current: FmWeeklyEntry? = nil, weeks: [FmWeeklyEntry] = []) {
        self.week = week
        self.current = current
        self.weeks = weeks
    }

    enum CodingKeys: String, CodingKey { case week, current, weeks }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        week = try values.decodeIfPresent(String.self, forKey: .week) ?? ""
        current = try values.decodeIfPresent(FmWeeklyEntry.self, forKey: .current)
        weeks = try values.decodeIfPresent([FmWeeklyEntry].self, forKey: .weeks) ?? []
    }
}

struct FmWeeklyVisibleTrack: Equatable {
    var track: Track
    var heard: Bool
    var originalIndex: Int
}

enum FmWeeklyView {
    /// 卡片「已听」优先用 heard_count，绝不用 progress_index。
    static func listenedCount(_ entry: FmWeeklyEntry) -> Int {
        let total = max(entry.total ?? entry.tracks.count, entry.tracks.count)
        if let heard = entry.heardCount { return min(max(0, heard), total) }
        if let flags = entry.heardFlags, flags.count == entry.tracks.count {
            return flags.filter { $0 }.count
        }
        if entry.completed == true { return total }
        return 0
    }

    /// 过滤缺 platform/source_id 的歌，heard_flags 仍按过滤前的原始序号对齐。
    static func visibleTracks(_ entry: FmWeeklyEntry) -> [FmWeeklyVisibleTrack] {
        let alignedFlags: [Bool]? = {
            guard let flags = entry.heardFlags, flags.count == entry.tracks.count else { return nil }
            return flags
        }()
        var out: [FmWeeklyVisibleTrack] = []
        for (index, item) in entry.tracks.enumerated() {
            guard let platform = item.platform, !platform.isEmpty,
                  let sourceID = item.sourceID, !sourceID.isEmpty else { continue }
            let track = Track(
                id: item.spotifyID, platform: platform,
                song: item.title ?? "", singer: item.artist ?? "",
                album: item.album, duration: item.duration,
                cover: MusicAPI.resolveResourceURLString(item.cover),
                sourceId: sourceID,
                selectedId: FmPoolTrack.ephemeralSelectedID(platform: platform, sourceID: sourceID))
            out.append(FmWeeklyVisibleTrack(track: track, heard: alignedFlags?[index] ?? false, originalIndex: index))
        }
        return out
    }

    static func firstUnheardIndex(_ tracks: [FmWeeklyVisibleTrack]) -> Int {
        tracks.firstIndex { !$0.heard } ?? 0
    }

    static func dateRange(_ week: String) -> String {
        let parts = week.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return week }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let end = calendar.date(byAdding: .day, value: 6, to: start) else { return week }
        let s = calendar.dateComponents([.month, .day], from: start)
        let e = calendar.dateComponents([.month, .day], from: end)
        guard let m1 = s.month, let d1 = s.day, let m2 = e.month, let d2 = e.day else { return week }
        return m1 == m2 ? "\(m1)月\(d1)日–\(d2)日" : "\(m1)月\(d1)日–\(m2)月\(d2)日"
    }

    static func minutes(_ entry: FmWeeklyEntry) -> Int {
        let totalSec = entry.tracks.reduce(0.0) { $0 + (($1.duration ?? 0)) }
        return totalSec > 0 ? Int((totalSec / 60).rounded()) : 0
    }
}

extension Notification.Name {
    /// started 成功发送后本地周唱片缓存已更新，发现页/详情页据此刷新已听与小勾。
    static let fmWeeklyCacheDidChange = Notification.Name("ApuMusic.fmWeeklyCacheDidChange")
}

enum FmWeeklyCache {
    static let storageKey = "fmWeekly.cache.v1"

    static func save(_ response: FmWeeklyResponse, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(response) {
            defaults.set(data, forKey: storageKey)
        }
    }

    static func load(defaults: UserDefaults = .standard) -> FmWeeklyResponse? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(FmWeeklyResponse.self, from: data)
    }

    /// started 成功发送后：本周唱片对应行先标已听，heard_count 加 1（同网站
    /// updateWeeklyEntryLocal）。heard_flags 仍按原始 tracks 序号对齐。
    @discardableResult
    static func markStarted(spotifyID: String, defaults: UserDefaults = .standard) -> Bool {
        guard var response = load(defaults: defaults),
              var current = response.current,
              let index = current.tracks.firstIndex(where: { $0.spotifyID == spotifyID }) else { return false }
        var flags = current.heardFlags ?? []
        if flags.count != current.tracks.count {
            flags = Array(repeating: false, count: current.tracks.count)
        }
        guard !flags[index] else { return false }
        let previous = FmWeeklyView.listenedCount(current)
        let total = max(current.total ?? current.tracks.count, current.tracks.count)
        flags[index] = true
        current.heardFlags = flags
        current.heardCount = min(total, previous + 1)
        response.current = current
        save(response, defaults: defaults)
        NotificationCenter.default.post(name: .fmWeeklyCacheDidChange, object: nil)
        return true
    }
}

// MARK: - build30: FM 播放事件（started / completed / manual_skip_early）

enum FmPlayEventName: String, Codable, CaseIterable, Hashable {
    case started
    case completed
    case manualSkipEarly = "manual_skip_early"
}

struct FmPlayEvent: Codable, Equatable {
    var spotifyID: String
    var event: FmPlayEventName

    enum CodingKeys: String, CodingKey {
        case event
        case spotifyID = "spotify_id"
    }
}

/// 每首 FM/周唱片歌只发一次 started：真正出声（progress > 0）才触发。
struct FmStartedTracker {
    private var lastSelection: UUID?

    mutating func shouldSendStarted(selection: UUID, position: Double) -> Bool {
        guard position > 0, lastSelection != selection else { return false }
        lastSelection = selection
        return true
    }
}

/// sendFmEvents 的 HTTP 错误：把状态码带到队列层，区分永久/暂时错误。
struct FmEventsHTTPError: Error, Equatable {
    let statusCode: Int

    /// 400/404/413/422：同批坏事件会永久堵住队列，必须丢弃本批继续发。
    var isPermanent: Bool { [400, 404, 413, 422].contains(statusCode) }
}

/// 本地持久化事件队列：失败保留，恢复后按每批最多 20 条合并补发。
/// 永久 HTTP 错误丢弃本批继续；暂时错误/断网保留；最多留 300 条最新事件。
@MainActor
final class FmEventQueue {
    static let shared = FmEventQueue()
    static let batchSize = 20
    static let maxPending = 300
    static let storageKey = "fmEventQueue.v1"
    private static let logger = Logger(subsystem: "ApuMusic", category: "fmevents")

    let defaults: UserDefaults
    private let sender: ([FmPlayEvent]) async throws -> Void
    private(set) var pending: [FmPlayEvent] = []
    private var flushing = false

    init(defaults: UserDefaults = .standard,
         sender: @escaping ([FmPlayEvent]) async throws -> Void = {
             // build30 复审：共享队列固定走 production URLSession，避免单元测试替换
             // MusicAPI.apiSession 后把 App 后台播放事件混进测试桩。
             try await MusicAPI.sendFmEvents($0, session: URLSession.shared)
         }) {
        self.defaults = defaults
        self.sender = sender
        if let data = defaults.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([FmPlayEvent].self, from: data) {
            let valid = saved.filter(Self.isValid)
            pending = Array(valid.suffix(Self.maxPending))
            if pending != saved { persist() }
        }
    }

    /// 入队前本地校验：spotify_id 非空、非 tmp-- 临时选源；事件只允许白名单三种。
    static func isValid(_ event: FmPlayEvent) -> Bool {
        let id = event.spotifyID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !id.hasPrefix("tmp--") else { return false }
        return FmPlayEventName.allCases.contains(event.event)
    }

    func enqueue(_ event: FmPlayEvent) {
        guard Self.isValid(event) else { return }
        pending.append(event)
        if pending.count > Self.maxPending {
            pending.removeFirst(pending.count - Self.maxPending)
        }
        persist()
    }

    func flush() async {
        guard !flushing else { return }
        flushing = true
        defer { flushing = false }
        while !pending.isEmpty {
            let batch = Array(pending.prefix(Self.batchSize))
            do {
                try await sender(batch)
            } catch {
                if let http = error as? FmEventsHTTPError, http.isPermanent {
                    // 400/404/413/422：一条坏事件会永久堵死队列，丢弃本批继续。
                    Self.logger.error("fm events dropped permanent status=\(http.statusCode, privacy: .public) count=\(batch.count, privacy: .public)")
                    pending.removeFirst(min(batch.count, pending.count))
                    persist()
                    continue
                }
                // 403/429/5xx/断网：暂时错误保留队列，等下次恢复/入队再补发。
                persist()
                return
            }
            // 发送成功后再更新本地周唱片：发现页已听数/小勾无需等重新拉取。
            for event in batch where event.event == .started {
                FmWeeklyCache.markStarted(spotifyID: event.spotifyID, defaults: defaults)
            }
            pending.removeFirst(min(batch.count, pending.count))
            persist()
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(pending) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

/// FM 洗牌队列：一次遍历不重复（Fisher–Yates），耗尽重洗牌时首曲不与上一曲相同。
/// 最近播放过的至多 100 首（recentIDs，spotify_id）：池子 ≥200 首时洗完把它们
/// 挪到队尾（之间保持洗牌顺序），重开/新一轮不马上重播刚听过的；池子不足 200 首不挪。
enum FmQueue {
    static func shuffledPool(_ pool: [Track], excluding excludedIDs: Set<String> = [], avoidingFirstID: String? = nil, recentIDs: [String] = []) -> [Track] {
        var shuffled = pool.filter { $0.canPlay && !excludedIDs.contains($0.id) }.shuffled()
        if shuffled.count > 1, let avoidingFirstID, shuffled[0].id == avoidingFirstID,
           let swapIndex = shuffled.firstIndex(where: { $0.id != avoidingFirstID }) {
            shuffled.swapAt(0, swapIndex)
        }
        movedRecentToTail = 0
        if shuffled.count >= 200, !recentIDs.isEmpty {
            let recent = Set(recentIDs)
            let tail = shuffled.filter { recent.contains($0.id) }
            if !tail.isEmpty {
                shuffled = shuffled.filter { !recent.contains($0.id) } + tail
                movedRecentToTail = tail.count
            }
        }
        return shuffled
    }

    /// 上一次 shuffledPool 挪到队尾的最近播放曲数（供 Player 打日志）。
    private(set) static var movedRecentToTail = 0
}

/// 最近播放过的 FM 歌曲 ID（spotify_id，最多 100 首，最近在前，先进先出淘汰）。
/// 一首歌开始播就记（不等播完），只存 ID 不存播放地址。
enum FmRecentStore {
    static let storageKey = "fmRecentIDs.v1"
    static let maxCount = 100

    static func load(defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: storageKey) ?? []
    }

    static func record(_ id: String, defaults: UserDefaults = .standard) {
        guard !id.isEmpty else { return }
        var ids = load(defaults: defaults).filter { $0 != id }
        ids.insert(id, at: 0)
        if ids.count > maxCount { ids.removeLast(ids.count - maxCount) }
        defaults.set(ids, forKey: storageKey)
    }
}

/// 首页「最近播放」货架：只存曲目元数据（不含播放地址），最多 12 首，最近在前。
enum RecentTracksStore {
    static let storageKey = "recentTracks.v1"
    static let maxCount = 12

    static func load(defaults: UserDefaults = .standard) -> [Track] {
        guard let data = defaults.data(forKey: storageKey),
              let tracks = try? JSONDecoder().decode([Track].self, from: data) else { return [] }
        return tracks
    }

    static func record(_ track: Track, defaults: UserDefaults = .standard) {
        var tracks = load(defaults: defaults).filter { $0.id != track.id }
        tracks.insert(track, at: 0)
        if tracks.count > maxCount { tracks.removeLast(tracks.count - maxCount) }
        if let data = try? JSONEncoder().encode(tracks) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

struct Track: Codable, Identifiable, Hashable {
    var id: String
    var platform: String
    var song: String
    var singer: String
    var album: String?
    var duration: Double?
    var cover: String?
    var sourceId: String?
    var selectedId: String?
    /// Other platform rows the backend matched for this song. Metadata only:
    /// the website never retries a second platform for one song, so nothing in
    /// the app may turn these into playback fallbacks.
    var alternateCandidates: [PlaybackCandidate]?
    var playable: Bool?
    var status: String?

    enum CodingKeys: String, CodingKey {
        case id, platform, song, singer, album, duration, cover, playable, status
        case sourceId = "source_id"
        case selectedId = "selected_id"
        case alternateCandidates = "candidates"
        case playbackCandidates = "playback_candidates"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? values.decode(String.self, forKey: .id) {
            id = text
        } else {
            id = String(try values.decode(Int64.self, forKey: .id))
        }
        platform = try values.decode(String.self, forKey: .platform)
        song = try values.decode(String.self, forKey: .song)
        singer = try values.decode(String.self, forKey: .singer)
        album = try values.decodeIfPresent(String.self, forKey: .album)
        duration = try values.decodeIfPresent(Double.self, forKey: .duration)
        cover = try values.decodeIfPresent(String.self, forKey: .cover)
        sourceId = (try? values.decodeIfPresent(String.self, forKey: .sourceId))
            ?? (try? values.decode(Int64.self, forKey: .sourceId)).map(String.init)
        selectedId = (try? values.decodeIfPresent(String.self, forKey: .selectedId))
            ?? (try? values.decode(Int64.self, forKey: .selectedId)).map(String.init)
        alternateCandidates = try values.decodeIfPresent([PlaybackCandidate].self, forKey: .alternateCandidates)
            ?? values.decodeIfPresent([PlaybackCandidate].self, forKey: .playbackCandidates)
        playable = try values.decodeIfPresent(Bool.self, forKey: .playable)
        status = try values.decodeIfPresent(String.self, forKey: .status)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(platform, forKey: .platform)
        try values.encode(song, forKey: .song)
        try values.encode(singer, forKey: .singer)
        try values.encodeIfPresent(album, forKey: .album)
        try values.encodeIfPresent(duration, forKey: .duration)
        try values.encodeIfPresent(cover, forKey: .cover)
        try values.encodeIfPresent(sourceId, forKey: .sourceId)
        try values.encodeIfPresent(selectedId, forKey: .selectedId)
        try values.encodeIfPresent(alternateCandidates, forKey: .alternateCandidates)
        try values.encodeIfPresent(playable, forKey: .playable)
        try values.encodeIfPresent(status, forKey: .status)
    }

    init(id: String, platform: String, song: String, singer: String,
         album: String? = nil, duration: Double? = nil, cover: String? = nil,
         sourceId: String? = nil, selectedId: String? = nil, alternateCandidates: [PlaybackCandidate]? = nil,
         playable: Bool? = nil, status: String? = nil) {
        self.id = id
        self.platform = platform
        self.song = song
        self.singer = singer
        self.album = album
        self.duration = duration
        self.cover = cover
        self.sourceId = sourceId
        self.selectedId = selectedId
        self.alternateCandidates = alternateCandidates
        self.playable = playable
        self.status = status
    }

    /// The website queues every row the API returned and only learns at play
    /// time whether a source exists; the one thing it never does is play a row
    /// the backend explicitly marked `playable: false`. So the app asks for any
    /// row except that one — including rows whose import match is recorded as
    /// missing, because the backend can still resolve them by row id (two of
    /// the 21 "missing" rows in the Spotify playlist play on the website).
    var canPlay: Bool {
        playable != false
    }
    /// The row id the API returned for this song. The website posts exactly
    /// this value as `selected_id` (`trackFromSearch` sets `selected_id:
    /// item.id`), so both clients ask the backend for the same matched row.
    var playbackSelectionID: String { selectedId ?? id }
    /// Rows shown for previews and debugging. Playback must only use
    /// `playbackSelectionID`; these are never playback fallbacks.
    var metadataSources: [PlaybackCandidate] {
        guard canPlay else { return [] }
        var candidates = alternateCandidates ?? []
        let primary = PlaybackCandidate(platform: platform, selectedID: playbackSelectionID, sourceID: sourceId)
        if !platform.isEmpty, !candidates.contains(primary) { candidates.insert(primary, at: 0) }
        return candidates
    }
    var artwork: URL? { Self.artworkURL(cover, tier: nil) }
    func artworkURL(tier: String) -> URL? { Self.artworkURL(cover, tier: tier) }
    static func artworkURL(_ value: String?, tier: String?) -> URL? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty,
              var parts = URLComponents(string: value), let host = parts.host?.lowercased(),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? ""), parts.user == nil, parts.password == nil else { return nil }
        let original = parts.url
        // UI tests serve deterministic local covers over plain HTTP; production
        // artwork URLs keep the existing HTTPS normalization below.
        if ProcessInfo.processInfo.environment["UITEST_MODE"] == "1",
           host == "127.0.0.1" || host == "localhost" { return original }
        let signedKeys = ["rs", "sig", "sign", "signature", "token", "auth", "expires", "x-amz-signature", "x-amz-credential", "x-amz-security-token", "x-goog-signature", "x-goog-credential", "x-goog-security-token"]
        if (parts.queryItems ?? []).contains(where: { signedKeys.contains($0.name.lowercased()) }) {
            if parts.scheme?.lowercased() == "http" { parts.scheme = "https" }
            return parts.url ?? original
        }
        parts.scheme = "https"
        guard let tier else { return parts.url }
        let target = tier == "large" ? 640 : (tier == "small" ? 64 : 300)
        func replace(_ pattern: String, _ replacement: String) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
            parts.path = regex.stringByReplacingMatches(in: parts.path, range: NSRange(parts.path.startIndex..., in: parts.path), withTemplate: replacement)
        }
        if host == "y.gtimg.cn" {
            let size = target >= 640 ? 800 : (target < 200 ? 120 : 300)
            replace(#"T002R\d+x\d+M000([^/]+)\.jpg$"#, "T002R\(size)x\(size)M000$1.jpg")
        } else if host == "music.126.net" || host.hasSuffix(".music.126.net") {
            var items = parts.queryItems ?? []
            items.removeAll { $0.name == "param" }
            items.append(.init(name: "param", value: "\(target)y\(target)"))
            parts.queryItems = items
        } else if host == "imge.kugou.com" {
            replace(#"/(stdmusic(?:_v2)?)/\d+/"#, "/$1/\(target)/")
        } else if host == "spotifycdn.com" || host.hasSuffix(".spotifycdn.com") || host == "scdn.co" || host.hasSuffix(".scdn.co") {
            let token = target >= 640 ? "0000b273" : (target < 200 ? "00004851" : "00001e02")
            replace(#"/image/(ab67616d)[0-9a-f]{8}([0-9a-f]{24})$"#, "/image/$1\(token)$2")
        } else if host == "i.ytimg.com" {
            let file = target >= 640 ? "maxresdefault.jpg" : (target >= 300 ? "hqdefault.jpg" : "default.jpg")
            replace(#"/(default|mqdefault|hqdefault|sddefault|maxresdefault)\.jpg$"#, "/\(file)")
        } else { return original }
        return parts.url
    }
    var thumbnail: URL? { artworkURL(tier: "medium") }

    static func == (lhs: Track, rhs: Track) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct PlaybackCandidate: Codable, Hashable {
    var platform: String
    var selectedID: String
    var sourceID: String?

    init(platform: String, selectedID: String, sourceID: String? = nil) {
        self.platform = platform
        self.selectedID = selectedID
        self.sourceID = sourceID
    }

    enum CodingKeys: String, CodingKey { case platform, id, selectedID = "selected_id", sourceID = "source_id" }

    /// `id` is decode-only (older search rows used a numeric database id).
    /// Writing an explicit encoder keeps `Codable` valid: `CodingKeys.id` has
    /// no matching stored property, so synthesis cannot produce one.
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(platform, forKey: .platform)
        try values.encode(selectedID, forKey: .selectedID)
        try values.encodeIfPresent(sourceID, forKey: .sourceID)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        platform = try values.decode(String.self, forKey: .platform)
        sourceID = try values.decodeIfPresent(String.self, forKey: .sourceID)
        if let selected = try values.decodeIfPresent(String.self, forKey: .selectedID) {
            selectedID = selected
        } else if let sourceID {
            selectedID = sourceID
        } else {
            selectedID = String(try values.decode(Int64.self, forKey: .id))
        }
    }
}

enum SearchRanking {
    static func preferOriginal(_ tracks: [Track], query: String, artist: String? = nil) -> [Track] {
        let normalizedQuery = TrackText.normalized(query)
        let normalizedArtist = TrackText.normalized(artist ?? "")
        return tracks.enumerated().sorted { lhs, rhs in
            let leftArtist = !normalizedArtist.isEmpty && TrackText.normalized(lhs.element.singer) == normalizedArtist
            let rightArtist = !normalizedArtist.isEmpty && TrackText.normalized(rhs.element.singer) == normalizedArtist
            let leftTitle = TrackText.normalized(lhs.element.song)
            let rightTitle = TrackText.normalized(rhs.element.song)
            let leftExact = leftTitle == normalizedQuery
            let rightExact = rightTitle == normalizedQuery
            if leftArtist != rightArtist { return leftArtist }
            if leftExact != rightExact { return leftExact }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}

enum TrackDeduplicator {
    static func merge(_ tracks: [Track]) -> [Track] {
        var result: [Track] = []
        for track in tracks {
            guard let index = result.firstIndex(where: { sameSong($0, track) }) else {
                result.append(track)
                continue
            }
            let existing = result[index]
            var candidates = existing.metadataSources
            for candidate in track.metadataSources {
                if let match = candidates.firstIndex(where: {
                    $0.platform == candidate.platform && $0.selectedID == candidate.selectedID
                }) {
                    if candidates[match].sourceID == nil { candidates[match].sourceID = candidate.sourceID }
                } else {
                    candidates.append(candidate)
                }
            }
            result[index].alternateCandidates = candidates
            if (existing.cover?.isEmpty != false), let cover = track.cover, !cover.isEmpty {
                result[index].cover = cover
            }
            if (existing.album?.isEmpty != false), let album = track.album, !album.isEmpty {
                result[index].album = album
            }
            if existing.duration == nil { result[index].duration = track.duration }
            result[index].playable = existing.playable != false && track.playable != false
        }
        return result
    }

    private static func sameSong(_ lhs: Track, _ rhs: Track) -> Bool {
        if lhs.platform == rhs.platform && lhs.playbackSelectionID == rhs.playbackSelectionID { return true }
        guard TrackText.normalized(lhs.song) == TrackText.normalized(rhs.song),
              TrackText.normalized(lhs.singer) == TrackText.normalized(rhs.singer),
              let leftDuration = lhs.duration, let rightDuration = rhs.duration else { return false }
        return abs(leftDuration - rightDuration) <= 3
    }

}

enum SearchGrouping {
    static func groups(for tracks: [Track], query: String) -> [SearchGroup] {
        let normalizedQuery = TrackText.normalized(query)
        guard !normalizedQuery.isEmpty else { return [] }
        let best = tracks.first {
            TrackText.normalized($0.song) == normalizedQuery || TrackText.normalized($0.singer) == normalizedQuery
        } ?? tracks.first
        return [
            SearchGroup(title: "最佳匹配", tracks: best.map { [$0] } ?? []),
            SearchGroup(title: "歌曲", tracks: tracks),
            SearchGroup(title: "专辑", names: unique(tracks.compactMap(\.album))),
            SearchGroup(title: "音乐人", names: unique(tracks.map(\.singer)))
        ].filter { !$0.tracks.isEmpty || !$0.names.isEmpty }
    }

    /// Songs credited to one artist row. A row's `singer` can list several
    /// names ("周杰伦/袁咏琳", "A & B", "A feat. B"); a track belongs to the
    /// artist when the whole credit line matches or any single credited name
    /// does, so the artist page shows that artist's songs and nothing else.
    static func tracks(forArtist name: String, in tracks: [Track]) -> [Track] {
        let wanted = TrackText.normalized(name)
        guard !wanted.isEmpty else { return [] }
        return tracks.filter { track in
            TrackText.normalized(track.singer) == wanted
                || artistCredits(track.singer).contains(wanted)
        }
    }

    private static let creditSplitter = try! NSRegularExpression(
        pattern: "(?i)\\b(?:feat\\.?|ft\\.?|featuring)\\b"
    )

    private static func artistCredits(_ value: String) -> [String] {
        var pieces: [String] = []
        for part in value.components(separatedBy: CharacterSet(charactersIn: "/、,，&;；")) {
            let whole = NSRange(part.startIndex..<part.endIndex, in: part)
            var cursor = part.startIndex
            for match in creditSplitter.matches(in: part, range: whole) {
                guard let range = Range(match.range, in: part) else { continue }
                pieces.append(String(part[cursor..<range.lowerBound]))
                cursor = range.upperBound
            }
            pieces.append(String(part[cursor...]))
        }
        return pieces.map { TrackText.normalized($0) }.filter { !$0.isEmpty }
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter {
            let name = TrackText.normalized($0)
            return !name.isEmpty && seen.insert(name).inserted
        }
    }
}

/// One artist row on the search page.
struct ArtistSummary: Decodable, Identifiable, Hashable {
    var platform: String
    var id: String
    var name: String
    var cover: String?
    var albumCount: Int?
    var songCount: Int?

    private enum CodingKeys: String, CodingKey { case platform, id, name, cover, album_count, song_count }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        platform = try values.decode(String.self, forKey: .platform)
        if let text = try? values.decode(String.self, forKey: .id) {
            id = text
        } else {
            id = String(try values.decode(Int64.self, forKey: .id))
        }
        name = try values.decode(String.self, forKey: .name)
        cover = try values.decodeIfPresent(String.self, forKey: .cover)
        albumCount = try values.decodeIfPresent(Int.self, forKey: .album_count)
        songCount = try values.decodeIfPresent(Int.self, forKey: .song_count)
    }
}

struct ArtistSearchResponse: Decodable { var artists: [ArtistSummary] }

/// An artist page: the artist plus the songs the catalog lists for it.
struct ArtistDetail: Decodable {
    var platform: String
    var id: String
    var name: String
    var cover: String?
    var tracks: [Track]
    var incomplete: Bool?
    var warnings: [String]?

    var needsHotListRetry: Bool { incomplete == true || !(warnings ?? []).isEmpty }
    var hotListNotice: String {
        if needsHotListRetry { return "部分热门歌曲暂未加载，已显示 \(tracks.count) 首，可重试。" }
        if tracks.isEmpty { return "没有找到符合条件的原版热门歌曲" }
        return "仅找到 \(tracks.count) 首符合条件的热门歌曲"
    }
    var hotListErrorNotice: String { "艺人热门歌曲暂时无法加载，已显示 \(tracks.count) 首，可重试。" }
}

struct SearchGroup: Identifiable {
    var title: String
    var tracks: [Track] = []
    var names: [String] = []
    var id: String { title }
}

private enum TrackText {
    static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "zh_Hans_CN"))
            .split(whereSeparator: {
                $0.unicodeScalars.allSatisfy {
                    CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols).contains($0)
                }
            })
            .joined()
    }
}

struct Platform: Decodable, Identifiable, Hashable {
    var id: String
    var label: String
}

struct HomeResponse: Decodable {
    var tracks: [Track]
    var mood: String?
    var playlists: [HomePlaylist]?
}

struct HomePlaylist: Decodable, Identifiable {
    var id: String
    var name: String
    var cover: String?
    var platform: String?
    var url: String?
}

struct SearchResponse: Decodable {
    var tracks: [Track]
    init(from decoder: Decoder) throws {
        if let tracks = try? [Track](from: decoder) { self.tracks = tracks; return }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let items = try container.decodeIfPresent([Track].self, forKey: .tracks) {
            tracks = items
        } else if let items = try container.decodeIfPresent([Track].self, forKey: .songs) {
            tracks = items
        } else {
            tracks = []
        }
    }
    private enum CodingKeys: String, CodingKey { case tracks, songs }
}
struct ContinueResponse: Decodable { var tracks: [Track]; var station: String? }
struct ContinueRequest: Encodable {
    var platform: String
    var seedId: String
    var seedIds: [String]
    var station: String?
    var exclude: [String]
    var limit = 10
    enum CodingKeys: String, CodingKey {
        case platform, station, exclude, limit
        case seedId = "seed_id"
        case seedIds = "seed_ids"
    }
}
struct TracksResponse: Decodable { var items: [Track] }
struct PlaylistResponse: Decodable { var playlists: [PlaylistSummary] }
struct PlaylistSummary: Decodable, Identifiable {
    var id: String
    var name: String
    var cover: String?
    var trackCount: Int?
    enum CodingKeys: String, CodingKey { case id, name, cover; case trackCount = "track_count" }
}
struct PlaylistDetail: Decodable {
    var id: String
    var name: String
    var cover: String?
    var items: [Track]
    private enum CodingKeys: String, CodingKey { case id, name, cover, items }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        cover = try container.decodeIfPresent(String.self, forKey: .cover)
        if let direct = try? container.decode([Track].self, forKey: .items) {
            items = direct
        } else {
            items = try container.decode(TracksResponse.self, forKey: .items).items
        }
    }
}
/// The quality tiers the website accepts (`components/player/ListeningSettings.vue`).
/// The website keeps the chosen tier in its own localStorage and never sends
/// it to the backend, so the app cannot read Ken's value from the API. Until
/// Ken confirms it, `siteQuality` is the value in `stores/status.js` on a
/// fresh browser; it is deliberately NOT a local UserDefaults preference and
/// there is no in-app picker: both clients must use the same outside choice.
enum PlaybackQuality: String {
    case standard, high, lossless, hires

    /// Verbatim default from `stores/status.js:56` (`quality: "high"`).
    /// Replace only after Ken confirms the value stored in his browser.
    static let siteQuality: PlaybackQuality = .high

    var isLossless: Bool {
        Self.losslessTiers.contains(rawValue)
    }
    static let losslessTiers: [String] = ["lossless", "hires", "hi-res"]
}

struct PlaybackRequest: Encodable {
    var platform: String
    var query: String
    var selectedId: String
    var quality: String
    var streamingMode: String? = nil
    /// Only sent on mobile data: the Worker caps at CD lossless only when
    /// net=cellular; Wi-Fi/unknown omits the key (= uncapped).
    var net: String? = nil
    /// FM ephemeral synthetic row metadata (web fm.js sends these too): used
    /// by the Worker for candidate identity and trial-clip duration checks.
    var title: String? = nil
    var artist: String? = nil
    var album: String? = nil
    var duration: Double? = nil
    enum CodingKeys: String, CodingKey {
        case platform, query, quality, title, artist, album, duration
        case selectedId = "selected_id"
        case streamingMode = "streaming_mode"
        case includeCover = "include_cover"
        case net
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(platform, forKey: .platform)
        try values.encode(query, forKey: .query)
        try values.encode(selectedId, forKey: .selectedId)
        try values.encode(quality, forKey: .quality)
        try values.encode(streamingMode, forKey: .streamingMode)
        try values.encode(false, forKey: .includeCover)
        try values.encodeIfPresent(net, forKey: .net)
        try values.encodeIfPresent(title, forKey: .title)
        try values.encodeIfPresent(artist, forKey: .artist)
        try values.encodeIfPresent(album, forKey: .album)
        try values.encodeIfPresent(duration, forKey: .duration)
    }
}
struct PlaybackTask: Decodable {
    var id: String
    var status: String
    var platform: String?
    var trackId: String?
    var selectedId: String?
    var duration: Double?
    var audioURL: String?
    var streamingURL: String?
    var streamingMode: String?
    var alacSourceURL: String?
    var quality: String?
    var bitrate: Int?
    var byteSize: Int64?
    var contentType: String?
    var format: String?
    var errorCode: String?
    var error: String?
    var reason: String?
    var timeout: Bool?
    var unavailableStatus: String?
    enum CodingKeys: String, CodingKey {
        case id, status, error, quality, format, bitrate, duration, platform, reason, timeout
        case unavailableStatus = "availability_status"
        case trackId = "track_id"
        case selectedId = "selected_id"
        case byteSize = "byte_size"
        case contentType = "content_type"
        case audioURL = "audio_url"
        case streamingURL = "streaming_url"
        case streamingMode = "streaming_mode"
        case alacSourceURL = "alac_source_url"
        case errorCode = "error_code"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? container.decode(String.self, forKey: .id) {
            id = text
        } else {
            id = String(try container.decode(Int64.self, forKey: .id))
        }
        status = try container.decode(String.self, forKey: .status)
        platform = try container.decodeIfPresent(String.self, forKey: .platform)
        trackId = try container.decodeIfPresent(String.self, forKey: .trackId)
        selectedId = try container.decodeIfPresent(String.self, forKey: .selectedId)
        duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        audioURL = try container.decodeIfPresent(String.self, forKey: .audioURL)
        streamingURL = try container.decodeIfPresent(String.self, forKey: .streamingURL)
        streamingMode = try container.decodeIfPresent(String.self, forKey: .streamingMode)
        alacSourceURL = try container.decodeIfPresent(String.self, forKey: .alacSourceURL)
        quality = try container.decodeIfPresent(String.self, forKey: .quality)
        bitrate = try container.decodeIfPresent(Int.self, forKey: .bitrate)
        byteSize = try container.decodeIfPresent(Int64.self, forKey: .byteSize)
        contentType = try container.decodeIfPresent(String.self, forKey: .contentType)
        format = try container.decodeIfPresent(String.self, forKey: .format)
        errorCode = try container.decodeIfPresent(String.self, forKey: .errorCode)
        error = try container.decodeIfPresent(String.self, forKey: .error)
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
        timeout = try container.decodeIfPresent(Bool.self, forKey: .timeout)
        unavailableStatus = try container.decodeIfPresent(String.self, forKey: .unavailableStatus)

    }

    var isDefinitivelyUnplayable: Bool {
        if unavailableStatus == "temporary" || timeout == true { return false }
        if unavailableStatus == "unavailable" { return true }
        return status == "failed" && errorCode == "unplayable"
    }
    var isRetryableFailure: Bool { unavailableStatus == "temporary" || status == "retryable" || errorCode == "temporary" || timeout == true }

    /// App.vue:339-348 `waitForReady`, for the app's own player: a completed
    /// task is ready, and a growing task only when the website considers its
    /// bytes natively decodable (plain FLAC/MP3, never the wasm packet stream).
    var isReadyForNativePlayback: Bool {
        if status == "completed" { return true }
        guard status == "streaming", streamingMode != "wasm_alac" else { return false }
        let tier = quality?.lowercased() ?? ""
        let container = format?.lowercased() ?? ""
        let progressive = container == "flac" || container == "mp3"
        if PlaybackQuality.losslessTiers.contains(tier), !progressive { return false }
        return true
    }

    func nativeAudioURL(relativeTo base: URL) -> URL? {
        guard isReadyForNativePlayback else { return nil }
        // The website's native path always plays `audio_url`. `alac_source_url`
        // only feeds its WebAssembly packet transport, which the app never
        // requests, so it must never become the app's audio URL.
        guard let path = audioURL, !path.isEmpty else { return nil }
        let root = base.appendingPathComponent("")
        guard let url = URL(string: path, relativeTo: root)?.absoluteURL,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.host != nil, url.user == nil else { return nil }
        let audioPath = "/playbacks/\(id)/audio"
        if url.host == base.host && url.port == base.port && url.scheme == base.scheme &&
            (components.path == base.path + audioPath || components.path == base.path + audioPath + "/source") {
            var items = components.queryItems ?? []
            items.removeAll { $0.name == "v" }
            items.append(URLQueryItem(name: "v", value: id))
            components.queryItems = items
        }
        return components.url
    }
}
struct PlaybackStatusResponse: Decodable {
    var task: PlaybackTask
    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self),
           var wrapped = try container.decodeIfPresent(PlaybackTask.self, forKey: .task)
            ?? container.decodeIfPresent(PlaybackTask.self, forKey: .playback) {
            if let envelope = try? container.decode(PlaybackEnvelope.self, forKey: .playback) {
                wrapped.unavailableStatus = envelope.availabilityStatus ?? wrapped.unavailableStatus
                wrapped.timeout = envelope.timeout ?? wrapped.timeout
                wrapped.reason = envelope.reason ?? wrapped.reason
                wrapped.errorCode = envelope.errorCode ?? wrapped.errorCode
                wrapped.error = envelope.error ?? wrapped.error
            }
            task = wrapped
        } else {
            task = try PlaybackTask(from: decoder)
        }
    }
    private enum CodingKeys: String, CodingKey { case task, playback }
}
private struct PlaybackEnvelope: Decodable {
    var availabilityStatus: String?
    var errorCode: String?
    var error: String?
    var reason: String?
    var timeout: Bool?
    enum CodingKeys: String, CodingKey { case error, reason, timeout; case availabilityStatus = "availability_status"; case errorCode = "error_code" }
}
struct Lyrics: Decodable {
    var available: Bool
    var plain: String?
    var translation: String?
    var words: [LyricLine]?

    var timedLines: [LyricLine] {
        if let words, !words.isEmpty { return words }
        guard let plain, !plain.isEmpty else { return [] }
        let pattern = #"^\[([0-9]{2}):([0-9]{2})(?:\.([0-9]{1,3}))?\](.*)$"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        func stamp(_ text: String, _ match: NSTextCheckingResult) -> Double? {
            guard let minutesRange = Range(match.range(at: 1), in: text),
                  let secondsRange = Range(match.range(at: 2), in: text),
                  let minutes = Double(text[minutesRange]),
                  let seconds = Double(text[secondsRange]) else { return nil }
            var fraction = 0.0
            if let fractionRange = Range(match.range(at: 3), in: text) {
                let digits = String(text[fractionRange])
                fraction = (Double(digits) ?? 0) / pow(10, Double(digits.count))
            }
            return minutes * 60 + seconds + fraction
        }
        var lines: [LyricLine] = []
        let textLines = plain.components(separatedBy: .newlines)
        for (index, text) in textLines.enumerated() {
            let whole = NSRange(text.startIndex..<text.endIndex, in: text)
            guard let match = expression.firstMatch(in: text, range: whole),
                  let textRange = Range(match.range(at: 4), in: text),
                  let start = stamp(text, match) else { continue }
            let nextStart = textLines.dropFirst(index + 1).compactMap { candidate -> Double? in
                let range = NSRange(candidate.startIndex..<candidate.endIndex, in: candidate)
                guard let candidateMatch = expression.firstMatch(in: candidate, range: range) else { return nil }
                return stamp(candidate, candidateMatch)
            }.first ?? start + 5
            let lyric = String(text[textRange]).trimmingCharacters(in: .whitespaces)
            lines.append(LyricLine(start: start, end: max(start, nextStart - 0.02), words: [LyricWord(start: start, end: nextStart, text: lyric)]))
        }
        return lines
    }
}
/// Which lyric line the playhead is on. The last line whose start has passed
/// is current, so a line stays highlighted through the small gaps between
/// timestamps, before the first line, and after the last one.
enum LyricTimeline {
    static func index(at position: Double, in lines: [LyricLine]) -> Int {
        guard !lines.isEmpty, position.isFinite else { return 0 }
        var current = 0
        for (offset, line) in lines.enumerated() {
            if line.start <= position { current = offset } else { break }
        }
        return current
    }
}

// `/api/v1/lyrics` `words` timings (`start`, `end`, and each word tuple) are milliseconds.
// `plain` LRC timestamps are parsed separately below and are already seconds.
struct LyricLine: Decodable {
    var start: Double
    var end: Double
    var words: [LyricWord]
    var text: String { words.map(\.text).joined() }

    init(start: Double, end: Double, words: [LyricWord]) {
        self.start = start
        self.end = end
        self.words = words
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        start = try values.decode(Double.self, forKey: .start) / 1000
        end = try values.decode(Double.self, forKey: .end) / 1000
        if let timedWords = try? values.decode([LyricWord].self, forKey: .words) {
            words = timedWords
        } else {
            let plain = try values.decode(String.self, forKey: .text)
            words = [LyricWord(start: start, end: end, text: plain)]
        }
    }

    private enum CodingKeys: String, CodingKey { case start, end, words, text }
}
struct LyricWord: Decodable {
    var start: Double
    var end: Double
    var text: String
    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        start = try container.decode(Double.self) / 1000
        end = try container.decode(Double.self) / 1000
        text = try container.decode(String.self)
    }

    init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

enum LibraryStore {
    private static let favoritesKey = "apu.favorite.tracks"
    private static let playlistsKey = "apu.playlists"
    static var favorites: [Track] {
        get { decode(Track.self, key: favoritesKey) }
        set { try? saveFavorites(newValue) }
    }
    static var playlists: [LocalPlaylist] {
        get { decode(LocalPlaylist.self, key: playlistsKey) }
        set { try? encode(newValue, key: playlistsKey) }
    }
    static func saveFavorites(_ tracks: [Track]) throws {
        try encode(tracks, key: favoritesKey)
    }
    private static func decode<T: Decodable>(_ type: T.Type, key: String) -> [T] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([T].self, from: data)) ?? []
    }
    private static func encode<T: Encodable>(_ items: [T], key: String) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(items), forKey: key)
    }
}

@MainActor
final class FavoriteLibrary: ObservableObject {
    @Published private(set) var tracks = LibraryStore.favorites
    @Published var errorMessage: String?

    func contains(_ track: Track) -> Bool { tracks.contains(track) }

    /// The heart fills immediately, exactly like Apple Music. A failed write
    /// restores the previous list and says so, so the button never lies.
    func toggle(_ track: Track) {
        let previous = tracks
        if let index = tracks.firstIndex(of: track) { tracks.remove(at: index) }
        else { tracks.insert(track, at: 0) }
        commit(previous)
    }
    func add(_ track: Track) {
        guard !contains(track) else { return }
        let previous = tracks
        tracks.insert(track, at: 0)
        commit(previous)
    }
    func remove(at offsets: IndexSet) {
        let previous = tracks
        tracks.remove(atOffsets: offsets)
        commit(previous)
    }
    func refresh() { tracks = LibraryStore.favorites }

    private func commit(_ previous: [Track]) {
        do { try LibraryStore.saveFavorites(tracks) }
        catch {
            tracks = previous
            errorMessage = "没能保存到「喜欢的歌曲」，请重试。"
        }
    }
}
struct LocalPlaylist: Codable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var tracks: [Track]
}

struct DownloadedTrack: Codable, Identifiable {
    var track: Track
    var filename: String
    var id: String { track.id }
}

enum DownloadStoreError: LocalizedError {
    /// A download for a track that already has a saved file tried to land
    /// without permission to replace it.
    case alreadyDownloaded

    var errorDescription: String? {
        switch self {
        case .alreadyDownloaded: return "这首歌已经下载过了"
        }
    }
}

enum DownloadStore {
    private static let key = "apu.downloaded.tracks"
    private static let lock = NSLock()
    private static let failureKey = "apu.download.failures"
    static let failureNotification = Notification.Name("ApuMusic.downloadFailure")
    /// Posted after the stored download list changes, so views can refresh a
    /// cached index instead of touching the filesystem from their body.
    static let changeNotification = Notification.Name("ApuMusic.downloadChanged")
    private static var records: [DownloadedTrack] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
            return (try? JSONDecoder().decode([DownloadedTrack].self, from: data)) ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }
    static var tracks: [DownloadedTrack] {
        lock.lock()
        defer { lock.unlock() }
        return records.filter { FileManager.default.fileExists(atPath: fileURL($0).path) }
    }
    static func fileURL(_ item: DownloadedTrack) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(item.filename)
    }
    static func localURL(for track: Track) -> URL? {
        guard let item = tracks.first(where: { $0.track.id == track.id }) else { return nil }
        return fileURL(item)
    }
    static func add(_ track: Track, file: URL, replaceExisting: Bool = false) throws {
        // A file the user already has is never deleted or overwritten unless the
        // caller explicitly asked to replace it (the “重新下载” action). A first
        // download, a background-completion and the repair pass all pass
        // replaceExisting = false, so a normal file survives them untouched.
        lock.lock()
        var updated = records
        let replaced = updated.filter { $0.track.id == track.id }
        if !replaceExisting, !replaced.isEmpty {
            lock.unlock()
            throw DownloadStoreError.alreadyDownloaded
        }
        let destination = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("\(UUID().uuidString).\(file.pathExtension)")
        do {
            try FileManager.default.copyItem(at: file, to: destination)
        } catch {
            lock.unlock()
            throw error
        }
        updated.removeAll { $0.track.id == track.id }
        updated.insert(DownloadedTrack(track: track, filename: destination.lastPathComponent), at: 0)
        records = updated
        lock.unlock()
        for item in replaced { try? FileManager.default.removeItem(at: fileURL(item)) }
        // Never post while holding the lock: observers read `tracks` back.
        NotificationCenter.default.post(name: changeNotification, object: nil)
    }
    static func remove(_ item: DownloadedTrack) {
        lock.lock()
        records.removeAll { $0.filename == item.filename }
        lock.unlock()
        try? FileManager.default.removeItem(at: fileURL(item))
        NotificationCenter.default.post(name: changeNotification, object: nil)
    }

    static func recordFailure(for track: Track, message: String) {
        lock.lock()
        var failures = UserDefaults.standard.dictionary(forKey: failureKey) as? [String: String] ?? [:]
        failures[track.id] = message
        UserDefaults.standard.set(failures, forKey: failureKey)
        lock.unlock()
        NotificationCenter.default.post(name: failureNotification, object: nil)
    }

    static func consumeFailures() -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        let failures = UserDefaults.standard.dictionary(forKey: failureKey) as? [String: String] ?? [:]
        UserDefaults.standard.removeObject(forKey: failureKey)
        return failures
    }
}
