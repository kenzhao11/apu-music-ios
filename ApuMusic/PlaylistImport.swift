import Foundation
import SwiftUI

/* ------------------------------------------------------------------ */
/* Playlist import: the app sends the public link to the backend, the  */
/* backend resolves the collection and matches every song onto a       */
/* playable source. Nothing is written server-side; the result becomes  */
/* a local playlist. The platform is never shown to the user.          */
/* ------------------------------------------------------------------ */

enum PlaylistImportError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case let .message(text): return text
        }
    }
}

struct ImportedItem: Codable {
    var platform: String
    var id: String
    var song: String
    var singer: String
    var album: String?
    var duration: Double?
    var cover: String?

    enum CodingKeys: String, CodingKey { case platform, id, song, singer, album, duration, cover }

    init(platform: String, id: String, song: String, singer: String,
         album: String? = nil, duration: Double? = nil, cover: String? = nil) {
        self.platform = platform
        self.id = id
        self.song = song
        self.singer = singer
        self.album = album
        self.duration = duration
        self.cover = cover
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? values.decode(String.self, forKey: .id) {
            id = text
        } else {
            id = String(try values.decode(Int64.self, forKey: .id))
        }
        platform = try values.decodeIfPresent(String.self, forKey: .platform) ?? ""
        song = try values.decodeIfPresent(String.self, forKey: .song) ?? ""
        singer = try values.decodeIfPresent(String.self, forKey: .singer) ?? ""
        album = try values.decodeIfPresent(String.self, forKey: .album)
        duration = try values.decodeIfPresent(Double.self, forKey: .duration)
        cover = try values.decodeIfPresent(String.self, forKey: .cover)
    }
}

struct ImportedCollection: Decodable {
    var platform: String?
    var id: String?
    var title: String?
    var cover: String?
    var sourceUrl: String?
    var items: [ImportedItem]
    var truncated: Bool?
    var note: String?

    enum CodingKeys: String, CodingKey {
        case platform, id, title, cover, items, truncated, note
        case sourceUrl = "source_url"
    }

    init(platform: String? = nil, id: String? = nil, title: String? = nil,
         cover: String? = nil, sourceUrl: String? = nil, items: [ImportedItem],
         truncated: Bool? = nil, note: String? = nil) {
        self.platform = platform
        self.id = id
        self.title = title
        self.cover = cover
        self.sourceUrl = sourceUrl
        self.items = items
        self.truncated = truncated
        self.note = note
    }
}

struct ImportedCandidate: Decodable {
    var platform: String
    var id: String
    var song: String
    var singer: String
    var album: String?
    var duration: Double?
    var cover: String?

    enum CodingKeys: String, CodingKey { case platform, id, song, singer, album, duration, cover }

    init(platform: String, id: String, song: String, singer: String,
         album: String? = nil, duration: Double? = nil, cover: String? = nil) {
        self.platform = platform
        self.id = id
        self.song = song
        self.singer = singer
        self.album = album
        self.duration = duration
        self.cover = cover
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? values.decode(String.self, forKey: .id) {
            id = text
        } else {
            id = String(try values.decode(Int64.self, forKey: .id))
        }
        platform = try values.decodeIfPresent(String.self, forKey: .platform) ?? ""
        song = try values.decodeIfPresent(String.self, forKey: .song) ?? ""
        singer = try values.decodeIfPresent(String.self, forKey: .singer) ?? ""
        album = try values.decodeIfPresent(String.self, forKey: .album)
        duration = try values.decodeIfPresent(Double.self, forKey: .duration)
        cover = try values.decodeIfPresent(String.self, forKey: .cover)
    }
}

struct MatchedImportItem: Decodable {
    var platform: String?
    var id: String?
    var song: String
    var singer: String
    var album: String?
    var duration: Double?
    var cover: String?
    var status: String?
    var candidates: [ImportedCandidate]?

