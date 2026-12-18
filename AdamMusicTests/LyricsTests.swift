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
