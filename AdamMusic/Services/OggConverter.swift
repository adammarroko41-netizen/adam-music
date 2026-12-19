import AudioToolbox
import Foundation
import SFBAudioEngine

/// iOS cannot play Ogg (Vorbis/Opus). Each Ogg song is decoded once into an AAC .m4a that AVPlayer plays,
/// kept in `directory`. ponytail: converted files of deleted songs stay until `removeStale` runs after a scan.
enum OggConverter {
    static func isOgg(_ relativePath: String) -> Bool {
        OggTags.extensions.contains((relativePath as NSString).pathExtension.lowercased())
    }

    /// Stable file name per root, path and modification date: a changed file gets converted again.
    static func fileName(for track: Track) -> String {
        let key = "\(track.root.rawValue)/\(track.relativePath)@\(Int(track.modified.timeIntervalSince1970))"
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325 // FNV-1a
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(hash, radix: 16) + ".m4a"
    }

    /// Decodes `source` into `destination` (AAC 256 kbit/s). Writes to a temp file first, so a crash leaves no half file.
    static func convert(_ source: URL, to destination: URL) throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        var folder = destination.deletingLastPathComponent()
        var noBackup = URLResourceValues()
        noBackup.isExcludedFromBackup = true // can be made again from the Ogg files
        try? folder.setResourceValues(noBackup)
        let temp = destination.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: temp) }
        // detectContentType: an Opus file named .ogg still finds the Opus decoder.
        let decoder = try AudioDecoder(url: source, detectContentType: true)
        let encoder = try AudioEncoder(url: temp, encoderName: .coreAudio)
        encoder.settings = [
            .coreAudioFileTypeID: kAudioFileM4AType,
            .coreAudioFormatID: kAudioFormatMPEG4AAC,
            .coreAudioAudioConverterPropertySettings: [kAudioConverterEncodeBitRate: 256_000],
        ]
        try AudioConverter.convert(decoder, using: encoder)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
    }
}