    init(platform: String? = nil, id: String? = nil, song: String = "", singer: String = "",
         album: String? = nil, duration: Double? = nil, cover: String? = nil,
         status: String? = nil, candidates: [ImportedCandidate]? = nil) {
        self.platform = platform
        self.id = id
        self.song = song
        self.singer = singer
        self.album = album
        self.duration = duration
        self.cover = cover
        self.status = status
        self.candidates = candidates
    }

    enum CodingKeys: String, CodingKey { case platform, id, song, singer, album, duration, cover, status, candidates }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        platform = try values.decodeIfPresent(String.self, forKey: .platform)
        id = (try? values.decodeIfPresent(String.self, forKey: .id))
            ?? (try? values.decode(Int64.self, forKey: .id)).map(String.init)
        song = try values.decodeIfPresent(String.self, forKey: .song) ?? ""
        singer = try values.decodeIfPresent(String.self, forKey: .singer) ?? ""
        album = try values.decodeIfPresent(String.self, forKey: .album)
        duration = try values.decodeIfPresent(Double.self, forKey: .duration)
        cover = try values.decodeIfPresent(String.self, forKey: .cover)
        status = try values.decodeIfPresent(String.self, forKey: .status)
        candidates = try values.decodeIfPresent([ImportedCandidate].self, forKey: .candidates)
    }
}

struct ImportMatchCounts: Decodable {
    var matched: Int?
    var total: Int?
}

struct ImportMatchResponse: Decodable {
    var items: [MatchedImportItem]
    var matches: ImportMatchCounts?
}

struct ImportOutcome {
    var playlist: LocalPlaylist
    var platform: String?
    var resolvedCount: Int
    var matched: Int
    var total: Int
    var skipped: Int
    var truncated: Bool
}

enum PlaylistImporter {
    /// Other platforms retain the backend's 60-song cap; Spotify is limited
    /// to the first 50 resolved items by the build11 product specification.
    static let matchLimit = 60

    static func itemsForMatching(collection: ImportedCollection) throws -> [ImportedItem] {
        guard !Build11Policy.isQishuiPlatform(collection.platform) else {
            throw PlaylistImportError.message("汽水音乐歌单导入暂未开放。")
        }
        let platform = collection.platform?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let limit = platform == "spotify" ? 50 : matchLimit
        return Array(collection.items.prefix(limit))
    }

    static func resolve(link: String) async throws -> ImportedCollection {
        var components = URLComponents(url: try MusicAPI.endpoint("collections/resolve"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "url", value: link)]
        guard let url = components.url else { throw PlaylistImportError.message("链接无法识别，请重新复制") }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpShouldHandleCookies = true
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        do {
            return try JSONDecoder().decode(ImportedCollection.self, from: data)
        } catch {
            throw PlaylistImportError.message("歌单内容无法读取，请换一个公开歌单链接")
        }
    }

