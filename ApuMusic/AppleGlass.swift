import SwiftUI

typealias AppleCircleGlassButtonStyle = AppleCircularGlassButtonStyle

struct AppleCollectionHeader: View {
    let title: String
    let tracks: [Track]
    var coverURL: URL? = nil
    let openPlayer: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadManager

    var body: some View {
        VStack(spacing: 18) {
            PlaylistArtwork(url: coverURL, tracks: tracks, size: 244)
                .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge))
                .overlay(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge).stroke(AppleTokens.coverRing, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .multilineTextAlignment(.center)
            Text("\(tracks.count) 首歌曲")
                .font(.subheadline)
                .foregroundStyle(AppleTokens.Text.secondary)
            HStack(spacing: 12) {
                Button {
                    if let first = tracks.first(where: \.canPlay) {
                        player.setQueue(tracks, start: first)
                        openPlayer()
                    }
                } label: { Label("播放", systemImage: "play.fill") }
                .buttonStyle(ApplePillButtonStyle(prominent: true))
                Button {
                    if let first = tracks.filter(\.canPlay).randomElement() {
                        player.setQueue(tracks, start: first)
                        player.shuffled = true
                        openPlayer()
                    }
                } label: { Label("随机播放", systemImage: "shuffle") }
                .buttonStyle(ApplePillButtonStyle())
            }
            Button {
                for track in tracks where track.canPlay { downloads.download(track) }
            } label: { Image(systemName: "arrow.down") }
            .buttonStyle(AppleCircularGlassButtonStyle())
            .accessibilityLabel("下载全部")
        }
        .foregroundStyle(AppleTokens.Text.primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .accessibilityIdentifier("Apple歌单头部")
    }
}
