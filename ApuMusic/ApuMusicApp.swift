import AVKit
import OSLog
import SwiftUI
import UIKit

@MainActor
final class ApuMusicAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == BackgroundAudioDownload.sessionIdentifier else { completionHandler(); return }
        BackgroundAudioDownload.shared.reconnect(completion: completionHandler)
    }
}

@main
struct ApuMusicApp: App {
    @UIApplicationDelegateAdaptor(ApuMusicAppDelegate.self) private var appDelegate
    @StateObject private var player = Player()
    @StateObject private var downloads = DownloadManager()
    @StateObject private var favorites = FavoriteLibrary()
    var body: some Scene {
        WindowGroup { MusicShell().environmentObject(player).environmentObject(downloads).environmentObject(favorites).preferredColorScheme(.dark) }
    }
}

struct MusicShell: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var favorites: FavoriteLibrary
    @Environment(\.scenePhase) private var scenePhase
    // build36: 底部 Dock 四个入口：首页、阿噗FM、发现、资料库；搜索移到首页右上角。
    @State private var selectedTab = 0
    @State private var playerPresented = false
    @State private var searchPresented = false
    private let tabs: [(String, String, Int)] = [
        ("house", "首页", 0), ("radio", "阿噗FM", 1), ("safari", "发现", 2), ("square.stack", "资料库", 3)
    ]
    private var ambientURL: URL? {
        player.current?.artworkURL(tier: "medium") ?? player.current?.artworkURL(tier: "small")
    }
    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch selectedTab {
                case 0: HomeScreen(openPlayer: { playerPresented = true }, openSearch: { searchPresented = true }, openFm: { selectedTab = 1 })
                case 1: FmScreen(onClose: { selectedTab = 0 }, embedded: true)
                    .environmentObject(player)
                    .environmentObject(favorites)
                case 2: DiscoverScreen(embedded: true)
                default: LibraryScreen(openPlayer: { playerPresented = true })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // 阿噗FM 标签本身就是播放页，不再重复迷你播放条；其余标签保留。
            if let current = player.current, selectedTab != 1 {
                HStack(spacing: 11) {
                    Button { playerPresented = true } label: {
                        HStack(spacing: 11) {
                            Artwork(url: current.artworkURL(tier: "medium"), fallbackURL: current.artworkURL(tier: "small"), size: 42, track: current)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(current.song).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                Text(player.playbackFailed ? player.playbackMessage : current.singer)
                                    .font(.system(size: 11)).foregroundStyle(AppleTokens.Text.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // 不能把播放/下一首嵌在外层 Button 里：嵌套 Button 会让
                    // “打开迷你播放器”的点击失效（UI 测试与真实点击都打不开播放页）。
                    .accessibilityIdentifier("打开迷你播放器")
                    Button { player.toggle() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .semibold)).frame(width: 42, height: 42)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
                    .accessibilityIdentifier("迷你播放控制")
                    Button { Task { await player.next() } } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 18, weight: .semibold)).frame(width: 36, height: 42)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("迷你下一首")
                    .accessibilityIdentifier("迷你下一首")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(height: 58)
                .foregroundStyle(AppleTokens.Text.primary)
                .appleGlass(cornerRadius: 29)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .overlay(alignment: .bottomLeading) {
                    GeometryReader { proxy in
                        Rectangle().fill(Color.white.opacity(0.86))
                            .frame(width: proxy.size.width * progressFraction, height: 2)
                    }
                    .frame(height: 2)
                }
            }
            // 四个标签各自占满 Dock 宽度；搜索已移到首页右上角。
            HStack(spacing: 0) {
                ForEach(tabs, id: \.2) { icon, title, index in
                    tab(icon, title, index)
                        .accessibilityIdentifier("导航-\(title)")
                }
            }
            .padding(.vertical, 6)
            .appleGlass(cornerRadius: 28)
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GlobalAmbientBackground(artworkURL: ambientURL, fallbackURL: nil, isPlaying: player.isPlaying)
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { logOrientationSize(proxy.size) }
                    .onChange(of: proxy.size) { size in logOrientationSize(size) }
            }
        }
        .overlay(alignment: .bottom) {
            if !player.availabilityNotice.isEmpty {
                Text(player.availabilityNotice).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 12)
                    .background(AppleTokens.Glass.fallback).clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(.bottom, 66).allowsHitTesting(false)
            }
        }
        .overlay {
            ZStack {
                if playerPresented {
                    NowPlayingScreen(closePlayer: { playerPresented = false })
                        .environmentObject(player)
                        .accessibilityIdentifier("播放器全屏叠层")
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
        }
        .animation(AppleTokens.Motion.spring, value: playerPresented)
        .fullScreenCover(isPresented: $searchPresented) {
            SearchScreen(openPlayer: { searchPresented = false; playerPresented = true }, focusOnOpen: true, onCancel: { searchPresented = false }, closeOnCancel: true)
                .environmentObject(player)
                .preferredColorScheme(.dark)
        }
        .alert("收藏提示", isPresented: Binding(
            get: { favorites.errorMessage != nil },
            set: { if !$0 { favorites.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { favorites.errorMessage = nil }
        } message: {
            Text(favorites.errorMessage ?? "")
        }
        // Download alerts live in their own view: observing the manager from
        // the shell would rebuild every tab on each progress update.
        .background(DownloadAlerts())
        .task {
            let isUITesting = ProcessInfo.processInfo.arguments.contains("-ui-testing")
                || ProcessInfo.processInfo.environment["UITEST_MODE"] == "1"
            if isUITesting { player.volume = 0 }
            // Unit test hosts link XCTest and must not issue live FM playback
            // requests while a test swaps the playback session for its stub.
            // Xcode 版本不同注入方式不同：ObjC 类名、环境变量、启动参数、已加载的 .xctest 包都检查。
            let environment = ProcessInfo.processInfo.environment
            let arguments = ProcessInfo.processInfo.arguments
            let isUnitTestHost = !isUITesting && (
                NSClassFromString("XCTestCase") != nil
                || NSClassFromString("XCTest.XCTestCase") != nil
                || environment["XCTestConfigurationFilePath"] != nil
                || environment["XCTestSessionIdentifier"] != nil
                || environment["XCTestBundlePath"] != nil
                || environment["XCInjectBundleInto"] != nil
                || arguments.contains(where: { $0.hasPrefix("-XCTest") })
                || Bundle.allBundles.contains { $0.bundlePath.hasSuffix(".xctest") }
            )
            guard !isUnitTestHost else { return }
            await FmEventQueue.shared.flush()
            // build21: 冷启动自动开播 FM（只跑这一次；已有当前曲不打断，
            // 从后台回来不重新触发——.task 不随前后台切换重跑）。
            await player.startFmFromColdStart()
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            Task { @MainActor in await FmEventQueue.shared.flush() }
        }
        .onChange(of: player.current?.id) { _ in
            if let track = player.current { RecentTracksStore.record(track) }
        }
        .onAppear {
            if let track = player.current { RecentTracksStore.record(track) }
        }
    }

    private func logOrientationSize(_ size: CGSize) {
        CodaLog.logger.notice("orientation \(size.width, privacy: .public) x \(size.height, privacy: .public)")
    }

    private var progressFraction: CGFloat {
        let timing = player.progress.timing
        guard timing.duration.isFinite, timing.duration > 0 else { return 0 }
        return min(max(timing.position / timing.duration, 0), 1)
    }

    private func tab(_ icon: String, _ title: String, _ index: Int) -> some View {
        Button { selectedTab = index } label: {
            VStack(spacing: 4) {
                Image(systemName: selectedTab == index ? "\(icon).fill" : icon).font(.system(size: 19, weight: .regular))
                Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(selectedTab == index ? AppleTokens.accent : AppleTokens.Text.secondary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// Only this view observes the download manager's alert. It is a zero-sized
/// background so the shell itself never rebuilds on progress updates.
struct DownloadAlerts: View {
    @EnvironmentObject private var downloads: DownloadManager

    var body: some View {
        Color.clear
            .alert("下载提示", isPresented: Binding(
                get: { downloads.alertMessage != nil },
                set: { if !$0 { downloads.alertMessage = nil } }
            )) {
                Button("好", role: .cancel) { downloads.alertMessage = nil }
            } message: {
                Text(downloads.alertMessage ?? "")
            }
    }
}

struct HomeScreen: View {
    var openPlayer: () -> Void
    var openSearch: () -> Void = {}
    var openFm: () -> Void = {}
    @State private var tracks: [Track] = []
    @State private var playlists: [PlaylistSummary] = []
    @State private var weekly: FmWeeklyResponse?
    @State private var recent: [Track] = RecentTracksStore.load()
    @State private var error = ""
    @State private var isLoading = true
    @EnvironmentObject private var player: Player

    private var recentShelf: [Track] {
        recent.isEmpty ? Array(tracks.prefix(12)) : recent
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    HStack(alignment: .center) {
                        Text("首页")
                            .font(.system(size: AppleTokens.Typography.pageTitle, weight: .bold))
                            .foregroundStyle(AppleTokens.Text.primary)
                            .accessibilityIdentifier("首页标题")
                        Spacer()
                        // 搜索从底部 Dock 移到首页右上角。
                        Button(action: openSearch) { Image(systemName: "magnifyingglass") }
                            .buttonStyle(AppleCircleGlassButtonStyle(size: 42))
                            .accessibilityLabel("搜索")
                            .accessibilityIdentifier("搜索按钮")
                    }
                    sectionTitle("为你推荐", trailing: "")
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 14) {
                            fmCard
                            if let entry = weekly?.current { weeklyCard(entry) }
                            if let first = tracks.first { recommendCard(first) }
                        }
                        .padding(.vertical, 2)
                    }
                    .scrollIndicators(.hidden)
                    sectionTitle("最近播放", trailing: "")
                    if isLoading && recentShelf.isEmpty {
                        ForEach(0..<6, id: \.self) { _ in TrackSkeletonRow() }
                    } else if !recentShelf.isEmpty {
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: 15) {
                                ForEach(recentShelf) { track in
                                    Button { player.setQueue(recentShelf, start: track); openPlayer() } label: {
                                        VStack(alignment: .leading, spacing: 8) {
                                            Artwork(url: track.artworkURL(tier: "medium"), fallbackURL: track.artworkURL(tier: "small"), size: 132, track: track)
                                            Text(track.song).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                            Text(track.singer).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        .frame(width: 132, alignment: .leading)
                                        .opacity(track.canPlay ? 1 : 0.48)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("最近播放-\(track.song)")
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .scrollIndicators(.hidden)
                    }
                    if !playlists.isEmpty {
                        sectionTitle("歌单", trailing: "")
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 14) {
                                ForEach(playlists) { playlist in
                                    NavigationLink { PlaylistScreen(id: playlist.id, title: playlist.name, openPlayer: openPlayer) } label: {
                                        VStack(alignment: .leading, spacing: 9) {
                                        PlaylistArtwork(url: playlist.cover.flatMap(URL.init(string:)), tracks: tracks, size: 164)
                                            Text(playlist.name).font(.system(size: 14, weight: .medium)).lineLimit(2)
                                        }.frame(width: 164, alignment: .leading)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }.scrollIndicators(.hidden)
                    }
                    if !error.isEmpty { Text(error).foregroundStyle(.secondary).font(.subheadline) }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
            }
            .refreshable { await load() }
        .task {
            guard tracks.isEmpty else { return }
            if ProcessInfo.processInfo.arguments.contains("--uitesting-preview") {
                tracks = [
                    Track(id: "preview-1", platform: "tencent", song: "夜空中最亮的星", singer: "逃跑计划",
                          album: "世界", duration: 276, cover: ""),
                    Track(id: "preview-2", platform: "netease", song: "晴天", singer: "周杰伦",
                          album: "叶惠美", duration: 269, cover: ""),
                    Track(id: "preview-3", platform: "kugou", song: "若把你", singer: "Kirsty刘瑾睿",
                          album: "若把你", duration: 208, cover: "")
                ]
                isLoading = false
            } else {
                await load()
            }
        }
            .screenAmbientBackground()
            // 效果图首页顶部只有大标题「首页」+ 头像，没有居中的 App 标题栏；
            // 搜索入口统一走底部玻璃圆钮（搜索按钮）。
            .toolbar(.hidden, for: .navigationBar)
        }
        .background(Color.clear)
        .onAppear { recent = RecentTracksStore.load() }
        .onChange(of: player.current?.id) { _ in
            if let track = player.current { RecentTracksStore.record(track) }
            recent = RecentTracksStore.load()
        }
    }

    private var fmCard: some View {
        Button { openFm() } label: {
            ZStack(alignment: .bottomLeading) {
                Artwork(url: player.current?.artworkURL(tier: "large"), size: 320, track: player.current)
                    .frame(width: 300, height: 184)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 5) {
                    Text("APU FM · 深夜电台").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppleTokens.Text.secondary)
                    Text("今夜的温柔，留给王菲").font(.system(size: 22, weight: .bold)).foregroundStyle(AppleTokens.Text.primary).lineLimit(2)
                    Text("根据你的红心歌曲持续播放").font(.system(size: 13)).foregroundStyle(AppleTokens.Text.secondary)
                }.padding(16)
            }
            .frame(width: 300, height: 184)
            .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: AppleTokens.Radius.card).stroke(AppleTokens.Glass.border, lineWidth: 0.5))
            .contentShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("首页FM卡")
    }

    private func weeklyCard(_ entry: FmWeeklyEntry) -> some View {
        let total = entry.total ?? entry.tracks.count
        let listened = FmWeeklyView.listenedCount(entry)
        return Button {
            let visible = FmWeeklyView.visibleTracks(entry)
            guard !visible.isEmpty else { return }
            player.playWeekly(week: entry.week, tracks: visible.map(\.track), startIndex: FmWeeklyView.firstUnheardIndex(visible))
            openFm()
        } label: {
            ZStack(alignment: .bottomLeading) {
                Artwork(url: weeklyCoverURL(entry), size: 320)
                    .frame(width: 300, height: 184)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 5) {
                    Text("本周黑胶 · \(FmWeeklyView.dateRange(entry.week))").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppleTokens.Text.secondary)
                    Text(entry.title ?? "本周黑胶").font(.system(size: 22, weight: .bold)).foregroundStyle(AppleTokens.Text.primary).lineLimit(2)
                    Text("\(total) 首 · 已听 \(listened)/\(total)").font(.system(size: 13)).foregroundStyle(AppleTokens.Text.secondary)
                }.padding(16)
            }
            .frame(width: 300, height: 184)
            .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: AppleTokens.Radius.card).stroke(AppleTokens.Glass.border, lineWidth: 0.5))
            .contentShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("首页本周黑胶卡")
    }

    private func recommendCard(_ track: Track) -> some View {
        Button { player.setQueue(tracks, start: track); openPlayer() } label: {
            ZStack(alignment: .bottomLeading) {
                Artwork(url: track.artworkURL(tier: "large"), size: 320, track: track)
                    .frame(width: 300, height: 184)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.74)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 4) {
                    Text("为你推荐").font(.system(size: 13, weight: .semibold))
                    Text(track.song).font(.system(size: 23, weight: .bold))
                    Text(track.singer).font(.system(size: 13)).foregroundStyle(AppleTokens.Text.secondary)
                }.padding(16)
            }
            .frame(width: 300, height: 184)
            .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.card))
            .contentShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("首页推荐大卡")
    }

    private func weeklyCoverURL(_ entry: FmWeeklyEntry) -> URL? {
        if let url = Track.artworkURL(MusicAPI.resolveResourceURLString(entry.coverURL), tier: nil) { return url }
        if let first = entry.covers?.first, let url = Track.artworkURL(MusicAPI.resolveResourceURLString(first), tier: nil) {
            return url
        }
        if let first = entry.tracks.first, let url = Track.artworkURL(MusicAPI.resolveResourceURLString(first.cover), tier: nil) {
            return url
        }
        return nil
    }

    private func sectionTitle(_ title: String, trailing: String) -> some View {
        HStack {
            Text(title).font(.system(size: AppleTokens.Typography.groupTitle, weight: .bold)).foregroundStyle(AppleTokens.Text.primary).accessibilityIdentifier(title)
            Spacer()
            if !trailing.isEmpty { Button(trailing) {}.font(.system(size: 13)).foregroundStyle(.secondary) }
        }
    }
    @MainActor private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let homeResponse: HomeResponse = MusicAPI.get("recommendations/home?platform=applemusic&limit=30")
            async let playlistResponse: PlaylistResponse = MusicAPI.get("local/imported-playlists")
            let home = try await homeResponse
            let collection = try await playlistResponse
            tracks = TrackDeduplicator.merge(home.tracks)
            playlists = collection.playlists
            if let fetched = try? await MusicAPI.fmWeekly() {
                weekly = fetched
                FmWeeklyCache.save(fetched)
            } else {
                weekly = FmWeeklyCache.load()
            }
            recent = RecentTracksStore.load()
            error = tracks.isEmpty ? "暂时没有推荐歌曲" : ""
        } catch { self.error = "暂时无法加载内容，请下拉重试。" }
    }
}