    static func match(items: [ImportedItem]) async throws -> ImportMatchResponse {
        var request = URLRequest(url: try MusicAPI.endpoint("collections/match"), timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpShouldHandleCookies = true
        request.httpBody = try JSONEncoder().encode(MatchRequest(items: items))
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        do {
            return try JSONDecoder().decode(ImportMatchResponse.self, from: data)
        } catch {
            throw PlaylistImportError.message("歌曲匹配结果无法读取，请重试")
        }
    }

    /// Songs per /collections/match request. One request cannot search
    /// a whole playlist: each search fans out to several upstream
    /// fetches and the Worker caps a request at ~50 subrequests, which
    /// a 40-song single shot burns within the first ~3 songs (the rest
    /// used to come back as false "not found" on production).
    static let matchBatchSize = 4

    /// Match every item in small batches, retrying rows the server
    /// deferred （搜索失败/预算不足） in later rounds until all rows have
    /// a definite answer or a full round makes no progress. Reports
    /// resolved/total after each batch for the progress label.
    static func matchAll(
        items: [ImportedItem],
        onProgress: ((Int, Int) -> Void)? = nil,
        fetch: ([ImportedItem]) async throws -> [MatchedImportItem]
    ) async throws -> [MatchedImportItem] {
        guard !items.isEmpty else { return [] }
        var rows: [MatchedImportItem?] = Array(repeating: nil, count: items.count)
        var pending = Array(items.indices)
        var stalls = 0
        while !pending.isEmpty && stalls < 5 {
            let roundStart = pending.count
            var retry: [Int] = []
            var cursor = 0
            while cursor < pending.count {
                let batchIdx = Array(pending[cursor..<min(cursor + matchBatchSize, pending.count)])
                let batchRows = try await fetch(batchIdx.map { items[$0] })
                var covered = Set<Int>()
                for (position, row) in batchRows.enumerated() where position < batchIdx.count {
                    let index = batchIdx[position]
                    rows[index] = row
                    covered.insert(index)
                    if row.status == "deferred" { retry.append(index) }
                }
                for index in batchIdx where !covered.contains(index) {
                    retry.append(index)
                }
                cursor += matchBatchSize
                let done = rows.filter { $0 != nil && $0!.status != "deferred" }.count
                onProgress?(done, items.count)
            }
            stalls = retry.count >= roundStart ? stalls + 1 : 0
            pending = retry
        }
        return items.indices.map { index in
            if let row = rows[index] { return row }
            let item = items[index]
            return MatchedImportItem(platform: item.platform, id: item.id, song: item.song, singer: item.singer, album: item.album, duration: item.duration, cover: item.cover, status: "deferred", candidates: [])
        }
    }

    static func matchAll(
        items: [ImportedItem],
        onProgress: ((Int, Int) -> Void)? = nil
    ) async throws -> [MatchedImportItem] {
        try await matchAll(items: items, onProgress: onProgress) { batch in
            try await match(items: batch).items
        }
    }

    static func buildPlaylist(collection: ImportedCollection, onProgress: ((Int, Int) -> Void)? = nil) async throws -> ImportOutcome {
        let expected = try itemsForMatching(collection: collection)
        guard !expected.isEmpty else {
            throw PlaylistImportError.message("这个歌单是空的，没有可导入的歌曲")
        }
        let matchedRows = try await matchAll(items: expected, onProgress: onProgress)
        // Partial import: matched rows become playable tracks; rows without
        // a trustworthy candidate stay in the playlist as grey placeholders
        // (playable == false) that 「重新匹配」 can retry later. An import is
        // only refused when there is nothing at all to show.
        let built = playlistTracks(from: matchedRows, fallbackCover: collection.cover)
        guard !built.tracks.isEmpty else {
            throw PlaylistImportError.message("这个歌单没有可导入的歌曲")
        }
        let name = (collection.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let playlist = LocalPlaylist(name: name.isEmpty ? "导入的歌单" : name, tracks: built.tracks)
        return ImportOutcome(
            playlist: playlist,
            platform: collection.platform,
            resolvedCount: expected.count,
            matched: built.matched,
            total: max(expected.count, built.matched + built.missing),
            skipped: built.missing,
            truncated: (collection.truncated ?? false) || collection.items.count > expected.count
        )
    }

    /// Pure mapping, so the import decision is testable without a network.
    /// Only `status == "matched"` rows with a candidate become tracks; the
    /// first candidate is the backend's own ranking (joox always last), and
    /// nothing here retries a second platform at play time.
    static func tracks(from rows: [MatchedImportItem], fallbackCover: String?)
        -> (tracks: [Track], matched: Int, skipped: Int) {
        var tracks: [Track] = []
        var seen = Set<String>()
        var matched = 0
        var skipped = 0
        for row in rows {
            guard row.status == "matched",
                  let candidate = row.candidates?.first,
                  !candidate.id.isEmpty,
                  !candidate.platform.isEmpty else {
                skipped += 1
                continue
            }
            let key = "\(candidate.platform):\(candidate.id)"
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            matched += 1
            let cover = [candidate.cover, row.cover, fallbackCover]
                .compactMap { $0 }
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            tracks.append(Track(
                id: candidate.id,
                platform: candidate.platform,
                song: row.song.isEmpty ? candidate.song : row.song,
                singer: row.singer.isEmpty ? candidate.singer : row.singer,
                album: row.album?.isEmpty == true ? nil : row.album,
                duration: row.duration ?? candidate.duration,
                cover: cover,
                sourceId: candidate.id,
                selectedId: candidate.id
            ))
        }
        return (tracks, matched, skipped)
    }

    /// Playlist rows for an import: playable tracks in row order, plus a
    /// grey placeholder (`playable == false`, status = the backend's
    /// missing/review/deferred) for every row without a trustworthy
    /// candidate, so nothing silently vanishes and 「重新匹配」 has
    /// something to retry. Duplicate playable candidates collapse exactly
    /// like `tracks(from:)`.
    static func playlistTracks(from rows: [MatchedImportItem], fallbackCover: String?)
        -> (tracks: [Track], matched: Int, missing: Int) {
        var tracks: [Track] = []
        var seenCandidates = Set<String>()
        var seenPlaceholders = Set<String>()
        var matched = 0
        var missing = 0
        for row in rows {
            if row.status == "matched",
               let candidate = row.candidates?.first,
               !candidate.id.isEmpty,
               !candidate.platform.isEmpty {
                let key = "\(candidate.platform):\(candidate.id)"
                guard !seenCandidates.contains(key) else { continue }
                seenCandidates.insert(key)
                matched += 1
                let cover = [candidate.cover, row.cover, fallbackCover]
                    .compactMap { $0 }
                    .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                tracks.append(Track(
                    id: candidate.id,
                    platform: candidate.platform,
                    song: row.song.isEmpty ? candidate.song : row.song,
                    singer: row.singer.isEmpty ? candidate.singer : row.singer,
                    album: row.album?.isEmpty == true ? nil : row.album,
                    duration: row.duration ?? candidate.duration,
                    cover: cover,
                    sourceId: candidate.id,
                    selectedId: candidate.id
                ))
            } else {
                missing += 1
                let sourceId = row.id ?? ""
                let baseId = sourceId.isEmpty ? "import-missing-\(tracks.count)" : "import-missing-\(sourceId)"
                var placeholderId = baseId
                var suffix = 2
                while seenPlaceholders.contains(placeholderId) {
                    placeholderId = "\(baseId)-\(suffix)"
                    suffix += 1
                }
                seenPlaceholders.insert(placeholderId)
                tracks.append(Track(
                    id: placeholderId,
                    platform: row.platform ?? "",
                    song: row.song,
                    singer: row.singer,
                    album: row.album,
                    duration: row.duration,
                    cover: row.cover ?? fallbackCover,
                    sourceId: sourceId.isEmpty ? nil : sourceId,
                    playable: false,
                    status: row.status ?? "missing"
                ))
            }
        }
        return (tracks, matched, missing)
    }

    /// Replace placeholders that a fresh match round could satisfy, in
    /// place and in order; everything else (playable tracks, still-missing
    /// placeholders) is returned untouched.
    static func applyRematch(to existing: [Track], rows: [MatchedImportItem], fallbackCover: String?) -> [Track] {
        let bySourceId = Dictionary(
            rows.compactMap { row -> (String, MatchedImportItem)? in
                guard let id = row.id, !id.isEmpty else { return nil }
                return (id, row)
            },
            uniquingKeysWith: { first, _ in first }
        )
        return existing.map { track in
            guard track.playable == false,
                  let sourceId = track.sourceId,
                  let row = bySourceId[sourceId],
                  row.status == "matched",
                  let candidate = row.candidates?.first,
                  !candidate.id.isEmpty,
                  !candidate.platform.isEmpty else { return track }
            let cover = [candidate.cover, row.cover, fallbackCover]
                .compactMap { $0 }
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return Track(
                id: candidate.id,
                platform: candidate.platform,
                song: row.song.isEmpty ? candidate.song : row.song,
                singer: row.singer.isEmpty ? candidate.singer : row.singer,
                album: row.album?.isEmpty == true ? nil : row.album,
                duration: row.duration ?? candidate.duration,
                cover: cover,
                sourceId: candidate.id,
                selectedId: candidate.id
            )
        }
    }

    /// Re-run matching for the grey rows of an imported playlist.
    static func rematch(tracks existing: [Track]) async throws -> [Track] {
        let missing = existing.filter { $0.playable == false }
        guard !missing.isEmpty else { return existing }
        let items = missing.map {
            ImportedItem(platform: $0.platform, id: $0.sourceId ?? $0.id, song: $0.song, singer: $0.singer, album: $0.album, duration: $0.duration, cover: $0.cover)
        }
        let rows = try await matchAll(items: items)
        return applyRematch(to: existing, rows: rows, fallbackCover: nil)
    }

    private struct MatchRequest: Encodable {
        var items: [ImportedItem]
    }

    private struct ImportAPIError: Decodable {
        var detail: String?
    }

    private static func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw PlaylistImportError.message("网络连接失败，请检查网络后重试")
        }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONDecoder().decode(ImportAPIError.self, from: data))?.detail
            if let detail, !detail.isEmpty {
                throw PlaylistImportError.message(detail)
            }
            throw PlaylistImportError.message("歌单导入失败（服务器返回 \(http.statusCode)）")
        }
    }
}

