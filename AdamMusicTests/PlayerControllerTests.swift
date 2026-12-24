import XCTest
@testable import AdamMusic

@MainActor
final class PlayerControllerTests: XCTestCase {
    private var library: LibraryController!
    private var player: PlayerController!
    private var ids: [SongID] = []

    override func setUp() async throws {
        let base = try makeTempDir("player-controller")
        let local = base.appendingPathComponent("Local", isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        for i in 1...4 {
            try AudioFixture.writeSilence(to: local.appendingPathComponent("S\(i) - Artist.wav"), seconds: 30)
        }
        library = LibraryController(store: Store(directory: base.appendingPathComponent("Store")), localRoot: local)
        await library.rescan()
        player = PlayerController(library: library)
        ids = library.index.tracks.map(\.id)
        XCTAssertEqual(ids.count, 4)
    }

    override func tearDown() async throws {
        player?.pause()
    }

    func testSwipeQueueOrderAndToasts() {
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.enqueue(ids[3])
        XCTAssertEqual(player.toast, "Zur Warteschlange hinzugefügt – Platz 1")
        player.enqueue(ids[2])
        XCTAssertEqual(player.toast, "Zur Warteschlange hinzugefügt – Platz 2")
        XCTAssertEqual(player.enqueueCount, 2)
        XCTAssertEqual(player.queue.upNext, [ids[3], ids[2]])
        player.next()
        XCTAssertEqual(player.queue.current, ids[3])
        player.next()
        XCTAssertEqual(player.queue.current, ids[2])
        player.next()
        XCTAssertEqual(player.queue.current, ids[1])
    }

    func testEnqueueWhileIdleLoadsSongPaused() {
        player.enqueue(ids[1])
        XCTAssertEqual(player.queue.current, ids[1])
        XCTAssertFalse(player.isPlaying)
        XCTAssertTrue(player.queue.upNext.isEmpty)
        XCTAssertEqual(player.toast, "Bereit zum Abspielen")
        XCTAssertEqual(player.currentTrack?.title, "S2")
    }

    func testSleepTimerExpiryPausesPlayback() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        player.now = { t0 }
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.startSleepTimer(minutes: 15)
        XCTAssertTrue(player.sleepTimer.isActive)
        player.tick(1)
        XCTAssertTrue(player.isPlaying)
        player.now = { t0.addingTimeInterval(15 * 60) }
        player.tick(2)
        XCTAssertFalse(player.isPlaying)
        XCTAssertFalse(player.sleepTimer.isActive)
        XCTAssertEqual(player.toast, "Sleep-Timer abgelaufen")
    }

