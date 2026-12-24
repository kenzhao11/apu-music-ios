import AVFoundation
import Foundation

/// Pure policy for AVAudioSession interruptions (navigation prompts, short
/// videos, calls). Player owns the side effects; this struct owns the rules.
struct AudioInterruptionPolicy: Equatable {
    /// Without `.shouldResume` (navigation prompts, short-video apps) we still
    /// resume short interruptions up to this many seconds.
    static let maxUnconditionalResumeSeconds: TimeInterval = 60

    private(set) var isInterrupted = false
    private(set) var wasPlayingBeforeInterruption = false
    private(set) var startedAt: Date?
    private(set) var userPausedDuringInterruption = false

    /// FM's 15-second no-sound watchdog must not count time while interrupted.
    var pausesFmWatchdog: Bool { isInterrupted }

    mutating func began(wasPlaying: Bool, at date: Date = Date()) {
        guard !isInterrupted else { return }
        isInterrupted = true
        wasPlayingBeforeInterruption = wasPlaying
        startedAt = date
        userPausedDuringInterruption = false
    }

    mutating func userPaused() {
        guard isInterrupted else { return }
        userPausedDuringInterruption = true
    }

    /// Returns whether playback should resume, then clears the interruption.
    mutating func ended(at date: Date = Date(), options: AVAudioSession.InterruptionOptions) -> Bool {
        guard isInterrupted else { return false }
        let wasPlaying = wasPlayingBeforeInterruption
        let pausedByUser = userPausedDuringInterruption
        let elapsed = startedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0
        isInterrupted = false
        wasPlayingBeforeInterruption = false
        startedAt = nil
        userPausedDuringInterruption = false
        guard wasPlaying, !pausedByUser else { return false }
        if options.contains(.shouldResume) { return true }
        return elapsed <= Self.maxUnconditionalResumeSeconds
    }

    /// iOS 14.5+ reports app suspension as an interruption reason; ignore it.
    static func isAppSuspendedInterruption(reasonRaw: UInt?) -> Bool {
        guard let raw = reasonRaw,
              let reason = AVAudioSession.InterruptionReason(rawValue: raw) else { return false }
        return reason == .appWasSuspended
    }

    /// A delayed AVAudioSession activation must not start playback when the
    /// user paused (or playback intent was cleared) while activation was in flight.
    static func shouldContinuePlaybackAfterActivation(wantsPlayback: Bool) -> Bool {
        wantsPlayback
    }

    struct MediaServicesResetPlan: Equatable {
        let shouldResume: Bool
        let position: Double
    }

    /// Media services reset rebuilds the current track: keep the paused intent
    /// and the playback position instead of always resuming from zero.
    static func mediaServicesResetPlan(wantsPlayback: Bool, position: Double) -> MediaServicesResetPlan {
        MediaServicesResetPlan(shouldResume: wantsPlayback, position: position.isFinite ? max(0, position) : 0)
    }
}

/// Route changes: unplugging headphones / losing Bluetooth / CarPlay must pause
/// instead of falling back to the loudspeaker; new devices do not auto-play.
enum AudioRouteChangePolicy: Equatable {
    enum Action: Equatable {
        case pause
        case retuneEffect
        case none
    }

    static func action(for reason: AVAudioSession.RouteChangeReason?) -> Action {
        switch reason {
        case .oldDeviceUnavailable?: return .pause
        case .newDeviceAvailable?: return .none
        default: return .retuneEffect
        }
    }

    static func shouldPause(for reason: AVAudioSession.RouteChangeReason?) -> Bool {
        action(for: reason) == .pause
    }
}
