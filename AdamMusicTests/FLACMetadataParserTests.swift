import XCTest
@testable import AdamMusic

final class FLACMetadataParserTests: XCTestCase {
    private func write(_ data: Data) throws -> URL {
        let url = try makeTempDir("flac-parser").appendingPathComponent("t.flac")
        try data.write(to: url)
        return url
    }

    private var fullFile: Data {
        FLACBuilder.file(
            FLACBuilder.block(type: 0, FLACBuilder.streamInfo(sampleRate: 44_100, totalSamples: 441_000)),
            FLACBuilder.block(type: 4, FLACBuilder.vorbis(["TITLE=Song", "ARTIST=A", "artist=B", "ALBUM=Album",
                                                           "ALBUMARTIST=AA", "TRACKNUMBER=3/12", "DISCNUMBER=2",
                                                           "ISRC=USABC1234567"])),
            FLACBuilder.block(type: 6, FLACBuilder.picture(type: 4, data: [1, 2])),
            FLACBuilder.block(type: 6, last: true, FLACBuilder.picture(type: 3, data: [9, 9, 9])))
    }

    func testReadsCommentsDurationAndPrefersFrontCover() throws {
        let tags = try XCTUnwrap(FLACMetadataParser.read(url: try write(fullFile)))
        let m = tags.metadata
        XCTAssertEqual(m.title, "Song")
        XCTAssertEqual(m.artist, "A, B")
        XCTAssertEqual(m.album, "Album")
        XCTAssertEqual(m.albumArtist, "AA")
        XCTAssertEqual(m.trackNumber, 3)
        XCTAssertEqual(m.discNumber, 2)
        XCTAssertEqual(m.isrc, "USABC1234567")
        XCTAssertEqual(m.duration, 10, accuracy: 0.001)
        XCTAssertEqual(tags.picture, Data([9, 9, 9]))
    }

    func testSkipsUnknownBlocks() throws {
        let data = FLACBuilder.file(
            FLACBuilder.block(type: 1, [UInt8](repeating: 0, count: 100)),
            FLACBuilder.block(type: 4, last: true, FLACBuilder.vorbis(["TITLE=After Padding"])))
        XCTAssertEqual(FLACMetadataParser.read(url: try write(data))?.metadata.title, "After Padding")
    }

    func testNonFLACReturnsNil() throws {
        XCTAssertNil(FLACMetadataParser.read(url: try write(Data("ID3 not flac".utf8))))
    }

    func testTruncatedFileDoesNotCrash() throws {
        let cut = fullFile.prefix(60)   // ends inside the comment block
        let tags = try XCTUnwrap(FLACMetadataParser.read(url: try write(Data(cut))))
        XCTAssertNil(tags.metadata.title)
        XCTAssertEqual(tags.duration, 10, accuracy: 0.001)
    }

    func testHostileLengthsDoNotCrash() throws {
        let lyingComments = FLACBuilder.le32(4) + Array("test".utf8) + FLACBuilder.le32(5)
            + FLACBuilder.le32(1_000_000) + Array("x".utf8)
        let lyingPicture = FLACBuilder.be32(3) + FLACBuilder.be32(0x7FFF_FFFF) + [1, 2, 3]
        let data = FLACBuilder.file(
            FLACBuilder.block(type: 4, lyingComments),
            FLACBuilder.block(type: 6, last: true, lyingPicture))
        let tags = try XCTUnwrap(FLACMetadataParser.read(url: try write(data)))
        XCTAssertTrue(tags.comments.isEmpty)
        XCTAssertNil(tags.picture)
    }

    func testLeadingInt() {
        XCTAssertEqual(FLACTags.leadingInt("7/10"), 7)
        XCTAssertEqual(FLACTags.leadingInt(" 4 "), 4)
        XCTAssertNil(FLACTags.leadingInt("A"))
        XCTAssertNil(FLACTags.leadingInt(nil))
    }
}