    func testSleepTimerFadesOutDuringLastSeconds() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        player.now = { t0 }
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.startSleepTimer(minutes: 15)
        player.now = { t0.addingTimeInterval(15 * 60 - 60) }
        player.tick(1)
        XCTAssertEqual(player.volume, 1)
        player.now = { t0.addingTimeInterval(15 * 60 - 4) }
        player.tick(2)
        XCTAssertEqual(player.volume, 0.5, accuracy: 0.01)
        player.now = { t0.addingTimeInterval(15 * 60) }
        player.tick(3)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.volume, 1)
    }

    func testInvalidSleepDurationIsIgnored() {
        player.startSleepTimer(minutes: 0)
        XCTAssertFalse(player.sleepTimer.isActive)
    }

    func testSleepAtEndOfSongStopsAfterThisSong() {
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.startSleepTimerAtEndOfSong()
        player.tick(25)
        XCTAssertTrue(player.isPlaying)
        player.songEnded()
        XCTAssertFalse(player.isPlaying)
        XCTAssertFalse(player.sleepTimer.isActive)
        XCTAssertEqual(player.queue.current, ids[1], "der nächste Song steht bereit")
        player.resume()
        player.songEnded()
        XCTAssertTrue(player.isPlaying, "danach läuft es normal weiter")
        XCTAssertEqual(player.queue.current, ids[2])
    }

    func testMissingFileIsSkipped() throws {
        try FileManager.default.removeItem(at: try XCTUnwrap(library.url(for: library.index.tracks[1])))
        player.play(ids: ids, startAt: 1, contextName: "Songs")
        XCTAssertEqual(player.queue.current, ids[2])
        XCTAssertTrue(player.isPlaying)
    }

    func testAllFilesMissingStopsCleanly() throws {
        for track in library.index.tracks {
            try FileManager.default.removeItem(at: try XCTUnwrap(library.url(for: track)))
        }
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        XCTAssertNil(player.queue.current)
        XCTAssertFalse(player.isPlaying)
    }

    func testPreviousWithinThreeSecondsGoesBack() {
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.next()
        player.tick(1)
        player.previous()
        XCTAssertEqual(player.queue.current, ids[0])
    }

    func testRepeatCycles() {
        XCTAssertEqual(player.queue.repeatMode, .off)
        player.cycleRepeat()
        XCTAssertEqual(player.queue.repeatMode, .all)
        player.cycleRepeat()
        XCTAssertEqual(player.queue.repeatMode, .one)
        player.cycleRepeat()
        XCTAssertEqual(player.queue.repeatMode, .off)
    }

    func testRepeatAllWithAllFilesMissingStopsCleanly() throws {
        for track in library.index.tracks {
            try FileManager.default.removeItem(at: try XCTUnwrap(library.url(for: track)))
        }
        player.cycleRepeat()
        XCTAssertEqual(player.queue.repeatMode, .all)
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        XCTAssertNil(player.queue.current)
        XCTAssertFalse(player.isPlaying)
        XCTAssertLessThanOrEqual(player.queue.history.count, ids.count + 1)
    }

    func testResumeAfterTimerExpiredWhilePausedKeepsPlaying() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        player.now = { t0 }
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.startSleepTimer(minutes: 15)
        player.pause()
        player.now = { t0.addingTimeInterval(3600) }
        player.resume()
        player.tick(1)
        XCTAssertTrue(player.isPlaying)
        XCTAssertFalse(player.sleepTimer.isActive)
    }

    private func freshDefaults() -> UserDefaults {
        let name = "player-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testAutoplayKeepsMusicGoingAfterContextEnds() {
        let defaults = freshDefaults()
        player = PlayerController(library: library, defaults: defaults)
        player.play(ids: [ids[0]], startAt: 0, contextName: "Einzeln")
        XCTAssertTrue(player.queue.upcomingContext.isEmpty)
        player.setAutoplay(true)
        let upcoming = player.queue.upcomingContext
        XCTAssertFalse(upcoming.isEmpty)
        XCTAssertFalse(upcoming.contains(ids[0]))
        XCTAssertEqual(Set(upcoming).count, upcoming.count)
        player.next()
        XCTAssertNotNil(player.queue.current)
        XCTAssertTrue(player.isPlaying)
        XCTAssertTrue(PlayerController(library: library, defaults: defaults).autoplay)
    }

    func testAutoplayOffStopsAtEndOfContext() {
        player = PlayerController(library: library, defaults: freshDefaults())
        XCTAssertFalse(player.autoplay)
        player.play(ids: [ids[0]], startAt: 0, contextName: "Einzeln")
        player.next()
        XCTAssertNil(player.queue.current)
    }

    func testAutoplayDoesNotOverrideRepeatAll() {
        player = PlayerController(library: library, defaults: freshDefaults())
        player.cycleRepeat()
        player.play(ids: [ids[0], ids[1]], startAt: 0, contextName: "Zwei")
        player.setAutoplay(true)
        XCTAssertEqual(player.queue.upcomingContext, [ids[1]])
    }

    func testCrossfadeSettingPersists() {
        let defaults = freshDefaults()
        player = PlayerController(library: library, defaults: defaults)
        XCTAssertFalse(player.crossfade)
        player.setCrossfade(true)
        XCTAssertTrue(PlayerController(library: library, defaults: defaults).crossfade)
    }

    func testCrossfadeStartAdvancesQueueInStep() throws {
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.enqueue(ids[3])
        let nextURL = try XCTUnwrap(library.url(for: try XCTUnwrap(library.track(for: ids[3]))))
        player.crossfadeStarted(to: nextURL)
        XCTAssertEqual(player.queue.current, ids[3])
        XCTAssertTrue(player.queue.upNext.isEmpty)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.elapsed, 0)
    }

    func testCrossfadeToStaleSongLoadsTheRealNext() throws {
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        let staleURL = try XCTUnwrap(library.url(for: try XCTUnwrap(library.track(for: ids[2]))))
        player.crossfadeStarted(to: staleURL)
        XCTAssertEqual(player.queue.current, ids[1])
        XCTAssertTrue(player.isPlaying)
    }

    func testCrossfadeLengthIsClampedAndPersists() {
        let defaults = freshDefaults()
        player = PlayerController(library: library, defaults: defaults)
        XCTAssertEqual(player.crossfadeSeconds, 6)
        player.setCrossfadeSeconds(30)
        XCTAssertEqual(player.crossfadeSeconds, 12)
        player.setCrossfadeSeconds(0.2)
        XCTAssertEqual(player.crossfadeSeconds, 1)
        player.setCrossfadeSeconds(8.4)
        XCTAssertEqual(PlayerController(library: library, defaults: defaults).crossfadeSeconds, 8)
    }

    func testPlayingRemembersWhatWasPlayedNewestFirst() {
        player.play(ids: ids, startAt: 1, contextName: "Songs")
        let album = RecentItem.album(library.track(for: ids[1])!.albumKey)
        player.play(ids: ids, startAt: 0, contextName: "Mix", source: .playlist("own:1"))
        player.play(ids: ids, startAt: 2, contextName: "Songs")
        XCTAssertEqual(library.userData.recentlyPlayed, [album, .playlist("own:1")])
    }

    func testTapInQueueListsPlaysThatSong() {
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.jumpToUpcoming(at: 2)
        XCTAssertEqual(player.currentTrack?.id, ids[3])
        XCTAssertTrue(player.isPlaying)
        player.enqueue(ids[1])
        player.jumpToUpNext(at: 0)
        XCTAssertEqual(player.currentTrack?.id, ids[1])
        XCTAssertTrue(player.queue.upNext.isEmpty)
    }

    func testRestartContinuesAtTheSamePlace() throws {
        let suite = "restart-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = PlayerController(library: library, defaults: defaults)
        first.play(ids: ids, startAt: 1, contextName: "Mix")
        first.enqueue(ids[3])
        first.pause()
        first.seek(to: 12)
        first.savePlayback()

        let reopened = PlayerController(library: LibraryController(store: library.store, localRoot: library.localRoot), defaults: defaults)
        XCTAssertEqual(reopened.queue.current, ids[1])
        XCTAssertEqual(reopened.queue.upNext, [ids[3]])
        XCTAssertEqual(reopened.contextName, "Mix")
        XCTAssertEqual(reopened.elapsed, 12)
        XCTAssertFalse(reopened.isPlaying, "nach dem Start erst auf Wiedergabe warten")
        reopened.resume()
        XCTAssertTrue(reopened.isPlaying)
        XCTAssertEqual(reopened.queue.current, ids[1])
        XCTAssertEqual(reopened.elapsed, 12)
        reopened.pause()
    }

    func testUnconvertedOggIsConvertedAndPlayedInsteadOfSkipped() async throws {
        let ogg = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "vorbis-mono", withExtension: "ogg"))
        try FileManager.default.copyItem(at: ogg, to: library.localRoot.appendingPathComponent("Alt - Band.ogg"))
        await library.rescan()
        let song = try XCTUnwrap(library.index.tracks.first { $0.relativePath == "Alt - Band.ogg" })
        try FileManager.default.removeItem(at: try XCTUnwrap(library.url(for: song)))
        XCTAssertTrue(library.needsConversion(song))

        player.play(ids: [song.id, ids[0]], startAt: 0, contextName: "Songs")
        XCTAssertEqual(player.queue.current, song.id, "nicht übersprungen")
        XCTAssertEqual(player.toast, "OGG wird umgewandelt …")
        player.pause()  // stays on the 1.5 s song
        let deadline = Date().addingTimeInterval(20)
        while library.needsConversion(song), Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNotNil(library.url(for: song))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(player.queue.current, song.id)
        XCTAssertFalse(player.isPlaying, "Pause während des Umwandelns bleibt")
    }

    func testPlayNextComesFirst() {
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.enqueue(ids[2])
        player.playNext(ids[3])
        XCTAssertEqual(player.queue.upNext, [ids[3], ids[2]])
    }
}
