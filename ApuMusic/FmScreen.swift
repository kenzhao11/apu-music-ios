import QuartzCore
import SwiftUI
import UIKit

/// 全屏 FM 页，对齐网站版（网易云黑胶页式）：模糊封面背景、黑胶唱片匀速旋转
/// （Core Animation，暂停冻结在当前角度）、唱针落/抬、切歌 580ms 时序
/// （抬针 150 → 滑出 140 → 滑入 140 → 落针 150）、点唱片切换歌词。
/// 视觉时序独立编排，音频由 Player 立即切换，不被动画拖慢。
struct FmScreen: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var favorites: FavoriteLibrary
    @State private var displayedTrack: Track?
    @State private var tonearmDown = false
    @State private var recordOffset: CGFloat = 0
    @State private var recordOpacity: Double = 1
    @State private var showingLyrics = false
    @State private var showingDiscover = false
    @State private var switchTask: Task<Void, Never>?

    private var recordSize: CGFloat { min(UIScreen.main.bounds.width - 64, 340) }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 16) {
                ZStack {
                    Text("阿噗FM")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("FM标题")
                    HStack {
                        Button {
                            showingDiscover = true
                        } label: {
                            Image(systemName: "rectangle.grid.2x2.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(AppleTokens.Glass.chip))
                                .overlay(Circle().stroke(AppleTokens.Glass.border, lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("发现")
                        .accessibilityIdentifier("FM发现按钮")
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 8)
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
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color(red: 29 / 255, green: 185 / 255, blue: 84 / 255)))
                        .accessibilityIdentifier("FM再听一遍")
                }
                if !player.playbackMessage.isEmpty || (player.playbackFailed && !player.fmActive) {
                    VStack(spacing: 8) {
                        if !player.playbackMessage.isEmpty {
                            Text(player.playbackMessage)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(player.playbackFailed ? Color.orange : Color.secondary)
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
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.white.opacity(0.18)))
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
        .onChange(of: player.current?.id) { _ in handleTrackChange() }
        .onChange(of: player.isPlaying) { playing in
            if switchTask == nil {
                withAnimation(.easeOut(duration: 0.3)) { tonearmDown = playing }
            }
        }
        .onDisappear { switchTask?.cancel(); switchTask = nil }
    }

    // MARK: - 背景（封面放大模糊 + 压暗，切歌淡入淡出）

    private var background: some View {
        // GeometryReader 强制背景层只占容器尺寸：ZStack 子元素尺寸会反向撑大容器。
        GeometryReader { geometry in
            ZStack {
                Color.black
                if let displayedTrack {
                    Artwork(url: displayedTrack.artworkURL(tier: "large"),
                            fallbackURL: displayedTrack.artworkURL(tier: "medium"),
                            size: 520,
                            track: displayedTrack)
                        .blur(radius: 36)
                        .opacity(0.5)
                        .id(displayedTrack.id)
                        .transition(.opacity)
                }
                Color.black.opacity(0.5)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .animation(.easeInOut(duration: 0.45), value: displayedTrack?.id)
        .ignoresSafeArea()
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
                    .offset(x: recordOffset)
                    .opacity(recordOpacity)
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

    private var recordFace: some View {
        ZStack {
            Circle()
                .fill(Color.black)
            ForEach(1...5, id: \.self) { ring in
                Circle()
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
                    .padding(CGFloat(ring) * recordSize * 0.055)
            }
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                .padding(2)
            Artwork(url: displayedTrack?.artworkURL(tier: "large"),
                    fallbackURL: displayedTrack?.artworkURL(tier: "medium"),
                    size: recordSize * 0.62,
                    track: displayedTrack)
                .clipShape(Circle())
            Circle()
                .fill(Color(white: 0.75))
                .frame(width: 10, height: 10)
        }
        .shadow(color: .black.opacity(0.6), radius: 18, y: 10)
    }

    private var tonearm: some View {
        ZStack(alignment: .topTrailing) {
            Capsule()
                .fill(LinearGradient(colors: [Color(white: 0.45), Color(white: 0.92), Color(white: 0.4)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 6, height: recordSize * 0.62)
                .padding(.top, 24)
                .rotationEffect(.degrees(17), anchor: .top)
            Capsule()
                .fill(LinearGradient(colors: [Color(white: 0.22), Color.black],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 14, height: 32)
                .rotationEffect(.degrees(24))
                .offset(x: -recordSize * 0.13, y: recordSize * 0.52)
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.96), Color(white: 0.55), Color(white: 0.3)],
                                     center: .topLeading, startRadius: 2, endRadius: 16))
                .frame(width: 28, height: 28)
                .shadow(color: .black.opacity(0.5), radius: 4, y: 3)
        }
        .frame(width: 150, height: recordSize * 0.72)
        .rotationEffect(.degrees(tonearmDown ? 0 : -40), anchor: UnitPoint(x: 0.82, y: 0.06))
        .accessibilityHidden(true)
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

    // MARK: - 切歌时序（580ms 独立编排，不阻塞音频）

    private func handleTrackChange() {
        guard let current = player.current else {
            displayedTrack = nil
            return
        }
        guard let existingTrack = displayedTrack, existingTrack.id != current.id else {
            if displayedTrack?.id != current.id { displayedTrack = current }
            return
        }
        let newTrack = current
        switchTask?.cancel()
        switchTask = Task { @MainActor in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                recordOffset = 0
                recordOpacity = 1
            }
            withAnimation(.easeOut(duration: 0.15)) { tonearmDown = false }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.14)) {
                recordOffset = -(recordSize + 60)
                recordOpacity = 0
            }
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            withTransaction(transaction) {
                displayedTrack = newTrack
                recordOffset = recordSize + 60
                recordOpacity = 0
            }
            withAnimation(.easeOut(duration: 0.14)) {
                recordOffset = 0
                recordOpacity = 1
            }
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                tonearmDown = player.isPlaying
            }
            switchTask = nil
        }
    }
}

/// 黑胶旋转：Core Animation 转 layer，暂停时冻结在当前角度（不回弹 0 度），
/// 恢复时从当前角度继续。内容是托管的 SwiftUI 唱面。
private struct VinylDisc<Content: View>: UIViewRepresentable {
    var spinning: Bool
    var content: Content

    init(spinning: Bool, @ViewBuilder content: () -> Content) {
        self.spinning = spinning
        self.content = content()
    }

    final class Coordinator {
        var host: UIHostingController<AnyView>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> DiscHostingView {
        let view = DiscHostingView()
        let host = UIHostingController(rootView: AnyView(content))
        host.view.backgroundColor = .clear
        view.hostingController = host
        view.addSubview(host.view)
        context.coordinator.host = host
        return view
    }

    func updateUIView(_ uiView: DiscHostingView, context: Context) {
        context.coordinator.host?.rootView = AnyView(content)
        uiView.updateSpinning(spinning)
    }
}

/// CATransform3D 的 Z 轴旋转角：与 CATransform3DMakeRotation 同号
/// （m21 存的是 -sin(rad)，直接 atan2(m21, m11) 会得到反向角，暂停冻结时会跳变）。
enum FmDiscAngle {
    static func angle(from transform: CATransform3D) -> Double {
        atan2(-Double(transform.m21), Double(transform.m11))
    }
}

private final class DiscHostingView: UIView {
    var hostingController: UIHostingController<AnyView>?
    private var spinning = false
    private static let spinKey = "apu.fm.spin"

    override func layoutSubviews() {
        super.layoutSubviews()
        hostingController?.view.frame = bounds
    }

    func updateSpinning(_ spinning: Bool) {
        guard spinning != self.spinning else { return }
        self.spinning = spinning
        let angle = currentAngle()
        layer.removeAnimation(forKey: Self.spinKey)
        layer.transform = CATransform3DMakeRotation(CGFloat(angle), 0, 0, 1)
        guard spinning else { return }
        let animation = CABasicAnimation(keyPath: "transform.rotation.z")
        animation.fromValue = angle
        animation.toValue = angle + 2 * Double.pi
        animation.duration = 18
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.fillMode = .forwards
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        layer.add(animation, forKey: Self.spinKey)
    }

    private func currentAngle() -> Double {
        let transform = layer.presentation()?.transform ?? layer.transform
        return FmDiscAngle.angle(from: transform)
    }
}
