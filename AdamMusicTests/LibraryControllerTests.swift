import AVFoundation
import UIKit
import XCTest
@testable import AdamMusic

@MainActor
final class LibraryControllerTests: XCTestCase {
    private var base: URL!

    override func setUp() async throws {
        base = try makeTempDir("library-controller")
        try FileManager.default.createDirectory(at: base.appendingPathComponent("Local"), withIntermediateDirectories: true)
    }

    private func makeController() -> LibraryController {
        LibraryController(store: Store(directory: base.appendingPathComponent("Store")),
                          localRoot: base.appendingPathComponent("Local"))
    }

    private func makeSpotiflac() throws -> URL {
        let root = base.appendingPathComponent("SpotiFLAC", isDirectory: true)
        let chill = root.appendingPathComponent("Chill", isDirectory: true)
        try FileManager.default.createDirectory(at: chill, withIntermediateDirectories: true)
        try AudioFixture.writeSilence(to: chill.appendingPathComponent("Song A - Artist.wav"), seconds: 1)
        try AudioFixture.writeSilence(to: chill.appendingPathComponent("Song B - Artist.wav"), seconds: 1)
        try AudioFixture.writeSilence(to: root.appendingPathComponent("Song C - Artist.wav"), seconds: 1)
        return root
    }

    func testFolderPlaylistsAppearAfterChoosingFolder() async throws {
        let library = makeController()
        XCTAssertTrue(library.needsFolder)
        await library.setFolder(try makeSpotiflac())
        XCTAssertFalse(library.needsFolder)
        XCTAssertEqual(library.index.tracks.count, 3)
        XCTAssertEqual(library.playlists.map(\.name), ["Chill"])
        XCTAssertEqual(library.playlists[0].items.map(\.title), ["Song A", "Song B"])
        XCTAssertNotNil(library.url(for: library.index.tracks[0]))
    }

    func testCachedSongsStayVisibleWhenFolderIsGone() async throws {
        let first = makeController()
        await first.setFolder(try makeSpotiflac())
        try FileManager.default.removeItem(at: base.appendingPathComponent("SpotiFLAC"))
        let library = makeController()
        XCTAssertTrue(library.folderAccessLost)
        await library.rescan()
        XCTAssertEqual(library.index.tracks.count, 3)
        XCTAssertNil(library.url(for: library.index.tracks[0]))
    }

    func testFavoritesAndOwnPlaylistsPersist() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        let first = library.index.tracks[0].id
        let second = library.index.tracks[1].id
        library.toggleFavorite(first)
        let playlist = library.createPlaylist(name: "Mix")
        library.add(first, to: playlist)
        library.add(second, to: playlist)
        library.moveItem(from: 1, to: 0, in: playlist)
        library.renamePlaylist(playlist, to: "Mix 2")

