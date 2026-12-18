import Foundation

/// The codec inside an Ogg file. YouTube downloads are mostly Opus, older rips Vorbis.
enum OggCodec: Equatable {
    case opus(channels: Int, preSkip: Int, gainDB: Double)
    case vorbis
}

/// What the first two packets of an Ogg file say: codec and tags (Vorbis comments, as in FLAC).
struct OggInfo: Equatable {
    var codec: OggCodec
    var tags: FLACTags
}

/// Reads the packets of the first logical stream of an Ogg file, page by page.
/// Every length is bounds-checked; a damaged file ends the packets instead of crashing.
final class OggPacketReader {
    static let extensions: Set<String> = ["ogg", "oga", "opus"]
    private static let maxPacketBytes = 32 << 20

    private let handle: FileHandle
    private var serial: UInt32?
    private var partial: [UInt8] = []
    private var ready: [[UInt8]] = []
    private var finished = false

    init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
    }

    deinit { try? handle.close() }

    /// nil at the end of the stream (or at the first damaged page).
    func nextPacket() -> [UInt8]? {
        while ready.isEmpty, !finished {
            if !readPage() { finished = true }
        }
        return ready.isEmpty ? nil : ready.removeFirst()
    }

    private func readPage() -> Bool {
        guard let headerData = try? handle.read(upToCount: 27), headerData.count == 27 else { return false }
        let header = [UInt8](headerData)
        guard header[0] == 0x4F, header[1] == 0x67, header[2] == 0x67, header[3] == 0x53 else { return false }
        let pageSerial = UInt32(header[14]) | UInt32(header[15]) << 8 | UInt32(header[16]) << 16 | UInt32(header[17]) << 24
        let segmentCount = Int(header[26])
        guard let lacingData = try? handle.read(upToCount: segmentCount), lacingData.count == segmentCount else { return false }
        let lacing = [UInt8](lacingData)
        let bodyLength = lacing.reduce(0) { $0 + Int($1) }
        guard let bodyData = try? handle.read(upToCount: bodyLength), bodyData.count == bodyLength else { return false }
        if serial == nil { serial = pageSerial }
        // Other logical streams (e.g. a second chained song or a video track) are skipped.
        guard pageSerial == serial else { return true }
        let body = [UInt8](bodyData)
        var offset = 0
        for length in lacing {
            let size = Int(length)
            partial.append(contentsOf: body[offset..<(offset + size)])
            offset += size
            guard partial.count <= Self.maxPacketBytes else { return false }
            if size < 255 {
                ready.append(partial)
                partial = []
            }
        }
        return true
    }

    /// Codec and tags from the identification and comment packets.
    static func info(url: URL) -> OggInfo? {
        guard let reader = try? OggPacketReader(url: url), let first = reader.nextPacket() else { return nil }
        let codec: OggCodec
        if first.starts(with: Array("OpusHead".utf8)), first.count >= 19 {
            let channels = Int(first[9])
            let preSkip = Int(first[10]) | Int(first[11]) << 8
            let gain = Int16(bitPattern: UInt16(first[16]) | UInt16(first[17]) << 8)
            codec = .opus(channels: channels, preSkip: preSkip, gainDB: Double(gain) / 256)
        } else if first.starts(with: [0x01] + Array("vorbis".utf8)) {
            codec = .vorbis
        } else {
            return nil
        }
        var tags = FLACTags()
        if let second = reader.nextPacket() {
            let opusTags = Array("OpusTags".utf8)
            let vorbisTags = [0x03] + Array("vorbis".utf8)
            if second.starts(with: opusTags) {
                tags.comments = FLACMetadataParser.vorbisComments(Array(second.dropFirst(opusTags.count)))
            } else if second.starts(with: vorbisTags) {
                tags.comments = FLACMetadataParser.vorbisComments(Array(second.dropFirst(vorbisTags.count)))
            }
        }
        // Cover art in Ogg is a base64 FLAC picture block inside the comments.
        if let encoded = tags.first("METADATA_BLOCK_PICTURE"),
           let block = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters) {
            tags.picture = FLACMetadataParser.pictureData([UInt8](block))
        }
        tags.comments["METADATA_BLOCK_PICTURE"] = nil
        return OggInfo(codec: codec, tags: tags)
    }

    /// Granule position of the last page of the first stream: for Opus the sample count including pre-skip.
    static func lastGranule(url: URL) -> Int64? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 27), head.count == 27,
              let size = try? handle.seekToEnd() else { return nil }
        let serial = [UInt8](head)[14..<18]
        let tailLength = min(size, 256 << 10)
        guard (try? handle.seek(toOffset: size - tailLength)) != nil,
              let tailData = try? handle.readToEnd() else { return nil }
        let tail = [UInt8](tailData)
        var i = tail.count - 27
        while i >= 0 {
            if tail[i] == 0x4F, tail[i + 1] == 0x67, tail[i + 2] == 0x67, tail[i + 3] == 0x53,
               tail[(i + 14)..<(i + 18)].elementsEqual(serial) {
                var granule: UInt64 = 0
                for k in 0..<8 { granule |= UInt64(tail[i + 6 + k]) << (8 * UInt64(k)) }
                let value = Int64(bitPattern: granule)
                if value >= 0 { return value }
            }
            i -= 1
        }
        return nil
    }

    /// Samples in one Opus packet, from its TOC byte (RFC 6716, 3.1).
    static func opusSamples(in packet: [UInt8]) -> Int {
        guard let toc = packet.first else { return 0 }
        let config = Int(toc >> 3)
        let frameSamples: Int  // at 48 kHz
        switch config {
        case 0...11: frameSamples = [480, 960, 1920, 2880][config % 4]
        case 12...15: frameSamples = [480, 960][config % 2]
        default: frameSamples = [120, 240, 480, 960][config % 4]
        }
        let frames: Int
        switch toc & 0x03 {
        case 0: frames = 1
        case 1, 2: frames = 2
        default: frames = packet.count > 1 ? Int(packet[1] & 0x3F) : 0
        }
        return frameSamples * frames
    }
}
