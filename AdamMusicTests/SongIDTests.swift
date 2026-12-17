import XCTest
@testable import AdamMusic

final class SongIDTests: XCTestCase {
    func testNormFoldsCaseDiacriticsWhitespaceAndFeat() {
        XCTAssertEqual(Normalizer.norm("  Beyoncé   (feat. JAY-Z) "), "beyonce")
        XCTAssertEqual(Normalizer.norm("Die Ärzte [ft. Someone]"), "die arzte")
        XCTAssertEqual(Normalizer.norm("Song (With You)"), "song")
        XCTAssertEqual(Normalizer.norm("Song (Remix)"), "song (remix)")
    }

    func testPrimaryArtist() {
        XCTAssertEqual(Normalizer.primaryArtist("A, B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("A & B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("A feat. B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("A ft. B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("A x B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("Lil Nas X"), "Lil Nas X")
    }

    func testSongIDPrefersISRC() {
        XCTAssertEqual(SongID.make(isrc: " usum71900764 ", title: "T", artist: "A").rawValue, "isrc:USUM71900764")
        XCTAssertEqual(SongID.make(isrc: nil, title: "Halo", artist: "Beyoncé feat. X").rawValue, "ta:halo|beyonce")
        XCTAssertEqual(SongID.make(isrc: "  ", title: "Halo", artist: "Beyoncé").rawValue, "ta:halo|beyonce")
    }

    func testFilenameParserSplitsAtLastDash() {
        XCTAssertEqual(FilenameParser.parse("Song - Artist.flac").title, "Song")
        XCTAssertEqual(FilenameParser.parse("Song - Artist.flac").artist, "Artist")
        XCTAssertEqual(FilenameParser.parse("Song - Remix - Artist.flac").title, "Song - Remix")
        XCTAssertEqual(FilenameParser.parse("Song - Remix - Artist.flac").artist, "Artist")
        XCTAssertEqual(FilenameParser.parse("JustTitle.mp3").title, "JustTitle")
        XCTAssertEqual(FilenameParser.parse("JustTitle.mp3").artist, FilenameParser.unknownArtist)
    }

    func testTrackMakeUsesTagsFirst() {
        let meta = ScannedMetadata(title: "Tagged", artist: "Tag Artist", albumArtist: "AA", album: "Al",
                                   trackNumber: 2, discNumber: 1, isrc: "ABC", duration: 99)
        let t = Track.make(root: .spotiflac, relativePath: "Chill/File - Name.flac", metadata: meta,
                           created: .distantPast, modified: .distantPast, fileSize: 5)
        XCTAssertEqual(t.title, "Tagged")
        XCTAssertEqual(t.artist, "Tag Artist")
        XCTAssertEqual(t.album, "Al")
        XCTAssertEqual(t.id.rawValue, "isrc:ABC")
        XCTAssertEqual(t.playlistFolder, "Chill")
        XCTAssertEqual(t.albumKey, "aa|al")
    }

    func testTrackMakeFallsBackToFilenameAndFolder() {
        let blank = ScannedMetadata(title: "  ", artist: nil, album: "")
        let inFolder = Track.make(root: .spotiflac, relativePath: "Chill/Song - Artist.flac", metadata: blank,
                                  created: .distantPast, modified: .distantPast, fileSize: 1)
        XCTAssertEqual(inFolder.title, "Song")
        XCTAssertEqual(inFolder.artist, "Artist")
        XCTAssertEqual(inFolder.album, "Chill")
        let atRoot = Track.make(root: .local, relativePath: "Song - Artist.flac", metadata: blank,
                                created: .distantPast, modified: .distantPast, fileSize: 1)
        XCTAssertEqual(atRoot.album, FilenameParser.unknownAlbum)
        XCTAssertNil(atRoot.playlistFolder)
    }

    func testPlaylistFolderOnlyForDirectSpotiflacSubfolders() {
        XCTAssertEqual(makeTrack("S", path: "Chill/S.flac").playlistFolder, "Chill")
        XCTAssertNil(makeTrack("S", path: "Artist/Album/S.flac").playlistFolder)
        XCTAssertNil(makeTrack("S", path: "S.flac").playlistFolder)
        XCTAssertNil(makeTrack("S", path: "Chill/S.flac", root: .local).playlistFolder)
    }
}