        let reopened = makeController()
        XCTAssertTrue(reopened.isFavorite(first))
        XCTAssertEqual(reopened.favorites.map(\.id), [first])
        XCTAssertEqual(reopened.userData.ownPlaylists.first?.name, "Mix 2")
        XCTAssertEqual(reopened.userData.ownPlaylists.first?.songs, [second, first])
        reopened.removeItem(at: 0, from: playlist)
        XCTAssertEqual(reopened.userData.ownPlaylists.first?.songs, [first])
        reopened.deletePlaylist(playlist)
        XCTAssertTrue(reopened.userData.ownPlaylists.isEmpty)
        reopened.toggleFavorite(first)
        XCTAssertFalse(reopened.isFavorite(first))
    }

    func testHiddenBackupPlaylistComesBackAndStaysHiddenAfterRestart() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        await library.importBackup(from: try backupZip([("Road", ["Song C"])], in: base))
        library.hide(try XCTUnwrap(library.playlists.first { $0.name == "Road" }))
        XCTAssertEqual(library.playlists.map(\.name), ["Chill"])
        let reopened = makeController()
        XCTAssertEqual(reopened.playlists.map(\.name), ["Chill"])
        reopened.showPlaylist(try XCTUnwrap(reopened.userData.hiddenPlaylists.keys.first))
        XCTAssertEqual(Set(reopened.playlists.map(\.name)), ["Chill", "Road"])
    }

    func testRecentSearchesNewestFirstOnceAtMostTwenty() {
        let library = makeController()
        for i in 1...25 { library.noteSearched(.artist("a\(i)")) }
        library.noteSearched(.artist("a10"))
        library.noteSearched(.song(SongID(rawValue: "x")))
        XCTAssertEqual(library.userData.recentSearches.count, 20)
        XCTAssertEqual(Array(library.userData.recentSearches.prefix(3)), [.song(SongID(rawValue: "x")), .artist("a10"), .artist("a25")])
        library.removeSearch(.artist("a10"))
        XCTAssertEqual(makeController().userData.recentSearches.count, 19)
        library.clearSearches()
        XCTAssertTrue(makeController().userData.recentSearches.isEmpty)
    }

    func testBackupImportReplacesPreviousImport() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        await library.importBackup(from: try backupZip([("Chill", ["Song B", "Song A"]), ("Road", ["Song C"])], in: base))
        XCTAssertEqual(library.userData.importedPlaylists.map(\.name), ["Chill", "Road"])
        let chill = try XCTUnwrap(library.playlists.first { $0.name == "Chill" })
        XCTAssertEqual(chill.source, .backup)
        XCTAssertEqual(chill.items.map(\.title), ["Song B", "Song A"])

        await library.importBackup(from: try backupZip([("Gym", ["Song C"])], in: base))
        XCTAssertEqual(library.userData.importedPlaylists.map(\.name), ["Gym"])
        XCTAssertEqual(Set(library.playlists.map(\.name)), ["Gym", "Chill"])
    }

    func testBrokenBackupLeavesDataUntouched() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        await library.importBackup(from: try backupZip([("Road", ["Song C"])], in: base))
        library.message = nil
        let bad = base.appendingPathComponent("bad.zip")
        try Data("nope".utf8).write(to: bad)
        await library.importBackup(from: bad)
        XCTAssertNotNil(library.message)
        XCTAssertEqual(library.userData.importedPlaylists.map(\.name), ["Road"])
    }

    func testHideFolderRemovesFolderPlaylist() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        library.hideFolder("Chill")
        XCTAssertTrue(library.playlists.isEmpty)
        XCTAssertEqual(makeController().userData.hiddenFolders, ["Chill"])
    }

    func testFolderLostWhileRunningKeepsCachedSongs() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        XCTAssertEqual(library.index.tracks.count, 3)
        try FileManager.default.removeItem(at: base.appendingPathComponent("SpotiFLAC"))
        await library.rescan()
        XCTAssertTrue(library.folderAccessLost)
        XCTAssertEqual(library.index.tracks.count, 3)
        XCTAssertEqual(makeController().index.tracks.count, 3)
    }

    func testUnchangedRescanDoesNotRewriteIndex() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        let indexFile = base.appendingPathComponent("Store/index.json")
        let before = try FileManager.default.attributesOfItem(atPath: indexFile.path)[.modificationDate] as? Date
        try await Task.sleep(for: .milliseconds(50))
        await library.rescan()
        let after = try FileManager.default.attributesOfItem(atPath: indexFile.path)[.modificationDate] as? Date
        XCTAssertEqual(before, after)
    }

    func testExtraFolderSongsJoinAndLeaveTheLibrary() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        let extra = base.appendingPathComponent("Andere", isDirectory: true)
        try FileManager.default.createDirectory(at: extra, withIntermediateDirectories: true)
        try AudioFixture.writeSilence(to: extra.appendingPathComponent("Song D - Other.wav"), seconds: 1)
        await library.addFolder(extra)
        XCTAssertEqual(library.index.tracks.count, 4)
        XCTAssertEqual(library.playlists.map(\.name), ["Chill"])
        let song = try XCTUnwrap(library.index.tracks.first { $0.title == "Song D" })
        XCTAssertNotNil(library.url(for: song))

        let reopened = makeController()
        XCTAssertEqual(reopened.userData.extraFolders.map(\.name), ["Andere"])
        await reopened.rescan()
        XCTAssertEqual(reopened.index.tracks.count, 4)

        await reopened.addFolder(extra)
        XCTAssertEqual(reopened.userData.extraFolders.count, 1)
        reopened.removeFolder(reopened.userData.extraFolders[0].id)
        XCTAssertEqual(reopened.index.tracks.count, 3)
        XCTAssertTrue(makeController().userData.extraFolders.isEmpty)
    }

    func testRecentlyPlayedKeepsTwelveWithoutDuplicates() {
        let library = makeController()
        for i in 0..<15 { library.notePlayed(.album("a\(i)")) }
        library.notePlayed(.album("a5"))
        XCTAssertEqual(library.userData.recentlyPlayed.count, 12)
        XCTAssertEqual(library.userData.recentlyPlayed.first, .album("a5"))
        XCTAssertEqual(Set(library.userData.recentlyPlayed).count, 12)
        XCTAssertEqual(makeController().userData.recentlyPlayed.first, .album("a5"))
    }

    func testSingleFilesAreCopiedIntoTheAppWithoutClobbering() async throws {
        let library = makeController()
        let outside = base.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let song = outside.appendingPathComponent("Song E - Artist.wav")
        try AudioFixture.writeSilence(to: song, seconds: 1)
        let note = outside.appendingPathComponent("notes.txt")
        try "x".write(to: note, atomically: true, encoding: .utf8)
        await library.importFiles([song, note])
        XCTAssertEqual(library.message, "1 von 2 Dateien importiert (nur Audiodateien).")
        await library.importFiles([song])
        XCTAssertEqual(library.message, "Diese Songs sind schon in der Bibliothek.")

        // Same name, other content: kept next to the first one, never overwritten.
        try AudioFixture.writeSilence(to: song, seconds: 2)
        await library.importFiles([song])
        XCTAssertEqual(library.message, "1 Song importiert.")
        let local = try FileManager.default.contentsOfDirectory(atPath: base.appendingPathComponent("Local").path).sorted()
        XCTAssertEqual(local, ["Song E - Artist 2.wav", "Song E - Artist.wav"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: song.path))
    }

    func testPlaylistFileInSpotiflacFolderBecomesPlaylistInFileOrder() async throws {
        let root = try makeSpotiflac()
        let m3u = """
        #EXTM3U
        #EXTINF:1,Artist - Song C
        /var/mobile/Containers/Data/Application/X/Documents/SpotiFLAC/Song C - Artist.wav
        #EXTINF:1,Artist - Song A
        /var/mobile/Containers/Data/Application/X/Documents/SpotiFLAC/Chill/Song A - Artist.wav
        """
        try m3u.write(to: root.appendingPathComponent("mix.m3u8"), atomically: true, encoding: .utf8)
        let library = makeController()
        await library.setFolder(root)
        let mix = try XCTUnwrap(library.playlists.first { $0.name == "mix" })
        XCTAssertEqual(mix.items.map(\.title), ["Song C", "Song A"])
        XCTAssertEqual(mix.playableIDs.count, 2)

        // Survives a restart from the cache and goes away with the file.
        XCTAssertNotNil(makeController().playlists.first { $0.name == "mix" })
        try FileManager.default.removeItem(at: root.appendingPathComponent("mix.m3u8"))
        await library.rescan()
        XCTAssertNil(library.playlists.first { $0.name == "mix" })
    }

    func testOggSongInFolderPlaysFromItsConvertedCopy() async throws {
        let root = try makeSpotiflac()
        let ogg = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "opus-stereo", withExtension: "ogg"))
        let song = root.appendingPathComponent("Langer Mix - DJ.ogg")
        try FileManager.default.copyItem(at: ogg, to: song)
        let library = makeController()
        await library.setFolder(root)
        let track = try XCTUnwrap(library.index.tracks.first { $0.relativePath == "Langer Mix - DJ.ogg" })
        let url = try XCTUnwrap(library.url(for: track))
        XCTAssertEqual(url.pathExtension, "m4a")
        XCTAssertTrue(url.path.hasPrefix(library.convertedRoot.path))
        let playable = try await AVURLAsset(url: url).load(.isPlayable)
        XCTAssertTrue(playable)

        // Gone from the folder: the converted copy is cleaned up as well.
        try FileManager.default.removeItem(at: song)
        await library.rescan()
        XCTAssertNil(library.index.tracks.first { $0.relativePath == "Langer Mix - DJ.ogg" })
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testOggSongsAreConvertedAfterTheScanAndGetTheirLength() async throws {
        let root = try makeSpotiflac()
        let vorbis = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "vorbis-mono", withExtension: "ogg"))
        try FileManager.default.copyItem(at: vorbis, to: root.appendingPathComponent("Alt - Band.ogg"))
        try Data(repeating: 0x42, count: 5000).write(to: root.appendingPathComponent("Kaputt - DJ.ogg"))
        let library = makeController()
        await library.setFolder(root)

        let song = try XCTUnwrap(library.index.tracks.first { $0.relativePath == "Alt - Band.ogg" })
        XCTAssertEqual(song.duration, 1.5, accuracy: 0.1, "Vorbis-Länge nach dem Umwandeln nachgetragen")
        XCTAssertEqual(library.url(for: song)?.pathExtension, "m4a")
        XCTAssertEqual(library.sourceURL(for: song)?.pathExtension, "ogg")
        let broken = try XCTUnwrap(library.index.tracks.first { $0.relativePath == "Kaputt - DJ.ogg" })
        XCTAssertNil(library.url(for: broken))
        let brokenCopy = try XCTUnwrap(library.convertedURL(for: broken))
        XCTAssertTrue(OggConverter.isDone(brokenCopy), "kaputte Datei wird nicht bei jedem Scan neu versucht")
        XCTAssertFalse(library.isConverting)
        XCTAssertNil(library.progress)

        // Survives a restart: the length stays.
        let reopened = makeController()
        let again = try XCTUnwrap(reopened.index.tracks.first { $0.relativePath == "Alt - Band.ogg" })
        XCTAssertEqual(again.duration, 1.5, accuracy: 0.1)
    }

    func testSongsCanBeAddedToFolderPlaylistsAndStayAfterRestart() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        let chill = try XCTUnwrap(library.playlists.first { $0.name == "Chill" })
        let songC = try XCTUnwrap(library.index.tracks.first { $0.title == "Song C" }).id
        let songA = try XCTUnwrap(library.index.tracks.first { $0.title == "Song A" }).id

        XCTAssertEqual(library.add([songC, songA], to: chill), 1, "Song A ist schon drin")
        XCTAssertEqual(library.add([songC], to: try XCTUnwrap(library.playlists.first { $0.name == "Chill" })), 0)
        let reopened = makeController()
        let after = try XCTUnwrap(reopened.playlists.first { $0.name == "Chill" })
        XCTAssertEqual(after.items.map(\.title), ["Song A", "Song B", "Song C"])

        reopened.removeAddition(at: try XCTUnwrap(after.items[2].addedIndex), from: after.key)
        XCTAssertEqual(reopened.playlists.first { $0.name == "Chill" }?.items.map(\.title), ["Song A", "Song B"])
    }

    func testOwnPlaylistPictureIsStoredScaledAndRemoved() throws {
        let library = makeController()
        let id = library.createPlaylist(name: "Flair")
        let key = try XCTUnwrap(library.playlists.first { $0.name == "Flair" }).key
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1000)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        }
        XCTAssertTrue(library.setCover(photo, for: key))
        XCTAssertTrue(makeController().hasCustomCover(key), "bleibt nach Neustart")
        let image = try XCTUnwrap(PlaylistCoverStore.image(for: key, in: library.coverDirectory))
        XCTAssertLessThanOrEqual(max(image.size.width * image.scale, image.size.height * image.scale), PlaylistCoverStore.maxSide)

        XCTAssertFalse(library.setCover(Data("kein Bild".utf8), for: key))
        XCTAssertNotNil(library.message)

        library.deletePlaylist(id)
        XCTAssertFalse(library.hasCustomCover(key))
        XCTAssertFalse(FileManager.default.fileExists(atPath: PlaylistCoverStore.fileURL(for: key, in: library.coverDirectory).path))
    }

    func testImportedPlaylistCanBeRenamedAndKeepsItsSongs() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        let chill = try XCTUnwrap(library.playlists.first)
        let songC = try XCTUnwrap(library.index.tracks.first { $0.title == "Song C" }).id
        library.add([songC], to: chill)
        library.rename(chill, to: "  Abends ")

        let reopened = makeController()
        await reopened.rescan()
        let renamed = try XCTUnwrap(reopened.playlists.first)
        XCTAssertEqual(renamed.name, "Abends")
        XCTAssertEqual(renamed.originalName, "Chill")
        XCTAssertEqual(renamed.id, chill.id)
        XCTAssertEqual(renamed.items.map(\.title), ["Song A", "Song B", "Song C"])

        // Hiding and showing works with the real folder name.
        reopened.hideFolder(renamed.originalName)
        XCTAssertTrue(reopened.playlists.isEmpty)
        reopened.showFolder("Chill")
        XCTAssertEqual(reopened.playlists.map(\.name), ["Abends"])
        reopened.rename(try XCTUnwrap(reopened.playlists.first), to: "Chill")
        XCTAssertTrue(reopened.userData.playlistNames.isEmpty)
    }

    func testBackupBringsFavoritesAndPlaylistsBack() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        let song = library.index.tracks[0].id
        library.toggleFavorite(song)
        library.add(song, to: library.createPlaylist(name: "Mix"))
        let file = base.appendingPathComponent("Sicherung.json")
        try library.backupData().write(to: file)

        let fresh = LibraryController(store: Store(directory: base.appendingPathComponent("Neu")), localRoot: base.appendingPathComponent("Local"))
        let own = fresh.createPlaylist(name: "Schon da")
        fresh.restoreBackup(from: file)
        fresh.restoreBackup(from: file)
        XCTAssertTrue(fresh.isFavorite(song))
        XCTAssertEqual(fresh.userData.ownPlaylists.map(\.name), ["Schon da", "Mix"], "zweimal einlesen verdoppelt nichts")
        XCTAssertEqual(fresh.userData.ownPlaylists.first?.id, own)
        XCTAssertNil(fresh.userData.folderBookmark)

        try Data("{}".utf8).write(to: file)
        fresh.restoreBackup(from: file)
        XCTAssertEqual(fresh.message, "Das ist keine Sicherung von Adam Music.")
    }
}
