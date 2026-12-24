import SwiftUI

/// Remembers the newest cover URL so cold launch / paused state / no current
/// track still shows the last played cover instead of a grey fallback.
enum RecentArtworkStore {
    static let key = "appleUI.recentArtworkURL.v1"

    static var last: URL? {
        guard let raw = UserDefaults.standard.string(forKey: key),
              let url = URL(string: raw), !raw.isEmpty else { return nil }
        return url
    }

    static func remember(_ url: URL?) {
        guard let url, !url.absoluteString.isEmpty else { return }
        UserDefaults.standard.set(url.absoluteString, forKey: key)
    }
}

/// App-wide cover-driven ambient background. Reuses CodaAmbientBackground's
/// Metal flow (already 0.8s crossfade between covers), pauses when playback is
/// paused, when the scene is inactive, or under Reduce Motion.
struct GlobalAmbientBackground: View {
    let artworkURL: URL?
    let fallbackURL: URL?
    let isPlaying: Bool
    var scrim: Bool = true

    @State private var shownURL: URL?

    private var url: URL? { artworkURL ?? fallbackURL ?? shownURL ?? RecentArtworkStore.last }

    var body: some View {
        ZStack {
            AppleTokens.Ambient.fallback.ignoresSafeArea()
            CodaAmbientBackground(
                artworkURL: url,
                fallbackURL: fallbackURL ?? shownURL ?? RecentArtworkStore.last,
                isPlaying: isPlaying
            )
            .opacity(1)
            if scrim {
                LinearGradient(
                    colors: [Color.black.opacity(0.10), Color.black.opacity(0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            if shownURL == nil { shownURL = url }
            RecentArtworkStore.remember(artworkURL ?? fallbackURL)
        }
        .onChange(of: artworkURL?.absoluteString) { _ in
            if let artworkURL {
                shownURL = artworkURL
                RecentArtworkStore.remember(artworkURL)
            }
        }
        .accessibilityIdentifier("GlobalAmbientBackground")
    }
}

/// 页面内的封面流动背景：SwiftUI `NavigationStack` 自带不透明黑底，会把
/// `MusicShell` 的 GlobalAmbientBackground 整片盖住（真机与模拟器截图都只剩
/// 底部 Dock 外露背景，内容区纯黑）。把背景画在 NavigationStack 里面的页面
/// 根视图上，才能让首页/资料库/歌单/已下载等页面透出 Apple Music 风背景。
struct ScreenAmbientBackground: ViewModifier {
    @EnvironmentObject private var player: Player
    var scrim: Bool = true

    private var artworkURL: URL? {
        player.current?.artworkURL(tier: "medium") ?? player.current?.artworkURL(tier: "small")
    }

    func body(content: Content) -> some View {
        content.background {
            GlobalAmbientBackground(
                artworkURL: artworkURL,
                fallbackURL: nil,
                isPlaying: player.isPlaying,
                scrim: scrim
            )
        }
    }
}

extension View {
    func screenAmbientBackground(scrim: Bool = true) -> some View {
        modifier(ScreenAmbientBackground(scrim: scrim))
    }
}
