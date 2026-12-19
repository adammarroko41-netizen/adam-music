import AVFoundation
import XCTest
@testable import AdamMusic

final class OggTagsTests: XCTestCase {
    /// One Ogg page carrying whole packets (lacing: 255-runs plus a final short segment per packet).
    private func page(_ packets: [[UInt8]], granule: Int64) -> [UInt8] {
        var lacing: [UInt8] = []
        for packet in packets {
            lacing += Array(repeating: 255, count: packet.count / 255) + [UInt8(packet.count % 255)]
        }
        var header: [UInt8] = Array("OggS".utf8) + [0, 0]
        header += withUnsafeBytes(of: UInt64(bitPattern: granule).littleEndian, Array.init)
        header += [UInt8](repeating: 0, count: 12) + [UInt8(lacing.count)]
        return header + lacing + packets.flatMap { $0 }
    }

    private func le32(_ v: Int) -> [UInt8] { withUnsafeBytes(of: UInt32(v).littleEndian, Array.init) }
    private func be32(_ v: Int) -> [UInt8] { withUnsafeBytes(of: UInt32(v).bigEndian, Array.init) }

    private func comments(prefix: [UInt8], _ entries: [String]) -> [UInt8] {
        var b = prefix + le32(3) + Array("abc".utf8) + le32(entries.count)
        for e in entries { b += le32(e.utf8.count) + Array(e.utf8) }
        return b
    }

    private func write(_ bytes: [UInt8]) throws -> URL {
        let url = try makeTempDir().appendingPathComponent("song.ogg")
        try Data(bytes).write(to: url)
        return url
    }

    func testVorbisTagsCoverAndDuration() throws {
        var id: [UInt8] = [1] + Array("vorbis".utf8) + le32(0) + [2] + le32(44_100)
        id += [UInt8](repeating: 0, count: 14)
        let image: [UInt8] = [0xFF, 0xD8, 0xFF, 0x01]
        let picture = be32(3) + be32(10) + Array("image/jpeg".utf8) + be32(0) + [UInt8](repeating: 0, count: 16)
            + be32(image.count) + image
        let long = String(repeating: "x", count: 600) // spans several lacing segments
        let comment = comments(prefix: [3] + Array("vorbis".utf8), [
            "TITLE=Lied", "ARTIST=Band", "ALBUM=Platte", "TRACKNUMBER=4/9", "COMMENT=\(long)",
            "METADATA_BLOCK_PICTURE=" + Data(picture).base64EncodedString(),
        ]) + [1]
        let audio = [UInt8](repeating: 7, count: 100)
        let url = try write(page([id], granule: 0) + page([comment], granule: 0) + page([audio], granule: 441_000))

        let tags = try XCTUnwrap(OggTags.read(url: url))
        XCTAssertEqual(tags.metadata.title, "Lied")
        XCTAssertEqual(tags.metadata.artist, "Band")
        XCTAssertEqual(tags.metadata.album, "Platte")
        XCTAssertEqual(tags.metadata.trackNumber, 4)
        XCTAssertEqual(tags.first("COMMENT")?.count, 600)
        XCTAssertNil(tags.first("METADATA_BLOCK_PICTURE"))
        XCTAssertEqual(tags.picture, Data(image))
        XCTAssertEqual(tags.duration, 10, accuracy: 0.001)
    }

    func testOpusDurationSubtractsPreSkip() throws {
        let head: [UInt8] = Array("OpusHead".utf8) + [1, 2, 0x38, 0x01] + le32(48_000) + [0, 0, 0]
        let tags = comments(prefix: Array("OpusTags".utf8), ["TITLE=Opus Lied"])
        let url = try write(page([head], granule: 0) + page([tags], granule: 0) + page([[1, 2, 3]], granule: 96_312))
        let read = try XCTUnwrap(OggTags.read(url: url))
        XCTAssertEqual(read.metadata.title, "Opus Lied")
        XCTAssertEqual(read.duration, 2, accuracy: 0.001) // (96312 - 312) / 48000
    }

    func testNotOggGivesNil() throws {
        XCTAssertNil(OggTags.read(url: try write(Array("not an ogg file at all, just text".utf8))))
    }

    func testTimeoutReturnsFallbackWhenWorkHangs() async {
        let start = Date()
        let value = await Blocking.withTimeout(0.2, fallback: "fallback") {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            return "late"
        }
        XCTAssertEqual(value, "fallback")
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        let fast = await Blocking.withTimeout(5, fallback: 0) { 42 }
        XCTAssertEqual(fast, 42)
    }
}

@MainActor
final class OggLibraryTests: XCTestCase {
    func testOggSongIsListedConvertedAndPlayable() async throws {
        let base = try makeTempDir("ogg-library")
        let music = base.appendingPathComponent("Musik", isDirectory: true)
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: base.appendingPathComponent("Local"), withIntermediateDirectories: true)
        try AudioFixture.writeSilence(to: music.appendingPathComponent("Ogg Lied - Sänger.ogg"), seconds: 2)

        let library = LibraryController(store: Store(directory: base.appendingPathComponent("Store")),
                                        localRoot: base.appendingPathComponent("Local"))
        await library.setFolder(music)

        let track = try XCTUnwrap(library.index.tracks.first)
        XCTAssertEqual(track.title, "Ogg Lied")
        XCTAssertEqual(track.duration, 2, accuracy: 0.2)
        let playable = try XCTUnwrap(library.url(for: track), "Ogg-Song wurde nicht umgewandelt")
        XCTAssertEqual(playable.pathExtension, "m4a")
        XCTAssertEqual(library.sourceURL(for: track)?.pathExtension, "ogg")
        let seconds = try await AVURLAsset(url: playable).load(.duration).seconds
        XCTAssertEqual(seconds, 2, accuracy: 0.3)
        let isPlayable = try await AVURLAsset(url: playable).load(.isPlayable)
        XCTAssertTrue(isPlayable)
        XCTAssertNil(library.progress)
        XCTAssertFalse(library.isConverting)

        // Song gone: its converted copy goes too.
        try FileManager.default.removeItem(at: music.appendingPathComponent("Ogg Lied - Sänger.ogg"))
        await library.rescan()
        XCTAssertTrue(library.index.tracks.isEmpty)
        let left = try FileManager.default.contentsOfDirectory(atPath: library.convertedRoot.path)
        XCTAssertEqual(left, [])
    }
}