struct SearchScreen: View {
    var openPlayer: () -> Void
    var embedsNavigationStack = true
    var focusOnOpen = false
    var onCancel: () -> Void = {}
    var closeOnCancel = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searchFocused: Bool
    @EnvironmentObject private var player: Player
    @State private var query = ""
    @State private var tracks: [Track] = []
    @State private var error = ""
    @State private var isLoading = false

    @State private var cachedResults: [String: [Track]] = [:]
    @State private var cachedArtists: [String: [ArtistSummary]] = [:]
    @State private var artists: [ArtistSummary] = []
    private var requestKey: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var bestArtist: ArtistSummary? { Build11Policy.bestArtist(in: artists, query: query) }

    var body: some View {
        if embedsNavigationStack {
            NavigationStack { searchContent }
                .tint(.white)
        } else {
            searchContent
        }
    }

    private var searchContent: some View {
        VStack(spacing: 0) {
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("歌曲、艺人", text: $query)
                            .focused($searchFocused)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.search)
                            .accessibilityIdentifier("搜索输入框")
                        if !query.isEmpty {
                            Button { query = ""; searchFocused = true } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }.accessibilityLabel("清空搜索")
                        }
                    }
                    .padding(11).background(AppleTokens.Glass.background).clipShape(RoundedRectangle(cornerRadius: 8))
                    Button("取消") {
                        searchFocused = false
                        query = ""; tracks = []; artists = []
                        if closeOnCancel { dismiss() } else { onCancel() }
                    }
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("取消搜索")
                }.padding(.horizontal, 16).padding(.vertical, 10)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if isLoading && tracks.isEmpty && artists.isEmpty {
                            ForEach(0..<8, id: \.self) { _ in TrackSkeletonRow() }
                        } else if tracks.isEmpty && artists.isEmpty {
                            Text(requestKey.isEmpty ? "搜索歌曲、艺人" : (error.isEmpty ? "没有找到歌曲或艺人" : error))
                                .font(.system(size: 14)).foregroundStyle(AppleTokens.Text.secondary)
                                .padding(.horizontal, 16).padding(.top, 16)
                        } else {
                            if let artist = bestArtist {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("最佳结果").font(.system(size: 22, weight: .bold))
                                    NavigationLink {
                                        ArtistScreen(name: artist.name, platform: artist.platform, id: artist.id, openPlayer: openPlayer, initialCover: artist.cover)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 10) {
                                            ArtistPortrait(cover: artist.cover, pixels: 300, size: 112).clipShape(Circle())
                                            Text(artist.name).font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                                            Text("艺人").font(.system(size: 13)).foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading).padding(18)
                                        .background(AppleTokens.Glass.chip).clipShape(RoundedRectangle(cornerRadius: 10))
                                    }.buttonStyle(.plain).accessibilityIdentifier("最佳艺人结果")
                                }.padding(.vertical, 14)
                            }
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                                TrackRow(track: track, index: index + 1, active: !track.canPlay) {
                                    guard track.canPlay else { player.markUnavailable(track); return }
                                    player.setQueue(tracks, start: track)
                                    openPlayer()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .screenAmbientBackground()
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            // 不能在此挂 accessibilityIdentifier("搜索页面")：容器 id 会覆盖子元素
            // （搜索输入框会被改成“搜索页面”，UI 测试与 VoiceOver 都找不到输入框）。
            .task {
                guard focusOnOpen else { return }
                await Task.yield()
                searchFocused = true
            }
            .task(id: requestKey) {
                tracks = []; artists = []; error = ""
                guard !requestKey.isEmpty else { return }
                try? await Task.sleep(for: .milliseconds(Build11Policy.searchDelayMilliseconds))
                guard !Task.isCancelled else { return }
                await search()
            }
    }

    @ViewBuilder
    private func artistLink(_ artist: ArtistSummary) -> some View {
        NavigationLink {
            ArtistScreen(name: artist.name, platform: artist.platform, id: artist.id, openPlayer: openPlayer, initialCover: artist.cover)
        } label: {
            ArtistRow(name: artist.name, cover: artist.cover)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("音乐人-\(artist.name)")
    }

    private func search() async {
        isLoading = true
        defer { isLoading = false }
        if let cached = cachedResults[requestKey] {
            tracks = cached
            // The artist list belongs to this query too: restoring the songs
            // alone left the previous search's artists on screen.
            artists = cachedArtists[requestKey] ?? []
            error = ""
            return
        }
        do {
            async let songs = MusicAPI.searchTracks(requestKey)
            async let artistList = MusicAPI.searchArtists(requestKey)
            let merged = TrackDeduplicator.merge(try await songs)
            let foundArtists = (try? await artistList) ?? []
            let result = SearchRanking.preferOriginal(merged, query: requestKey, artist: Build11Policy.bestArtist(in: foundArtists, query: requestKey)?.name)
            guard !Task.isCancelled else { return }
            tracks = result
            artists = foundArtists
            cachedResults[requestKey] = result
            cachedArtists[requestKey] = foundArtists
            error = tracks.isEmpty && foundArtists.isEmpty ? "没有找到歌曲" : ""
        } catch {
            guard !Task.isCancelled else { return }
            tracks = []
            artists = []
            self.error = "搜索暂时不可用"
        }
    }
}

