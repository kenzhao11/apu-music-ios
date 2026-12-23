import SwiftUI

/// App-wide cover-driven ambient background. Reuses CodaAmbientBackground's
/// Metal flow (already 0.8s crossfade between covers), pauses when playback is
/// paused, when the scene is inactive, or under Reduce Motion.
struct GlobalAmbientBackground: View {
    let artworkURL: URL?
    let fallbackURL: URL?
    let isPlaying: Bool
    var scrim: Bool = true

    @State private var shownURL: URL?

    private var url: URL? { artworkURL ?? fallbackURL ?? shownURL }

    var body: some View {
        ZStack {
            AppleTokens.Ambient.fallback.ignoresSafeArea()
            CodaAmbientBackground(
                artworkURL: url,
                fallbackURL: fallbackURL ?? shownURL,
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
        .onAppear { if shownURL == nil { shownURL = url } }
        .onChange(of: artworkURL?.absoluteString) { _ in
            if let artworkURL { shownURL = artworkURL }
        }
        .accessibilityIdentifier("GlobalAmbientBackground")
    }
}
