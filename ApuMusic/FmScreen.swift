import QuartzCore
import SwiftUI
import UIKit

/// 全屏 FM 页：Apple Music 风播放器外壳，背景复用全局封面流动背景
/// （与主站/播放页同一套 GlobalAmbientBackground / CodaAmbientBackground，
/// 换色 0.8 秒），中心大封面、点封面切换歌词；FM 选歌/预载/换源/上报逻辑不动。
struct FmScreen: View {
    /// build36: 阿噗FM 成为底部 Dock 标签（嵌入空间）时的返回首页回调。
    var onClose: (() -> Void)? = nil
    var embedded: Bool = false
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var favorites: FavoriteLibrary
    @State private var displayedTrack: Track?
    @State private var showingLyrics = false
    @State private var showingDiscover = false
    @GestureState private var pullDown: CGFloat = 0

    private var recordSize: CGFloat {
        if embedded { return min(UIScreen.main.bounds.width - 112, 250) }
        return min(UIScreen.main.bounds.width - 64, 340)
    }

    var body: some View {
        ZStack {
            background
            VStack(spacing: embedded ? 10 : 16) {
                ZStack {
                    VStack(spacing: 2) {
                        Text("阿噗FM")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .accessibilityIdentifier("FM标题")
                        Text("APU FM / 深夜电台")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppleTokens.Text.secondary)
                    }
                    HStack {
                        if let onClose {
                            Button(action: onClose) {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(AppleCircularGlassButtonStyle(size: 40))
                            .accessibilityLabel("返回首页")
                            .accessibilityIdentifier("FM返回按钮")
                        }
                        Spacer()
                        Button {
                            showingDiscover = true
                        } label: {
                            Image(systemName: "rectangle.grid.2x2.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(AppleCircularGlassButtonStyle(size: 40))
                        .accessibilityLabel("发现")
                        .accessibilityIdentifier("FM发现按钮")
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, embedded ? 0 : 8)
                channelPills
                Spacer(minLength: 4)
                stage
                meta
                PlaybackProgressControls(progress: player.progress, seek: player.seek)
                    .padding(.horizontal, 28)
                controls
                HStack(spacing: 10) {
                    Button("频道") { showingDiscover = true }
                        .buttonStyle(ApplePillButtonStyle())
                    Button("本周黑胶") { showingDiscover = true }
                        .buttonStyle(ApplePillButtonStyle())
                    Button("歌词") { showingLyrics.toggle() }
                        .buttonStyle(ApplePillButtonStyle())
                }
                .accessibilityIdentifier("FM底部胶囊")
                if player.weeklyCompleted {
                    Button("再听一遍") { player.replayWeekly() }
                        .buttonStyle(ApplePillButtonStyle())
                        .accessibilityIdentifier("FM再听一遍")
                }
                if !player.playbackMessage.isEmpty || (player.playbackFailed && !player.fmActive) {
                    VStack(spacing: 8) {
                        if !player.playbackMessage.isEmpty {
                            Text(player.playbackMessage)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(AppleTokens.Text.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                                .accessibilityIdentifier("播放状态")
                        }
                        if player.playbackFailed && !player.fmActive {
                            Button("重试") {
                                Task {
                                    await player.startFmIfNeeded()
                                    if displayedTrack == nil { displayedTrack = player.current }
                                }
                            }
                            .buttonStyle(ApplePillButtonStyle())
                            .accessibilityIdentifier("FM重试按钮")
                        }
                    }
                }
                Spacer(minLength: 6)
            }
            .padding(.bottom, 10)
        }
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // build36：进入阿噗FM必须能回首页——左上角返回按钮 + 下滑手势 / 左边缘右滑返回。
        .offset(y: pullDown)
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .updating($pullDown) { value, state, _ in
                    guard embedded else { return }
                    if value.startLocation.x < 22, value.translation.width > 0,
                       abs(value.translation.width) > abs(value.translation.height) {
                        state = min(value.translation.width, 140)
                    } else if value.translation.height > 0,
                              abs(value.translation.height) > abs(value.translation.width) {
                        state = min(value.translation.height, 160)
                    }
                }
                .onEnded { value in
                    guard embedded, let onClose else { return }
                    let edgeSwipe = value.startLocation.x < 22 && value.translation.width > 70
                        && abs(value.translation.width) > abs(value.translation.height)
                    if edgeSwipe || value.translation.height > 110 { onClose() }
                }
        )
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: pullDown)
        // 根容器不能挂 accessibilityIdentifier：SwiftUI 会把它覆盖到全部子元素上
        // （子按钮的 FM播放控制/FM下一首 会被改成同一个 id），故不挂、测试按标题文本查。
        .task {
            if displayedTrack == nil { displayedTrack = player.current }
            await player.startFmIfNeeded()
            if displayedTrack == nil { displayedTrack = player.current }
        }
        .fullScreenCover(isPresented: $showingDiscover) {
            DiscoverScreen().environmentObject(player).preferredColorScheme(.dark)
        }
        .onChange(of: player.current?.id) { _ in
            withAnimation(AppleTokens.Motion.spring) { displayedTrack = player.current }
        }
    }

    private var channelPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FmScene.allCases, id: \.self) { scene in
                    let selected = player.fmScene == scene
                    Button(scene.title) {
                        _ = player.selectFmChannel(scene: scene, lang: player.fmLang)
                    }
                    .buttonStyle(ApplePillButtonStyle(prominent: selected))
                    .accessibilityIdentifier("FM频道-\(scene.title)")
                }
                Menu {
                    ForEach(FmLang.allCases, id: \.self) { lang in
                        Button(lang.title) {
                            _ = player.selectFmChannel(scene: player.fmScene, lang: lang)
                        }
                    }
                } label: {
                    Text(player.fmLang.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(Capsule().fill(AppleTokens.Glass.chip))
                        .overlay(Capsule().stroke(AppleTokens.Glass.border, lineWidth: 0.5))
                }
                .accessibilityIdentifier("FM语种")
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - 背景（与主站/播放页共用全局封面流动背景）

    private var background: some View {
        GlobalAmbientBackground(
            artworkURL: displayedTrack?.artworkURL(tier: "large") ?? player.current?.artworkURL(tier: "large"),
            fallbackURL: displayedTrack?.artworkURL(tier: "medium") ?? player.current?.artworkURL(tier: "medium"),
            isPlaying: player.isPlaying,
            scrim: false
        )
    }

    // MARK: - 唱片 + 唱针 / 歌词

    private var stage: some View {
        ZStack {
            if showingLyrics, player.lyrics.hasLyrics {
                PlayingLyrics(lyrics: player.lyrics, height: recordSize)
                    .frame(width: recordSize, height: recordSize)
                    .accessibilityIdentifier("FM歌词")
            } else {
                Artwork(url: displayedTrack?.artworkURL(tier: "large"),
                        fallbackURL: displayedTrack?.artworkURL(tier: "medium"),
                        size: recordSize,
                        track: displayedTrack)
                    .frame(width: recordSize, height: recordSize)
                    .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge, style: .continuous).stroke(AppleTokens.coverRing, lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.45), radius: 26, y: 14)
                    .frame(width: recordSize, height: recordSize)
            }
        }
        .frame(height: recordSize)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("FM唱片")
        .accessibilityHint(player.lyrics.hasLyrics ? "点按切换歌词" : "")
        .onTapGesture {
            if player.lyrics.hasLyrics { showingLyrics.toggle() }
        }
    }