struct ArtistRow: View {
    var name: String
    var cover: String?

    var body: some View {
        HStack(spacing: 12) {
            ArtistPortrait(cover: cover, pixels: 300, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 15, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                Text("艺人").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 60)
        .contentShape(Rectangle())
    }
}

struct ArtistScreen: View {
    var name: String
    /// Empty for the fallback row built from song credits.
    var platform: String = ""
    var id: String = ""
    var openPlayer: () -> Void
    @EnvironmentObject private var player: Player
    var initialCover: String? = nil
    @State private var displayName = ""
    @State private var portrait: String?
    @State private var tracks: [Track] = []
    @State private var isLoading = true
    @State private var message = ""
    @State private var hotListIncomplete = false
    @State private var showAllHotTracks = false
    @State private var headerY: CGFloat = 0
    init(name: String, platform: String = "", id: String = "", openPlayer: @escaping () -> Void, initialCover: String? = nil) {
        self.name = name
        self.platform = platform
        self.id = id
        self.openPlayer = openPlayer
        self.initialCover = initialCover
    }
    private var artistName: String { displayName.isEmpty ? name : displayName }
    private var topTracks: [Track] { Array(tracks.prefix(10)) }
    private var visibleHotTracks: [Track] { Array(topTracks.prefix(showAllHotTracks ? 10 : 5)) }
    private var headerOpacity: Double { Double(max(0, min(1, 1 + headerY / 260))) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GeometryReader { geometry in
                    ZStack(alignment: .bottomLeading) {
                        ArtistPortrait(cover: portrait ?? initialCover, pixels: 640, size: geometry.size.width, circular: false)
                        LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                        Text(artistName).font(.system(size: 38, weight: .bold)).foregroundStyle(.white)
                            .padding(20)
                    }
                    .opacity(headerOpacity)
                    .preference(key: ArtistHeaderOffsetKey.self, value: geometry.frame(in: .named("artistScroll")).minY)
                }
                .frame(height: UIScreen.main.bounds.width)
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Spacer()
                        Button {
                            if let first = topTracks.first(where: \.canPlay) {
                                player.setQueue(topTracks, start: first); openPlayer()
                            }
                        } label: {
                            Image(systemName: "play.fill").font(.system(size: 25)).foregroundStyle(.black)
                                .frame(width: 64, height: 64).background(Color.white).clipShape(Circle())
                        }
                        .disabled(topTracks.isEmpty).accessibilityLabel("播放热门歌曲")
                    }
                    Text("热门").font(.system(size: 23, weight: .bold))
                    if isLoading && tracks.isEmpty {
                        ForEach(0..<5, id: \.self) { _ in TrackSkeletonRow() }
                    } else if topTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(message.isEmpty ? "没有找到这位艺人的歌曲" : message)
                                .foregroundStyle(.secondary)
                            if hotListIncomplete {
                                Button("重试加载热门歌曲") { Task { await load() } }
                                    .accessibilityIdentifier("重试艺人热门")
                            }
                        }.padding(.vertical, 16)
                    } else {
                        ForEach(Array(visibleHotTracks.enumerated()), id: \.element.id) { index, track in
                            Button {
                                guard track.canPlay else { player.markUnavailable(track); return }
                                player.setQueue(topTracks, start: track); openPlayer()
                            } label: {
                                HStack(spacing: 12) {
                                    Text("\(index + 1)").font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 20)
                                    Artwork(url: track.artworkURL(tier: "medium"), size: 46, track: track)
                                    Text(track.song).font(.system(size: 15, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                                    Spacer(minLength: 0)
                                }.frame(height: 60).contentShape(Rectangle())
                            }.buttonStyle(.plain).opacity(track.canPlay ? 1 : 0.45)
                        }
                        if topTracks.count > 5 {
                            Button(showAllHotTracks ? "收起" : "查看更多") { showAllHotTracks.toggle() }
                                .font(.system(size: 14, weight: .medium)).padding(.vertical, 8)
                                .accessibilityIdentifier("查看更多热门歌曲")
                        }
                        if hotListIncomplete {
                            HStack {
                                Text("部分热门歌曲暂未加载，已显示 \(topTracks.count) 首，可重试。")
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                                Spacer(minLength: 8)
                                Button("重试") { Task { await load() } }
                                    .font(.system(size: 13, weight: .medium))
                                    .accessibilityIdentifier("重试艺人热门")
                            }.padding(.vertical, 8)
                        } else if topTracks.count < 10 {
                            Text("仅找到 \(topTracks.count) 首符合条件的热门歌曲")
                                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 8)
                        }
                    }
                }.padding(16)
            }
        }
        .coordinateSpace(name: "artistScroll")
        .onPreferenceChange(ArtistHeaderOffsetKey.self) { headerY = $0 }
        .screenAmbientBackground()
        .navigationTitle(headerY < -180 ? artistName : "")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("音乐人页面")
        .task { await load() }
    }

    /// Artist pages use only the two platforms' dedicated hot lists; never
    /// substitute songs from a general keyword search.
    private func load() async {
        isLoading = true
        defer { isLoading = false }
        guard !platform.isEmpty, !id.isEmpty else {
            tracks = []
            hotListIncomplete = false
            message = "无法确认艺人来源，暂不能加载热门歌曲"
            return
        }
        do {
            let detail = try await MusicAPI.artistDetail(platform: platform, id: id)
            displayName = detail.name.isEmpty ? name : detail.name
            portrait = detail.cover
            tracks = Array(detail.tracks.prefix(10))
            hotListIncomplete = detail.needsHotListRetry
            message = tracks.isEmpty && !hotListIncomplete ? detail.hotListNotice : ""
        } catch {
            hotListIncomplete = true
            message = ArtistDetail(platform: platform, id: id, name: name, cover: portrait, tracks: tracks,
                                   incomplete: true, warnings: ["request failed"]).hotListErrorNotice
        }
    }
}

private struct ArtistHeaderOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Only receives the artist API's portrait, never a song artwork fallback.
struct ArtistPortrait: View {
    var cover: String?
    var pixels: Int
    var size: CGFloat
    var circular = true
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            AppleTokens.Glass.background
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: "person.fill").font(.system(size: size * 0.4)).foregroundStyle(AppleTokens.Text.secondary) }
        }
        .frame(width: size, height: size).clipped()
        .clipShape(RoundedRectangle(cornerRadius: circular ? size / 2 : 0))
        .task(id: "\(cover ?? ""):\(pixels)") {
            image = nil
            guard let url = Build11Policy.artistImageURL(cover, pixels: pixels) else { return }
            let fetched = await ArtworkCache.shared.image(for: url, pixelSize: pixels)
            guard !Task.isCancelled else { return }; image = fetched
        }
    }
}

private enum LibraryLandscapeRoute: Identifiable {
    case favorites
    case downloaded
    case local(LocalPlaylist)
    case imported(PlaylistSummary)

    var id: String {
        switch self {
        case .favorites: return "favorites"
        case .downloaded: return "downloaded"
        case .local(let playlist): return "local-\(playlist.id)"
        case .imported(let playlist): return "imported-\(playlist.id)"
        }
    }
}

