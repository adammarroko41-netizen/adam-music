import Foundation

/// Builds silent-looking E-AC-3 frames and a small MP4 around them. Not decodable, but its headers are complete.
enum AtmosBuilder {
    private struct Bits {
        var bits: [UInt8] = []
        mutating func add(_ value: Int, _ count: Int) {
            for i in (0..<count).reversed() { bits.append(UInt8(value >> i & 1)) }
        }
        func bytes(_ size: Int) -> [UInt8] {
            let padded = bits + [UInt8](repeating: 0, count: size * 8 - bits.count)
            return stride(from: 0, to: padded.count, by: 8).map { i in padded[i..<(i + 8)].reduce(0) { $0 << 1 | $1 } }
        }
    }

    /// One 5.1 frame of 256 bytes. `atmos` nil: no additional information at all.
    static func frame(atmos: Bool?, mixing: Bool = true, bsid: Int = 16) -> [UInt8] {
        var b = Bits()
        b.add(0x0B77, 16)
        b.add(0, 2); b.add(0, 3); b.add(127, 11)      // independent, substream 0, 256 bytes
        b.add(0, 2); b.add(3, 2)                      // 48 kHz, 6 blocks
        b.add(7, 3); b.add(1, 1); b.add(bsid, 5)      // 3/2 + LFE
        b.add(31, 5); b.add(1, 1); b.add(0xAA, 8)     // dialnorm, compression
        b.add(mixing ? 1 : 0, 1)
        if mixing {
            b.add(1, 2); b.add(0x3F, 6); b.add(0x3F, 6)
            b.add(1, 1); b.add(15, 5)                 // LFE mix level
            b.add(1, 1); b.add(51, 6)                 // programme scale
            b.add(0, 1)
            b.add(3, 2); b.add(1, 5); b.add(0xFFFFFF, 24) // mix data of (1 + 2) bytes
            b.add(1, 1)
            for i in 0..<6 { b.add(i % 2, 1); if i % 2 == 1 { b.add(31, 5) } }
        }
        b.add(1, 1)
        b.add(0, 3); b.add(3, 2); b.add(2, 2); b.add(1, 1); b.add(0xFF, 8); b.add(0, 1)
        b.add(atmos == nil ? 0 : 1, 1)
        if let atmos {
            b.add(1, 6); b.add(0, 7); b.add(atmos ? 1 : 0, 1); b.add(16, 8)
        }
        return b.bytes(256)
    }

    private static func box(_ type: String, _ body: [UInt8]...) -> [UInt8] {
        let content = body.flatMap { $0 }
        return FLACBuilder.be32(content.count + 8) + Array(type.utf8) + content
    }
    private static func be16(_ v: Int) -> [UInt8] { [UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)] }
    private static func zeros(_ n: Int) -> [UInt8] { [UInt8](repeating: 0, count: n) }

    static func mp4(frame: [UInt8], frames: Int = 60) -> Data {
        func be32(_ v: Int) -> [UInt8] { FLACBuilder.be32(v) }
        let samples = frames * 1536
        let matrix = be32(0x10000) + zeros(12) + be32(0x10000) + zeros(12) + be32(0x40000000)
        let ftyp = box("ftyp", Array("M4A ".utf8), be32(0), Array("M4A isommp42".utf8))
        // 13 bits data rate, 1 substream; 48 kHz, bsid 16, 3/2 + LFE. Without the Atmos flag, like an older ffmpeg writes it.
        let dec3 = box("dec3", [0x0C, 0x00, 0x20, 0x0F, 0x00])
        let entry = box("ec-3", zeros(6), be16(1), zeros(8), be16(6), be16(16), zeros(4), be32(48000 << 16), dec3)
        let table = box("stbl",
            box("stsd", be32(0), be32(1), entry),
            box("stts", be32(0), be32(1), be32(frames), be32(1536)),
            box("stsc", be32(0), be32(1), be32(1), be32(frames), be32(1)),
            box("stsz", be32(0), be32(frame.count), be32(frames)),
            box("stco", be32(0), be32(1), be32(ftyp.count + 8)))
        let media = box("mdia",
            box("mdhd", be32(0), zeros(8), be32(48000), be32(samples), be16(0x55C4), be16(0)),
            box("hdlr", zeros(8), Array("soun".utf8), zeros(12), Array("Sound\0".utf8)),
            box("minf", box("smhd", zeros(8)),
                box("dinf", box("dref", be32(0), be32(1), box("url ", be32(1)))), table))
        let track = box("trak",
            box("tkhd", be32(7), zeros(8), be32(1), be32(0), be32(samples), zeros(8), be16(0), be16(0), be16(0x100), be16(0), matrix, zeros(8)),
            media)
        let moov = box("moov",
            box("mvhd", be32(0), zeros(8), be32(48000), be32(samples), be32(0x10000), be16(0x100), zeros(10), matrix, zeros(24), be32(2)),
            track)
        return Data(ftyp + box("mdat", (0..<frames).flatMap { _ in frame }) + moov)
    }
}