struct PlaylistImportSheet: View {
    var onImported: (LocalPlaylist) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var busy = false
    @State private var message = ""
    @State private var summary = ""
    @State private var matchProgress = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("粘贴公开歌单或专辑链接，导入到「你的歌单」。")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                TextField("https://…", text: $link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(14)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("歌单导入链接输入框")
                Button {
                    Task { await importLink() }
                } label: {
                    HStack(spacing: 8) {
                        if busy { ProgressView().tint(.black) }
                        Text(busy ? "正在导入…" : "导入")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.black)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(red: 0.72, green: 0.92, blue: 0.56))
                    .clipShape(Capsule())
                }
                .disabled(busy || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(busy || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)

                if busy && !matchProgress.isEmpty {
                    Text(matchProgress)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("歌单导入进度")
                }

                if !message.isEmpty {
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(red: 0.95, green: 0.55, blue: 0.5))
                }
                if !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .background(Color.black)
            .navigationTitle("导入歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(summary.isEmpty ? "关闭" : "完成") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("歌单导入页面")
    }

    private func importLink() async {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        guard !Build11Policy.isQishuiLink(text) else {
            message = "汽水音乐歌单导入暂未开放。"
            return
        }
        busy = true
        message = ""
        summary = ""
        matchProgress = ""
        do {
            let collection = try await PlaylistImporter.resolve(link: text)
            let outcome = try await PlaylistImporter.buildPlaylist(collection: collection) { done, total in
                matchProgress = "已处理 \(done)/\(total) 首"
            }
            onImported(outcome.playlist)
            let unmatched = outcome.playlist.tracks.filter { !$0.canPlay }
            var lines = ["导入 \(outcome.matched)/\(outcome.total) 首，\(unmatched.count) 首暂无音源。"]
            if !unmatched.isEmpty {
                lines.append(unmatched.map { "\($0.song) — \($0.singer)（已留在歌单里，可重新匹配）" }.joined(separator: "\n"))
            }
            if outcome.truncated {
                if outcome.platform?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "spotify" {
                    lines.append("Spotify 公开歌单仅解析前 50 首范围；本次导入 \(outcome.matched)/\(outcome.total) 首可播。")
                } else {
                    lines.append("公开页面只列出部分歌曲，剩下的没导入。")
                }
            }
            summary = lines.joined(separator: "\n")
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "导入失败，请稍后重试"
        }
        busy = false
        matchProgress = ""
    }
}
