import Foundation

/// What a song's file holds: shown in the player („FLAC 24 Bit / 96 kHz“, „Dolby Atmos“).
struct AudioQuality: Codable, Hashable {
    var codec: String
    var sampleRate: Double? = nil
    /// Only for lossless formats; lossy ones show their bit rate.
    var bitDepth: Int? = nil
    var kbps: Int? = nil
    var channels: Int? = nil
    /// Dolby Digital Plus with Atmos objects (JOC). Six channels alone are plain 5.1, not Atmos.
    var isAtmos = false

    var label: String {
        if isAtmos { return "Dolby Atmos" }
        var text = codec
        if let bitDepth, let sampleRate, sampleRate > 0 {
            let khz = String(format: "%g", (sampleRate / 100).rounded() / 10).replacingOccurrences(of: ".", with: ",")
            text += " \(bitDepth) Bit / \(khz) kHz"
        } else if let kbps, kbps > 0 {
            text += " \(kbps) kbit/s"
        }
        switch channels {
        case 6: text += " · 5.1"
        case 8: text += " · 7.1"
        default: break
        }
        return text
    }
}

/// Finds the Dolby Atmos flag in E-AC-3 audio (ETSI TS 102 366 Annex E, TS 103 420).
/// Read from the audio itself, not from the MP4 header: older ffmpeg versions drop the flag there when they repack a file.
enum EAC3Parser {
    /// `bytes`: one or more complete E-AC-3 frames.
    static func hasAtmos(_ bytes: [UInt8]) -> Bool {
        var start = 0
        while start + 6 <= bytes.count, bytes[start] == 0x0B, bytes[start + 1] == 0x77 {
            let size = ((Int(bytes[start + 2]) & 7) << 8 | Int(bytes[start + 3])) * 2 + 2
            if frameHasAtmos(Array(bytes[start..<min(start + size, bytes.count)])) { return true }
            start += size
        }
        return false
    }

    private static func frameHasAtmos(_ frame: [UInt8]) -> Bool {
        var b = BitReader(frame)
        b.skip(16)                                              // sync word
        let type = b.read(2)                                    // 0 independent, 1 dependent, 2 converted AC-3
        b.skip(3 + 11)                                          // substream, frame size
        let rate = b.read(2)
        var blockCode = 3
        if rate == 3 { b.skip(2) } else { blockCode = b.read(2) }
        let mode = b.read(3)                                    // channel layout
        let lfe = b.flag()
        guard (11...16).contains(b.read(5)) else { return false } // plain AC-3 has no Atmos
        b.skip(5)
        if b.flag() { b.skip(8) }
        if mode == 0 { b.skip(5); if b.flag() { b.skip(8) } }
        if type == 1, b.flag() { b.skip(16) }
        if b.flag() {                                           // mixing metadata
            if mode > 2 { b.skip(2) }
            if mode & 1 != 0, mode > 2 { b.skip(6) }
            if mode & 4 != 0 { b.skip(6) }
            if lfe, b.flag() { b.skip(5) }
            if type == 0 {
                if b.flag() { b.skip(6) }
                if mode == 0, b.flag() { b.skip(6) }
                if b.flag() { b.skip(6) }
                switch b.read(2) {
                case 1: b.skip(5)
                case 2: b.skip(12)
                case 3:
                    let length = b.read(5)
                    b.skip((length + 2) * 8)
                default: break
                }
                if mode < 2 {
                    if b.flag() { b.skip(14) }
                    if mode == 0, b.flag() { b.skip(14) }
                }
                if b.flag() {
                    if blockCode == 0 {
                        b.skip(5)
                    } else {
                        for _ in 0..<[1, 2, 3, 6][blockCode] where b.flag() { b.skip(5) }
                    }
                }
            }
        }
        if b.flag() {                                           // informational metadata
            b.skip(5)
            if mode == 2 { b.skip(4) }
            if mode >= 6 { b.skip(2) }
            if b.flag() { b.skip(8) }
            if mode == 0, b.flag() { b.skip(8) }
            if rate < 3 { b.skip(1) }
        }
        if type == 0, blockCode != 3 { b.skip(1) }
        if type == 2, blockCode == 3 || b.flag() { b.skip(6) }
        guard b.flag() else { return false }                    // additional information follows
        b.skip(6 + 7)
        return b.flag()
    }

    /// Past the end it returns zeros, so a damaged frame simply counts as „no Atmos“.
    private struct BitReader {
        private let bytes: [UInt8]
        private var position = 0
        init(_ bytes: [UInt8]) { self.bytes = bytes }

        mutating func read(_ count: Int) -> Int {
            var value = 0
            for _ in 0..<count {
                let byte = position / 8
                value = value << 1 | (byte < bytes.count ? Int(bytes[byte] >> (7 - UInt8(position % 8))) & 1 : 0)
                position += 1
            }
            return value
        }
        mutating func flag() -> Bool { read(1) == 1 }
        mutating func skip(_ count: Int) { position += count }
    }
}
