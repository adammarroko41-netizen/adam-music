import XCTest
@testable import AdamMusic

final class PlaybackQueueTests: XCTestCase {
    private let a = SongID(rawValue: "a"), b = SongID(rawValue: "b"), c = SongID(rawValue: "c"), d = SongID(rawValue: "d")
    private let x = SongID(rawValue: "x"), y = SongID(rawValue: "y"), z = SongID(rawValue: "z")

    private func queue(_ ids: [SongID], at index: Int = 0) -> PlaybackQueue {
        var q = PlaybackQueue()
        q.shuffler = { Array($0.reversed()) }
        q.play(context: ids, startAt: index)
        return q
    }

    func testEnqueueIntoEmptyQueueIsPriorityOneAndPlaysNext() {
        var q = queue([a, b, c])
        XCTAssertEqual(q.enqueue(x), 1)
        XCTAssertEqual(q.advance(auto: true), x)
    }

    func testFurtherEnqueuesAppendInOrder() {
        var q = queue([a, b, c])
        XCTAssertEqual(q.enqueue(x), 1)
        XCTAssertEqual(q.enqueue(y), 2)
        XCTAssertEqual(q.enqueue(z), 3)
        XCTAssertEqual(q.upNext, [x, y, z])
        XCTAssertEqual(q.advance(auto: true), x)
        XCTAssertEqual(q.advance(auto: true), y)
        XCTAssertEqual(q.advance(auto: true), z)
        XCTAssertEqual(q.advance(auto: true), b)
    }

    func testContextResumesWhereItLeftOff() {
        var q = queue([a, b, c])
        q.enqueue(x)
        XCTAssertEqual(q.advance(auto: true), x)
        XCTAssertEqual(q.advance(auto: true), b)
    }

    func testPlayKeepsUpNext() {
        var q = queue([a, b])
        q.enqueue(x)
        q.play(context: [c, d], startAt: 0)
        XCTAssertEqual(q.current, c)
        XCTAssertEqual(q.upNext, [x])
        XCTAssertEqual(q.advance(auto: true), x)
        XCTAssertEqual(q.advance(auto: true), d)
    }

    func testSameSongMayBeEnqueuedTwice() {
        var q = queue([a])
        q.enqueue(x)
        XCTAssertEqual(q.enqueue(x), 2)
        XCTAssertEqual(q.upNext, [x, x])
    }

    func testEndOfContextWithoutRepeatStops() {
        var q = queue([a, b], at: 1)
        XCTAssertNil(q.advance(auto: true))
        XCTAssertNil(q.current)
    }

    func testRepeatAllWraps() {
        var q = queue([a, b], at: 1)
        q.repeatMode = .all
        XCTAssertEqual(q.advance(auto: true), a)
    }

    func testRepeatOneOnlyAppliesToAutoAdvance() {
        var q = queue([a, b])
        q.repeatMode = .one
        XCTAssertEqual(q.advance(auto: true), a)
        XCTAssertEqual(q.advance(auto: false), b)
    }

    func testBackAfterThreeSecondsRestarts() {
        var q = queue([a, b])
        q.advance(auto: false)
        XCTAssertEqual(q.back(elapsed: 3.5), .restart)
        XCTAssertEqual(q.current, b)
    }

    func testBackWithinThreeSecondsGoesToPreviousAndRestoresPosition() {
        var q = queue([a, b, c])
        q.advance(auto: false)
        XCTAssertEqual(q.back(elapsed: 1), .previous(a))
        XCTAssertEqual(q.current, a)
        XCTAssertEqual(q.advance(auto: false), b)
    }

    func testBackWithEmptyHistoryRestarts() {
        var q = queue([a, b])
        XCTAssertEqual(q.back(elapsed: 0), .restart)
    }

    func testBackToUpNextSongThenContinuesContext() {
        var q = queue([a, b, c])
        q.enqueue(x)
        q.advance(auto: true)          // x
        q.advance(auto: true)          // b
        XCTAssertEqual(q.back(elapsed: 0), .previous(x))
        XCTAssertEqual(q.advance(auto: true), b)
    }

