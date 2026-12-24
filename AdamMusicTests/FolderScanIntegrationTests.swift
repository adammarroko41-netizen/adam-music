import AVFoundation
import XCTest
@testable import AdamMusic

final class FolderScanIntegrationTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = try makeTempDir("scan")
        let chill = root.appendingPathComponent("Chill", isDirectory: true)
        try FileManager.default.createDirectory(at: chill, withIntermediateDirectories: true)
        try AudioFixture.writeSilence(to: chill.appendingPathComponent("Song A - Artist A.wav"), seconds: 1)
        try AudioFixture.writeSilence(to: root.appendingPathComponent("Song B - Artist B.m4a"), seconds: 1)
        let flac = chill.appendingPathComponent("Song C - Artist C.flac")
        try AudioFixture.writeSilence(to: flac, seconds: 1)
        try FLACBuilder.injectComments(["TITLE=Tagged C", "ARTIST=Artist C", "ALBUM=Album C",
                                        "ISRC=TEST00000001", "TRACKNUMBER=2"], into: flac)
        try Data("x".utf8).write(to: root.appendingPathComponent("notes.txt"))
        try Data("x".utf8).write(to: root.appendingPathComponent(".hidden.flac"))
    }

    private func scan(cache: [Track] = []) async -> [Track] {
        await FolderAccess.scan(roots: [ScanRoot(url: root, kind: .spotiflac)], cache: cache)
    }

    func testScanFindsAudioReadsTagsAndFallsBackToFilenames() async throws {
        let tracks = await scan()
        XCTAssertEqual(tracks.map(\.relativePath).sorted(),
                       ["Chill/Song A - Artist A.wav", "Chill/Song C - Artist C.flac", "Song B - Artist B.m4a"])
        let a = try XCTUnwrap(tracks.first { $0.relativePath.hasSuffix(".wav") })
        XCTAssertEqual(a.title, "Song A")
        XCTAssertEqual(a.artist, "Artist A")
        XCTAssertEqual(a.playlistFolder, "Chill")
        XCTAssertEqual(a.duration, 1, accuracy: 0.1)
        let c = try XCTUnwrap(tracks.first { $0.relativePath.hasSuffix(".flac") })
        XCTAssertEqual(c.title, "Tagged C")
        XCTAssertEqual(c.isrc, "TEST00000001")
        XCTAssertEqual(c.trackNumber, 2)
        XCTAssertEqual(c.id.rawValue, "isrc:TEST00000001")
        XCTAssertEqual(c.duration, 1, accuracy: 0.1)
        let b = try XCTUnwrap(tracks.first { $0.relativePath.hasSuffix(".m4a") })
        XCTAssertNil(b.playlistFolder)
    }

    func testEveryFormatIsPlayableAndDecodable() async throws {
        for file in FolderAccess.listAudioFiles(in: root) {
            let playable = try await AVURLAsset(url: file.url).load(.isPlayable)
            XCTAssertTrue(playable, file.relativePath)
            let decoded = try AVAudioFile(forReading: file.url)
            XCTAssertGreaterThan(decoded.length, 0, file.relativePath)
        }
    }

    func testUnchangedFilesReuseCacheAndChangedFilesAreReread() async throws {
        var first = await scan()
        let i = try XCTUnwrap(first.firstIndex { $0.relativePath.hasSuffix(".m4a") })
        first[i].title = "Cached Title"
        let reused = await scan(cache: first)
        XCTAssertEqual(reused.first { $0.relativePath.hasSuffix(".m4a") }?.title, "Cached Title")

        let path = root.appendingPathComponent("Song B - Artist B.m4a").path
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(120)], ofItemAtPath: path)
        let reread = await scan(cache: first)
        XCTAssertEqual(reread.first { $0.relativePath.hasSuffix(".m4a") }?.title, "Song B")
    }

    func testSongsReadBeforeQualityExistedGetItOnceAndKeepTheRest() async throws {
        var old = await scan()
        for i in old.indices {
            old[i].quality = nil
            old[i].duration = 77
        }
        let updated = await scan(cache: old)
        XCTAssertTrue(updated.allSatisfy { $0.quality != nil && $0.duration == 77 })
        XCTAssertEqual(updated.first { $0.relativePath.hasSuffix(".flac") }?.quality?.codec, "FLAC")
        XCTAssertEqual(updated.first { $0.relativePath.hasSuffix(".m4a") }?.quality?.codec, "AAC")
        XCTAssertEqual(updated.first { $0.relativePath.hasSuffix(".wav") }?.quality?.label, "WAV 16 Bit / 8 kHz")
    }

    func testStableHashIsDeterministic() {
        XCTAssertEqual(ArtworkCache.stableHash("aa|al"), ArtworkCache.stableHash("aa|al"))
        XCTAssertNotEqual(ArtworkCache.stableHash("aa|al"), ArtworkCache.stableHash("aa|am"))
    }
}
