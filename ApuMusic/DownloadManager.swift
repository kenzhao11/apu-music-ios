import Foundation
import SwiftUI

/// How often a download's progress may be published. Every published value
/// invalidates every view that observes `DownloadManager`, so reporting each
/// received chunk made a long list re-render dozens of times per second.
enum DownloadProgressGate {
    static let minimumDelta = 0.01
    static let minimumInterval: TimeInterval = 0.2

    static func shouldPublish(previous: Double?, next: Double, elapsed: TimeInterval) -> Bool {
        guard next.isFinite, next >= 0 else { return false }
        guard let previous else { return true }
        if next < previous { return false }
        if next >= 1 { return true }
        if next - previous >= minimumDelta { return true }
        return elapsed >= minimumInterval
    }
}

@MainActor
final class DownloadManager: ObservableObject {
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var preparing = Set<String>()
    @Published private(set) var errors: [String: String] = [:]
    /// Track ids that already have a saved file. Kept in memory so a list row
    /// never has to decode the download list or stat the filesystem while it
    /// builds its body.
    @Published private(set) var downloadedIDs: Set<String> = []
    @Published var alertMessage: String?

    private static let maximumConcurrent = 3

    private var tasks: [String: Task<Void, Never>] = [:]
    private var failureObserver: NSObjectProtocol?
    private var changeObserver: NSObjectProtocol?
    private var gates: [String: (value: Double, publishedAt: Date)] = [:]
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
    }

    deinit {
        if let failureObserver { NotificationCenter.default.removeObserver(failureObserver) }
        if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
    }

    private func consumeRestoredFailures() {
        for (trackID, message) in DownloadStore.consumeFailures() {
            errors[trackID] = message
            alertMessage = "下载失败：\(message)"
        }
    }

    /// One pass over the stored list, off the per-row path.
    func refreshDownloadedIndex() {
        downloadedIDs = Set(DownloadStore.tracks.map(\.track.id))
    }

    func isDownloaded(_ track: Track) -> Bool {
        downloadedIDs.contains(track.id)
    }

    func download(_ track: Track) {
        guard tasks[track.id] == nil else { return }
        // A row the backend already reported as unplayable is never requested.
        guard track.canPlay else {
            errors[track.id] = "这首歌暂时无法播放。"
            alertMessage = "下载失败：这首歌暂时无法播放。"
            return
        }
        errors[track.id] = nil
        progress[track.id] = 0
        gates[track.id] = (0, .distantPast)
        preparing.insert(track.id)
        let job = Task {
            defer {
                tasks[track.id] = nil
                preparing.remove(track.id)
                gates[track.id] = nil
                if isDownloaded(track) { progress[track.id] = 1 }
                else { progress[track.id] = nil }
            }
            do {
                await acquireSlot()
                defer { releaseSlot() }
                try Task.checkCancellation()
                // Identical request to playback: same site quality tier,
                // same matched row, same audio URL.
                let prepared = try await PlaybackResolver.prepare(track: track, forDownload: true)
                try Task.checkCancellation()
                progress[track.id] = 0.01
                let local = try await CompatibleAudio.localFile(from: prepared.audioURL, track: track) { [weak self] value in
                    Task { @MainActor in self?.publish(0.01 + value * 0.98, for: track.id) }
                }
                defer { try? FileManager.default.removeItem(at: local) }
                try Task.checkCancellation()
                try DownloadStore.add(track, file: local)
                progress[track.id] = 1
                downloadedIDs.insert(track.id)
            } catch {
                guard !Task.isCancelled else { return }
                let message = PlaybackFailure.message(error)
                errors[track.id] = message
                alertMessage = "下载失败：\(message)"
            }
        }
        // `preparing` is already on, so the row shows a spinner while queued.
        tasks[track.id] = job
    }

    func cancel(_ track: Track) {
        tasks[track.id]?.cancel()
        // Keep the job registered until its cancellation unwinds; this also
        // prevents a second tap racing the first transfer's cleanup.
    }

    /// Publishes only when the value moved enough to matter.
    private func publish(_ value: Double, for id: String) {
        let previous = gates[id]
        let elapsed = previous.map { Date().timeIntervalSince($0.publishedAt) } ?? .greatestFiniteMagnitude
        guard DownloadProgressGate.shouldPublish(previous: previous?.value, next: value, elapsed: elapsed) else { return }
        gates[id] = (value, Date())
        progress[id] = value
    }

    /// At most `maximumConcurrent` transfers run at once; the rest wait here.
    private func acquireSlot() async {
        if availableSlots > 0 {
            availableSlots -= 1
            return
        }
        await withCheckedContinuation { continuation in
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