    func testBackFromPriorityTwoThenNextReturnsToPriorityTwo() {
        var q = queue([a, b, c])
        q.enqueue(x); q.enqueue(y); q.enqueue(z)
        q.advance(auto: false)         // x = Priorität 1
        q.advance(auto: false)         // y = Priorität 2
        XCTAssertEqual(q.back(elapsed: 0), .previous(x))
        XCTAssertEqual(q.advance(auto: false), y)
        XCTAssertEqual(q.advance(auto: false), z)
        XCTAssertEqual(q.advance(auto: false), b)
    }

    func testSeveralBacksReplayForwardInOrder() {
        var q = queue([a, b, c])
        q.enqueue(x); q.enqueue(y)
        q.advance(auto: false)         // x
        q.advance(auto: false)         // y
        q.advance(auto: false)         // b
        XCTAssertEqual(q.back(elapsed: 0), .previous(y))
        XCTAssertEqual(q.back(elapsed: 0), .previous(x))
        XCTAssertEqual(q.peekNext(), y)
        XCTAssertEqual(q.advance(auto: false), y)
        XCTAssertEqual(q.advance(auto: false), b)
        XCTAssertEqual(q.advance(auto: false), c)
    }

    func testSkippedBackSongShowsAgainAsPriorityOne() {
        var q = queue([a, b, c])
        q.enqueue(x); q.enqueue(y); q.enqueue(z)
        q.advance(auto: false)         // x
        q.advance(auto: false)         // y
        q.back(elapsed: 0)             // x
        XCTAssertEqual(q.upNext, [y, z])
    }

    func testShuffleOnlyShufflesRemainingContextAndKeepsUpNext() {
        var q = queue([a, b, c, d], at: 1)
        q.enqueue(x)
        q.setShuffle(true)
        XCTAssertEqual(q.context, [a, b, d, c])
        XCTAssertEqual(q.upNext, [x])
        XCTAssertEqual(q.advance(auto: true), x)
        XCTAssertEqual(q.advance(auto: true), d)
    }

    func testShuffleOffRestoresOriginalOrderAtCurrentSong() {
        var q = queue([a, b, c, d], at: 1)
        q.setShuffle(true)
        XCTAssertEqual(q.advance(auto: true), d)
        q.setShuffle(false)
        XCTAssertEqual(q.context, [a, b, c, d])
        XCTAssertEqual(q.contextIndex, 3)
        XCTAssertNil(q.advance(auto: true))
    }

    func testPlayWithShuffleOnShufflesAfterStart() {
        var q = PlaybackQueue()
        q.shuffler = { Array($0.reversed()) }
        q.setShuffle(true)
        q.play(context: [a, b, c, d], startAt: 1)
        XCTAssertEqual(q.context, [a, b, d, c])
        XCTAssertEqual(q.current, b)
    }

    func testMoveAndRemoveUpNext() {
        var q = queue([a])
        q.enqueue(x); q.enqueue(y); q.enqueue(z)
        q.moveUpNext(from: 2, to: 0)
        XCTAssertEqual(q.upNext, [z, x, y])
        q.moveUpNext(from: 0, to: 3)
        XCTAssertEqual(q.upNext, [x, y, z])
        q.removeUpNext(at: 1)
        XCTAssertEqual(q.upNext, [x, z])
        q.removeUpNext(at: 9)
        q.moveUpNext(from: 9, to: 0)
        XCTAssertEqual(q.upNext, [x, z])
    }

    func testRemoveUpcoming() {
        var q = queue([a, b, c, d])
        q.removeUpcoming(at: 1)
        XCTAssertEqual(q.context, [a, b, d])
        XCTAssertEqual(q.upcomingContext, [b, d])
        q.removeUpcoming(at: 5)
        XCTAssertEqual(q.upcomingContext, [b, d])
    }