    // MARK: - 歌名/歌手与控制

    private var meta: some View {
        VStack(spacing: 5) {
            Text(displayedTrack?.song ?? player.current?.song ?? "")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(AppleTokens.Text.primary)
                .lineLimit(1)
                .accessibilityIdentifier("FM歌曲名")
            Text(displayedTrack?.singer ?? player.current?.singer ?? "")
                .font(.system(size: 15))
                .foregroundStyle(AppleTokens.Text.secondary)
                .lineLimit(1)
            if let reunion = FmPoolTrack.reunionText(likedAtMS: player.fmLikedAtMS(for: displayedTrack ?? player.current)) {
                Text(reunion)
                    .font(.system(size: 12))
                    .foregroundStyle(AppleTokens.Text.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("FM重逢文案")
            }
            AudioBadgeRow()
        }
        .padding(.horizontal, 24)
    }

    private var controls: some View {
        HStack(spacing: 26) {
            Button { Task { await player.next() } } label: {
                Image(systemName: "hand.thumbsdown")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle(AppleTokens.Text.secondary)
            .accessibilityLabel("不想听")
            .accessibilityIdentifier("FM不想听")

            Button {
                if player.weeklyCompleted { player.replayWeekly() } else { player.toggle() }
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 34, weight: .bold))
                    .frame(width: 56, height: 56)
            }
            .foregroundStyle(.white)
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            .accessibilityIdentifier("FM播放控制")

            Button { Task { await player.next() } } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 28, weight: .bold))
                    .frame(width: 54, height: 54)
            }
            .foregroundStyle(.white)
            .accessibilityLabel("下一首")
            .accessibilityIdentifier("FM下一首")

            Button {
                if let track = player.current { favorites.toggle(track) }
            } label: {
                Image(systemName: (player.current.map { favorites.contains($0) } ?? false) ? "heart.fill" : "heart")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle((player.current.map { favorites.contains($0) } ?? false) ? AppleTokens.accent : Color.white.opacity(0.82))
            .accessibilityLabel("红心")
            .accessibilityIdentifier("FM红心")
        }
        .padding(.vertical, 2)
        .appleGlass(cornerRadius: AppleTokens.Radius.pill)
    }

}

/// CATransform3D 的 Z 轴旋转角：与 CATransform3DMakeRotation 同号
/// （m21 存的是 -sin(rad)，直接 atan2(m21, m11) 会得到反向角，暂停冻结时会跳变）。
enum FmDiscAngle {
    static func angle(from transform: CATransform3D) -> Double {
        atan2(-Double(transform.m21), Double(transform.m11))
    }
}
