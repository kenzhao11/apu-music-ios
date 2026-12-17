import SwiftUI

/// Four large blurred color blobs behind the player. Their motion uses a
/// clock that only accumulates while active, so backgrounding or pausing
/// freezes the exact position and resuming continues from there.
struct CodaAmbientBackground: View {
    let palette: CoverPalette
    let isPlaying: Bool

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var accumulated: Double = 0
    @State private var activeSince: Date?

    private var shouldRun: Bool { scenePhase == .active && isPlaying && !reduceMotion }

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldRun)) { timeline in
                let elapsed = elapsedTime(at: timeline.date)
                let blobSide = max(proxy.size.width, proxy.size.height) * 0.62
                let blurRadius = max(38, max(proxy.size.width, proxy.size.height) * 0.10)
                ZStack {
                    Color.black
                    ForEach(Array(palette.uiColorsForFourBlobs.enumerated()), id: \.offset) { index, color in
                        let point = CodaAmbientMotion.normalizedPosition(index: index, elapsed: elapsed)
                        Circle()
                            .fill(Color(uiColor: color))
                            .frame(width: blobSide, height: blobSide)
                            .position(x: point.x * proxy.size.width, y: point.y * proxy.size.height)
                    }
                }
                .blur(radius: blurRadius)
                .drawingGroup()
                .clipped()
                .overlay(Color.black.opacity(palette.overlayOpacity))
            }
        }
        .ignoresSafeArea()
        .accessibilityIdentifier("CodaAmbientBackground")
        .onAppear {
            syncClock()
            CodaLog.logger.notice("ambient appear palette=\(CodaLog.paletteDescription(palette), privacy: .public) active=\(shouldRun, privacy: .public)")
        }
        .onDisappear { pauseClock() }
        .onChange(of: scenePhase) { _ in
            if scenePhase == .active { resumeClock() } else { pauseClock() }
        }
        .onChange(of: isPlaying) { _ in
            if shouldRun { resumeClock() } else { pauseClock() }
        }
        .onChange(of: reduceMotion) { _ in
            if shouldRun { resumeClock() } else { pauseClock() }
        }
    }

    private func elapsedTime(at date: Date) -> Double {
        guard let activeSince else { return accumulated }
        return accumulated + max(0, date.timeIntervalSince(activeSince))
    }

    private func syncClock() {
        if shouldRun { resumeClock() } else { pauseClock() }
    }

    private func resumeClock() {
        guard shouldRun, activeSince == nil else { return }
        activeSince = Date()
    }

    private func pauseClock() {
        if let activeSince {
            accumulated += max(0, Date().timeIntervalSince(activeSince))
        }
        activeSince = nil
    }
}