    func testPeekNextDoesNotMutate() {
        var q = queue([a, b])
        q.enqueue(x)
        XCTAssertEqual(q.peekNext(), x)
        XCTAssertEqual(q.upNext, [x])
        XCTAssertEqual(q.current, a)
    }

    func testPlayWithInvalidIndexIsIgnored() {
        var q = queue([a, b])
        q.play(context: [c], startAt: 3)
        XCTAssertEqual(q.current, a)
    }

    func testAppendToContextExtendsUpcomingAndKeepsShuffleBase() {
        var q = queue([a, b])
        q.advance(auto: true)
        XCTAssertTrue(q.upcomingContext.isEmpty)
        q.appendToContext([c, d])
        XCTAssertEqual(q.upcomingContext, [c, d])
        XCTAssertEqual(q.advance(auto: true), c)
        q.setShuffle(true)
        q.setShuffle(false)
        XCTAssertEqual(q.context, [a, b, c, d])
        XCTAssertEqual(q.current, c)
    }

    func testAppendToContextWithoutContextStartsAtFirstAppended() {
        var q = PlaybackQueue()
        q.enqueue(x)
        q.advance(auto: false)
        XCTAssertEqual(q.current, x)
        q.appendToContext([c])
        XCTAssertEqual(q.peekNext(), c)
    }

    func testTapInContextJumpsThereAndKeepsUpNext() {
        var q = queue([a, b, c, d])
        q.enqueue(x)
        q.jumpToUpcoming(at: 1)
        XCTAssertEqual(q.current, c)
        XCTAssertEqual(q.upcomingContext, [d])
        XCTAssertEqual(q.upNext, [x])
        XCTAssertEqual(q.advance(auto: true), x)
        XCTAssertEqual(q.advance(auto: true), d)
        q.jumpToUpcoming(at: 5)
        XCTAssertEqual(q.current, d, "out of range changes nothing")
    }

    func testTapInUpNextSkipsTheOnesBefore() {
        var q = queue([a, b])
        q.enqueue(x); q.enqueue(y); q.enqueue(z)
        q.jumpToUpNext(at: 1)
        XCTAssertEqual(q.current, y)
        XCTAssertEqual(q.upNext, [z])
        XCTAssertEqual(q.back(elapsed: 0), .previous(a))
        XCTAssertEqual(q.upNext, [y, z], "Zurück puts the song back like a normal skip")
    }

    func testBackGoesToTheSongAboveWhenStartedInTheMiddle() {
        var q = queue([a, b, c, d], at: 2)
        XCTAssertEqual(q.back(elapsed: 0), .previous(b))
        XCTAssertEqual(q.back(elapsed: 0), .previous(a))
        XCTAssertEqual(q.back(elapsed: 0), .restart)
        XCTAssertEqual(q.advance(auto: false), b)
    }

    func testBackNeverLeavesTheNewList() {
        var q = queue([a, b])
        q.play(context: [x, y, z], startAt: 1)
        XCTAssertEqual(q.back(elapsed: 0), .previous(x))
        XCTAssertEqual(q.upcomingContext, [y, z])
    }

    func testPlayNextGoesBeforeEverythingQueued() {
        var q = queue([a, b])
        q.enqueue(x)
        q.playNext(y)
        XCTAssertEqual(q.upNext, [y, x])
    }

    func testQueueSurvivesSaving() throws {
        var q = queue([a, b, c])
        q.repeatMode = .all
        q.enqueue(x); q.enqueue(y)
        q.advance(auto: false)  // x
        var restored = try JSONDecoder().decode(PlaybackQueue.self, from: JSONEncoder().encode(q))
        XCTAssertEqual(restored.current, x)
        XCTAssertEqual(restored.upNext, [y])
        XCTAssertEqual(restored.upcomingContext, [b, c])
        XCTAssertEqual(restored.repeatMode, .all)
        XCTAssertEqual(restored.back(elapsed: 0), .previous(a))
        XCTAssertEqual(restored.upNext, [x, y])
    }
}
