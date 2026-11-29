import AVFoundation
import Foundation
import OSLog
import SwiftUI

/// How often a download's progress may be published. Each published value
/// invalidates the one row that observes it, so reporting every received chunk
/// would still redraw a row dozens of times per second.
enum DownloadProgressGate {
    static let minimumDelta = 0.01
    static let minimumInterval: TimeInterval = 0.25

    static func shouldPublish(previous: Double?, next: Double, elapsed: TimeInterval) -> Bool {
        guard next.isFinite, next >= 0 else { return false }
        guard let previous else { return true }
        if next < previous { return false }
        if next >= 1 { return true }
        if next - previous >= minimumDelta { return true }
        return elapsed >= minimumInterval
    }
}

/// One track's download state. Only the row showing that track observes it, so
/// a progress update redraws one row instead of the whole list.
@MainActor
final class TrackDownload: ObservableObject, Identifiable {
    nonisolated let id: String
    @Published var progress: Double?
    @Published var preparing = false
    @Published var error: String?
    @Published var downloaded = false

    private var lastValue: Double?
    private var lastPublishedAt = Date.distantPast

    nonisolated init(id: String) {
        self.id = id
    }

    /// Publishes only when the value moved enough to matter.
    func publish(_ value: Double) {
        let elapsed = Date().timeIntervalSince(lastPublishedAt)
        // Keep actual UI updates below three per second even though the pure
        // policy helper independently accepts a 250 ms elapsed-time case.
        if lastValue != nil, value < 1, elapsed < 0.35 { return }
        guard DownloadProgressGate.shouldPublish(previous: lastValue, next: value, elapsed: elapsed) else { return }
        lastValue = value
        lastPublishedAt = Date()
        progress = value
    }
}

@MainActor
final class DownloadManager: ObservableObject {
    /// Rare changes only: a job started/stopped, or a file was saved/removed.
    @Published private(set) var preparing = Set<String>()
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var downloadedIDs: Set<String> = []
    @Published var alertMessage: String?

    /// Per-track state, deliberately not published: only the row that already
    /// has the object observes it.
    private(set) var states: [String: TrackDownload] = [:]

    private static let maximumConcurrent = 3
    private static let logger = Logger(subsystem: "ApuMusic", category: "download")

    private var tasks: [String: Task<Void, Never>] = [:]
    private var failureObserver: NSObjectProtocol?
    private var changeObserver: NSObjectProtocol?
    private var availableSlots = DownloadManager.maximumConcurrent
    private var slotWaiters: [CheckedContinuation<Void, Never>] = []

