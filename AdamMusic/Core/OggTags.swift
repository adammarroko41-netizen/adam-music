import Foundation

/// Tags and length of Ogg Vorbis / Ogg Opus files. Same Vorbis-comment layout as FLAC, so it fills `FLACTags`.
/// Every length is bounds-checked; a damaged file yields whatever was readable.
enum OggTags {
    static let extensions: Set<String> = ["ogg", "oga", "opus"]
    private static let maxHeaderBytes = 16 << 20

    static func read(url: URL) -> FLACTags? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var data = Data()
        var want = 256 << 10
        var packets: [[UInt8]] = []
        // The comment packet may hold a big cover spread over many pages: read more until both headers are complete.
        while true {
            guard let chunk = try? handle.read(upToCount: want - data.count) else { break }
            data.append(chunk)
            packets = Self.packets([UInt8](data), limit: 2)
            if packets.count >= 2 || chunk.isEmpty || data.count >= maxHeaderBytes { break }
            want = min(want * 2, maxHeaderBytes)
        }
        guard let head = packets.first else { return nil }
        var tags = FLACTags()
        let rate: Double
        let preSkip: Int64
        if head.starts(with: Array("\u{01}vorbis".utf8)), head.count >= 16 {
            rate = Double(le(head, 12, 4))
            preSkip = 0
        } else if head.starts(with: Array("OpusHead".utf8)), head.count >= 12 {
            rate = 48_000
            preSkip = Int64(le(head, 10, 2))
        } else {
            return nil
        }
        if packets.count >= 2 {
            let comment = packets[1]
            let skip = comment.starts(with: Array("\u{03}vorbis".utf8)) ? 7
                : comment.starts(with: Array("OpusTags".utf8)) ? 8 : -1
            if skip > 0 {
                var comments = FLACMetadataParser.vorbisComments(Array(comment.dropFirst(skip)))
                if let encoded = comments.removeValue(forKey: "METADATA_BLOCK_PICTURE") {
                    for text in encoded {
                        guard let raw = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
                              let picture = FLACMetadataParser.pictureData([UInt8](raw)) else { continue }
                        let isFront = raw.count >= 4 && raw[raw.startIndex + 3] == 3 && raw.prefix(3).allSatisfy { $0 == 0 }
                        if tags.picture == nil || isFront { tags.picture = picture }
                        if isFront { break }
                    }
                }
                tags.comments = comments
            }
        }
        if rate > 0, let granule = lastGranule(handle) {
            tags.duration = max(0, Double(granule - preSkip) / rate)
        }
        return tags
    }

    /// Reassembles the first `limit` packets from Ogg pages (lacing values < 255 end a packet).
    static func packets(_ b: [UInt8], limit: Int) -> [[UInt8]] {
        var result: [[UInt8]] = []
        var current: [UInt8] = []
        var p = 0
        while p + 27 <= b.count, result.count < limit {
            guard b[p] == 0x4F, b[p + 1] == 0x67, b[p + 2] == 0x67, b[p + 3] == 0x53 else { break }
            let segments = Int(b[p + 26])
            guard p + 27 + segments <= b.count else { break }
            var body = p + 27 + segments
            for i in 0..<segments {
                let length = Int(b[p + 27 + i])
                guard body + length <= b.count else { return result }
                current.append(contentsOf: b[body..<(body + length)])
                body += length
                if length < 255 {
                    result.append(current)
                    current = []
                    if result.count == limit { return result }
                }
            }
            p = body
        }
        return result
    }

    /// Granule position of the last page = total samples (Vorbis) or 48 kHz samples incl. pre-skip (Opus).
    private static func lastGranule(_ handle: FileHandle) -> Int64? {
        guard let size = try? handle.seekToEnd(), size > 27 else { return nil }
        let start = size > 65_536 ? size - 65_536 : 0
        guard (try? handle.seek(toOffset: start)) != nil, let tail = try? handle.readToEnd() else { return nil }
        let b = [UInt8](tail)
        var p = b.count - 27
        while p >= 0 {
            if b[p] == 0x4F, b[p + 1] == 0x67, b[p + 2] == 0x67, b[p + 3] == 0x53, b[p + 4] == 0 {
                let granule = Int64(bitPattern: UInt64(le(b, p + 6, 8)))
                if granule > 0 { return granule }
            }
            p -= 1
        }
        return nil
    }

    private static func le(_ b: [UInt8], _ p: Int, _ n: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in 0..<n where p + i < b.count { value |= UInt64(b[p + i]) << (8 * UInt64(i)) }
        return value
    }
}
