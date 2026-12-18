import SwiftUI

/// build30: 横屏封面流底部的一条简单控制（进度条 + 上一首/播放暂停/下一首）。
struct CoverFlowPlaybackBar: View {
    @EnvironmentObject private var player: Player
    let showPrevious: Bool
    let playIdentifier: String
    let previousIdentifier: String
    let nextIdentifier: String

    var body: some View {
        VStack(spacing: 2) {
            CompactCoverFlowSlider(progress: player.progress, seek: player.seek)
            HStack(spacing: 28) {
                if showPrevious {
                    Button { Task { await player.previous() } } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("上一首")
                    .accessibilityIdentifier(previousIdentifier)
                }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(.white)
                        .foregroundStyle(.black)
                        .clipShape(Circle())
                }
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
                .accessibilityIdentifier(playIdentifier)
                Button { Task { await player.next() } } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("下一首")
                .accessibilityIdentifier(nextIdentifier)
            }
        }
        .padding(.horizontal, 34)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .background(
            LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.55)],
                           startPoint: .top, endPoint: .bottom)
        )
    }
}

private struct CompactCoverFlowSlider: View {
    @ObservedObject var progress: PlaybackProgress
    var seek: (Double) -> Void

    var body: some View {
        Slider(value: Binding(get: { progress.timing.position }, set: seek),
               in: 0...max(progress.timing.duration, 1))
            .tint(Color(red: 0, green: 0.87, blue: 0.9))
            .accessibilityIdentifier("封面流进度条")
    }
}
