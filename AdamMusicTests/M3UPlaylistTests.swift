import XCTest
@testable import AdamMusic

final class M3UPlaylistTests: XCTestCase {
    /// Same shape as SpotiFLAC's export: absolute paths into SpotiFLAC's own app folder, "Artist - Title" in #EXTINF.
    private let sample = """
    #EXTM3U
    #EXTINF:157,Alpha Artist - First Song
    /var/mobile/Containers/Data/Application/00000000-0000-0000-0000-000000000000/Documents/SpotiFLAC/First Song - Alpha Artist.flac
    #EXTINF:206,Beta, Gamma - Second Song (feat. Gamma) - Live
    /var/mobile/Containers/Data/Application/00000000-0000-0000-0000-000000000000/Documents/SpotiFLAC/Second Song (feat. Gamma) - Live - Beta, Gamma.flac
    #EXTINF:186,Delta - Third
    /var/mobile/Containers/Data/Application/00000000-0000-0000-0000-000000000000/Documents/SpotiFLAC/Third (feat. Echo) - Delta, Echo.m4a
    #EXTINF:99,Nobody - Missing
    /var/mobile/Containers/Data/Application/00000000-0000-0000-0000-000000000000/Documents/SpotiFLAC/Missing - Nobody.flac
    """

    func testParsesOrderFileNamesAndExtinf() {
        let list = M3UPlaylist.parse(sample, name: "mix")
        XCTAssertEqual(list.name, "mix")
        XCTAssertEqual(list.entries.map(\.fileName), ["First Song - Alpha Artist.flac",
                                                      "Second Song (feat. Gamma) - Live - Beta, Gamma.flac",
                                                      "Third (feat. Echo) - Delta, Echo.m4a", "Missing - Nobody.flac"])
        XCTAssertEqual(list.entries[1].artist, "Beta, Gamma")
        XCTAssertEqual(list.entries[1].title, "Second Song (feat. Gamma) - Live")
        XCTAssertEqual(list.entries[0].duration, 157)
    }

    func testPlainListWithoutExtinfAndWindowsPaths() {
        let list = M3UPlaylist.parse("\u{FEFF}Song A - X.mp3\r\nC:\\Music\\Song B - Y.mp3\r\n", name: "p")
        XCTAssertEqual(list.entries.map(\.fileName), ["Song A - X.mp3", "Song B - Y.mp3"])
        XCTAssertNil(list.entries[0].title)
    }

    func testFileKeyIgnoresCaseAndUnicodeForm() {
        XCTAssertEqual(M3UPlaylist.fileKey("YO y TU\u{0301} - Bee\u{0301}le.flac"), M3UPlaylist.fileKey("yo y tú - beéle.FLAC"))
    }

    func testResolvesByFileNameThenByTagsAndKeepsMissing() {
        let first = makeTrack("First Song", "Alpha Artist", path: "First Song - Alpha Artist.flac")
        // Tagged title differs from the #EXTINF title; only the file name can find it.
        let third = makeTrack("Third (feat. Echo)", "Delta, Echo", path: "Third (feat. Echo) - Delta, Echo.m4a")
        // Different file name, found through artist + title from #EXTINF.
        let second = makeTrack("Second Song (feat. Gamma) - Live", "Beta, Gamma", path: "Other Folder/renamed.flac")
        let index = LibraryIndex(files: [first, second, third])
        let fileIDs = Dictionary(uniqueKeysWithValues: [first, third].map {
            (M3UPlaylist.fileKey(($0.relativePath as NSString).lastPathComponent), $0.id)
        })
        let lists = PlaylistResolver.resolve(own: [], imported: [], folders: [],
                                             files: [M3UPlaylist.parse(sample, name: "mix")], fileIDs: fileIDs, index: index)
        XCTAssertEqual(lists.map(\.name), ["mix"])
        XCTAssertEqual(lists[0].source, .file)
        XCTAssertEqual(lists[0].items.map(\.songID), [first.id, second.id, third.id, nil])
        XCTAssertEqual(lists[0].items[3].title, "Missing")
        XCTAssertEqual(lists[0].playableIDs, [first.id, second.id, third.id])
    }
}
