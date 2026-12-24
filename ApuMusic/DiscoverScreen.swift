import SwiftUI

/// Apple Music 风发现（浏览）页：顶部场景/语种 + 本周黑胶卡片，全屏或嵌入打开。
/// 背景复用全局封面流动背景；强调色仅用于当前 Tab/当前行/红心，其他按钮均为白色/浅玻璃；
/// SpotifyTheme 仅保留旧标识符/测试兼容，其值全部指向 AppleTokens。
private enum SpotifyTheme {
    // Apple Music redesign: legacy name kept for existing tests/identifiers,
    // every value now points at the shared Apple design tokens.
    static let background = AppleTokens.Ambient.fallback
    static let topGradient = Color.clear
    static let card = AppleTokens.Glass.background
    static let cardPressed = Color.white.opacity(0.2)
    static let secondaryText = AppleTokens.Text.secondary
    static let tertiaryText = AppleTokens.Text.tertiary
    static let chip = AppleTokens.Glass.chip
    static let line = Color.white.opacity(0.12)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

struct DiscoverScreen: View {
    var embedded: Bool = false
    @EnvironmentObject private var player: Player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var weekly: FmWeeklyResponse?
    @State private var weeklyLoaded = false
    @State private var detailWeek: String?

    private var detailEntry: FmWeeklyEntry? {
        guard let detailWeek else { return nil }
        if let entry = weekly?.current, entry.week == detailWeek { return entry }
        return weekly?.weeks.first { $0.week == detailWeek }
    }

    var body: some View {
        ZStack {
            if embedded {
                Color.clear
            } else {
                GlobalAmbientBackground(
                    artworkURL: player.current?.artworkURL(tier: "large"),
                    fallbackURL: player.current?.artworkURL(tier: "medium"),
                    isPlaying: player.isPlaying,
                    scrim: true
                )
            }
            if let entry = detailEntry {
                WeeklyDetailView(entry: entry, player: player, onBack: {
                    detailWeek = nil
                    Task { await loadWeekly() }
                })
            } else {
                mainContent
            }
            if !player.fmChannelNotice.isEmpty {
                VStack {
                    Spacer()
                    Text(player.fmChannelNotice)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(SpotifyTheme.cardPressed))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.5))
                        .accessibilityIdentifier("频道提示")
                        .padding(.bottom, 32)
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .task { await loadWeekly() }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            Task { await loadWeekly() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .fmWeeklyCacheDidChange)) { _ in
            if let cached = FmWeeklyCache.load() { weekly = cached }
        }
    }

