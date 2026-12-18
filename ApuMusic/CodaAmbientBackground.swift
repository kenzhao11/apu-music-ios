import SwiftUI
import UIKit

/// Cover-art driven Metal background. The heavy blur is produced once on a
/// background queue and cached by artwork URL; CAMetalLayer + CADisplayLink
/// render the drifting, folded layers at 30fps.
struct CodaAmbientBackground: View {
    let artworkURL: URL?
    let fallbackURL: URL?
    let isPlaying: Bool
    var timeline: CodaBackgroundTimeline? = nil

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shouldRun: Bool {
        scenePhase == .active && isPlaying && !reduceMotion
    }

    var body: some View {
        CodaMetalBackgroundRepresentable(
            artworkURL: artworkURL,
            fallbackURL: fallbackURL,
            isRunning: shouldRun,
            timeline: timeline
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .ignoresSafeArea()
        .accessibilityIdentifier("CodaAmbientBackground")
        .onChange(of: shouldRun) { running in timeline?.setRunning(running) }
        .onAppear {
            timeline?.setRunning(shouldRun)
            CodaLog.logger.notice(
                "ambient appear size=\(UIScreen.main.bounds.width, privacy: .public)x\(UIScreen.main.bounds.height, privacy: .public) artwork=\(artworkURL?.absoluteString ?? "nil", privacy: .public) running=\(shouldRun, privacy: .public) reduceMotion=\(reduceMotion, privacy: .public)"
            )
        }
    }
}