struct LibraryScreen: View {
    var openPlayer: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var favoriteLibrary: FavoriteLibrary
    @State private var summaries: [PlaylistSummary] = []
    @State private var localPlaylists = LibraryStore.playlists
    @State private var creatingPlaylist = false
    @State private var playlistName = ""
    @State private var importingPlaylist = false
    @State private var landscapeRoute: LibraryLandscapeRoute?

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                Group {
                    if geometry.size.width > geometry.size.height {
                        landscapeCoverFlow
                    } else {
                        portraitList
                    }
                }
                .statusBarHidden(geometry.size.width > geometry.size.height)
            }
            .screenAmbientBackground()
            .navigationTitle("资料库")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { AudioSettingsScreen() } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("音频设置")
                        .accessibilityIdentifier("音频设置")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { creatingPlaylist = true } label: { Label("新建歌单", systemImage: "plus") }
                        Button { importingPlaylist = true } label: { Label("导入歌单", systemImage: "square.and.arrow.down") }
                    } label: { Image(systemName: "plus") }
                    .accessibilityIdentifier("歌单菜单")
                }
            }
            .sheet(isPresented: $importingPlaylist) {
                PlaylistImportSheet { playlist in
                    localPlaylists.append(playlist)
                    LibraryStore.playlists = localPlaylists
                }
            }
            .task { await load() }
            .alert("新建歌单", isPresented: $creatingPlaylist) {
                TextField("歌单名称", text: $playlistName)
                Button("取消", role: .cancel) { }
                Button("创建") {
                    let name = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { localPlaylists.append(LocalPlaylist(name: name, tracks: [])); LibraryStore.playlists = localPlaylists }
                    playlistName = ""
                }
            }
        }
        .tint(.white)
        .accessibilityIdentifier("我的收藏页面")
    }

    private var portraitList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AmbientSectionHeader(title: "资料库").padding(.top, 4)
                AmbientCard {
                    NavigationLink { LibraryPlaylistsScreen(openPlayer: openPlayer) } label: {
                        AmbientNavRow(icon: "music.note.list", title: "歌单")
                    }.buttonStyle(.plain)
                    AmbientRowDivider()
                    NavigationLink { LibraryArtistsScreen(openPlayer: openPlayer) } label: {
                        AmbientNavRow(icon: "music.mic", title: "歌手")
                    }.buttonStyle(.plain)
                    AmbientRowDivider()
                    NavigationLink { LibraryAlbumsScreen(openPlayer: openPlayer) } label: {
                        AmbientNavRow(icon: "square.stack", title: "专辑")
                    }.buttonStyle(.plain)
                    AmbientRowDivider()
                    NavigationLink { LibrarySongsScreen(openPlayer: openPlayer) } label: {
                        AmbientNavRow(icon: "music.note", title: "歌曲")
                    }.buttonStyle(.plain)
                    AmbientRowDivider()
                    NavigationLink { DownloadedScreen(openPlayer: openPlayer) } label: {
                        AmbientNavRow(icon: "arrow.down.circle", title: "已下载", detail: "\(DownloadStore.tracks.count) 首")
                    }.buttonStyle(.plain)
                    AmbientRowDivider()
                    NavigationLink { FavoriteScreen(openPlayer: openPlayer) } label: {
                        AmbientNavRow(icon: "heart.fill", title: "喜欢的歌曲", detail: "\(favoriteLibrary.tracks.count) 首")
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                if !localPlaylists.isEmpty || !summaries.isEmpty {
                    AmbientSectionHeader(title: "最近添加").padding(.top, 6)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                        ForEach(localPlaylists) { playlist in
                            NavigationLink { LocalPlaylistScreen(playlist: playlist, openPlayer: openPlayer) } label: {
                                LibraryCoverCard(
                                    title: playlist.name,
                                    subtitle: "\(playlist.tracks.count) 首歌曲",
                                    coverURL: playlist.tracks.first(where: { $0.artwork != nil })?.artworkURL(tier: "large"),
                                    tracks: playlist.tracks
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(summaries) { playlist in
                            NavigationLink { PlaylistScreen(id: playlist.id, title: playlist.name, openPlayer: openPlayer) } label: {
                                LibraryCoverCard(
                                    title: playlist.name,
                                    subtitle: "\(playlist.trackCount ?? 0) 首歌曲",
                                    coverURL: playlist.cover.flatMap { Track.artworkURL($0, tier: "large") },
                                    tracks: []
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
    }

    private var landscapeCoverFlow: some View {
        let entries = landscapeEntries
        return CodaCoverFlowView(items: entries.map(\.item), emptyText: "暂无歌单") { index in
            guard entries.indices.contains(index) else { return }
            landscapeRoute = entries[index].route
        }
        .background {
            if let landscapeRoute {
                NavigationLink(
                    isActive: Binding(
                        get: { self.landscapeRoute != nil },
                        set: { if !$0 { self.landscapeRoute = nil } }
                    )
                ) {
                    landscapeDestination(landscapeRoute)
                } label: {
                    EmptyView()
                }
            }
        }
    }

    private var landscapeEntries: [(item: CodaCoverFlowItem, route: LibraryLandscapeRoute)] {
        var entries: [(item: CodaCoverFlowItem, route: LibraryLandscapeRoute)] = []
        let favoriteCover = favoriteLibrary.tracks.first(where: { $0.artwork != nil }) ?? favoriteLibrary.tracks.first
        entries.append((
            CodaCoverFlowItem(
                id: "favorites",
                title: "喜欢的歌曲",
                subtitle: "\(favoriteLibrary.tracks.count) 首歌曲",
                artworkURL: favoriteCover?.artworkURL(tier: "large"),
                fallbackURL: favoriteCover?.artworkURL(tier: "medium")
            ),
            .favorites
        ))
        let downloaded = DownloadStore.tracks.first
        entries.append((
            CodaCoverFlowItem(
                id: "downloaded",
                title: "已下载",
                subtitle: "\(DownloadStore.tracks.count) 首歌曲",
                artworkURL: downloaded?.track.artworkURL(tier: "large"),
                fallbackURL: downloaded?.track.artworkURL(tier: "medium")
            ),
            .downloaded
        ))
        for playlist in localPlaylists {
            let coverTrack = playlist.tracks.first(where: { $0.artwork != nil }) ?? playlist.tracks.first
            entries.append((
                CodaCoverFlowItem(
                    id: "local-\(playlist.id)",
                    title: playlist.name,
                    subtitle: "\(playlist.tracks.count) 首歌曲",
                    artworkURL: coverTrack?.artworkURL(tier: "large"),
                    fallbackURL: coverTrack?.artworkURL(tier: "medium")
                ),
                .local(playlist)
            ))
        }
        for playlist in summaries {
            entries.append((
                CodaCoverFlowItem(
                    id: "imported-\(playlist.id)",
                    title: playlist.name,
                    subtitle: "\(playlist.trackCount ?? 0) 首歌曲",
                    artworkURL: Track.artworkURL(playlist.cover, tier: "large"),
                    fallbackURL: Track.artworkURL(playlist.cover, tier: "medium")
                ),
                .imported(playlist)
            ))
        }
        return entries
    }

    @ViewBuilder
    private func landscapeDestination(_ route: LibraryLandscapeRoute) -> some View {
        switch route {
        case .favorites:
            FavoriteScreen(openPlayer: openPlayer)
        case .downloaded:
            DownloadedScreen(openPlayer: openPlayer)
        case .local(let playlist):
            LocalPlaylistScreen(playlist: playlist, openPlayer: openPlayer)
        case .imported(let playlist):
            PlaylistScreen(id: playlist.id, title: playlist.name, openPlayer: openPlayer)
        }
    }
    private func load() async {
        favoriteLibrary.refresh()
        localPlaylists = LibraryStore.playlists
        do { let value: PlaylistResponse = try await MusicAPI.get("local/imported-playlists"); summaries = value.playlists }
        catch { }
    }
}

@MainActor
private func libraryAllTracks(favorites: FavoriteLibrary, localPlaylists: [LocalPlaylist]) -> [Track] {
    var seen = Set<String>()
    var result: [Track] = []
    for track in favorites.tracks + localPlaylists.flatMap(\.tracks) + DownloadStore.tracks.map(\.track) {
        if seen.insert(track.id).inserted { result.append(track) }
    }
    return result
}

private struct LibraryCoverCard: View {
    let title: String
    let subtitle: String
    let coverURL: URL?
    let tracks: [Track]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlaylistArtwork(url: coverURL, tracks: tracks, size: 132)
                .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge))
                .overlay(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge).stroke(AppleTokens.coverRing, lineWidth: 0.5))
            Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
            Text(subtitle).font(.system(size: 12)).foregroundStyle(AppleTokens.Text.secondary).lineLimit(1)
        }
        .foregroundStyle(AppleTokens.Text.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TrackListScreen: View {
    var title: String
    var tracks: [Track]
    var openPlayer: () -> Void
    @EnvironmentObject private var player: Player

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if tracks.isEmpty {
                    Text("暂无歌曲").font(.system(size: 14)).foregroundStyle(AppleTokens.Text.secondary).padding(.top, 28)
                } else {
                    AmbientCard {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            TrackRow(track: track, index: index + 1, active: !track.canPlay) {
                                guard track.canPlay else { player.markUnavailable(track); return }
                                player.setQueue(tracks, start: track)
                                openPlayer()
                            }
                            .padding(.horizontal, 10)
                            if index < tracks.count - 1 { AmbientRowDivider(leading: 12) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .screenAmbientBackground()
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

private struct LibraryPlaylistsScreen: View {
    var openPlayer: () -> Void
    @State private var summaries: [PlaylistSummary] = []
    @State private var localPlaylists = LibraryStore.playlists

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(localPlaylists) { playlist in
                    NavigationLink { LocalPlaylistScreen(playlist: playlist, openPlayer: openPlayer) } label: {
                        HStack(spacing: 12) {
                            Artwork(url: playlist.tracks.first?.artwork, size: 50)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(playlist.name).font(.system(size: 15, weight: .medium))
                                Text("\(playlist.tracks.count) 首歌曲").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(AppleTokens.Text.tertiary)
                        }
                        .foregroundStyle(AppleTokens.Text.primary)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    AmbientRowDivider(leading: 14)
                }
                ForEach(summaries) { playlist in
                    NavigationLink { PlaylistScreen(id: playlist.id, title: playlist.name, openPlayer: openPlayer) } label: {
                        HStack(spacing: 12) {
                            Artwork(url: playlist.cover.flatMap(URL.init(string:)), size: 50)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(playlist.name).font(.system(size: 15, weight: .medium))
                                Text("\(playlist.trackCount ?? 0) 首歌曲").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(AppleTokens.Text.tertiary)
                        }
                        .foregroundStyle(AppleTokens.Text.primary)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AppleTokens.Glass.background)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppleTokens.Glass.border, lineWidth: 0.5)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .screenAmbientBackground()
        .navigationTitle("歌单").navigationBarTitleDisplayMode(.inline)
        .task {
            localPlaylists = LibraryStore.playlists
            if let value: PlaylistResponse = try? await MusicAPI.get("local/imported-playlists") { summaries = value.playlists }
        }
    }
}

private struct LibraryArtistsScreen: View {
    var openPlayer: () -> Void
    @EnvironmentObject private var favorites: FavoriteLibrary
    @State private var localPlaylists = LibraryStore.playlists

    private var tracks: [Track] { libraryAllTracks(favorites: favorites, localPlaylists: localPlaylists) }
    private var singers: [String] {
        Array(Set(tracks.map { $0.singer.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if singers.isEmpty {
                    Text("暂无歌手").font(.system(size: 14)).foregroundStyle(AppleTokens.Text.secondary).padding(.top, 28)
                } else {
                    AmbientCard {
                        ForEach(Array(singers.enumerated()), id: \.element) { index, singer in
                            NavigationLink {
                                TrackListScreen(title: singer, tracks: tracks.filter { $0.singer == singer }, openPlayer: openPlayer)
                            } label: {
                                AmbientNavRow(icon: "music.mic", title: singer)
                            }.buttonStyle(.plain)
                            if index < singers.count - 1 { AmbientRowDivider() }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .screenAmbientBackground()
        .navigationTitle("歌手").navigationBarTitleDisplayMode(.inline)
        .onAppear { localPlaylists = LibraryStore.playlists }
    }
}

private struct LibraryAlbumsScreen: View {
    var openPlayer: () -> Void
    @EnvironmentObject private var favorites: FavoriteLibrary
    @State private var localPlaylists = LibraryStore.playlists

    private var tracks: [Track] { libraryAllTracks(favorites: favorites, localPlaylists: localPlaylists) }
    private var albums: [String] {
        Array(Set(tracks.compactMap { $0.album?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if albums.isEmpty {
                    Text("暂无专辑").font(.system(size: 14)).foregroundStyle(AppleTokens.Text.secondary).padding(.top, 28)
                } else {
                    AmbientCard {
                        ForEach(Array(albums.enumerated()), id: \.element) { index, album in
                            NavigationLink {
                                TrackListScreen(title: album, tracks: tracks.filter { $0.album == album }, openPlayer: openPlayer)
                            } label: {
                                AmbientNavRow(icon: "square.stack", title: album)
                            }.buttonStyle(.plain)
                            if index < albums.count - 1 { AmbientRowDivider() }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .screenAmbientBackground()
        .navigationTitle("专辑").navigationBarTitleDisplayMode(.inline)
        .onAppear { localPlaylists = LibraryStore.playlists }
    }
}

private struct LibrarySongsScreen: View {
    var openPlayer: () -> Void
    @EnvironmentObject private var favorites: FavoriteLibrary
    @State private var localPlaylists = LibraryStore.playlists

    var body: some View {
        TrackListScreen(title: "歌曲", tracks: libraryAllTracks(favorites: favorites, localPlaylists: localPlaylists), openPlayer: openPlayer)
            .onAppear { localPlaylists = LibraryStore.playlists }
    }
}

struct PlaylistScreen: View {
    var id: String
    var title: String
    var openPlayer: () -> Void
    @EnvironmentObject private var player: Player
    @State private var detail: PlaylistDetail?
    @State private var message = ""
    var body: some View {
        GeometryReader { geometry in
            Group {
                if geometry.size.width > geometry.size.height {
                    landscapeCoverFlow
                } else {
                    portraitList
                }
            }
            .statusBarHidden(geometry.size.width > geometry.size.height)
        }
        .screenAmbientBackground()
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("歌单详情")
        .task {
            do { detail = try await MusicAPI.get("local/imported-playlists/\(id)") }
            catch { message = "歌单暂时无法加载" }
        }
    }

    private var portraitList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if let detail {
                    AppleCollectionHeader(title: detail.name, tracks: detail.items, coverURL: detail.cover.flatMap(URL.init(string:)), openPlayer: openPlayer)
                    ForEach(Array(detail.items.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, index: index + 1, active: !track.canPlay) {
                            guard track.canPlay else { player.markUnavailable(track); return }
                            player.setQueue(detail.items, start: track); openPlayer()
                        }
                    }
                } else if !message.isEmpty { Text(message).foregroundStyle(.secondary).padding(.top, 40) }
            }.padding(.horizontal, 18)
        }
    }

    private var landscapeEmptyText: String {
        if !message.isEmpty { return message }
        guard let detail else { return "" }
        return detail.items.isEmpty ? "暂无歌曲" : ""
    }

    private var landscapeCoverFlow: some View {
        let items = (detail?.items ?? []).map { track in
            CodaCoverFlowItem(
                id: track.id,
                title: track.song,
                subtitle: track.singer,
                artworkURL: track.artworkURL(tier: "large"),
                fallbackURL: track.artworkURL(tier: "medium")
            )
        }
        return CodaCoverFlowView(items: items, emptyText: landscapeEmptyText) { index in
            guard let detail, detail.items.indices.contains(index) else { return }
            let track = detail.items[index]
            guard track.canPlay else {
                player.markUnavailable(track)
                return
            }
            if player.current?.id == track.id {
                player.toggle()
            } else {
                player.setQueue(detail.items, start: track)
                openPlayer()
            }
        }
    }
}

struct LocalPlaylistScreen: View {
    var playlist: LocalPlaylist
    var openPlayer: () -> Void
    @EnvironmentObject private var player: Player
    @State private var tracks: [Track] = []
    @State private var rematching = false
    @State private var rematchMessage = ""
    @State private var editing = false
    private var missingCount: Int { tracks.filter { !$0.canPlay }.count }
    var body: some View {
        GeometryReader { geometry in
            Group {
                if geometry.size.width > geometry.size.height {
                    landscapeCoverFlow
                } else {
                    portraitList
                }
            }
            .statusBarHidden(geometry.size.width > geometry.size.height)
        }
        .screenAmbientBackground()
        .navigationTitle(playlist.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation(.easeInOut(duration: 0.2)) { editing.toggle() } } label: {
                    AmbientEditToggleLabel(editing: editing)
                }
            }
            if missingCount > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(rematching ? "匹配中…" : "重新匹配") { Task { await rematchMissing() } }
                        .disabled(rematching)
                        .accessibilityIdentifier("重新匹配按钮")
                }
            }
        }
        .onAppear { tracks = playlist.tracks }
    }

    private var portraitList: some View {
        ScrollView {
            VStack(spacing: 0) {
                AppleCollectionHeader(title: playlist.name, tracks: tracks, openPlayer: openPlayer)
                if missingCount > 0 {
                    Text("\(missingCount) 首暂无音源，已留在歌单里\(rematchMessage.isEmpty ? "" : "：\(rematchMessage)")")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18).padding(.bottom, 10)
                }
                if !tracks.isEmpty {
                    AmbientCard {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            HStack(spacing: 2) {
                                if editing {
                                    Button(role: .destructive) {
                                        removeTrack(at: index)
                                    } label: {
                                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.leading, 8)
                                    .accessibilityLabel("删除\(track.song)")
                                }
                                TrackRow(track: track, index: index + 1, active: !track.canPlay) {
                                    guard track.canPlay else { player.markUnavailable(track); return }; player.setQueue(tracks, start: track); openPlayer()
                                }
                            }
                            .padding(.horizontal, 10)
                            if index < tracks.count - 1 { AmbientRowDivider(leading: 12) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 28)
        }
    }

    private func removeTrack(at index: Int) {
        guard tracks.indices.contains(index) else { return }
        tracks.remove(at: index)
        guard let playlistIndex = LibraryStore.playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        var all = LibraryStore.playlists; all[playlistIndex].tracks = tracks; LibraryStore.playlists = all
    }

    private var landscapeCoverFlow: some View {
        let items = tracks.map { track in
            CodaCoverFlowItem(
                id: track.id,
                title: track.song,
                subtitle: track.singer,
                artworkURL: track.artworkURL(tier: "large"),
                fallbackURL: track.artworkURL(tier: "medium")
            )
        }
        return CodaCoverFlowView(items: items, emptyText: "暂无歌曲") { index in
            guard tracks.indices.contains(index) else { return }
            let track = tracks[index]
            guard track.canPlay else {
                player.markUnavailable(track)
                return
            }
            if player.current?.id == track.id {
                player.toggle()
            } else {
                player.setQueue(tracks, start: track)
                openPlayer()
            }
        }
    }

    private func rematchMissing() async {
        guard !rematching else { return }
        rematching = true
        rematchMessage = ""
        do {
            let updated = try await PlaylistImporter.rematch(tracks: tracks)
            tracks = updated
            if let playlistIndex = LibraryStore.playlists.firstIndex(where: { $0.id == playlist.id }) {
                var all = LibraryStore.playlists; all[playlistIndex].tracks = updated; LibraryStore.playlists = all
            }
            let left = updated.filter { !$0.canPlay }.count
            rematchMessage = left == 0 ? "已全部匹配" : "仍有 \(left) 首暂无音源"
        } catch {
            rematchMessage = (error as? LocalizedError)?.errorDescription ?? "重新匹配失败，请稍后重试"
        }
        rematching = false
    }
}

struct FavoriteScreen: View {
    var openPlayer: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var favorites: FavoriteLibrary
    @State private var editing = false
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if favorites.tracks.isEmpty {
                    Text("暂无喜欢的歌曲").font(.system(size: 14)).foregroundStyle(AppleTokens.Text.secondary).padding(.top, 28)
                } else {
                    AmbientCard {
                        ForEach(Array(favorites.tracks.enumerated()), id: \.element.id) { index, track in
                            HStack(spacing: 2) {
                                if editing {
                                    Button(role: .destructive) {
                                        favorites.remove(at: IndexSet(integer: index))
                                    } label: {
                                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.leading, 8)
                                    .accessibilityLabel("删除\(track.song)")
                                }
                                TrackRow(track: track, index: index + 1, active: !track.canPlay) {
                                    guard track.canPlay else { player.markUnavailable(track); return }
                                    player.setQueue(favorites.tracks, start: track)
                                    openPlayer()
                                }
                            }
                            .padding(.horizontal, 10)
                            if index < favorites.tracks.count - 1 { AmbientRowDivider(leading: 12) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .screenAmbientBackground()
        .navigationTitle("喜欢的歌曲")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation(.easeInOut(duration: 0.2)) { editing.toggle() } } label: {
                    AmbientEditToggleLabel(editing: editing)
                }
            }
        }
        .onAppear { favorites.refresh() }
    }
}

private struct PageSwipeState {
    var excluded: Bool?
    var dragging = false
}

private struct PlayerExclusionFramesKey: PreferenceKey {
    static var defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value.append(contentsOf: nextValue())
    }
}

private extension View {
    @ViewBuilder
    func clearPresentationBackground() -> some View {
        if #available(iOS 16.4, *) {
            self.presentationBackground(.clear)
        } else {
            self
        }
    }

    /// Registers a region that must not start a page-wide song swipe.
    func playerExclusionZone() -> some View {
        background(GeometryReader { proxy in
            Color.clear
                .preference(key: PlayerExclusionFramesKey.self,
                            value: [proxy.frame(in: .named("player"))])
                .allowsHitTesting(false)
        })
    }
}

/// 当前实际音质小标 + 音效快捷切换（播放页与 FM 页共用）。
struct AudioBadgeRow: View {
    @EnvironmentObject private var player: Player
    var body: some View {
        HStack(spacing: 8) {
            Text(player.currentQualityLabel)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(AppleTokens.Text.primary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 1))
                .accessibilityIdentifier("音质徽标")
            Button { player.cycleEffectPreset() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "waveform")
                    Text("音效·\(player.effectPreset.rawValue)")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.16)))
            }
            .accessibilityIdentifier("音效快捷按钮")
        }
    }
}

struct AudioSettingsScreen: View {
    @EnvironmentObject private var player: Player
    @State private var customGains: [Double] = AudioPreferences.customGainsDB
    @State private var debugEffectEnabled: Bool = AudioPreferences.debugEffectEnabled
    private let bandLabels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AmbientSectionHeader(title: "音质")
                AmbientCard {
                    HStack {
                        Text("音质").font(.system(size: 15))
                        Spacer(minLength: 8)
                        Picker("音质", selection: Binding(
                            get: { player.qualityTier },
                            set: { player.setQualityTier($0) })) {
                            Text("标准").tag(PlaybackQuality.standard)
                            Text("高品").tag(PlaybackQuality.high)
                            Text("无损").tag(PlaybackQuality.lossless)
                        }
                        .pickerStyle(.menu)
                        .tint(.white)
                        .accessibilityIdentifier("音质选择")
                    }
                    .padding(.horizontal, 16).frame(minHeight: 48)
                    AmbientRowDivider(leading: 16)
                    HStack {
                        Text("移动网络音质").font(.system(size: 15))
                        Spacer(minLength: 8)
                        Picker("移动网络音质", selection: Binding(
                            get: { player.cellularQualityPreference },
                            set: { player.setCellularQualityPreference($0) })) {
                            Text("320k（默认）").tag(CellularQualityPreference.cap320)
                            Text("跟随 Wi-Fi").tag(CellularQualityPreference.followWifi)
                        }
                        .pickerStyle(.menu)
                        .tint(.white)
                        .accessibilityIdentifier("移动网络音质选择")
                    }
                    .padding(.horizontal, 16).frame(minHeight: 48)
                    AmbientRowDivider(leading: 16)
                    Text("实际音质由音源决定，界面会按当前歌曲显示小标。")
                        .font(.caption).foregroundStyle(AppleTokens.Text.secondary)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                }
                .padding(.horizontal, 16)

                AmbientSectionHeader(title: "音效")
                AmbientCard {
                    ForEach(Array(AudioEffectPreset.settingsVisible(debugEnabled: debugEffectEnabled).enumerated()), id: \.element) { index, preset in
                        Button {
                            player.setEffectPreset(preset)
                        } label: {
                            HStack {
                                Text(preset.rawValue).foregroundStyle(.white)
                                Spacer()
                                if player.effectPreset == preset {
                                    Image(systemName: "checkmark").foregroundStyle(Color.white)
                                }
                            }
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("音效-\(preset.rawValue)")
                        AmbientRowDivider(leading: 16)
                    }
                    Text(Player.currentAudioRoute() == .headphone ? "当前：耳机版参数" : "当前：外放版参数（耳机插入后自动切换）")
                        .font(.caption).foregroundStyle(AppleTokens.Text.secondary)
                        .padding(.horizontal, 16).padding(.top, 8)
                    Toggle("调试音效（电话音）", isOn: Binding(
                        get: { debugEffectEnabled },
                        set: { on in
                            debugEffectEnabled = on
                            AudioPreferences.debugEffectEnabled = on
                            if !on, player.effectPreset == .debugPhone {
                                player.setEffectPreset(.studio)
                            }
                        }))
                        .tint(Color.white)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .accessibilityIdentifier("调试音效开关")
                    if debugEffectEnabled {
                        Text("极端 EQ：1kHz 以下深切，听感像电话音。打开后上方列表会出现「电话音（调试）」，切过去若没变化说明音效链未生效。")
                            .font(.caption).foregroundStyle(AppleTokens.Text.secondary)
                            .padding(.horizontal, 16).padding(.bottom, 10)
                    }
                }
                .padding(.horizontal, 16)

                if player.effectPreset == .custom {
                    AmbientSectionHeader(title: "自定义均衡器")
                    AmbientCard {
                        ForEach(Array(zip(bandLabels.indices, bandLabels)), id: \.0) { index, label in
                            HStack {
                                Text(label).font(.system(size: 12)).frame(width: 34, alignment: .leading)
                                Slider(value: Binding(
                                    get: { customGains[index] },
                                    set: { value in
                                        customGains[index] = value
                                        player.setCustomGain(at: index, value: value)
                                    }), in: -12...12, step: 1)
                                Text(String(format: "%+.0f", customGains[index]))
                                    .font(.system(size: 12)).frame(width: 40, alignment: .trailing)
                            }
                            .padding(.horizontal, 16).frame(minHeight: 40)
                            .accessibilityIdentifier("均衡器-\(label)")
                        }
                    }
                    .padding(.horizontal, 16)
                }

                Text(AppVersion.displayString)
                    .font(.footnote)
                    .foregroundStyle(AppleTokens.Text.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 8)
                    .accessibilityIdentifier("版本号")
            }
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .screenAmbientBackground()
        .foregroundStyle(.white)
        .navigationTitle("音频设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct NowPlayingScreen: View {
    var closePlayer: () -> Void
    private let logger = Logger(subsystem: "ApuMusic", category: "lyrics")
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var favorites: FavoriteLibrary
    @State private var showingFullLyrics = false
    @StateObject private var backgroundTimeline = CodaBackgroundTimeline()
    @State private var palette = CoverPalette.fallback(.darkGray)
    @State private var showingQueue = false
    @State private var coverOffset: CGFloat = 0
    @State private var coverOpacity: Double = 1
    @State private var coverSwitching = false
    @State private var exclusionFrames: [CGRect] = []
    @GestureState private var pageSwipeState = PageSwipeState()

    private var coverSize: CGFloat {
        let bounds = UIScreen.main.bounds
        if bounds.width > bounds.height {
            return min(bounds.width / 2 - 52, max(112, bounds.height * 0.34))
        }
        return min(bounds.width - 46, 376)
    }

    private var artworkKey: String {
        "\(player.current?.id ?? ""):\(player.current?.artworkURL(tier: "medium")?.absoluteString ?? "")"
    }

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            ZStack {
                CodaAmbientBackground(
                    artworkURL: player.current?.artworkURL(tier: "large"),
                    fallbackURL: player.current?.artworkURL(tier: "medium"),
                    isPlaying: player.isPlaying,
                    timeline: backgroundTimeline
                )
                VStack(spacing: 0) {
                    playerHeader
                    if landscape {
                        landscapeBody(in: geometry)
                    } else {
                        portraitBody
                    }
                }
            }
        }
        .coordinateSpace(name: "player")
        .onPreferenceChange(PlayerExclusionFramesKey.self) { exclusionFrames = $0 }
        .simultaneousGesture(pageSwipe)
        .fullScreenCover(isPresented: $showingFullLyrics) {
            LyricsScreen(lyrics: player.lyrics, backgroundColor: palette.primary, timeline: backgroundTimeline) {
                showingFullLyrics = false
            }
            .environmentObject(player)
        }
        .task(id: artworkKey) {
            await loadPalette(for: player.current?.artworkURL(tier: "medium"))
        }
        .sheet(isPresented: $showingQueue) {
            NavigationStack {
                List {
                    ForEach(Array(player.queue.enumerated()), id: \.element.id) { index, track in
                        Button {
                            player.setQueue(player.queue, start: track)
                            showingQueue = false
                        } label: {
                            TrackRow(track: track, index: index + 1, active: index == player.currentIndex) { }
                        }
                        .foregroundStyle(.white)
                        .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
                    }
                    .onMove(perform: player.move)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .screenAmbientBackground()
                .navigationTitle("播放队列")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
            }
        }
    }

    private var portraitBody: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    coverArtwork(size: coverSize)
                        .padding(.top, 4)
                    songInfoRow
                    PlaybackProgressControls(progress: player.progress, seek: player.seek, centerLabel: qualityDetailLabel)
                        .playerExclusionZone()
                    downloadProgress
                    playbackButtons
                    volumeControl
                    LyricsCard(lyrics: player.lyrics, backgroundColor: Color(uiColor: palette.primary)) {
                        logger.debug("Lyrics preview tapped; opening full-screen lyrics")
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { showingFullLyrics = true }
                    }
                    .playerExclusionZone()
                    bottomControls
                }
                .padding(.horizontal, 23).padding(.bottom, 22)
            }
            .scrollDisabled(pageSwipeState.dragging)
            playbackStatus
        }
    }

    private func landscapeBody(in geometry: GeometryProxy) -> some View {
        let halfWidth = geometry.size.width / 2
        let side = min(halfWidth - 52, max(112, geometry.size.height * 0.34))
        return HStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 12) {
                    coverArtwork(size: side)
                    songInfoRow
                    PlaybackProgressControls(progress: player.progress, seek: player.seek, centerLabel: qualityDetailLabel)
                        .playerExclusionZone()
                    downloadProgress
                    playbackButtons
                    volumeControl
                    bottomControls
                    playbackStatus
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            }
            .frame(width: halfWidth)
            .scrollDisabled(pageSwipeState.dragging)
            PlayingLyrics(lyrics: player.lyrics, height: nil)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .frame(width: geometry.size.width - halfWidth)
                .frame(maxHeight: .infinity)
                .playerExclusionZone()
        }
        .frame(maxHeight: .infinity)
    }

    private func coverArtwork(size: CGFloat) -> some View {
        ZStack {
            Artwork(url: player.current?.artworkURL(tier: "large"), fallbackURL: player.current?.artworkURL(tier: "medium"), size: size, track: player.current)
                .id(player.current?.id ?? "")
                .offset(y: coverOffset)
                .opacity(coverOpacity)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge, style: .continuous).stroke(AppleTokens.coverRing, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.42), radius: 26, y: 14)
        .scaleEffect(player.isPlaying ? 1 : 0.85)
        .animation(AppleTokens.Motion.spring, value: player.isPlaying)
        // 真机 iOS 26 上跨层级 matchedGeometryEffect 会把迷你条封面错位到屏幕
        // 右侧、播放页封面消失（FM 页不走 matched 所以正常）；改为各自独立渲染
        // 封面 + 缩放/淡入，保证搜索/已下载歌曲播放页都有海报。
        .contentShape(Rectangle())
        .accessibilityLabel("歌曲封面")
        .accessibilityHint("上滑下一首，下滑上一首")
    }

    private var songInfoRow: some View {
        HStack(spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                Text(player.current?.song ?? "").font(.system(size: 22, weight: .bold)).lineLimit(2)
                Text(player.current?.singer ?? "").font(.system(size: 15)).foregroundStyle(.secondary).lineLimit(1)
                AudioBadgeRow()
            }
            Spacer(minLength: 0)
            Button(action: toggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isFavorite ? AppleTokens.accent : Color.white)
            }
            .buttonStyle(AppleCircularGlassButtonStyle(size: 36))
            .accessibilityLabel(isFavorite ? "取消喜欢" : "喜欢")
            Button { if let current = player.current { downloads.download(current) } } label: {
                if let state = downloads.states[player.current?.id ?? ""] {
                    TrackDownloadControl(state: state, size: 22)
                } else if let current = player.current, downloads.isDownloaded(current) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(.secondary)
                } else {
                    Image(systemName: "arrow.down.to.line").font(.system(size: 20)).foregroundStyle(.white)
                }
            }
            .buttonStyle(AppleCircularGlassButtonStyle(size: 36))
            .accessibilityLabel("下载歌曲")
        }
    }

    private var qualityDetailLabel: String {
        // 只有源文件确为 24-bit 时才会显示「无损 · 24-bit」；未知分辨率不推测。
        PlaybackQualityDetail.label(quality: player.currentQualityLabel,
                                    bitDepth: player.currentBitDepth, sampleRate: player.currentSampleRate)
    }

    private var volumeControl: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").font(.system(size: 11)).foregroundStyle(AppleTokens.Text.tertiary)
            Slider(value: Binding(get: { Double(player.volume) },
                                  set: { player.volume = Float($0) }), in: 0...1)
                .tint(.white)
                .accessibilityIdentifier("音量条")
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 12)).foregroundStyle(AppleTokens.Text.secondary)
        }
    }

    @ViewBuilder
    private var downloadProgress: some View {
        if let current = player.current,
           let state = downloads.states[current.id], let value = state.progress {
            ProgressView(value: value).frame(width: 110)
        }
    }

    private var playbackButtons: some View {
        HStack {
            Button { player.shuffled.toggle() } label: {
                Image(systemName: "shuffle").foregroundStyle(player.shuffled ? Color.white : Color.white.opacity(0.55))
            }
            Spacer()
            Button { Task { await player.previous() } } label: { Image(systemName: "backward.end.fill").font(.system(size: 26)) }
            Spacer()
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 25, weight: .bold))
                    .frame(width: 68, height: 68).background(.white).foregroundStyle(.black).clipShape(Circle())
            }
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            .accessibilityIdentifier("全屏播放控制")
            Spacer()
            Button { Task { await player.next() } } label: { Image(systemName: "forward.end.fill").font(.system(size: 26)) }
            Spacer()
            Button { player.repeatMode = (player.repeatMode + 1) % 3 } label: {
                Image(systemName: player.repeatMode == 2 ? "repeat.1" : "repeat")
                    .foregroundStyle(player.repeatMode > 0 ? Color.white : Color.white.opacity(0.55))
            }
        }
    }

    private var bottomControls: some View {
        HStack(spacing: 34) {
            Button {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { showingFullLyrics = true }
            } label: {
                Label("歌词", systemImage: "quote.bubble")
            }
            .accessibilityLabel("全屏歌词")
            AppleRoutePicker()
                .frame(width: 28, height: 28)
                .accessibilityLabel("投放")
            Button { showingQueue = true } label: {
                Label("队列", systemImage: "list.bullet")
            }
            .accessibilityLabel("播放队列")
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.top, 6)
    }

    @ViewBuilder
    private var playbackStatus: some View {
        if !player.playbackMessage.isEmpty {
            Text(player.playbackMessage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppleTokens.Text.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(AppleTokens.Glass.background)
                .accessibilityIdentifier("播放状态")
        }
    }

    @MainActor
    private func loadPalette(for url: URL?) async {
        guard let url else {
            CodaLog.logger.notice("palette failed reason=no-url fallback=darkGray")
            crossfadePalette(.fallback(.darkGray))
            return
        }
        CodaLog.logger.notice("palette start url=\(url.absoluteString, privacy: .public)")
        if let cached = CoverPaletteCache.shared.cachedPalette(forKey: url.absoluteString) {
            CodaLog.logger.notice("palette immediate cache key=\(url.absoluteString, privacy: .public) \(CodaLog.paletteDescription(cached), privacy: .public)")
            crossfadePalette(cached)
            return
        }
        guard let image = await ArtworkCache.shared.image(for: url, pixelSize: 64), !Task.isCancelled else {
            CodaLog.logger.notice("palette failed reason=image-unavailable key=\(url.absoluteString, privacy: .public)")
            if !Task.isCancelled { crossfadePalette(.fallback(.darkGray)) }
            return
        }
        if Task.isCancelled { return }
        // While the background extraction is pending, use the existing
        // single-color policy as the immediate fallback.
        let fallback = CoverPalette.fallbackColor(image)
        CodaLog.logger.notice("palette fallback key=\(url.absoluteString, privacy: .public) \(CodaLog.paletteDescription(fallback), privacy: .public)")
        crossfadePalette(fallback)
        let extracted = await CoverPaletteCache.shared.palette(for: url, image: image)
        guard !Task.isCancelled else {
            CodaLog.logger.notice("palette failed reason=task-cancelled-after-extract key=\(url.absoluteString, privacy: .public)")
            return
        }
        CodaLog.logger.notice("palette applied key=\(url.absoluteString, privacy: .public) \(CodaLog.paletteDescription(extracted), privacy: .public)")
        crossfadePalette(extracted)
    }

    @MainActor
    private func crossfadePalette(_ next: CoverPalette) {
        withAnimation(.easeInOut(duration: 0.8)) {
            palette = next
        }
    }

    private var pageSwipe: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .named("player"))
            .updating($pageSwipeState) { value, state, _ in
                if state.excluded == nil {
                    state.excluded = gestureStartsInExcludedZone(value.startLocation)
                }
                guard !coverSwitching,
                      state.excluded == false,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                state.dragging = true
            }
            .onChanged { value in
                guard !coverSwitching,
                      !pageSwipeBlocked(at: value.startLocation) else { return }
                let vertical = value.translation.height
                guard abs(vertical) > abs(value.translation.width) else { return }
                coverOffset = vertical
                coverOpacity = 1 - min(abs(vertical) / (coverSize * 3), 0.22)
            }
            .onEnded { value in
                guard !coverSwitching,
                      !pageSwipeBlocked(at: value.startLocation) else { return }
                let vertical = value.translation.height
                let horizontal = value.translation.width
                let predicted = value.predictedEndTranslation.height
                let predictedHorizontal = value.predictedEndTranslation.width
                let verticalDominant = abs(vertical) > abs(horizontal) * 1.35
                let predictedDominant = abs(predicted) > abs(predictedHorizontal) * 1.35
                let shouldSwitch = verticalDominant
                    && (abs(vertical) > 60 || (predictedDominant && abs(predicted) > 140))
                guard shouldSwitch else {
                    bounceCover(up: vertical < 0)
                    return
                }
                if vertical < 0 { nextFromCover() } else { previousFromCover() }
            }
    }

    private func pageSwipeBlocked(at start: CGPoint) -> Bool {
        pageSwipeState.excluded ?? gestureStartsInExcludedZone(start)
    }

    private func gestureStartsInExcludedZone(_ point: CGPoint) -> Bool {
        // The sheet header/dismiss strip is the first 80pt of this page.
        if point.y < 80 { return true }
        // The progress slider is the only horizontal control on this screen;
        // there is no volume slider or horizontal carousel. Any future control
        // that must own horizontal drags uses `playerExclusionZone()`.
        return exclusionFrames.contains { $0.contains(point) }
    }

    private func nextFromCover() {
        guard !player.queue.isEmpty else { return }
        let canAdvance = player.shuffled || player.repeatMode == 1 || player.currentIndex < player.queue.count - 1
        guard canAdvance else {
            bounceCover(up: true)
            return
        }
        moveCover(direction: -1) { await player.next() }
    }

    private func previousFromCover() {
        guard !player.queue.isEmpty else { return }
        if !player.shuffled && player.currentIndex == 0 {
            bounceCover(up: false)
            player.restartCurrent()
            return
        }
        moveCover(direction: 1) { await player.previous() }
    }

    private func moveCover(direction: CGFloat, action: @escaping () async -> Void) {
        coverSwitching = true
        withAnimation(.easeOut(duration: 0.16)) {
            coverOffset = direction * coverSize * 0.55
            coverOpacity = 0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            let before = player.current?.id
            await action()
            let changed = player.current?.id != before
            coverOffset = -direction * coverSize * 0.38
            coverOpacity = 0
            // Let the new artwork identity commit at the incoming edge before
            // animating it into place.
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                coverOffset = 0
                coverOpacity = 1
            }
            if changed {
                let feedback = UIImpactFeedbackGenerator(style: .light)
                feedback.impactOccurred()
            }
            coverSwitching = false
        }
    }

    private func bounceCover(up: Bool) {
        guard !coverSwitching else { return }
        // A horizontal or tap-like gesture never moved the cover, so there is
        // nothing to spring back from.
        guard abs(coverOffset) > 1 else { return }
        coverSwitching = true
        withAnimation(.easeOut(duration: 0.12)) {
            coverOffset = up ? -24 : 24
            coverOpacity = 0.86
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(110))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                coverOffset = 0
                coverOpacity = 1
            }
            coverSwitching = false
        }
    }

    private var playerHeader: some View {
        ZStack(alignment: .leading) {
            VStack(spacing: 3) {
                Text("正在播放").font(.system(size: 13, weight: .semibold))
                Text(player.current?.album ?? "阿噗音乐").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 55)
            .frame(maxWidth: .infinity)

            Button { closePlayer() } label: {
                Image(systemName: "chevron.down").font(.system(size: 15, weight: .semibold))
                    .frame(width: 48, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起播放器")
            .accessibilityIdentifier("收起播放器")
        }
        .frame(height: 52)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 44).onEnded { gesture in
            guard gesture.translation.height > 110,
                  gesture.translation.height > abs(gesture.translation.width) * 1.15 else { return }
            closePlayer()
        })
    }
    private var isFavorite: Bool { player.current.map(favorites.contains) ?? false }
    private func toggleFavorite() {
        guard let track = player.current else { return }
        favorites.toggle(track)
    }
}

