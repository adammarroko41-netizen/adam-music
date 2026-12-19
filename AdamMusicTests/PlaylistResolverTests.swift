import XCTest
@testable import AdamMusic

final class PlaylistResolverTests: XCTestCase {
    private let alpha = makeTrack("Alpha", isrc: "ISRC0000000A", duration: 200)
    private let beta = makeTrack("Beta", "Artist feat. Guest", duration: 180)
    private let gamma1 = makeTrack("Gamma", isrc: "ISRC0000000C", duration: 200)
    private let gamma2 = makeTrack("Gamma", isrc: "ISRC0000000D", duration: 240)
    private var index: LibraryIndex { LibraryIndex(files: [alpha, beta, gamma1, gamma2]) }

    private func entry(_ title: String, _ artist: String = "Artist", isrc: String? = nil, duration: Double? = nil) -> ImportedEntry {
        ImportedEntry(title: title, artist: artist, album: nil, isrc: isrc, durationSeconds: duration)
    }

    func testISRCWinsOverTitle() {
        XCTAssertEqual(PlaylistResolver.match(entry("Other Title", isrc: "isrc0000000a"), in: index), alpha.id)
    }

    func testTitleArtistMatchIgnoresCaseDiacriticsAndFeat() {
        XCTAssertEqual(PlaylistResolver.match(entry("BETA", "ártist"), in: index), beta.id)
    }

    func testDurationBreaksTies() {
        XCTAssertEqual(PlaylistResolver.match(entry("Gamma", duration: 238), in: index), gamma2.id)
        XCTAssertEqual(PlaylistResolver.match(entry("Gamma", duration: 201), in: index), gamma1.id)
        XCTAssertNil(PlaylistResolver.match(entry("Gamma", duration: 220), in: index))
    }

    func testAmbiguousWithoutDurationTakesFirst() {
        XCTAssertNotNil(PlaylistResolver.match(entry("Gamma"), in: index))
    }

    func testMissingSongKeepsItsPosition() {
        let lists = PlaylistResolver.resolve(own: [], imported: [ImportedPlaylist(name: "P", entries: [entry("Alpha"), entry("Nope"), entry("Beta")])],
                                             folders: [], index: index)
        XCTAssertEqual(lists[0].items.map(\.title), ["Alpha", "Nope", "Beta"])
        XCTAssertTrue(lists[0].items[1].isMissing)
        XCTAssertEqual(lists[0].playableIDs, [alpha.id, beta.id])
    }

    func testBackupMergesWithSameNamedFolder() {
        let folder = FolderPlaylist(name: "chill", songs: [beta.id, alpha.id, gamma1.id])
        let lists = PlaylistResolver.resolve(own: [], imported: [ImportedPlaylist(name: "Chill", entries: [entry("Alpha", isrc: "ISRC0000000A")])],
                                             folders: [folder], index: index)
        XCTAssertEqual(lists.count, 1)
        XCTAssertEqual(lists[0].name, "Chill")
        XCTAssertEqual(lists[0].source, .backup)
        XCTAssertEqual(lists[0].playableIDs, [alpha.id, beta.id, gamma1.id])
    }

    func testOwnThenBackupThenUnmatchedFolders() {
        let own = OwnPlaylist(name: "Mine", songs: [alpha.id, SongID(rawValue: "isrc:GONE")])
        let lists = PlaylistResolver.resolve(own: [own], imported: [ImportedPlaylist(name: "B", entries: [])],
                                             folders: [FolderPlaylist(name: "F", songs: [beta.id])], index: index)
        XCTAssertEqual(lists.map(\.name), ["Mine", "B", "F"])
        XCTAssertEqual(lists[0].source, .own(own.id))
        XCTAssertEqual(lists[0].items.map(\.isMissing), [false, true])
        XCTAssertEqual(lists[2].source, .folder)
        XCTAssertEqual(lists[2].playableIDs, [beta.id])
    }

    func testSongsAddedInTheAppFollowImportedOnes() {
        let additions = ["backup:" + Normalizer.norm("Chill"): [gamma1.id], "folder:" + Normalizer.norm("F"): [alpha.id]]
        let lists = PlaylistResolver.resolve(own: [], imported: [ImportedPlaylist(name: "Chill", entries: [entry("Alpha")])],
                                             folders: [FolderPlaylist(name: "F", songs: [beta.id])],
                                             additions: additions, index: index)
        XCTAssertEqual(lists[0].playableIDs, [alpha.id, gamma1.id])
        XCTAssertEqual(lists[0].items.map(\.addedIndex), [nil, 0])
        XCTAssertEqual(lists[1].playableIDs, [beta.id, alpha.id])
        XCTAssertEqual(lists[1].key, "folder:" + Normalizer.norm("F"))
    }
}
