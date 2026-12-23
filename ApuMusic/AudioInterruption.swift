import Foundation

/// Tracks whether playback was active when an audio-session interruption began,
/// so ending an interruption (navigation prompt, another app's audio, call)
/// resumes only if the user had not paused in the meantime.
struct AudioInterruptionState: Equatable {
    private(set) var interrupted = false
    private(set) var shouldResume = false

    mutating func began(wasPlaying: Bool) {
        guard !interrupted else { return }
        interrupted = true
        shouldResume = wasPlaying
    }

    mutating func userPaused() {
        guard interrupted else { return }
        shouldResume = false
    }

    mutating func ended(shouldResumeOption _: Bool = false) -> Bool {
        guard interrupted else { return false }
        let resume = shouldResume
        interrupted = false
        shouldResume = false
        return resume
    }
}