struct DownloadedScreen: View {
    var openPlayer: () -> Void
    @EnvironmentObject private var player: Player
    @State private var items = DownloadStore.tracks
    @State private var editing = false
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if items.isEmpty {
                    Text("暂无已下载歌曲").font(.system(size: 14)).foregroundStyle(AppleTokens.Text.secondary).padding(.top, 28)
                } else {
                    HStack(spacing: 12) {
                        Button {
                            player.playDownloadedQueue(items.map(\.track), shuffled: false)
                            openPlayer()
                        } label: { Label("播放全部", systemImage: "play.fill") }
                        .buttonStyle(ApplePillButtonStyle(prominent: true))
                        Button {
                            player.playDownloadedQueue(items.map(\.track), shuffled: true)
                            openPlayer()
                        } label: { Label("随机播放", systemImage: "shuffle") }
                        .buttonStyle(ApplePillButtonStyle())
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    AmbientCard {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 2) {
                                if editing {
                                    Button(role: .destructive) {
                                        DownloadStore.remove(item)
                                        items = DownloadStore.tracks
                                    } label: {
                                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.leading, 8)
                                    .accessibilityLabel("删除\(item.track.song)")
                                }
                                TrackRow(track: item.track, index: index + 1) {
                                    player.setQueue(items.map(\.track), start: item.track, downloadedQueue: true)
                                    openPlayer()
                                }
                            }
                            .padding(.horizontal, 10)
                            if index < items.count - 1 { AmbientRowDivider(leading: 12) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .screenAmbientBackground()
        .navigationTitle("已下载").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation(.easeInOut(duration: 0.2)) { editing.toggle() } } label: {
                    AmbientEditToggleLabel(editing: editing)
                }
            }
        }
        .onAppear { items = DownloadStore.tracks }
    }
}