    init() {
        failureObserver = NotificationCenter.default.addObserver(
            forName: DownloadStore.failureNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.consumeRestoredFailures() }
        }
        changeObserver = NotificationCenter.default.addObserver(
            forName: DownloadStore.changeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshDownloadedIndex() }
        }
        consumeRestoredFailures()
        refreshDownloadedIndex()
        repairInvalidDownloads()
    }

    deinit {
        if let failureObserver { NotificationCenter.default.removeObserver(failureObserver) }
        if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
    }

    private func consumeRestoredFailures() {
        for (trackID, message) in DownloadStore.consumeFailures() {
            errors[trackID] = message
            states[trackID]?.error = message
            alertMessage = "下载失败：\(message)"
        }
    }

    /// One pass over the stored list, off the per-row path.
    func refreshDownloadedIndex() {
        let ids = Set(DownloadStore.tracks.map(\.track.id))
        downloadedIDs = ids
        for (id, state) in states where !ids.contains(id) {
            state.downloaded = false
        }
    }

    func isDownloaded(_ track: Track) -> Bool {
        downloadedIDs.contains(track.id)
    }

    func download(_ track: Track) {
        start(track, intent: .firstDownload)
    }

    /// Explicit "重新下载": the saved file is replaced only after the new copy
    /// is verified complete, exactly like a first download.
    func redownload(_ track: Track) {
        start(track, intent: .replaceExisting)
    }

    /// What the caller is allowed to do with a file that already exists.
    private enum DownloadIntent: Equatable {
        /// First download or repair: an existing file must survive untouched.
        case firstDownload
        /// The user chose “重新下载”: the verified new file may replace the old.
        case replaceExisting
    }

    private func start(_ track: Track, intent: DownloadIntent) {
        guard track.canPlay else {
            errors[track.id] = "这首歌暂时无法播放。"
            alertMessage = "下载失败：这首歌暂时无法播放。"
            return
        }
        // A queued or running transfer always wins; "重新下载" only replaces a
        // finished file. This keeps one job per track and one owner of its state.
        guard tasks[track.id] == nil else { return }
        // A normal file is never replaced except by the explicit action. The
        // repair pass removes its confirmed-invalid record first, so it is not
        // blocked here and still cannot touch a healthy file.
        if intent == .firstDownload, isDownloaded(track) { return }

        let state = states[track.id] ?? TrackDownload(id: track.id)
        state.progress = 0
        state.preparing = true
        state.error = nil
        states[track.id] = state
        errors[track.id] = nil
        preparing.insert(track.id)

        let job = Task {
            defer {
                tasks[track.id] = nil
                preparing.remove(track.id)
                state.preparing = false
            }
            do {
                await acquireSlot()
                defer { releaseSlot() }
                try Task.checkCancellation()
                // Identical request to playback: same site quality tier,
                // same matched row, same audio URL.
                let prepared = try await PlaybackResolver.prepare(track: track, forDownload: true)
                try Task.checkCancellation()
                state.progress = 0.01
                let local = try await CompatibleAudio.localFile(from: prepared.audioURL, track: track) { value in
                    Task { @MainActor in state.publish(0.01 + value * 0.98) }
                }
                defer { try? FileManager.default.removeItem(at: local) }
                try Task.checkCancellation()
                try DownloadStore.add(track, file: local, replaceExisting: intent == .replaceExisting)
                state.progress = 1
                state.downloaded = true
                state.error = nil
                downloadedIDs.insert(track.id)
            } catch {
                guard !Task.isCancelled else { return }
                let message = PlaybackFailure.message(error)
                state.error = message
                errors[track.id] = message
                alertMessage = "下载失败：\(message)"
            }
        }
        tasks[track.id] = job
    }

    func cancel(_ track: Track) {
        tasks[track.id]?.cancel()
        // Keep the job registered until its cancellation unwinds; this also
        // prevents a second tap racing the first transfer's cleanup.
    }

    /// Removes only downloads this app can prove are a trial clip or broken,
    /// then asks for the full version again. A file whose duration is unknown
    /// is left alone.
    private func repairInvalidDownloads() {
        let stored = DownloadStore.tracks
        guard !stored.isEmpty else { return }
        Task.detached(priority: .utility) {
            var broken: [(DownloadedTrack, Double, Double)] = []
            for item in stored {
                let expected = item.track.duration
                guard let expected, expected.isFinite, expected > 0 else { continue }
                let file = DownloadStore.fileURL(item)
                guard let actual = CompatibleAudio.audioDuration(file) else { continue }
                guard AudioCompleteness.isClearlyShorter(actual: actual, expected: expected) else { continue }
                broken.append((item, actual, expected))
            }
            guard !broken.isEmpty else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                var lines: [String] = []
                for (item, actual, expected) in broken {
                    DownloadStore.remove(item)
                    // Drop the cached index entry before asking again, otherwise
                    // the first-download guard would treat it as already saved.
                    self.downloadedIDs.remove(item.track.id)
                    self.states[item.track.id]?.downloaded = false
                    lines.append("\(item.track.song) — \(item.track.singer)（音频 \(Int(actual))s / 歌曲 \(Int(expected))s）")
                    self.download(item.track)
                }
                DownloadManager.writeRepairLog(lines)
            }
        }
    }

    /// First cleanup leaves a readable record on the device.
    private static func writeRepairLog(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let file = directory.appendingPathComponent("download-repair.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        var text = "== \(stamp)\n"
        for line in lines { text += "- \(line)\n" }
        logger.notice("Repaired \(lines.count, privacy: .public) incomplete downloads")
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
        } else {
            try? Data(text.utf8).write(to: file)
        }
    }

    /// At most `maximumConcurrent` transfers run at once; the rest wait here.
    private func acquireSlot() async {
        if availableSlots > 0 {
            availableSlots -= 1
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            slotWaiters.append(continuation)
        }
    }

    private func releaseSlot() {
        if slotWaiters.isEmpty {
            availableSlots = min(availableSlots + 1, Self.maximumConcurrent)
        } else {
            slotWaiters.removeFirst().resume()
        }
    }
}