    private var mainContent: some View {
        ZStack(alignment: .top) {
            Color.clear
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    topBar
                    browseHero
                    VStack(alignment: .leading, spacing: 0) {
                        sectionHeading("场景频道")
                        sceneGrid
                        langRow.padding(.top, 16)
                        sectionHeading("本周黑胶").padding(.top, 28)
                        weeklySection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 48)
                }
            }
        }
    }

    private var browseHero: some View {
        let candidates = player.fmPoolRaw.compactMap { item -> (String, URL)? in
            guard let raw = item.cover, let url = Track.artworkURL(MusicAPI.resolveResourceURLString(raw), tier: "large") else { return nil }
            return (item.title, url)
        }
        return Group {
            if !candidates.isEmpty {
                TabView {
                    ForEach(Array(candidates.prefix(5).enumerated()), id: \.offset) { _, item in
                        ZStack(alignment: .bottomLeading) {
                            Artwork(url: item.1, size: 400)
                                .frame(maxWidth: .infinity)
                                .frame(height: 172)
                                .clipped()
                            LinearGradient(colors: [.clear, .black.opacity(0.68)], startPoint: .center, endPoint: .bottom)
                            Text(item.0).font(.system(size: 21, weight: .bold)).padding(16)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.card))
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .frame(height: 172)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("发现浏览轮播")
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            if !embedded {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.6))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
                .accessibilityIdentifier("发现返回")
            } else {
                Color.clear.frame(width: 36, height: 36)
            }
            Text("发现")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .accessibilityIdentifier("发现标题")
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 9)
        .padding(.bottom, 10)
    }

    private func sectionHeading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white)
            .padding(.bottom, 12)
    }

    private var sceneGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(FmScene.allCases, id: \.self) { scene in
                SceneTile(
                    scene: scene,
                    coverURL: sceneCoverURL(scene),
                    selected: player.fmScene == scene,
                    action: { _ = player.selectFmChannel(scene: scene, lang: player.fmLang) })
            }
        }
    }

    private func sceneCoverURL(_ scene: FmScene) -> URL? {
        let matches = player.fmPoolRaw.filter {
            guard let cover = $0.cover, !cover.isEmpty else { return false }
            return FmChannelFilter.trackInScene(mood: $0.mood, tempo: $0.tempo, scene: scene)
        }
        guard !matches.isEmpty else { return nil }
        let day = Int(Date().timeIntervalSince1970 / 86400)
        let offset = (day + scene.rawValue.count * 7) % matches.count
        let cover = MusicAPI.resolveResourceURLString(matches[offset].cover)
        return Track.artworkURL(cover, tier: nil)
    }

    private var langRow: some View {
        HStack(spacing: 10) {
            Text("语种")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .fixedSize()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FmLang.allCases, id: \.self) { lang in
                        let selected = player.fmLang == lang
                        Button {
                            _ = player.selectFmChannel(scene: player.fmScene, lang: lang)
                        } label: {
                            Text(lang.title)
                                .font(.system(size: 13, weight: selected ? .bold : .medium))
                                .foregroundStyle(selected ? Color.black : Color.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(selected ? Color.white : SpotifyTheme.chip))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("语种-\(lang.title)")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var weeklySection: some View {
        if !weeklyLoaded {
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text("正在加载本周唱片…")
                    .font(.system(size: 13))
                    .foregroundStyle(SpotifyTheme.secondaryText)
                Spacer()
            }
            .padding(.vertical, 20)
        } else if let current = weekly?.current {
            WeeklyCard(
                entry: current,
                onOpen: { detailWeek = current.week },
                onPlay: { playWeekly(current) })
            pastShelf.padding(.top, 12)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("本周唱片还没准备好")
                    .font(.system(size: 14))
                    .foregroundStyle(SpotifyTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(RoundedRectangle(cornerRadius: 8).fill(SpotifyTheme.card))
                    .accessibilityIdentifier("本周唱片空状态")
                pastShelf
            }
        }
    }

    private var pastEntries: [FmWeeklyEntry] {
        guard let weekly else { return [] }
        let currentWeek = weekly.current?.week ?? weekly.week
        return weekly.weeks.filter { $0.week != currentWeek }
    }

    @ViewBuilder
    private var pastShelf: some View {
        let entries = pastEntries
        if entries.isEmpty {
            Text("往期唱片会放在这里")
                .font(.system(size: 13))
                .foregroundStyle(SpotifyTheme.tertiaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
                .accessibilityIdentifier("往期唱片空状态")
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(entries, id: \.week) { entry in
                        PastWeeklyCard(entry: entry, onOpen: { detailWeek = entry.week })
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func playWeekly(_ entry: FmWeeklyEntry, startIndex: Int? = nil) {
        let visible = FmWeeklyView.visibleTracks(entry)
        guard !visible.isEmpty else { return }
        let start = startIndex ?? FmWeeklyView.firstUnheardIndex(visible)
        player.playWeekly(week: entry.week, tracks: visible.map(\.track), startIndex: start)
    }

    @MainActor
    private func loadWeekly() async {
        do {
            let data = try await MusicAPI.fmWeekly()
            weekly = data
            FmWeeklyCache.save(data)
        } catch {
            weekly = FmWeeklyCache.load()
        }
        weeklyLoaded = true
    }
}

// MARK: - Scene tile

private struct SceneTile: View {
    let scene: FmScene
    let coverURL: URL?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                AppleTokens.Glass.background
                GeometryReader { geo in
                    if let coverURL {
                        Artwork(url: coverURL, size: 84)
                            .rotationEffect(.degrees(25))
                            .position(x: geo.size.width - 24, y: geo.size.height - 18)
                    }
                }
                .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 4) {
                    Text(scene.title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                    Text(scene.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(14)
                if selected {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.black.opacity(0.28), lineWidth: 3))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(14)
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .background(AppleTokens.Glass.background)
            .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppleTokens.Radius.card, style: .continuous)
                    .stroke(selected ? Color.white.opacity(0.88) : AppleTokens.Glass.border, lineWidth: selected ? 2 : 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("场景-\(scene.title)")
    }
}

// MARK: - Weekly card

private struct DiscoverCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(configuration.isPressed ? SpotifyTheme.cardPressed : SpotifyTheme.card))
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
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

private struct WeeklyCard: View {
    let entry: FmWeeklyEntry
    let onOpen: () -> Void
    let onPlay: () -> Void

    var body: some View {
        let listened = FmWeeklyView.listenedCount(entry)
        let total = entry.total ?? entry.tracks.count
        let minutes = FmWeeklyView.minutes(entry)
        let subtitle = "\(total) 首 · 约 \(minutes > 0 ? "\(minutes)" : "--") 分钟 · 已听 \(listened)/\(total)"
        ZStack(alignment: .bottomTrailing) {
            Button(action: onOpen) {
                HStack(alignment: .center, spacing: 12) {
                    Artwork(url: weeklyCoverURL(entry), size: 104)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("唱片 · \(FmWeeklyView.dateRange(entry.week))")
                            .font(.system(size: 12))
                            .foregroundStyle(SpotifyTheme.secondaryText)
                            .lineLimit(1)
                        Text(entry.title ?? "")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .multilineTextAlignment(.leading)
                            .accessibilityIdentifier("本周唱片标题")
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(SpotifyTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                            .accessibilityIdentifier("本周唱片信息")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 预留给右下角圆形播放键，保证小屏文字不与播放键重叠。
                    .padding(.trailing, 54)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(DiscoverCardButtonStyle())
            .accessibilityLabel("唱片 · \(FmWeeklyView.dateRange(entry.week))，\(entry.title ?? "")，\(subtitle)")
            .accessibilityIdentifier("本周唱片卡片")

            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color.white))
            }
            .buttonStyle(.plain)
            .padding(.trailing, 14)
            .padding(.bottom, 14)
            .accessibilityLabel("播放本周唱片")
            .accessibilityIdentifier("本周唱片播放")
        }
    }
}

private struct PastWeeklyCard: View {
    let entry: FmWeeklyEntry
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    Artwork(url: weeklyCoverURL(entry), size: 120)
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white))
                        .padding(8)
                }
                Text(entry.title ?? "")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(FmWeeklyView.dateRange(entry.week))
                    .font(.system(size: 12))
                    .foregroundStyle(SpotifyTheme.secondaryText)
            }
            .padding(10)
            .frame(width: 140, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(SpotifyTheme.card))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("往期唱片-\(entry.week)")
    }
}

