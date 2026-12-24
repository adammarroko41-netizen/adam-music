import XCTest
@testable import AdamMusic

final class AudioQualityTests: XCTestCase {
    func testLabels() {
        XCTAssertEqual(AudioQuality(codec: "FLAC", sampleRate: 96_000, bitDepth: 24, channels: 2).label, "FLAC 24 Bit / 96 kHz")
        XCTAssertEqual(AudioQuality(codec: "FLAC", sampleRate: 44_100, bitDepth: 16, channels: 6).label, "FLAC 16 Bit / 44,1 kHz · 5.1")
        XCTAssertEqual(AudioQuality(codec: "MP3", sampleRate: 44_100, kbps: 320, channels: 2).label, "MP3 320 kbit/s")
        XCTAssertEqual(AudioQuality(codec: "Dolby Digital Plus", kbps: 768, channels: 6, isAtmos: true).label, "Dolby Atmos")
        XCTAssertEqual(AudioQuality(codec: "OGG").label, "OGG")
    }

    func testFLACStreamInfoAndYear() throws {
        // 96 kHz, 2 channels, 24 bit: rate 20 bits, channels-1 3 bits, bits-1 5 bits.
        var info = FLACBuilder.streamInfo(sampleRate: 96_000, totalSamples: 96_000)
        info[12] |= 1 << 1 | 1
        info[13] |= 0x70
        XCTAssertEqual(FLACMetadataParser.streamInfoQuality(info),
                       AudioQuality(codec: "FLAC", sampleRate: 96_000, bitDepth: 24, channels: 2))
        XCTAssertEqual(FLACTags.year("2024-05-17"), 2024)
        XCTAssertNil(FLACTags.year("ab"))
        XCTAssertNil(FLACTags.year("0"))
    }

    func testAtmosFlagInFrames() {
        for mixing in [true, false] {
            XCTAssertTrue(EAC3Parser.hasAtmos(AtmosBuilder.frame(atmos: true, mixing: mixing)))
            XCTAssertFalse(EAC3Parser.hasAtmos(AtmosBuilder.frame(atmos: false, mixing: mixing)))
            XCTAssertFalse(EAC3Parser.hasAtmos(AtmosBuilder.frame(atmos: nil, mixing: mixing)), "5.1 allein ist kein Atmos")
        }
        XCTAssertTrue(EAC3Parser.hasAtmos(AtmosBuilder.frame(atmos: nil) + AtmosBuilder.frame(atmos: true)))
        XCTAssertFalse(EAC3Parser.hasAtmos(AtmosBuilder.frame(atmos: true, bsid: 8)), "normales AC-3")
    }

    func testDamagedFramesDoNotCrash() {
        let frame = AtmosBuilder.frame(atmos: true)
        for length in 0..<40 { _ = EAC3Parser.hasAtmos(Array(frame.prefix(length))) }
        XCTAssertFalse(EAC3Parser.hasAtmos([UInt8](repeating: 0xFF, count: 300)))
        XCTAssertFalse(EAC3Parser.hasAtmos([]))
    }

    /// File → scan → song and automatic playlist.
    @MainActor
    func testAtmosFileGetsItsOwnPlaylistAndDoesNotHideTheNormalFile() async throws {
        let base = try makeTempDir("atmos")
        let local = base.appendingPathComponent("Local", isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        try AtmosBuilder.mp4(frame: AtmosBuilder.frame(atmos: true)).write(to: local.appendingPathComponent("Song - Artist.m4a"))
        try AtmosBuilder.mp4(frame: AtmosBuilder.frame(atmos: nil)).write(to: local.appendingPathComponent("Surround - Artist.m4a"))
        try AudioFixture.writeSilence(to: local.appendingPathComponent("Song - Artist.wav"), seconds: 1)
        let library = LibraryController(store: Store(directory: base.appendingPathComponent("Store")), localRoot: local)
        await library.rescan()

        XCTAssertEqual(library.index.tracks.count, 3, "Atmos- und normale Datei sind zwei Songs")
        let atmos = library.index.tracks.filter(\.isAtmos)
        XCTAssertEqual(atmos.map(\.title), ["Song"])
        XCTAssertEqual(atmos.first?.quality?.label, "Dolby Atmos")
        let surround = library.index.tracks.first { $0.title == "Surround" }
        XCTAssertEqual(surround?.quality?.codec, "Dolby Digital Plus")
        XCTAssertEqual(surround?.quality?.channels, 6)

        let list = try XCTUnwrap(library.playlists.first)
        XCTAssertEqual(list.name, "Dolby Atmos")
        XCTAssertEqual(list.playableIDs, atmos.map(\.id))
        library.hide(list)
        XCTAssertTrue(library.playlists.isEmpty)
    }

    func testAtmosTwinGetsItsPlainIDBackWhenTheNormalFileIsGone() {
        let normal = makeTrack("A", path: "A.flac")
        var atmos = makeTrack("A", path: "A.m4a")
        atmos.quality = AudioQuality(codec: "Dolby Digital Plus", isAtmos: true)
        let both = Track.separatingAtmos([normal, atmos])
        XCTAssertEqual(both[0].id, normal.id)
        XCTAssertNotEqual(both[1].id, normal.id)
        XCTAssertEqual(Track.separatingAtmos(both).map(\.id), both.map(\.id), "zweites Einlesen ändert nichts")
        XCTAssertEqual(Track.separatingAtmos([both[1]])[0].id, normal.id)
    }

    func testNoAtmosPlaylistWithoutAtmosSongs() {
        let lists = PlaylistResolver.resolve(own: [], imported: [], folders: [], index: LibraryIndex(files: [makeTrack("A")]))
        XCTAssertTrue(lists.isEmpty)
    }
}
