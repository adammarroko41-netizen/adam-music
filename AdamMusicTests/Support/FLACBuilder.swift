import Foundation

/// Builds FLAC metadata bytes for tests.
enum FLACBuilder {
    static func block(type: UInt8, last: Bool = false, _ body: [UInt8]) -> [UInt8] {
        let n = body.count
        let flag: UInt8 = last ? 0x80 : 0
        return [flag | type, UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)] + body
    }

    static func streamInfo(sampleRate: Int, totalSamples: Int) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 34)
        b[10] = UInt8((sampleRate >> 12) & 0xFF)
        b[11] = UInt8((sampleRate >> 4) & 0xFF)
        b[12] = UInt8((sampleRate & 0x0F) << 4)
        b[13] = UInt8((totalSamples >> 32) & 0x0F)
        b[14] = UInt8((totalSamples >> 24) & 0xFF)
        b[15] = UInt8((totalSamples >> 16) & 0xFF)
        b[16] = UInt8((totalSamples >> 8) & 0xFF)
        b[17] = UInt8(totalSamples & 0xFF)
        return b
    }

    static func vorbis(_ entries: [String], vendor: String = "test") -> [UInt8] {
        var b = le32(vendor.utf8.count) + Array(vendor.utf8) + le32(entries.count)
        for e in entries { b += le32(e.utf8.count) + Array(e.utf8) }
        return b
    }

    static func picture(type: Int, data: [UInt8]) -> [UInt8] {
        let mime = Array("image/jpeg".utf8)
        return be32(type) + be32(mime.count) + mime + be32(0)
            + be32(1) + be32(1) + be32(24) + be32(0) + be32(data.count) + data
    }

    static func file(_ blocks: [UInt8]...) -> Data {
        Data(Array("fLaC".utf8) + blocks.flatMap { $0 })
    }

    /// Appends a VORBIS_COMMENT block to a real FLAC file, keeping all existing blocks and the audio.
    static func injectComments(_ entries: [String], into url: URL) throws {
        let bytes = [UInt8](try Data(contentsOf: url))
        precondition(Array(bytes[0..<4]) == Array("fLaC".utf8), "not a FLAC file")
        var p = 4
        var blocks: [UInt8] = []
        var last = false
        while !last {
            last = bytes[p] & 0x80 != 0
            let high = Int(bytes[p + 1]) << 16
            let length = high | Int(bytes[p + 2]) << 8 | Int(bytes[p + 3])
            var header = Array(bytes[p..<(p + 4)])
            header[0] &= 0x7F
            blocks += header + Array(bytes[(p + 4)..<(p + 4 + length)])
            p += 4 + length
        }
        let out = Array("fLaC".utf8) + blocks + block(type: 4, last: true, vorbis(entries)) + Array(bytes[p...])
        try Data(out).write(to: url)
    }

    static func le32(_ v: Int) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
    }

    static func be32(_ v: Int) -> [UInt8] {
        [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }
}
