import XCTest
@testable import ApuMusic

final class DownloadedQueueTests: XCTestCase {
    func testDownloadedPlaybackModeClosesPreviousShuffleAndBlocksNetworkPrefetch() {
        var shuffledMode = DownloadedPlaybackMode()
        shuffledMode.activate(shuffled: true)
        XCTAssertTrue(shuffledMode.usesFixedShuffleRound)
        XCTAssertFalse(shuffledMode.allowsNetworkPrefetch)
        XCTAssertFalse(shuffledMode.shouldPrefetchNextTrack(fmActive: false, shuffled: true, repeatMode: 0))

        shuffledMode.activate(shuffled: false)
        XCTAssertTrue(shuffledMode.isActive)
        XCTAssertFalse(shuffledMode.usesFixedShuffleRound)
        XCTAssertFalse(shuffledMode.allowsNetworkPrefetch)
        XCTAssertFalse(shuffledMode.shouldPrefetchNextTrack(fmActive: false, shuffled: false, repeatMode: 0))

        shuffledMode.clear()
        XCTAssertFalse(shuffledMode.isActive)
        XCTAssertTrue(shuffledMode.allowsNetworkPrefetch)
        XCTAssertTrue(shuffledMode.shouldPrefetchNextTrack(fmActive: false, shuffled: false, repeatMode: 0))
    }

    func testDownloadedTracksExcludeMissingLocalFilesFromQueueSource() throws {
        let fileManager = FileManager.default
        let temporary = fileManager.temporaryDirectory
        let first = temporary.appendingPathComponent(UUID().uuidString + ".mp3")
        let second = temporary.appendingPathComponent(UUID().uuidString + ".mp3")
        try Data([1, 2, 3]).write(to: first)
        try Data([4, 5, 6]).write(to: second)
        let retained = track("downloaded-retained")
        let missing = track("downloaded-missing")
        var missingItem: DownloadedTrack?
        defer {
            for item in DownloadStore.tracks where [retained.id, missing.id].contains(item.track.id) {
                DownloadStore.remove(item)
            }
            if let missingItem { DownloadStore.remove(missingItem) }
            try? fileManager.removeItem(at: first)
            try? fileManager.removeItem(at: second)
        }

        try DownloadStore.add(retained, file: first)
        try DownloadStore.add(missing, file: second)
        let storedMissingItem = try XCTUnwrap(DownloadStore.tracks.first { $0.track.id == missing.id })
        missingItem = storedMissingItem
        try fileManager.removeItem(at: DownloadStore.fileURL(storedMissingItem))

        XCTAssertEqual(DownloadStore.tracks.filter { [retained.id, missing.id].contains($0.track.id) }.map(\.track.id), [retained.id])
    }

    func testDownloadedShuffleQueuePlaysOneFixedPermutationAndRepeatsAfterWholeRound() {
        let tracks = [track("one"), track("two"), track("three"), track("four")]
        let shuffled = [tracks[2], tracks[0], tracks[3], tracks[1]]
        var queue = PlaybackQueue(tracks: shuffled, startingAt: shuffled[0])
        var played = [queue.current?.id].compactMap { $0 }

        for _ in 1..<tracks.count {
            if let next = queue.advanceInFixedShuffleRound() { played.append(next.id) }
        }
        XCTAssertEqual(played.first, shuffled.first?.id)
        XCTAssertEqual(played, shuffled.map(\.id))
        XCTAssertEqual(Set(played).count, tracks.count)
        XCTAssertNil(queue.advanceInFixedShuffleRound())
        XCTAssertNotNil(queue.advanceIntoNewShuffleRound())

        var nextRound = [queue.current?.id].compactMap { $0 }
        for _ in 1..<tracks.count {
            if let next = queue.advanceInFixedShuffleRound() { nextRound.append(next.id) }
        }
        XCTAssertEqual(Set(nextRound), Set(tracks.map(\.id)))
        XCTAssertEqual(nextRound.count, tracks.count)
    }

    private func track(_ id: String) -> Track {
        Track(id: id, platform: "netease", song: id, singer: "Artist", playable: true)
    }
}
