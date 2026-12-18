import AVFoundation
import XCTest
@testable import AdamMusic

/// Fixtures (made with ffmpeg): 1.5 s of a 440 Hz tone.
/// opus-stereo.ogg: Opus, stereo, 48 kHz, tags. vorbis-mono.ogg: Vorbis, mono, 44.1 kHz, tags.
final class OggConverterTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = try makeTempDir("ogg")
    }

    private func fixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "ogg"), "Fixture \(name).ogg fehlt im Test-Bundle")
    }

    /// Peak level, to make sure the result is the tone and not silence.
    private func peak(of url: URL) throws -> Float {
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = try XCTUnwrap(buffer.floatChannelData)
        var peak: Float = 0
        for channel in 0..<Int(buffer.format.channelCount) {
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(samples[channel][i])) }
        }
        return peak
    }

    func testReadsOpusHeaderAndTags() throws {
        let info = try XCTUnwrap(OggPacketReader.info(url: try fixture("opus-stereo")))
        XCTAssertEqual(info.codec, .opus(channels: 2, preSkip: 312, gainDB: 0))
        XCTAssertEqual(info.tags.metadata.title, "Opus Titel")
        XCTAssertEqual(info.tags.metadata.artist, "Opus Künstler")
        XCTAssertEqual(info.tags.metadata.album, "Opus Album")
        XCTAssertEqual(info.tags.metadata.isrc, "OGGTEST00001")
        XCTAssertEqual(OggPacketReader.lastGranule(url: try fixture("opus-stereo")), 72312)
    }

    func testReadsVorbisHeaderAndTags() throws {
        let info = try XCTUnwrap(OggPacketReader.info(url: try fixture("vorbis-mono")))
        XCTAssertEqual(info.codec, .vorbis)
        XCTAssertEqual(info.tags.metadata.title, "Vorbis Titel")
        XCTAssertEqual(info.tags.metadata.artist, "Vorbis Künstler")
    }

    func testOpusPacketLengthFromTOC() {
        XCTAssertEqual(OggPacketReader.opusSamples(in: [0xF8]), 960)          // CELT 20 ms, one frame
        XCTAssertEqual(OggPacketReader.opusSamples(in: [0x0B, 0x03]), 2880)   // SILK 20 ms, three frames
        XCTAssertEqual(OggPacketReader.opusSamples(in: []), 0)
    }

    func testConvertsOpus() throws {
        let target = dir.appendingPathComponent("opus.m4a")
        let seconds = try OggConverter.convert(try fixture("opus-stereo"), to: target)
        XCTAssertEqual(seconds, 1.5, accuracy: 0.05)
        let file = try AVAudioFile(forReading: target)
        XCTAssertEqual(file.fileFormat.sampleRate, 48000)
        XCTAssertEqual(file.fileFormat.channelCount, 2)
        XCTAssertEqual(Double(file.length) / 48000, 1.5, accuracy: 0.1)
        XCTAssertGreaterThan(try peak(of: target), 0.05)
    }

    func testConvertsVorbis() throws {
        let target = dir.appendingPathComponent("vorbis.m4a")
        let seconds = try OggConverter.convert(try fixture("vorbis-mono"), to: target)
        XCTAssertEqual(seconds, 1.5, accuracy: 0.05)
        let file = try AVAudioFile(forReading: target)
        XCTAssertEqual(file.fileFormat.sampleRate, 44100)
        XCTAssertEqual(file.fileFormat.channelCount, 1)
        XCTAssertGreaterThan(try peak(of: target), 0.05)
    }

    func testDamagedFilesFailWithoutCrashingOrLeavingFiles() throws {
        let garbage = dir.appendingPathComponent("garbage.ogg")
        try Data(repeating: 0x42, count: 5000).write(to: garbage)
        XCTAssertThrowsError(try OggConverter.convert(garbage, to: dir.appendingPathComponent("garbage.m4a")))

        let truncated = dir.appendingPathComponent("truncated.ogg")
        try Data(try Data(contentsOf: try fixture("opus-stereo")).prefix(6000)).write(to: truncated)
        _ = try? OggConverter.convert(truncated, to: dir.appendingPathComponent("truncated.m4a"))

        let left = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix(".") }
        XCTAssertEqual(left, [], "keine halben Temp-Dateien")
    }

    func testScanConvertsOnceAndShowsTags() async throws {
        let music = dir.appendingPathComponent("Music", isDirectory: true)
        let converted = dir.appendingPathComponent("Converted", isDirectory: true)
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: try fixture("opus-stereo"), to: music.appendingPathComponent("Langer Mix - DJ.ogg"))
        try Data(repeating: 0x42, count: 5000).write(to: music.appendingPathComponent("Kaputt - DJ.ogg"))
        let roots = [ScanRoot(url: music, kind: .spotiflac)]

        let first = await FolderAccess.scan(roots: roots, cache: [], converted: converted)
        XCTAssertEqual(first.count, 2)
        let mix = try XCTUnwrap(first.first { $0.relativePath == "Langer Mix - DJ.ogg" })
        XCTAssertEqual(mix.title, "Opus Titel")
        XCTAssertEqual(mix.duration, 1.5, accuracy: 0.1)
        let mixFile = OggConverter.convertedURL(in: converted, root: .spotiflac, relativePath: mix.relativePath,
                                                size: mix.fileSize, modified: mix.modified)
        XCTAssertTrue(FileManager.default.fileExists(atPath: mixFile.path))
        let broken = try XCTUnwrap(first.first { $0.relativePath == "Kaputt - DJ.ogg" })
        XCTAssertEqual(broken.title, "Kaputt")
        let brokenFile = OggConverter.convertedURL(in: converted, root: .spotiflac, relativePath: broken.relativePath,
                                                   size: broken.fileSize, modified: broken.modified)
        XCTAssertTrue(OggConverter.isDone(brokenFile), "kaputte Datei wird nicht bei jedem Scan neu versucht")

        let stamp = try FileManager.default.attributesOfItem(atPath: mixFile.path)[.modificationDate] as? Date
        let second = await FolderAccess.scan(roots: roots, cache: first, converted: converted)
        XCTAssertEqual(second, first)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: mixFile.path)[.modificationDate] as? Date, stamp)

        let withoutFolder = await FolderAccess.scan(roots: roots, cache: [])
        XCTAssertEqual(withoutFolder, [], "ohne Umwandlungsordner keine Ogg-Songs")
    }
}
