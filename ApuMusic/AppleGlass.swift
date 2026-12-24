import SwiftUI

/// Glass surface. iOS 26+ uses the system Liquid Glass material when the
/// compiler has its API; iOS 16–25 simulates it with .ultraThinMaterial plus
/// the shared tint, border, top highlight and shadow values.
struct AppleGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = AppleTokens.Radius.card
    var tint: Bool = true

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(AppleTokens.Glass.border, lineWidth: AppleTokens.Glass.borderWidth))
        } else {
            simulated(content)
        }
        #else
        simulated(content)
        #endif
    }

    @ViewBuilder
    private func simulated(_ content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        if tint {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(AppleTokens.Glass.background)
                        }
                    }
                    .overlay(alignment: .top) {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [AppleTokens.Glass.highlight, .clear], startPoint: .top, endPoint: .center),
                                lineWidth: 1
                            )
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(AppleTokens.Glass.border, lineWidth: AppleTokens.Glass.borderWidth)
                    }
                    .shadow(color: AppleTokens.Glass.shadow, radius: AppleTokens.Glass.shadowRadius, x: 0, y: AppleTokens.Glass.shadowY)
            }
    }
}

extension View {
    func appleGlass(cornerRadius: CGFloat = AppleTokens.Radius.card, tint: Bool = true) -> some View {
        modifier(AppleGlassModifier(cornerRadius: cornerRadius, tint: tint))
    }
}

/// Pill glass button used by 播放 / 随机播放 / FM pills.
struct ApplePillButtonStyle: ButtonStyle {
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(minHeight: 40)
            .background {
                Capsule(style: .continuous)
                    .fill(prominent ? Color.white.opacity(0.22) : AppleTokens.Glass.chip)
                    .overlay(Capsule(style: .continuous).stroke(AppleTokens.Glass.border, lineWidth: 0.5))
            }
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(AppleTokens.Motion.fastSpring, value: configuration.isPressed)
    }
}

/// Round glass icon button (back, download, more, search, favorite).
struct AppleCircularGlassButtonStyle: ButtonStyle {
    var size: CGFloat = 40

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(AppleTokens.Glass.chip))
            .overlay(Circle().stroke(AppleTokens.Glass.border, lineWidth: 0.5))
            .shadow(color: AppleTokens.Glass.shadow.opacity(0.5), radius: 10, y: 4)
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(AppleTokens.Motion.fastSpring, value: configuration.isPressed)
    }
}

/// Kept for older call sites/tests; the canonical name is
/// `AppleCircularGlassButtonStyle`.
typealias AppleCircleGlassButtonStyle = AppleCircularGlassButtonStyle

struct AppleCollectionHeader: View {
    let title: String
    let tracks: [Track]
    var coverURL: URL? = nil
    let openPlayer: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadManager

    private var subtitle: String {
        let singer = tracks.first?.singer.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let count = "\(tracks.count) 首歌曲"
        return singer.isEmpty ? count : "\(singer) · \(count)"
    }

    var body: some View {
        VStack(spacing: 16) {
            PlaylistArtwork(url: coverURL, tracks: tracks, size: 244)
                .clipShape(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge))
                .overlay(RoundedRectangle(cornerRadius: AppleTokens.Radius.coverLarge).stroke(AppleTokens.coverRing, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(AppleTokens.Text.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button {
                    if let first = tracks.first(where: \.canPlay) {
                        player.setQueue(tracks, start: first)
                        openPlayer()
                    }
                } label: { Label("播放", systemImage: "play.fill") }
                .buttonStyle(ApplePillButtonStyle(prominent: true))
                .accessibilityLabel("播放全部")
                Button {
                    if let first = tracks.filter(\.canPlay).randomElement() {
                        player.setQueue(tracks, start: first)
                        player.shuffled = true
                        openPlayer()
                    }
                } label: { Label("随机播放", systemImage: "shuffle") }
                .buttonStyle(ApplePillButtonStyle())
            }
            HStack(spacing: 12) {
                Button {
                    for track in tracks where track.canPlay { downloads.download(track) }
                } label: { Image(systemName: "arrow.down") }
                .buttonStyle(AppleCircularGlassButtonStyle())
                .accessibilityLabel("下载全部")
                Menu {
                    ForEach(LibraryStore.playlists) { playlist in
                        Button(playlist.name) {
                            var items = LibraryStore.playlists
                            guard let index = items.firstIndex(where: { $0.id == playlist.id }) else { return }
                            let known = Set(items[index].tracks)
                            items[index].tracks.append(contentsOf: tracks.filter { !known.contains($0) })
                            LibraryStore.playlists = items
                        }
                    }
                } label: { Image(systemName: "ellipsis") }
                .buttonStyle(AppleCircularGlassButtonStyle())
                .accessibilityLabel("更多")
            }
        }
        .foregroundStyle(AppleTokens.Text.primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .accessibilityIdentifier("Apple歌单头部")
    }
}