struct LyricsCard: View {
    @ObservedObject var lyrics: PlaybackLyrics
    var backgroundColor: Color
    var open: () -> Void
    var body: some View {
        Button(action: open) {
            LyricsPreview(lyrics: lyrics, backgroundColor: backgroundColor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("展开歌词")
        .accessibilityHint(lyrics.hasLyrics ? "单击打开全屏歌词" : "歌词尚未加载或为空，单击查看全屏歌词页")
    }
}

/// The compact lyrics block on the player page: three lines around the
/// current one, no nested scrolling, tap opens the full-screen view.
struct LyricsPreview: View {
    @ObservedObject var lyrics: PlaybackLyrics
    var backgroundColor: Color

    var body: some View {
        VStack(alignment: .center, spacing: 7) {
            PlayingLyrics(lyrics: lyrics, height: 120)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(16)
        .background {
            ZStack {
                backgroundColor
                Color.black.opacity(0.38)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .accessibilityIdentifier("歌词预览")
    }
}

struct LyricsScreen: View {
    @ObservedObject var lyrics: PlaybackLyrics
    var backgroundColor: UIColor
    var timeline: CodaBackgroundTimeline? = nil
    var onClose: () -> Void
    @EnvironmentObject private var player: Player

    var body: some View {
        ZStack {
            CodaAmbientBackground(artworkURL: player.current?.artworkURL(tier: "large"),
                                  fallbackURL: player.current?.artworkURL(tier: "medium"),
                                  isPlaying: player.isPlaying,
                                  timeline: timeline)
            Color.black.opacity(0.16)
                .ignoresSafeArea()
                .accessibilityIdentifier("全屏歌词")
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { onClose() } label: {
                        Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("关闭歌词")
                    Spacer(minLength: 0)
                    VStack(spacing: 2) {
                        Text(player.current?.song ?? "").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(player.current?.singer ?? "").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Color.clear.frame(width: 44, height: 44)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                VStack {
                    if lyrics.lines.isEmpty {
                        Spacer(minLength: 0)
                        Text(lyrics.text.isEmpty ? "暂无歌词" : lyrics.text).font(.system(size: 17)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).padding(.horizontal, 28)
                        Spacer(minLength: 0)
                    } else {
                        PlayingLyrics(lyrics: lyrics, height: nil, isFullScreen: true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                    if value.translation.height > 100 { onClose() }
                })
                LyricsControlBar()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LyricsControlBar: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        VStack(spacing: 6) {
            PlaybackProgressControls(progress: player.progress, seek: player.seek)
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 24, weight: .bold))
                    .frame(width: 58, height: 58)
                    .background(.white).foregroundStyle(.black).clipShape(Circle())
            }
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            .accessibilityIdentifier("歌词播放控制")
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }
}

struct PlayingLyrics: View {
    @ObservedObject var lyrics: PlaybackLyrics
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var clock = CodaKaraokeClock()
    @State private var followPolicy = LyricsFollowPolicy()
    @State private var scrollTask: Task<Void, Never>?
    @State private var lyricDragActive = false
    /// `nil` lets the scroll view take all remaining height (full-screen use).
    var height: CGFloat? = 150
    var isFullScreen: Bool = false

    var body: some View {
        if lyrics.lines.isEmpty {
            Text(lyrics.text.isEmpty ? "暂无歌词" : lyrics.text)
                .font(.system(size: 15)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            GeometryReader { geometry in
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                                let active = index == lyrics.currentIndex
                                let distance = abs(index - lyrics.currentIndex)
                                let translation = lyrics.translations.indices.contains(index) ? lyrics.translations[index] : nil
                                let segments = CodaKaraokeTiming.segments(forLineAt: index, in: lyrics.lines)
                                CodaKaraokeLineView(
                                    clock: clock,
                                    index: index,
                                    line: line,
                                    translation: translation,
                                    active: active,
                                    distance: distance,
                                    segments: segments,
                                    reduceMotion: reduceMotion,
                                    animationKey: lyrics.currentIndex
                                )
                                .id(index)
                            }
                        }
                        .padding(.horizontal, isFullScreen ? 24 : 0)
                        .padding(.top, max(30, geometry.size.height * CodaKaraokeStyle.focusAnchorY))
                        .padding(.bottom, max(30, geometry.size.height * (1 - CodaKaraokeStyle.focusAnchorY)))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .modifier(CodaLyricsScrollBounceModifier(reduceMotion: reduceMotion))
                    .simultaneousGesture(DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            guard abs(value.translation.height) >= abs(value.translation.width) else { return }
                            if !lyricDragActive {
                                lyricDragActive = true
                                followPolicy.beginDragging()
                                scrollTask?.cancel()
                            }
                        }
                        .onEnded { value in
                            guard lyricDragActive else { return }
                            lyricDragActive = false
                            guard abs(value.translation.height) >= abs(value.translation.width) else { return }
                            followPolicy.endDragging(at: ProcessInfo.processInfo.systemUptime)
                            scrollTask?.cancel()
                            scrollTask = Task { @MainActor in
                                try? await Task.sleep(for: .seconds(3))
                                guard !Task.isCancelled,
                                      followPolicy.canFollow(at: ProcessInfo.processInfo.systemUptime) else { return }
                                withAnimation(reduceMotion ? .easeInOut(duration: 0.18) : .easeInOut(duration: 0.25)) {
                                    proxy.scrollTo(lyrics.currentIndex, anchor: CodaKaraokeStyle.focusAnchor)
                                }
                            }
                        })
                    .onAppear {
                        clock.start { player.currentPlaybackSeconds() }
                        proxy.scrollTo(lyrics.currentIndex, anchor: CodaKaraokeStyle.focusAnchor)
                    }
                    .onChange(of: lyrics.currentIndex) { index in
                        guard followPolicy.canFollow(at: ProcessInfo.processInfo.systemUptime) else { return }
                        let animation: Animation = reduceMotion
                            ? .easeInOut(duration: 0.2)
                            : .spring(response: CodaKaraokeStyle.springResponse,
                                      dampingFraction: CodaKaraokeStyle.springDampingFraction)
                        withAnimation(animation) {
                            proxy.scrollTo(index, anchor: CodaKaraokeStyle.focusAnchor)
                        }
                    }
                    .onDisappear {
                        scrollTask?.cancel()
                        clock.stop()
                    }
                }
            }.frame(height: height)
        }
    }
}

struct AppleRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = .white
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct PlaybackProgressControls: View {
    @ObservedObject var progress: PlaybackProgress
    var seek: (Double) -> Void
    var centerLabel: String? = nil

    var body: some View {
        VStack(spacing: 5) {
            Slider(value: Binding(get: { progress.timing.position }, set: seek),
                   in: 0...max(progress.timing.duration, 1))
                .tint(.white)
            HStack {
                Text(time(progress.timing.position)).accessibilityIdentifier("已播放时间")
                Spacer(minLength: 4)
                if let centerLabel {
                    Text(centerLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppleTokens.Text.secondary)
                        .accessibilityIdentifier("进度条音质")
                }
                Spacer(minLength: 4)
                Text("-\(time(max(0, progress.timing.duration - progress.timing.position)))")
            }
            .font(.system(size: 11, design: .rounded))
            .foregroundStyle(AppleTokens.Text.secondary)
        }
    }

    private func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        return "\(Int(seconds) / 60):\(String(format: "%02d", Int(seconds) % 60))"
    }
}

struct TrackRow: View {
    var track: Track
    var index: Int
    var active = false
    var action: () -> Void
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var favorites: FavoriteLibrary
    @EnvironmentObject private var player: Player
    private var unavailable: Bool { !track.canPlay || player.isUnavailable(track) }
    var body: some View {
        HStack(spacing: 8) {
            Button {
                if unavailable { player.markUnavailable(track) } else { action() }
            } label: {
                HStack(spacing: 11) {
                ZStack {
                    Text("\(index)")
                        .font(.system(size: 12, design: .rounded))
                        .opacity(player.current?.id == track.id ? 0 : 1)
                    if player.current?.id == track.id {
                        Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                            .symbolRenderingMode(.hierarchical)
                    }
                }
                .frame(width: 20)
                Artwork(url: track.artworkURL(tier: "medium"), fallbackURL: track.artworkURL(tier: "small"), size: 42, track: track)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.song).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    Text(track.singer).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    if let album = track.album, !album.isEmpty {
                        Text(album).font(.system(size: 11)).foregroundStyle(AppleTokens.Text.secondary).lineLimit(1)
                    }
                    if track.playable == false {
                        Text("暂无音源").font(.system(size: 11)).foregroundStyle(AppleTokens.Text.secondary).lineLimit(1)
                    }
                }
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("歌曲-\(track.song)")
            if let seconds = track.duration, seconds > 0 {
                Text("\(Int(seconds) / 60):\(String(format: "%02d", Int(seconds) % 60))")
                    .font(.system(size: 11, design: .rounded)).foregroundStyle(.tertiary)
            }
            Button { downloads.download(track) } label: {
                if let state = downloads.states[track.id] {
                    // Only this row observes this track's progress.
                    TrackDownloadControl(state: state)
                } else if downloads.errors[track.id] != nil {
                    Image(systemName: "exclamationmark.circle")
                        .font(.system(size: 15)).foregroundStyle(AppleTokens.Text.secondary)
                } else {
                    // The in-memory index replaces a filesystem lookup in every
                    // row body, which used to lock and decode the download list.
                    Image(systemName: downloads.isDownloaded(track) ? "checkmark.circle.fill" : "arrow.down.to.line")
                        .font(.system(size: 15)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 30, height: 44)
            .buttonStyle(.plain)
            .disabled(unavailable || downloads.isDownloaded(track))
            .accessibilityLabel("下载\(track.song)")
            Menu {
                Button { addFavorite() } label: { Label(favorites.contains(track) ? "从喜欢的歌曲移除" : "加入喜欢的歌曲", systemImage: "heart") }
                ForEach(LibraryStore.playlists) { playlist in
                    Button(playlist.name) { addToPlaylist(playlist) }
                }
                if downloads.isDownloaded(track) {
                    Divider()
                    // Explicit re-download; the old file is replaced only after
                    // the new copy is verified complete.
                    Button("重新下载") { downloads.redownload(track) }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 30, height: 40)
            }
        }
        .padding(.horizontal, 5)
        .frame(height: 64)
        .opacity(unavailable ? 0.45 : 1)
        .foregroundStyle(unavailable ? Color.secondary : (player.current?.id == track.id ? AppleTokens.accent : Color.white))
    }
    private func addFavorite() {
        favorites.toggle(track)
    }
    private func addToPlaylist(_ playlist: LocalPlaylist) {
        var items = LibraryStore.playlists
        guard let index = items.firstIndex(where: { $0.id == playlist.id }) else { return }
        if !items[index].tracks.contains(track) { items[index].tracks.append(track); LibraryStore.playlists = items }
    }
}

struct FeaturedTrack: View {
    var track: Track
    var body: some View {
        HStack(spacing: 10) {
            Artwork(url: track.artworkURL(tier: "medium"), fallbackURL: track.artworkURL(tier: "small"), size: 58, track: track)
            VStack(alignment: .leading, spacing: 5) {
                Text(track.song).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                Text(track.singer).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(maxWidth: .infinity, minHeight: 74)
        .background(AppleTokens.Glass.background)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .opacity(track.canPlay ? 1 : 0.48)
    }
}

struct Artwork: View {
    var url: URL?
    var size: CGFloat
    var fallbackURL: URL? = nil
    var track: Track? = nil
    @State private var image: UIImage?
    @State private var fallbackImage: UIImage?

    init(url: URL?, fallbackURL: URL? = nil, size: CGFloat, track: Track? = nil) {
        self.url = url
        self.fallbackURL = fallbackURL
        self.size = size
        self.track = track
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let fallbackImage {
                Image(uiImage: fallbackImage).resizable().scaledToFill()
            } else {
                ZStack {
                    AppleTokens.Glass.background
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.32, weight: .light))
                        .foregroundStyle(AppleTokens.Text.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .task(id: "\(track?.platform ?? ""):\(track?.id ?? ""):\(url?.absoluteString ?? ""):\(size)") {
            image = nil
            fallbackImage = nil
            let pixels = Int((size * UIScreen.main.scale).rounded())
            if let fallbackURL {
                fallbackImage = ArtworkCache.shared.cachedImage(for: fallbackURL, pixelSize: pixels)
                    ?? ArtworkCache.shared.cachedPreviewImage(for: fallbackURL)
            }
            var primaryURL = url
            if primaryURL == nil, let track { primaryURL = await ArtworkCache.shared.artworkURL(for: track, tier: size >= 240 ? "large" : "medium") }
            guard !Task.isCancelled, let primaryURL else { return }
            var fetched = await ArtworkCache.shared.image(for: primaryURL, pixelSize: pixels)
            guard !Task.isCancelled else { return }
            if fetched == nil, let original = track?.artwork, original != primaryURL {
                fetched = await ArtworkCache.shared.image(for: original, pixelSize: pixels)
            }
            guard !Task.isCancelled else { return }
            if fetched == nil, let fallbackURL, fallbackURL != primaryURL {
                fetched = await ArtworkCache.shared.image(for: fallbackURL, pixelSize: pixels)
            }
            guard !Task.isCancelled else { return }
            image = fetched
        }
    }
}

struct PlaylistArtwork: View {
    var url: URL?
    var tracks: [Track]
    var size: CGFloat

    var body: some View {
        Group {
            if let url {
                Artwork(url: Track.artworkURL(url.absoluteString, tier: "large"), fallbackURL: url, size: size)
            } else if let firstCover = tracks.first(where: { $0.artwork != nil })?.artworkURL(tier: "medium") {
                Artwork(url: firstCover, fallbackURL: tracks.first(where: { $0.artwork != nil })?.artworkURL(tier: "small"), size: size)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "music.note.list").font(.system(size: size * 0.23, weight: .light))
                    Text("歌单").font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(AppleTokens.Text.secondary)
                .frame(width: size, height: size)
                .background(AppleTokens.Glass.background)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}

/// Progress for one track. Observing a per-track object is what keeps a
/// progress update from redrawing the whole list.
struct TrackDownloadControl: View {
    @ObservedObject var state: TrackDownload
    var size: CGFloat = 21

    var body: some View {
        if state.preparing && (state.progress ?? 0) < 0.01 {
            ProgressView()
        } else if let value = state.progress {
            ProgressView(value: value).frame(width: size)
        } else if state.downloaded {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(.secondary)
        } else {
            Image(systemName: "arrow.down.to.line").font(.system(size: 15)).foregroundStyle(.secondary)
        }
    }
}

struct TrackSkeletonRow: View {
    var body: some View {
        HStack(spacing: 11) {
            RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.09)).frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 7) {
                RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.12)).frame(width: 178, height: 11)
                RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.07)).frame(width: 116, height: 9)
            }
            Spacer()
        }
        .frame(height: 64)
        .accessibilityHidden(true)
    }
}
