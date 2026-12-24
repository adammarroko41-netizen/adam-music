import XCTest
@testable import AdamMusic

final class LibraryIndexTests: XCTestCase {
    func testDuplicateFilesAppearOnceUsingSmallestPath() {
        let road = makeTrack("Song", path: "Road/Song - Artist.flac", isrc: "X1")
        let chill = makeTrack("Song", path: "Chill/Song - Artist.flac", isrc: "X1")
        let index = LibraryIndex(files: [road, chill])
        XCTAssertEqual(index.tracks.count, 1)
        XCTAssertEqual(index.tracks[0].relativePath, "Chill/Song - Artist.flac")
        let folders = LibraryIndex.folderPlaylists(files: [road, chill], hidden: [])
        XCTAssertEqual(folders.map(\.name), ["Chill", "Road"])
        XCTAssertEqual(folders.map(\.songs), [[road.id], [road.id]])
    }

    func testSongsSortedIgnoringCaseAndDiacritics() {
        let index = LibraryIndex(files: [makeTrack("zebra"), makeTrack("Über"), makeTrack("apfel")])
        XCTAssertEqual(index.tracks.map(\.title), ["apfel", "Über", "zebra"])
    }

    func testAlbumsGroupedAndOrderedByDiscThenTrack() {
        let files = [
            makeTrack("B", album: "X", albumArtist: "AA", trackNumber: 2),
            makeTrack("A", album: "X", albumArtist: "AA", trackNumber: 1),
            makeTrack("C", album: "X", albumArtist: "AA", trackNumber: 1, discNumber: 2),
            makeTrack("D", album: "X", albumArtist: "AA"),
            makeTrack("E", "Other", album: "X"),
        ]
        let albums = LibraryIndex(files: files).albums
        XCTAssertEqual(albums.count, 2)
        XCTAssertEqual(albums[0].artist, "AA")
        XCTAssertEqual(albums[0].tracks.map(\.title), ["A", "B", "D", "C"])
        XCTAssertEqual(albums[1].artist, "Other")
    }

    func testArtistsGroupedByPrimaryArtist() {
        let index = LibraryIndex(files: [makeTrack("A", "Kendrick"), makeTrack("B", "Kendrick feat. SZA"), makeTrack("C", "SZA")])
        XCTAssertEqual(index.artists.map(\.name), ["Kendrick", "SZA"])
        XCTAssertEqual(index.artists[0].tracks.count, 2)
    }

    func testFolderPlaylistsOnlyDirectSubfoldersSortedByCreationWithoutHidden() {
        let late = makeTrack("Late", path: "Chill/Late - Artist.flac", created: 20)
        let early = makeTrack("Early", path: "Chill/Early - Artist.flac", created: 10)
        let nested = makeTrack("Deep", path: "Old/Album/Deep - Artist.flac")
        let top = makeTrack("Top", path: "Top - Artist.flac")
        let local = makeTrack("Loc", path: "Gym/Loc - Artist.flac", root: .local)
        let hidden = makeTrack("H", path: "Hidden/H - Artist.flac")
        let lists = LibraryIndex.folderPlaylists(files: [late, early, nested, top, local, hidden], hidden: ["Hidden"])
        XCTAssertEqual(lists.map(\.name), ["Chill"])
        XCTAssertEqual(lists[0].songs, [early.id, late.id])
    }

    func testSearchMatchesTitleArtistAlbumIgnoringDiacritics() {
        let halo = makeTrack("Halo", "Beyoncé", album: "I Am")
        let index = LibraryIndex(files: [halo, makeTrack("Other", "Someone", album: "Else")])
        XCTAssertEqual(index.search("beyonce").map(\.id), [halo.id])
        XCTAssertEqual(index.search("i am").map(\.id), [halo.id])
        XCTAssertEqual(index.search("HALO").map(\.id), [halo.id])
        XCTAssertTrue(index.search("   ").isEmpty)
    }

    func testSearchFindsWordsInAnyOrderExactHitsFirst() {
        let song = makeTrack("Rafat Rafat", "Cotneus", album: "Single")
        let mixed = makeTrack("A Cotneus Song", "Rafat", album: "Single")
        let index = LibraryIndex(files: [song, mixed, makeTrack("Rafat", "Someone")])
        XCTAssertEqual(Set(index.search("Cotneus Rafat").map(\.id)), [song.id, mixed.id])
        XCTAssertEqual(index.search("rafat cotneus").first?.id, song.id)
        XCTAssertTrue(index.search("Cotneus Xyz").isEmpty)
    }

    func testNewestAlbumsFirstAtMostTwelve() {
        let files = (1...15).map { makeTrack("S\($0)", album: "Album \($0)", created: TimeInterval($0)) }
        let titles = LibraryIndex(files: files + [makeTrack("Neu", album: "Album 1", created: 99)]).newestAlbums.map(\.title)
        XCTAssertEqual(titles.count, 12)
        XCTAssertEqual(Array(titles.prefix(3)), ["Album 1", "Album 15", "Album 14"])
    }

    func testCandidatesUseTitleAndPrimaryArtist() {
        let t = makeTrack("Gamma", "Artist feat. Guest")
        let index = LibraryIndex(files: [t])
        XCTAssertEqual(index.candidates(title: "GAMMA", artist: "artist").map(\.id), [t.id])
        XCTAssertTrue(index.candidates(title: "Gamma", artist: "Nobody").isEmpty)
    }

    func testSortingAndLetters() {
        let index = LibraryIndex(files: [makeTrack("zebra"), makeTrack("Über"), makeTrack("99 Luft"), makeTrack("apfel"), makeTrack("Ampel")])
        let sorted = SongSort.title.sorted(index.tracks.reversed(), by: index.sortKeys)
        XCTAssertEqual(sorted.map(\.title), ["99 Luft", "Ampel", "apfel", "Über", "zebra"])
        let letters = SongSort.title.letters(sorted, by: index.sortKeys)
        XCTAssertEqual(letters.map(\.letter), ["#", "A", "U", "Z"])
        XCTAssertEqual(letters[1].song, sorted[1].id)
        XCTAssertTrue(SongSort.added.letters(sorted, by: index.sortKeys).isEmpty)
    }
}