// MARK: - Weekly detail

private struct WeeklyDetailView: View {
    let entry: FmWeeklyEntry
    @ObservedObject var player: Player
    let onBack: () -> Void

    var body: some View {
        let visible = FmWeeklyView.visibleTracks(entry)
        let total = entry.total ?? entry.tracks.count
        let listened = FmWeeklyView.listenedCount(entry)
        let minutes = FmWeeklyView.minutes(entry)
        let startIndex = FmWeeklyView.firstUnheardIndex(visible)
        let locallyDone = player.weeklyCompleted && player.weeklyWeek == entry.week
        let done = entry.completed == true || locallyDone
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: onBack) {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                        Text("返回").font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.black.opacity(0.62)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("周唱片返回")
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 10)

                hero(visible: visible, total: total, listened: listened, minutes: minutes,
                     startIndex: startIndex, done: done)
                    .padding(.horizontal, 16)

                VStack(spacing: 0) {
                    ForEach(visible.indices, id: \.self) { index in
                        let item = visible[index]
                        let isCurrent = player.weeklyActive && !player.weeklyCompleted
                            && player.weeklyWeek == entry.week
                            && player.current?.id == item.track.id
                        WeeklyRow(
                            index: index,
                            item: item,
                            isCurrent: isCurrent,
                            onTap: {
                                player.playWeekly(week: entry.week,
                                                  tracks: visible.map(\.track),
                                                  startIndex: index)
                            })
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 10)
                .padding(.bottom, 40)
            }
        }
        .background(SpotifyTheme.background.ignoresSafeArea())
    }

    private func hero(visible: [FmWeeklyVisibleTrack], total: Int, listened: Int,
                      minutes: Int, startIndex: Int, done: Bool) -> some View {
        let mood = topMood
        let fraction = total > 0 ? min(max(Double(listened) / Double(total), 0), 1) : 0
        let playTitle: String = done ? "再听一遍" : (startIndex > 0 ? "继续·第 \(startIndex + 1) 首" : "播放")
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Artwork(url: weeklyCoverURL(entry), size: 108)
                VStack(alignment: .leading, spacing: 7) {
                    Text("\(FmWeeklyView.dateRange(entry.week)) · \((entry.isCurrent ?? true) ? "本周唱片" : "往期唱片")")
                        .font(.system(size: 12))
                        .foregroundStyle(SpotifyTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(entry.title ?? "")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("周唱片详情标题")
                    Text("共 \(total) 首 · 约 \(minutes) 分钟" + (mood.isEmpty ? "" : " · \(mood)"))
                        .font(.system(size: 13))
                        .foregroundStyle(SpotifyTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("周唱片详情信息")
                    Button {
                        guard !visible.isEmpty else { return }
                        player.playWeekly(week: entry.week,
                                          tracks: visible.map(\.track),
                                          startIndex: done ? 0 : startIndex)
                    } label: {
                        Text(playTitle)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("周唱片播放")
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(SpotifyTheme.line)
                            Capsule().fill(Color.white.opacity(0.9))
                                .frame(width: geo.size.width * fraction)
                        }
                    }
                    .frame(height: 4)
                    .padding(.top, 4)
                    Text("已听 \(listened)/\(total)")
                        .font(.system(size: 12))
                        .foregroundStyle(SpotifyTheme.secondaryText)
                        .accessibilityIdentifier("周唱片已听")
                    if done {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("本周唱片听完了")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                            Button {
                                guard !visible.isEmpty else { return }
                                player.playWeekly(week: entry.week,
                                                  tracks: visible.map(\.track),
                                                  startIndex: 0)
                            } label: {
                                Text("再听一遍")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .overlay(Capsule().stroke(Color.white.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("再听一遍详情")
                        }
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(AppleTokens.Glass.background))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var topMood: String {
        var counts: [String: Int] = [:]
        for track in entry.tracks {
            if let mood = track.mood, !mood.isEmpty { counts[mood, default: 0] += 1 }
        }
        return counts.sorted { $0.value > $1.value }.first?.key ?? ""
    }
}

private struct WeeklyRow: View {
    let index: Int
    let item: FmWeeklyVisibleTrack
    let isCurrent: Bool
    let onTap: () -> Void

    private var durationText: String {
        let sec = max(0, Int((item.track.duration ?? 0).rounded()))
        return String(format: "%d:%02d", sec / 60, sec % 60)
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Group {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white)
                    } else {
                        Text("\(index + 1)")
                            .font(.system(size: 13))
                            .foregroundStyle(SpotifyTheme.secondaryText)
                            .monospacedDigit()
                    }
                }
                .frame(width: 22)
                Artwork(url: item.track.artworkURL(tier: "small"), size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.track.song)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    Text(item.track.singer)
                        .font(.system(size: 13))
                        .foregroundStyle(SpotifyTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if item.heard {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(SpotifyTheme.secondaryText)
                        .frame(width: 16)
                } else {
                    Color.clear.frame(width: 16)
                }
                Text(durationText)
                    .font(.system(size: 12))
                    .foregroundStyle(SpotifyTheme.secondaryText)
                    .monospacedDigit()
                    .frame(minWidth: 34, alignment: .trailing)
            }
            .frame(height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("周唱片歌曲-\(index + 1)")
    }
}
