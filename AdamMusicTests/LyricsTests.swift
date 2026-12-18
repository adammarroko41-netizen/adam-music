import XCTest
@testable import AdamMusic

final class LyricsTests: XCTestCase {
    private func texts(_ lines: [LyricLine]?) -> [String] { lines?.map(\.text) ?? [] }

    func testSyncedLyricsAreSortedLinesWithTimes() throws {
        let raw = "[ar:Artist]\n[ti:Title]\n[00:12.34]Erste Zeile\n[00:15.00][01:15.00]Refrain\r\n[00:20.00]\n[00:21.5]Letzte"
        let lines = try XCTUnwrap(Lyrics.parse(raw))
        XCTAssertEqual(texts(lines), ["Erste Zeile", "Refrain", "", "Letzte", "Refrain"])
        XCTAssertEqual(lines.map(\.time), [12.34, 15, 20, 21.5, 75])
        XCTAssertTrue(Lyrics.isSynced(lines))
    }

    func testColonFractionAndWordStampsAreUnderstood() throws {
        let lines = try XCTUnwrap(Lyrics.parse("[01:02:50]<01:02.50>Hal<01:03.00>lo"))
        XCTAssertEqual(lines, [LyricLine(time: 62.5, text: "Hallo")])
    }

    /// Exactly what SpotiFLAC wrote into the user's „$100,000,000“ file.
    func testSpotiflacWordSyncedLyricsWithVoiceTags() throws {
        let raw = """
        [02:09.10]v1: <02:09.105>tens, <02:09.566>twenties, <02:10.017>that'll <02:10.433>get <02:10.700>you <02:10.932>all—<02:11.398>
        [02:12.88]v1: <02:12.881>Clap<02:13.558>
        v1: <02:14.354>Yeah, <02:14.809>clap<02:15.292>
        """
        let lines = try XCTUnwrap(Lyrics.parse(raw))
        XCTAssertEqual(lines.map(\.text), ["tens, twenties, that'll get you all—", "Clap", "Yeah, clap"])
        for (line, expected) in zip(lines, [129.1, 132.88, 134.354]) {
            XCTAssertEqual(line.time ?? -1, expected, accuracy: 0.001)
        }
    }

    func testPlainLyricsStayUnchanged() {
        let lines = Lyrics.parse("Zeile [nicht entfernen]\nZwei")
        XCTAssertEqual(texts(lines), ["Zeile [nicht entfernen]", "Zwei"])
        XCTAssertFalse(Lyrics.isSynced(lines ?? []))
    }

    func testBlankLyricsAreNil() {
        XCTAssertNil(Lyrics.parse("  \n[00:01.00]\n"))
        XCTAssertNil(Lyrics.parse(nil))
    }

    func testActiveLineFollowsTheSong() throws {
        let lines = try XCTUnwrap(Lyrics.parse("[00:05.00]A\n[00:10.00]B\n[00:20.00]C"))
        XCTAssertNil(Lyrics.activeIndex(lines, at: 1))
        XCTAssertEqual(Lyrics.activeIndex(lines, at: 5), 0)
        XCTAssertEqual(Lyrics.activeIndex(lines, at: 12), 1)
        XCTAssertEqual(Lyrics.activeIndex(lines, at: 300), 2)
    }

    func testReadsLyricsFromFLAC() async throws {
        let url = try makeTempDir("lyrics").appendingPathComponent("t.flac")
        try FLACBuilder.file(
            FLACBuilder.block(type: 0, FLACBuilder.streamInfo(sampleRate: 44_100, totalSamples: 441_000)),
            FLACBuilder.block(type: 4, last: true, FLACBuilder.vorbis(["TITLE=Song", "LYRICS=[00:01.00]Hallo\n[00:02.00]Welt"])))
            .write(to: url)
        let lyrics = await MetadataReader.lyrics(url: url)
        XCTAssertEqual(lyrics, [LyricLine(time: 1, text: "Hallo"), LyricLine(time: 2, text: "Welt")])
    }

    func testUnsyncedLyricsKeyIsAccepted() async throws {
        let url = try makeTempDir("lyrics").appendingPathComponent("u.flac")
        try FLACBuilder.file(
            FLACBuilder.block(type: 0, FLACBuilder.streamInfo(sampleRate: 44_100, totalSamples: 441_000)),
            FLACBuilder.block(type: 4, last: true, FLACBuilder.vorbis(["UNSYNCEDLYRICS=Nur Text"])))
            .write(to: url)
        let lyrics = await MetadataReader.lyrics(url: url)
        XCTAssertEqual(texts(lyrics), ["Nur Text"])
    }

    func testSyncedSidecarLRCWinsOverPlainTag() async throws {
        let dir = try makeTempDir("lyrics")
        let url = dir.appendingPathComponent("s.flac")
        try FLACBuilder.file(
            FLACBuilder.block(type: 0, FLACBuilder.streamInfo(sampleRate: 44_100, totalSamples: 441_000)),
            FLACBuilder.block(type: 4, last: true, FLACBuilder.vorbis(["LYRICS=Nur Text"])))
            .write(to: url)
        try "[00:03.00]Synchron".write(to: dir.appendingPathComponent("s.lrc"), atomically: true, encoding: .utf8)
        let lyrics = await MetadataReader.lyrics(url: url)
        XCTAssertEqual(lyrics, [LyricLine(time: 3, text: "Synchron")])
    }
}
