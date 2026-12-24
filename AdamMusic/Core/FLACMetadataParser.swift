import Foundation

struct FLACTags: Equatable {
    /// Upper-cased keys; a key may appear several times (e.g. ARTIST).
    var comments: [String: [String]] = [:]
    var picture: Data?
    var duration: Double = 0
    var quality: AudioQuality?

    func first(_ key: String) -> String? { comments[key.uppercased()]?.first }
    func joined(_ key: String) -> String? { comments[key.uppercased()].map { $0.joined(separator: ", ") } }

    var metadata: ScannedMetadata {
        ScannedMetadata(title: first("TITLE"), artist: joined("ARTIST"),
                        albumArtist: first("ALBUMARTIST") ?? first("ALBUM ARTIST"),
                        album: first("ALBUM"),
                        trackNumber: Self.leadingInt(first("TRACKNUMBER")),
                        discNumber: Self.leadingInt(first("DISCNUMBER")),
                        isrc: first("ISRC"), duration: duration,
                        year: Self.year(first("DATE") ?? first("YEAR") ?? first("ORIGINALDATE")), quality: quality)
    }

    /// "2024-05-17" → 2024
    static func year(_ s: String?) -> Int? {
        s.flatMap { Int($0.trimmingCharacters(in: .whitespaces).prefix(4)) }.flatMap { (1000...9999).contains($0) ? $0 : nil }
    }

    /// "3/12" → 3
    static func leadingInt(_ s: String?) -> Int? {
        guard let head = s?.split(separator: "/").first else { return nil }
        return Int(head.trimmingCharacters(in: .whitespaces))
    }
}

/// Reads only the metadata blocks at the start of a FLAC file. Every length field is bounds-checked;
/// a damaged file yields whatever was readable instead of crashing.
enum FLACMetadataParser {
    private static let maxBlockBytes = 32 << 20

    static func read(url: URL) -> FLACTags? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let magic = try? handle.read(upToCount: 4), magic == Data("fLaC".utf8) else { return nil }

        var tags = FLACTags()
        var frontCoverFound = false
        var isLast = false
        var blocksRead = 0
        while !isLast, blocksRead < 128 {
            blocksRead += 1
            guard let header = try? handle.read(upToCount: 4), header.count == 4 else { break }
            let h = [UInt8](header)
            isLast = h[0] & 0x80 != 0
            let type = h[0] & 0x7F
            let length = Int(h[1]) << 16 | Int(h[2]) << 8 | Int(h[3])
            switch type {
            case 0, 4, 6:
                guard length <= maxBlockBytes, let body = try? handle.read(upToCount: length), body.count == length
                else { return tags }
                let bytes = [UInt8](body)
                if type == 0 {
                    tags.duration = streamInfoDuration(bytes)
                    tags.quality = streamInfoQuality(bytes)
                } else if type == 4 {
                    tags.comments.merge(vorbisComments(bytes)) { $0 + $1 }
                } else if !frontCoverFound, let data = pictureData(bytes) {
                    let isFront = be32(bytes, 0) == 3
                    if tags.picture == nil || isFront { tags.picture = data }
                    frontCoverFound = isFront
                }
            default:
                guard let offset = try? handle.offset() else { return tags }
                do { try handle.seek(toOffset: offset + UInt64(length)) } catch { return tags }
            }
        }
        return tags
    }

    static func streamInfoQuality(_ b: [UInt8]) -> AudioQuality? {
        guard b.count >= 18 else { return nil }
        let rate = Int(b[10]) << 12 | Int(b[11]) << 4 | Int(b[12]) >> 4
        let bits = (Int(b[12] & 1) << 4 | Int(b[13] >> 4)) + 1
        return AudioQuality(codec: "FLAC", sampleRate: Double(rate), bitDepth: bits, channels: Int(b[12] >> 1 & 7) + 1)
    }

    static func streamInfoDuration(_ b: [UInt8]) -> Double {
        guard b.count >= 18 else { return 0 }
        let rateHigh = Int(b[10]) << 12
        let sampleRate = rateHigh | Int(b[11]) << 4 | Int(b[12]) >> 4
        let samplesHigh = (Int(b[13]) & 0x0F) << 32
        let samplesMid = Int(b[14]) << 24 | Int(b[15]) << 16
        let total = samplesHigh | samplesMid | Int(b[16]) << 8 | Int(b[17])
        return sampleRate > 0 ? Double(total) / Double(sampleRate) : 0
    }

    static func vorbisComments(_ b: [UInt8]) -> [String: [String]] {
        var p = 0
        func u32() -> Int? {
            guard p + 4 <= b.count else { return nil }
            let low = Int(b[p]) | Int(b[p + 1]) << 8
            let value = low | Int(b[p + 2]) << 16 | Int(b[p + 3]) << 24
            p += 4
            return value
        }
        var result: [String: [String]] = [:]
        guard let vendorLength = u32(), p + vendorLength <= b.count else { return result }
        p += vendorLength
        guard let count = u32() else { return result }
        for _ in 0..<min(count, 10_000) {
            guard let length = u32(), p + length <= b.count else { break }
            let entry = String(decoding: b[p..<(p + length)], as: UTF8.self)
            p += length
            guard let eq = entry.firstIndex(of: "=") else { continue }
            result[entry[..<eq].uppercased(), default: []].append(String(entry[entry.index(after: eq)...]))
        }
        return result
    }

    static func pictureData(_ b: [UInt8]) -> Data? {
        var p = 4
        guard let mimeLength = be32(b, p) else { return nil }
        p += 4 + mimeLength
        guard let descriptionLength = be32(b, p) else { return nil }
        p += 4 + descriptionLength + 16
        guard let dataLength = be32(b, p) else { return nil }
        p += 4
        guard dataLength > 0, p + dataLength <= b.count else { return nil }
        return Data(b[p..<(p + dataLength)])
    }

    private static func be32(_ b: [UInt8], _ p: Int) -> Int? {
        guard p >= 0, p + 4 <= b.count else { return nil }
        let high = Int(b[p]) << 24 | Int(b[p + 1]) << 16
        return high | Int(b[p + 2]) << 8 | Int(b[p + 3])
    }
}
